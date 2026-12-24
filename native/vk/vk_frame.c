// native/vk/vk_frame.c (WS1): records the work of a frame, hands it to the chip, copies data in and out, shows the picture.
//
// Everything recorded goes into the open submission. A frame ends with one; `flush` makes more of them. Each has a number,
// its serial, and a fence that says when the chip is done with it. The draws of the screen have a command buffer of their
// own, which runs at the very end of the frame. So copies and calculations may still be recorded after screen_begin: they
// run before the first draw.
#include "vk_local.h"
#include <SDL3/SDL.h>
#include <SDL3/SDL_vulkan.h>
#include <stdlib.h>

enum { SLOTS = 8, MOST_PASSES = 128, RING_BYTES = 16 << 20, MOST_TOUCHED = 64, MOST_IMAGES = 16, NAME = 24 };
enum {
    WORK = VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT, ARGS = VK_PIPELINE_STAGE_DRAW_INDIRECT_BIT, COPY = VK_PIPELINE_STAGE_TRANSFER_BIT,
    DRAW = VK_PIPELINE_STAGE_VERTEX_SHADER_BIT | VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT,
};
static const uint64_t NOT_YET = UINT64_MAX;

typedef struct { VkQueryPool pool; int count; char names[MOST_PASSES][NAME + 1]; } Stamps;
typedef struct {                                        // one submission
    VkCommandBuffer cmd;
    VkFence fence;
    Stamps stamps;
    uint64_t serial, ring;                              // ring: how far the staging ring was filled
    bool open, under_way, reads;
    int frame;                                          // the frame that ended with it, or -1
} Slot;
typedef struct {                                        // one frame: the draws of its screen
    VkCommandBuffer cmd;
    VkSemaphore acquired;
    Stamps stamps;
    uint64_t first, last;                               // submissions from the opening of the screen to the end; last 0: still open
} Frame;

static VkCommandPool pool;
static Slot slots[SLOTS];
static Frame frames[FRAMES_UNDER_WAY];
static uint64_t serial = 1, finished, frame_number;
static char pass_name[NAME + 1];
static struct { PassTime list[MOST_PASSES]; int count; } gathering, shown;
VkRenderPass screen_pass;
bool screen_deep;
uint32_t headless_width = 1280, headless_height = 720, headless_turn;

static struct { VkBuffer buffer; Piece piece; uint64_t head, tail; } ring;      // data on its way to the chip
static struct { VkBuffer buffer; Piece piece; Ranges ranges; } back;            // data on its way back
typedef struct {
    uint32_t id;
    uint64_t serial, at, bytes;
    VkBuffer own;                                       // large ones have a buffer of their own
    Piece piece;
    uint32_t width, height, turn;                       // a screenshot: as the display has it
    bool swapped;                                       // blue comes first
} Ticket;
static struct { Ticket *list; int count, room; } tickets;
static struct { double ms; char names[60]; } longest;
static uint32_t last_ticket;                            // no number is used twice, not even after a lost device
typedef struct { uint64_t serial; VkBuffer buffer; VkImage image; VkImageView view; Piece piece; Pipeline *pipeline; } Dying;
static struct { Dying *list; int count, room; } dying;

static struct {
    VkSurfaceKHR surface;
    VkSwapchainKHR chain;
    VkFormat format;
    VkSurfaceTransformFlagBitsKHR transform;
    VkExtent2D asked;                                   // what the surface said when the chain was made
    uint32_t count, image, width, height, turn;         // size as the display has it; quarter turns clockwise
    VkImage images[MOST_IMAGES];
    VkImageView views[MOST_IMAGES];
    VkFramebuffer targets[MOST_IMAGES];
    VkSemaphore done[MOST_IMAGES];
    Piece piece;                                        // without a window: memory of the one image that stands in for the screen
    struct { VkImage image; VkImageView view; Piece piece; } depth;      // one for all pictures: a frame begins with an empty one
    int window_w, window_h;
    uint32_t age, shot;                                 // shot: ticket of the wanted screenshot
    int stale;                                          // 1: look whether it still fits, 2: make a new one
    bool open, visible, can_copy;
    float told[8];
} screen;
static Handle about;                                    // the buffer behind number 64

// ── Order: one kind of barrier, set where it is needed ──────────────────────────────────

static struct {
    VkPipelineStageFlags before;                        // what was recorded since the last barrier
    struct { uint64_t what, from, to; bool written; } touched[MOST_TOUCHED];    // by copies
    int count;
} order;

static void barrier(void) {
    if (!order.before) return;
    VkMemoryBarrier all = {
        .sType = VK_STRUCTURE_TYPE_MEMORY_BARRIER,
        .srcAccessMask = (order.before & (WORK | DRAW) ? VK_ACCESS_SHADER_WRITE_BIT : 0) | (order.before & COPY ? VK_ACCESS_TRANSFER_WRITE_BIT : 0),
        .dstAccessMask = VK_ACCESS_SHADER_READ_BIT | VK_ACCESS_SHADER_WRITE_BIT | VK_ACCESS_INDIRECT_COMMAND_READ_BIT | VK_ACCESS_TRANSFER_READ_BIT | VK_ACCESS_TRANSFER_WRITE_BIT,
    };
    vkCmdPipelineBarrier(frame_cmd(), order.before, WORK | ARGS | COPY | DRAW, 0, 1, &all, 0, NULL, 0, NULL);
    order.before = 0;
    order.count = 0;
}
void gfx_barrier(void) { barrier(); }

static void before_copy(uint64_t what, uint64_t from, uint64_t to, bool written) {
    bool clash = order.count == MOST_TOUCHED || (order.before & ~(VkPipelineStageFlags)COPY);
    for (int i = 0; i < order.count && !clash; i++)
        clash = order.touched[i].what == what && order.touched[i].from < to && from < order.touched[i].to && (written || order.touched[i].written);
    if (clash) barrier();
    order.touched[order.count].what = what;
    order.touched[order.count].from = from;
    order.touched[order.count].to = to;
    order.touched[order.count++].written = written;
    order.before |= COPY;
}
static void before_work(void) { if (order.before & COPY) barrier(); }

// ── Submissions ─────────────────────────────────────────────────────────────────────────

static void stamps_reset(Stamps *t, VkCommandBuffer cmd) {
    t->count = 0;
    if (t->pool) vkCmdResetQueryPool(cmd, t->pool, 0, MOST_PASSES);
}
static void stamp(Stamps *t, VkCommandBuffer cmd, const char *name) {
    if (!t->pool || t->count >= MOST_PASSES - 1 || (t->count && strcmp(t->names[t->count - 1], name) == 0)) return;
    SDL_strlcpy(t->names[t->count], name, NAME + 1);
    vkCmdWriteTimestamp(cmd, VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT, t->pool, (uint32_t)t->count++);
}
static void stamps_end(Stamps *t, VkCommandBuffer cmd) {
    if (t->pool && t->count) vkCmdWriteTimestamp(cmd, VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT, t->pool, (uint32_t)t->count);
}
static void gather(Stamps *t) {
    uint64_t at[MOST_PASSES];
    if (!t->pool || !t->count || vk.lost) return;
    VkResult r = vkGetQueryPoolResults(vk.device, t->pool, 0, (uint32_t)t->count + 1, sizeof at, at, 8, VK_QUERY_RESULT_64_BIT);
    uint64_t mask = vk.stamp_bits >= 64 ? UINT64_MAX : (1ull << vk.stamp_bits) - 1;
    for (int i = 0; r == VK_SUCCESS && i < t->count; i++) {
        PassTime one = { 0 };
        TEXT_SET(one.name, t->names[i]);
        int k = 0;                                      // the same name twice in a frame: one entry
        while (k < gathering.count && memcmp(&gathering.list[k].name, &one.name, sizeof one.name) != 0) k++;
        if (k == MOST_PASSES) break;
        if (k == gathering.count) gathering.list[gathering.count++] = one;
        gathering.list[k].ms += (float)((double)((at[i + 1] - at[i]) & mask) * (double)vk.about.limits.timestampPeriod / 1e6);
    }
    // The longest piece of work so far. A phone's driver gives up when one takes too long (often 2 s), so it is worth knowing how near we come.
    double all = r == VK_SUCCESS ? (double)((at[t->count] - at[0]) & mask) * (double)vk.about.limits.timestampPeriod / 1e6 : 0;
    if (all > longest.ms * 1.25 + 50) {
        longest.ms = all;
        SDL_snprintf(longest.names, sizeof longest.names, "%s to %s", t->names[0], t->names[t->count - 1]);
        host_logf(1, "the longest piece of work for the chip: %.0f ms, %s", all, longest.names);
    }
    t->count = 0;
}

static void bury(uint64_t safe) {                       // destroys what no submission uses any more
    int kept = 0;
    for (int i = 0; i < dying.count; i++) {
        Dying *d = &dying.list[i];
        if (d->serial > safe) { dying.list[kept++] = *d; continue; }
        if (d->view) vkDestroyImageView(vk.device, d->view, NULL);
        if (d->image) vkDestroyImage(vk.device, d->image, NULL);
        if (d->buffer) vkDestroyBuffer(vk.device, d->buffer, NULL);
        memory_give(&d->piece);
        pipeline_free(d->pipeline);
    }
    dying.count = kept;
}
void frame_later(VkBuffer buffer, VkImage image, VkImageView view, Piece piece, Pipeline *pipeline) {
    if (dying.count == dying.room) {
        int room = dying.room ? dying.room * 2 : 64;
        Dying *bigger = realloc(dying.list, (size_t)room * sizeof *bigger);
        if (!bigger) return;                            // out of memory: it stays until the end
        dying.list = bigger; dying.room = room;
    }
    dying.list[dying.count++] = (Dying){ serial, buffer, image, view, piece, pipeline };
}

static void retire(void) {                              // the oldest submission under way is done
    Slot *s = &slots[++finished % SLOTS];
    s->under_way = false;
    ring.tail = s->ring;
    gather(&s->stamps);
    if (s->frame < 0) return;
    gather(&frames[s->frame].stamps);
    shown = gathering;
    gathering.count = 0;
}
uint64_t frame_serial(void) { return serial; }
uint64_t frame_finished(void) {
    while (finished + 1 < serial && (vk.lost || vkGetFenceStatus(vk.device, slots[(finished + 1) % SLOTS].fence) == VK_SUCCESS)) retire();
    uint64_t safe = finished;                           // draws belong to the submission that ends their frame, maybe a later one
    for (int i = 0; i < FRAMES_UNDER_WAY; i++)
        if (frames[i].first && (!frames[i].last || frames[i].last > finished) && frames[i].first <= safe) safe = frames[i].first - 1;
    return safe;
}
void frame_wait(uint64_t until) {
    while (finished < until && finished + 1 < serial) {
        if (!vk.lost && !vk_ok(vkWaitForFences(vk.device, 1, &slots[(finished + 1) % SLOTS].fence, VK_TRUE, UINT64_MAX), "waiting for the chip")) vk.lost = true;
        retire();
    }
}

static bool cmd_begin(VkCommandBuffer cmd) {
    VkCommandBufferBeginInfo once = { .sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO, .flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT };
    return vk_ok(vkBeginCommandBuffer(cmd, &once), "starting to record");
}
VkCommandBuffer frame_cmd(void) {
    Slot *s = &slots[serial % SLOTS];
    if (s->open) return s->cmd;
    if (s->under_way) frame_wait(s->serial);
    cmd_begin(s->cmd);
    s->open = true;
    s->reads = false;
    stamps_reset(&s->stamps, s->cmd);
    if (pass_name[0]) stamp(&s->stamps, s->cmd, pass_name);
    return s->cmd;
}

static void to_host(VkCommandBuffer cmd) {              // copies out are complete for the processor when the fence is
    VkMemoryBarrier read = { .sType = VK_STRUCTURE_TYPE_MEMORY_BARRIER, .srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT, .dstAccessMask = VK_ACCESS_HOST_READ_BIT };
    vkCmdPipelineBarrier(cmd, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_PIPELINE_STAGE_HOST_BIT, 0, 1, &read, 0, NULL, 0, NULL);
}
static void names_of(const Stamps *t, char out[400]) {
    out[0] = 0;
    for (int k = 0; k < t->count; k++) { if (k) SDL_strlcat(out, ", ", 400); SDL_strlcat(out, t->names[k], 400); }
    if (!out[0]) SDL_strlcpy(out, "nothing that has a name", 400);
}
// The driver gave up: what the chip was busy with, for the log. Every piece of work that was handed over and did not come back, the oldest first.
void frames_say_lost(void) {
    char names[400];
    for (uint64_t i = finished + 1; i < serial && i <= finished + 8; i++) { names_of(&slots[i % SLOTS].stamps, names); host_logf(3, "the chip was at work on: %s", names); }
    host_logf(3, "%d pieces of work had not come back; %u MB of memory were in use; the longest piece before took %.0f ms (%s)", (int)(serial - 1 - finished),
              (unsigned)(memory_used() >> 20), longest.ms, longest.names[0] ? longest.names : "-");
}
static void submit(Frame *f) {                          // f: this submission ends the frame and shows its screen
    VkCommandBuffer list[2] = { frame_cmd(), f ? f->cmd : VK_NULL_HANDLE };
    Slot *s = &slots[serial % SLOTS];
    if (f) barrier();
    if (s->reads) to_host(s->cmd);
    stamps_end(&s->stamps, s->cmd);
    bool fine = vk_ok(vkEndCommandBuffer(s->cmd), "ending the recording"), show = f && !vk.headless;
    static const VkPipelineStageFlags where = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
    VkSubmitInfo info = {
        .sType = VK_STRUCTURE_TYPE_SUBMIT_INFO, .commandBufferCount = f ? 2 : 1, .pCommandBuffers = list,
        .waitSemaphoreCount = show, .pWaitSemaphores = f ? &f->acquired : NULL, .pWaitDstStageMask = &where,
        .signalSemaphoreCount = show, .pSignalSemaphores = &screen.done[screen.image],
    };
    if (!vk.lost) {
        vkResetFences(vk.device, 1, &s->fence);
        if (!fine || !vk_ok(vkQueueSubmit(vk.queue, 1, &info, s->fence), "handing work to the chip")) vk.lost = true;
        else if (vk.weak.longest_ms) {                  // tests: a watchdog, as phones have one
            frame_wait(serial - 1);                     // only this piece counts, not what waits before it
            if (vkWaitForFences(vk.device, 1, &s->fence, VK_TRUE, (uint64_t)vk.weak.longest_ms * 1000000) == VK_TIMEOUT) {
                char names[400];
                names_of(&s->stamps, names);
                host_logf(3, "test: a piece of work took more than %d ms, so the chip is lost: %s", vk.weak.longest_ms, names);
                vkWaitForFences(vk.device, 1, &s->fence, VK_TRUE, UINT64_MAX);       // a real one stops the work; this one only says so
                vk.lost = true;
            }
        }
    }
    s->open = false;
    s->under_way = true;
    s->serial = serial;
    s->ring = ring.head;
    s->frame = f ? (int)(f - frames) : -1;
    if (f) order.before |= DRAW;                        // what the draws read may only be overwritten after the next barrier
    serial++;
}

void gfx_flush(void) { if (slots[serial % SLOTS].open) submit(NULL); }

// ── Data in ─────────────────────────────────────────────────────────────────────────────

static uint8_t *staging(uint64_t bytes, VkBuffer *buffer, uint64_t *at) {
    if (bytes <= RING_BYTES / 4) {
        uint64_t start = (ring.head + 15) & ~15ull;
        if (start % RING_BYTES + bytes > RING_BYTES) start += RING_BYTES - start % RING_BYTES;
        if (start + bytes - ring.tail > RING_BYTES) frame_finished();
        if (start + bytes - ring.tail <= RING_BYTES) {
            ring.head = start + bytes;
            *buffer = ring.buffer;
            *at = start % RING_BYTES;
            return ring.piece.mapped + *at;
        }
    }
    Piece piece;                                        // too large, or the ring is full: a buffer for this one time
    if (!buffer_make(bytes, VK_BUFFER_USAGE_TRANSFER_SRC_BIT, FOR_WRITING, buffer, &piece)) return NULL;
    uint8_t *mapped = piece.mapped;
    frame_later(*buffer, VK_NULL_HANDLE, VK_NULL_HANDLE, piece, NULL);
    *at = 0;
    return mapped;
}

static uint64_t number_of(const void *handle) { return (uint64_t)(uintptr_t)handle; }

void gfx_write_buffer(const Handle *h, uint64_t offset, Bytes data) {
    Thing *t = thing(h, BUFFER, "write_buffer");
    if (!t || data.len <= 0) return;
    uint64_t bytes = (uint64_t)data.len;
    if (offset > t->bytes || bytes > t->bytes - offset) {
        host_complain("gfx::write_buffer: %llu bytes at %llu do not fit into a buffer of %llu", (unsigned long long)bytes, (unsigned long long)offset, (unsigned long long)t->bytes);
        return;
    }
    VkBufferCopy part = { .dstOffset = offset, .size = bytes };
    VkBuffer from;
    uint8_t *to = staging(bytes, &from, &part.srcOffset);
    if (!to) return;
    memcpy(to, data.data, bytes);
    thing_keep(t, offset, data);
    before_copy(number_of(t->buffer), offset, offset + bytes, true);
    vkCmdCopyBuffer(frame_cmd(), from, t->buffer, 1, &part);
}

void gfx_write_texture(const Handle *h, Bytes data) {
    Thing *t = thing(h, TEXTURE, "write_texture");
    if (!t) return;
    if ((uint64_t)data.len != t->bytes) {
        host_complain("gfx::write_texture: this texture has %llu bytes (%u x %u x %u, %s), but %llu came", (unsigned long long)t->bytes, t->width, t->height, t->depth,
                  formats[t->format].name, (unsigned long long)data.len);
        return;
    }
    VkBufferImageCopy part = { .imageSubresource = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1 }, .imageExtent = { t->width, t->height, t->depth } };
    VkBuffer from;
    uint8_t *to = staging(t->bytes, &from, &part.bufferOffset);
    if (!to) return;
    memcpy(to, data.data, t->bytes);
    thing_keep(t, 0, data);
    before_copy(number_of(t->image), 0, 1, true);
    vkCmdCopyBufferToImage(frame_cmd(), from, t->image, VK_IMAGE_LAYOUT_GENERAL, 1, &part);
}

void frame_clear_buffer(VkBuffer b, uint64_t bytes) {
    before_copy(number_of(b), 0, bytes, true);
    vkCmdFillBuffer(frame_cmd(), b, 0, VK_WHOLE_SIZE, 0);
}
static void change_layout(VkCommandBuffer cmd, VkImage i, VkImageLayout from, VkImageLayout to, VkPipelineStageFlags after, VkAccessFlags then) {
    VkImageMemoryBarrier b = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER, .dstAccessMask = then, .oldLayout = from, .newLayout = to,
        .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED, .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
        .image = i, .subresourceRange = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1 },
    };
    vkCmdPipelineBarrier(cmd, COPY, after, 0, 0, NULL, 0, NULL, 1, &b);
}
void frame_clear_image(VkImage i) {                     // from here on it stays in the one layout that allows everything
    change_layout(frame_cmd(), i, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_GENERAL, COPY, VK_ACCESS_TRANSFER_WRITE_BIT);
    before_copy(number_of(i), 0, 1, true);
    VkClearColorValue nothing = { 0 };
    VkImageSubresourceRange all = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1 };
    vkCmdClearColorImage(frame_cmd(), i, VK_IMAGE_LAYOUT_GENERAL, &nothing, 1, &all);
}

// ── Data back ───────────────────────────────────────────────────────────────────────────

static Ticket *ticket_new(void) {
    if (tickets.count == tickets.room) {
        int room = tickets.room ? tickets.room * 2 : 64;
        Ticket *bigger = realloc(tickets.list, (size_t)room * sizeof *bigger);
        if (!bigger) return NULL;
        tickets.list = bigger; tickets.room = room;
    }
    Ticket *t = &tickets.list[tickets.count++];
    if (!++last_ticket) last_ticket = 1;
    *t = (Ticket){ .id = last_ticket, .serial = NOT_YET };
    return t;
}
static bool ticket_room(Ticket *t, uint64_t bytes, VkBuffer *to) {
    t->bytes = bytes;
    if (bytes <= RING_BYTES / 4 && ranges_take(&back.ranges, bytes, 16, &t->at)) { *to = back.buffer; return true; }
    t->at = 0;
    if (!buffer_make(bytes, VK_BUFFER_USAGE_TRANSFER_DST_BIT, FOR_READING, &t->own, &t->piece)) { t->own = VK_NULL_HANDLE; t->bytes = 0; return false; }
    *to = t->own;
    return true;
}
static void ticket_end(int i) {
    Ticket *t = &tickets.list[i];
    if (t->own) frame_later(t->own, VK_NULL_HANDLE, VK_NULL_HANDLE, t->piece, NULL);
    else if (t->bytes) ranges_give(&back.ranges, t->at, t->bytes);
    tickets.list[i] = tickets.list[--tickets.count];
}

uint32_t gfx_read_later(const Handle *h, uint64_t offset, uint64_t bytes) {
    Thing *b = thing(h, BUFFER, "read_later");
    if (!b || !bytes) return 0;
    if (offset > b->bytes || bytes > b->bytes - offset) {
        host_complain("gfx::read_later: bytes %llu to %llu do not lie in a buffer of %llu", (unsigned long long)offset, (unsigned long long)(offset + bytes), (unsigned long long)b->bytes);
        return 0;
    }
    Ticket *t = ticket_new();
    VkBuffer to;
    if (!t) return 0;
    if (!ticket_room(t, bytes, &to)) { ticket_end(tickets.count - 1); return 0; }
    before_copy(number_of(b->buffer), offset, offset + bytes, false);
    VkBufferCopy part = { offset, t->at, bytes };
    vkCmdCopyBuffer(frame_cmd(), b->buffer, to, 1, &part);
    slots[serial % SLOTS].reads = true;
    t->serial = serial;
    return t->id;
}

static void read_picture(const Ticket *t, const uint8_t *from, Out out) {     // turned upright, red first, opaque
    uint32_t w = t->turn & 1 ? t->height : t->width, h = t->turn & 1 ? t->width : t->height;
    for (uint32_t y = 0; y < h; y++) {
        uint8_t line[256 * 4];
        for (uint32_t x = 0, n = 0; x < w; x++) {
            uint32_t px = t->turn == 0 ? x : t->turn == 1 ? t->width - 1 - y : t->turn == 2 ? t->width - 1 - x : y;
            uint32_t py = t->turn == 0 ? y : t->turn == 1 ? x : t->turn == 2 ? t->height - 1 - y : t->height - 1 - x;
            const uint8_t *p = from + ((uint64_t)py * t->width + px) * 4;
            line[n * 4] = p[t->swapped ? 2 : 0]; line[n * 4 + 1] = p[1]; line[n * 4 + 2] = p[t->swapped ? 0 : 2]; line[n * 4 + 3] = 255;
            if (++n == 256 || x == w - 1) { out_bytes(out, line, (int64_t)n * 4); n = 0; }
        }
    }
}

bool gfx_read(uint32_t id, Out out, bool wait) {
    int i = 0;
    while (i < tickets.count && tickets.list[i].id != id) i++;
    if (i == tickets.count || !id) return false;
    uint64_t due = tickets.list[i].serial;
    if (due == NOT_YET) return false;                   // a screenshot of the frame that is still being recorded
    if (due > finished) frame_finished();
    if (due > finished) {
        if (!wait) return false;
        if (due >= serial) gfx_flush();
        frame_wait(due);
    }
    if (vk.lost) return false;
    const Ticket *t = &tickets.list[i];
    const uint8_t *from = t->own ? t->piece.mapped : back.piece.mapped + t->at;
    if (t->width) read_picture(t, from, out); else out_bytes(out, from, (int64_t)t->bytes);
    ticket_end(i);
    return true;
}

// ── Work ────────────────────────────────────────────────────────────────────────────────

void gfx_pass(Bytes name) {
    SDL_snprintf(pass_name, sizeof pass_name, "%.*s", (int)name.len, (const char *)name.data);
    VkCommandBuffer cmd = frame_cmd();
    if (pass_name[0]) stamp(&slots[serial % SLOTS].stamps, cmd, pass_name);
}
void gfx_run(const Handle *p, Bytes push, uint32_t x, uint32_t y, uint32_t z) {
    if (!x || !y || !z) return;
    const uint32_t *most = vk.about.limits.maxComputeWorkGroupCount;
    if (x > most[0] || y > most[1] || z > most[2]) {
        host_complain("gfx::run: %u x %u x %u groups, but this chip allows %u x %u x %u", x, y, z, most[0], most[1], most[2]);
        return;
    }
    before_work();
    if (!pipeline_bind(frame_cmd(), p, push, false)) return;
    vkCmdDispatch(frame_cmd(), x, y, z);
    order.before |= WORK;
}
void gfx_run_indirect(const Handle *p, Bytes push, const Handle *args, uint64_t offset) {
    Thing *a = thing(args, BUFFER, "run_indirect");
    if (!a) return;
    if (offset % 4 || offset > a->bytes || a->bytes - offset < 12) { host_complain("gfx::run_indirect: no three numbers at %llu", (unsigned long long)offset); return; }
    before_work();
    if (!pipeline_bind(frame_cmd(), p, push, false)) return;
    vkCmdDispatchIndirect(frame_cmd(), a->buffer, offset);
    order.before |= WORK | ARGS;
}

// ── The screen ──────────────────────────────────────────────────────────────────────────

static float behind[3];                                 // the colour of a picture before anything is drawn
void gfx_deep_screen(float red, float green, float blue) {
    behind[0] = red; behind[1] = green; behind[2] = blue;
    if (!vk.device) screen_deep = true;
}
static bool open_depth(void) {
    if (!screen_deep) return true;
    VkImageCreateInfo info = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO, .imageType = VK_IMAGE_TYPE_2D, .format = VK_FORMAT_D16_UNORM, .extent = { screen.width, screen.height, 1 },
        .mipLevels = 1, .arrayLayers = 1, .samples = VK_SAMPLE_COUNT_1_BIT, .tiling = VK_IMAGE_TILING_OPTIMAL, .usage = VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT,
    };
    VkMemoryRequirements needs;
    if (!vk_ok(vkCreateImage(vk.device, &info, NULL, &screen.depth.image), "making the depth buffer")) { screen.depth.image = VK_NULL_HANDLE; return false; }
    vkGetImageMemoryRequirements(vk.device, screen.depth.image, &needs);
    if (!memory_take(needs, FOR_IMAGES, &screen.depth.piece) || !vk_ok(vkBindImageMemory(vk.device, screen.depth.image, screen.depth.piece.memory, screen.depth.piece.at), "placing the depth buffer")) return false;
    VkImageViewCreateInfo look = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO, .image = screen.depth.image, .viewType = VK_IMAGE_VIEW_TYPE_2D, .format = VK_FORMAT_D16_UNORM,
        .subresourceRange = { VK_IMAGE_ASPECT_DEPTH_BIT, 0, 1, 0, 1 },
    };
    return vk_ok(vkCreateImageView(vk.device, &look, NULL, &screen.depth.view), "looking at the depth buffer");
}
static void close_depth(void) {                         // the chip is idle
    if (screen.depth.view) vkDestroyImageView(vk.device, screen.depth.view, NULL);
    if (screen.depth.image) { vkDestroyImage(vk.device, screen.depth.image, NULL); memory_give(&screen.depth.piece); }
    memset(&screen.depth, 0, sizeof screen.depth);
}
static bool make_target(uint32_t i) {
    VkImageViewCreateInfo look = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO, .image = screen.images[i], .viewType = VK_IMAGE_VIEW_TYPE_2D, .format = screen.format,
        .subresourceRange = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1 },
    };
    VkSemaphoreCreateInfo semaphore = { .sType = VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO };
    if (!vk_ok(vkCreateImageView(vk.device, &look, NULL, &screen.views[i]), "looking at the screen")) return false;
    VkImageView both[2] = { screen.views[i], screen.depth.view };
    VkFramebufferCreateInfo target = {
        .sType = VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO, .renderPass = screen_pass, .attachmentCount = screen_deep ? 2 : 1, .pAttachments = both,
        .width = screen.width, .height = screen.height, .layers = 1,
    };
    return vk_ok(vkCreateFramebuffer(vk.device, &target, NULL, &screen.targets[i]), "drawing on the screen") &&
           vk_ok(vkCreateSemaphore(vk.device, &semaphore, NULL, &screen.done[i]), "making a signal");
}
static void close_targets(void) {
    for (uint32_t i = 0; i < screen.count; i++) {
        if (screen.targets[i]) vkDestroyFramebuffer(vk.device, screen.targets[i], NULL);
        if (screen.views[i]) vkDestroyImageView(vk.device, screen.views[i], NULL);
        if (screen.done[i]) vkDestroySemaphore(vk.device, screen.done[i], NULL);
        screen.targets[i] = VK_NULL_HANDLE; screen.views[i] = VK_NULL_HANDLE; screen.done[i] = VK_NULL_HANDLE;
    }
    screen.count = 0;
    close_depth();
}
static void close_surface(void) {
    if (!screen.surface) return;
    vkDeviceWaitIdle(vk.device);
    close_targets();
    if (screen.chain) vkDestroySwapchainKHR(vk.device, screen.chain, NULL);
    vkDestroySurfaceKHR(vk.instance, screen.surface, NULL);
    screen.chain = VK_NULL_HANDLE;
    screen.surface = VK_NULL_HANDLE;
}

static bool open_surface(void) {
    static int tries;                                   // Android may take the window away before the game hears of it: then the next frame knows
    if (!SDL_Vulkan_CreateSurface(window_get(), vk.instance, NULL, &screen.surface)) {
        if (++tries == (ON_ANDROID ? 120 : 1)) host_complain("vulkan: no surface for the window: %s", SDL_GetError());
        screen.surface = VK_NULL_HANDLE;
        return false;
    }
    tries = 0;
    screen.age = window_surface_age();
    window_tell_rate();
    VkBool32 works = VK_FALSE;
    vkGetPhysicalDeviceSurfaceSupportKHR(vk.physical, vk.family, screen.surface, &works);
    VkSurfaceFormatKHR list[64];
    uint32_t n = 64;
    VkResult r = vkGetPhysicalDeviceSurfaceFormatsKHR(vk.physical, screen.surface, &n, list);
    static const VkFormat wish[] = { VK_FORMAT_R8G8B8A8_UNORM, VK_FORMAT_B8G8R8A8_UNORM, VK_FORMAT_A8B8G8R8_UNORM_PACK32 };
    VkFormat found = VK_FORMAT_UNDEFINED;
    for (size_t k = 0; k < SDL_arraysize(wish) && !found; k++)
        for (uint32_t i = 0; r >= 0 && i < n; i++)
            if (list[i].format == wish[k] && list[i].colorSpace == VK_COLOR_SPACE_SRGB_NONLINEAR_KHR) found = wish[k];
    if (!works || !found || (screen.format && found != screen.format)) {
        host_complain("vulkan: this chip cannot draw into the window (works %d, format %d, before %d)", works, (int)found, (int)screen.format);
        close_surface();
        return false;
    }
    screen.format = found;
    return true;
}

static bool open_chain(int window_w, int window_h) {
    VkSurfaceCapabilitiesKHR can;
    VkResult r = vkGetPhysicalDeviceSurfaceCapabilitiesKHR(vk.physical, screen.surface, &can);
    if (r == VK_ERROR_SURFACE_LOST_KHR) { close_surface(); return false; }
    if (!vk_ok(r, "asking about the screen")) return false;
    VkExtent2D size = can.currentExtent;
    if (size.width == UINT32_MAX) {                     // the window decides (Wayland)
        size.width = SDL_clamp((uint32_t)window_w, can.minImageExtent.width, can.maxImageExtent.width);
        size.height = SDL_clamp((uint32_t)window_h, can.minImageExtent.height, can.maxImageExtent.height);
    }
    if (!size.width || !size.height) return false;      // minimised
    if (screen.chain && screen.stale < 2 && size.width == screen.asked.width && size.height == screen.asked.height && can.currentTransform == screen.transform) {
        screen.stale = 0;                               // only "not perfect", and a new one would be the same
        screen.window_w = window_w; screen.window_h = window_h;
        return true;
    }
    vkDeviceWaitIdle(vk.device);
    close_targets();
    screen.asked = size;
    screen.transform = can.currentTransform;
    screen.turn = can.currentTransform == VK_SURFACE_TRANSFORM_ROTATE_90_BIT_KHR ? 1 : can.currentTransform == VK_SURFACE_TRANSFORM_ROTATE_180_BIT_KHR ? 2 :
                  can.currentTransform == VK_SURFACE_TRANSFORM_ROTATE_270_BIT_KHR ? 3 : 0;
    screen.width = screen.turn & 1 ? size.height : size.width;       // a turned display wants its own sides
    screen.height = screen.turn & 1 ? size.width : size.height;
    screen.can_copy = can.supportedUsageFlags & VK_IMAGE_USAGE_TRANSFER_SRC_BIT;
    VkCompositeAlphaFlagBitsKHR alpha = VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR;
    while (!(can.supportedCompositeAlpha & alpha) && alpha < VK_COMPOSITE_ALPHA_INHERIT_BIT_KHR) alpha = (VkCompositeAlphaFlagBitsKHR)(alpha << 1);
    uint32_t images = SDL_max(can.minImageCount, 3u);
    if (can.maxImageCount && images > can.maxImageCount) images = can.maxImageCount;
    VkSwapchainKHR old = screen.chain;
    VkSwapchainCreateInfoKHR info = {
        .sType = VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR, .surface = screen.surface, .minImageCount = images, .imageFormat = screen.format,
        .imageColorSpace = VK_COLOR_SPACE_SRGB_NONLINEAR_KHR, .imageExtent = { screen.width, screen.height }, .imageArrayLayers = 1,
        .imageUsage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | (screen.can_copy ? VK_IMAGE_USAGE_TRANSFER_SRC_BIT : 0),
        .preTransform = screen.turn || can.currentTransform == VK_SURFACE_TRANSFORM_IDENTITY_BIT_KHR ? can.currentTransform : VK_SURFACE_TRANSFORM_IDENTITY_BIT_KHR,
        .compositeAlpha = alpha, .presentMode = VK_PRESENT_MODE_FIFO_KHR, .clipped = VK_TRUE, .oldSwapchain = old,
    };
    r = vkCreateSwapchainKHR(vk.device, &info, NULL, &screen.chain);
    if (old) vkDestroySwapchainKHR(vk.device, old, NULL);
    if (r < 0) screen.chain = VK_NULL_HANDLE;
    if (r == VK_ERROR_SURFACE_LOST_KHR || r == VK_ERROR_NATIVE_WINDOW_IN_USE_KHR) { close_surface(); return false; }
    if (!vk_ok(r, "making the pictures of the screen")) return false;
    uint32_t n = MOST_IMAGES;
    if (!vk_ok(vkGetSwapchainImagesKHR(vk.device, screen.chain, &n, screen.images), "taking the pictures of the screen")) return false;
    screen.count = n;
    if (!open_depth()) return false;
    for (uint32_t i = 0; i < n; i++) if (!make_target(i)) return false;
    screen.stale = 0;
    screen.window_w = window_w; screen.window_h = window_h;
    host_logf(1, "screen: %u x %u, turned %u degrees, %u pictures, format %d", screen.width, screen.height, screen.turn * 90, n, (int)screen.format);
    return true;
}

static bool screen_ready(void) {
    if (vk.headless) return screen.count > 0;
    if (!window_in_front()) return false;
    if (screen.surface && screen.age != window_surface_age()) close_surface();
    if (!screen.surface && !open_surface()) return false;
    int w = 0, h = 0;
    SDL_GetWindowSizeInPixels(window_get(), &w, &h);
    // Android tells a new size only after the next picture, and never says that the old one no longer fits. So ask every time;
    // the answer comes from the app's own memory.
    if (ON_ANDROID && !screen.stale) screen.stale = 1;
    return screen.chain && !screen.stale && w == screen.window_w && h == screen.window_h ? true : open_chain(w, h);
}
static bool fetch_image(Frame *f) {
    screen.image = 0;
    for (int i = 0; i < 3 && !vk.lost && screen_ready(); i++) {
        if (vk.headless) return true;
        VkResult r = vkAcquireNextImageKHR(vk.device, screen.chain, 1000000000, f->acquired, VK_NULL_HANDLE, &screen.image);
        if (r == VK_SUBOPTIMAL_KHR) screen.stale = SDL_max(screen.stale, 1);
        if (r == VK_SUCCESS || r == VK_SUBOPTIMAL_KHR) return true;
        if (r == VK_ERROR_OUT_OF_DATE_KHR) screen.stale = 2;
        else if (r == VK_ERROR_SURFACE_LOST_KHR) close_surface();
        else { if (r != VK_TIMEOUT && r != VK_NOT_READY) vk_ok(r, "taking a picture of the screen"); return false; }
    }
    return false;
}

static void tell_shaders(void) {                        // number 64: how the display is turned, and how large the screen is
    static const float turns[4][4] = { { 1, 0, 0, 1 }, { 0, 1, -1, 0 }, { -1, 0, 0, -1 }, { 0, -1, 1, 0 } };
    WindowInfo window = { 0 };
    if (!vk.headless) host_window(&window);
    float now[8];
    memcpy(now, turns[screen.turn], sizeof turns[0]);
    now[4] = (float)(screen.turn & 1 ? screen.height : screen.width);
    now[5] = (float)(screen.turn & 1 ? screen.width : screen.height);
    now[6] = window.width > 0 ? window.width : now[4];
    now[7] = window.height > 0 ? window.height : now[5];
    if (memcmp(now, screen.told, sizeof now) == 0) return;
    memcpy(screen.told, now, sizeof now);
    gfx_write_buffer(&about, 0, (Bytes){ (const uint8_t *)now, sizeof now });
}

void gfx_surface_size(uint32_t *width, uint32_t *height) {
    *width = screen.turn & 1 ? screen.height : screen.width;
    *height = screen.turn & 1 ? screen.width : screen.height;
}

static Frame *this_frame(void) {                        // its slot is free when the frame three before it is done
    Frame *f = &frames[frame_number % FRAMES_UNDER_WAY];
    if (f->last) { frame_wait(f->last); f->first = f->last = 0; }
    return f;
}

void gfx_frame_begin(void) {
    this_frame();
    if (device_gone()) device_again();
    pass_name[0] = 0;
    bury(frame_finished());
    for (int i = tickets.count - 1; i >= 0; i--)        // nobody came to fetch it
        if (tickets.list[i].serial != NOT_YET && tickets.list[i].serial + 600 < serial) ticket_end(i);
}

void gfx_screen_begin(void) {
    if (screen.open) return;
    Frame *f = this_frame();
    screen.open = true;
    screen.visible = fetch_image(f);
    if (!screen.visible) return;
    f->first = serial;
    tell_shaders();
    cmd_begin(f->cmd);
    stamps_reset(&f->stamps, f->cmd);
    stamp(&f->stamps, f->cmd, "screen");
    VkClearValue empty[2] = { { .color = { .float32 = { behind[0], behind[1], behind[2], 1 } } }, { .depthStencil = { 1, 0 } } };
    VkRenderPassBeginInfo begin = {
        .sType = VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO, .renderPass = screen_pass, .framebuffer = screen.targets[screen.image],
        .renderArea = { { 0, 0 }, { screen.width, screen.height } }, .clearValueCount = screen_deep ? 2 : 1, .pClearValues = empty,
    };
    VkViewport view = { 0, 0, (float)screen.width, (float)screen.height, 0, 1 };
    vkCmdBeginRenderPass(f->cmd, &begin, VK_SUBPASS_CONTENTS_INLINE);
    vkCmdSetViewport(f->cmd, 0, 1, &view);
    vkCmdSetScissor(f->cmd, 0, 1, &begin.renderArea);
}

void gfx_draw(const Handle *p, Bytes push, uint32_t vertices, uint32_t instances, uint32_t first) {
    if (!screen.open) { host_complain("gfx::draw: only between screen_begin and frame_end"); return; }
    if (!screen.visible || !vertices || !instances) return;
    VkCommandBuffer cmd = frames[frame_number % FRAMES_UNDER_WAY].cmd;
    if (pipeline_bind(cmd, p, push, true)) vkCmdDraw(cmd, vertices, instances, first, 0);
}

uint32_t gfx_screenshot(void) {
    if (!screen.shot) { Ticket *t = ticket_new(); screen.shot = t ? t->id : 0; }
    return screen.shot;
}
static void take_shot(VkCommandBuffer cmd) {            // after the last draw
    int i = 0;
    while (i < tickets.count && tickets.list[i].id != screen.shot) i++;
    screen.shot = 0;
    if (i == tickets.count) return;
    Ticket *t = &tickets.list[i];
    VkBuffer to;
    if (!screen.can_copy || !ticket_room(t, (uint64_t)screen.width * screen.height * 4, &to)) { host_complain("this screen gives no screenshots"); ticket_end(i); return; }
    VkBufferImageCopy part = { .bufferOffset = t->at, .imageSubresource = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1 }, .imageExtent = { screen.width, screen.height, 1 } };
    VkImage from = screen.images[screen.image];
    if (!vk.headless) change_layout(cmd, from, VK_IMAGE_LAYOUT_PRESENT_SRC_KHR, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, COPY, VK_ACCESS_TRANSFER_READ_BIT);
    vkCmdCopyImageToBuffer(cmd, from, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, to, 1, &part);
    if (!vk.headless) change_layout(cmd, from, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, VK_IMAGE_LAYOUT_PRESENT_SRC_KHR, VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT, 0);
    to_host(cmd);
    t->width = screen.width; t->height = screen.height; t->turn = screen.turn;
    t->swapped = screen.format == VK_FORMAT_B8G8R8A8_UNORM;
    t->serial = serial;
}

void gfx_frame_end(void) {
    if (!screen.open && (!vk.headless || screen.shot)) gfx_screen_begin();
    Frame *f = &frames[frame_number % FRAMES_UNDER_WAY];
    static uint64_t last_end;
    if (screen.open && screen.visible) {
        vkCmdEndRenderPass(f->cmd);
        stamps_end(&f->stamps, f->cmd);
        frame_cmd();                                    // may have to wait for a slot, before the serial is noted
        if (screen.shot) take_shot(f->cmd);
        if (!vk_ok(vkEndCommandBuffer(f->cmd), "ending the drawing")) vk.lost = true;
        submit(f);
        if (!vk.headless && !vk.lost) {
            VkPresentInfoKHR show = {
                .sType = VK_STRUCTURE_TYPE_PRESENT_INFO_KHR, .waitSemaphoreCount = 1, .pWaitSemaphores = &screen.done[screen.image],
                .swapchainCount = 1, .pSwapchains = &screen.chain, .pImageIndices = &screen.image,
            };
            VkResult r = vkQueuePresentKHR(vk.queue, &show);
            if (r == VK_SUBOPTIMAL_KHR) screen.stale = SDL_max(screen.stale, 1);
            else if (r == VK_ERROR_OUT_OF_DATE_KHR) screen.stale = 2;
            else if (r == VK_ERROR_SURFACE_LOST_KHR) close_surface();
            else vk_ok(r, "showing the picture");
        }
    } else {
        if (screen.shot) { for (int i = 0; i < tickets.count; i++) if (tickets.list[i].id == screen.shot) { ticket_end(i); break; } screen.shot = 0; }
        frame_cmd();
        submit(NULL);
        if (!vk.headless) {                             // nothing waits for the display now, so the clock does
            uint64_t now = SDL_GetTicksNS();
            if (now - last_end < 16000000) SDL_DelayNS(16000000 - (now - last_end));
        }
    }
    last_end = SDL_GetTicksNS();
    f->last = serial - 1;
    screen.open = false;
    frame_number++;
}

void gfx_times(Out out) { frame_finished(); out_add(out, shown.list, shown.count, sizeof shown.list[0]); }

// ── Start and end ───────────────────────────────────────────────────────────────────────

static bool open_pass(void) {
    VkAttachmentDescription picture = {
        .format = screen.format, .samples = VK_SAMPLE_COUNT_1_BIT, .loadOp = VK_ATTACHMENT_LOAD_OP_CLEAR, .storeOp = VK_ATTACHMENT_STORE_OP_STORE,
        .stencilLoadOp = VK_ATTACHMENT_LOAD_OP_DONT_CARE, .stencilStoreOp = VK_ATTACHMENT_STORE_OP_DONT_CARE, .initialLayout = VK_IMAGE_LAYOUT_UNDEFINED,
        .finalLayout = vk.headless ? VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL : VK_IMAGE_LAYOUT_PRESENT_SRC_KHR,
    };
    VkAttachmentDescription list[2] = { picture, {      // the depth is never stored: on a phone it stays inside the chip
        .format = VK_FORMAT_D16_UNORM, .samples = VK_SAMPLE_COUNT_1_BIT, .loadOp = VK_ATTACHMENT_LOAD_OP_CLEAR, .storeOp = VK_ATTACHMENT_STORE_OP_DONT_CARE,
        .stencilLoadOp = VK_ATTACHMENT_LOAD_OP_DONT_CARE, .stencilStoreOp = VK_ATTACHMENT_STORE_OP_DONT_CARE, .initialLayout = VK_IMAGE_LAYOUT_UNDEFINED,
        .finalLayout = VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL,
    } };
    VkAttachmentReference here = { 0, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL }, deep = { 1, VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL };
    VkSubpassDescription only = { .pipelineBindPoint = VK_PIPELINE_BIND_POINT_GRAPHICS, .colorAttachmentCount = 1, .pColorAttachments = &here, .pDepthStencilAttachment = screen_deep ? &deep : NULL };
    enum { OUTPUT = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT };
    VkPipelineStageFlags depths = screen_deep ? VK_PIPELINE_STAGE_EARLY_FRAGMENT_TESTS_BIT | VK_PIPELINE_STAGE_LATE_FRAGMENT_TESTS_BIT : 0;
    VkAccessFlags kept = screen_deep ? VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_WRITE_BIT : 0, looks = screen_deep ? VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_READ_BIT : 0;
    VkSubpassDependency around[2] = {
        { VK_SUBPASS_EXTERNAL, 0, OUTPUT | COPY | depths, OUTPUT | depths, VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT | kept, VK_ACCESS_COLOR_ATTACHMENT_READ_BIT | VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT | kept | looks, 0 },
        { 0, VK_SUBPASS_EXTERNAL, OUTPUT, COPY, VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT, VK_ACCESS_TRANSFER_READ_BIT, 0 },
    };
    VkRenderPassCreateInfo info = {
        .sType = VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO, .attachmentCount = screen_deep ? 2 : 1, .pAttachments = list, .subpassCount = 1, .pSubpasses = &only,
        .dependencyCount = 2, .pDependencies = around,
    };
    return vk_ok(vkCreateRenderPass(vk.device, &info, NULL, &screen_pass), "making the render pass");
}
static bool open_picture(void) {                        // without a window: one image stands in for the screen
    VkImageCreateInfo info = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO, .imageType = VK_IMAGE_TYPE_2D, .format = screen.format, .extent = { screen.width, screen.height, 1 },
        .mipLevels = 1, .arrayLayers = 1, .samples = VK_SAMPLE_COUNT_1_BIT, .tiling = VK_IMAGE_TILING_OPTIMAL,
        .usage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT,
    };
    VkMemoryRequirements needs;
    if (!vk_ok(vkCreateImage(vk.device, &info, NULL, &screen.images[0]), "making the picture")) return false;
    screen.count = 1;
    screen.can_copy = true;
    vkGetImageMemoryRequirements(vk.device, screen.images[0], &needs);
    return memory_take(needs, FOR_IMAGES, &screen.piece) &&
           vk_ok(vkBindImageMemory(vk.device, screen.images[0], screen.piece.memory, screen.piece.at), "placing the picture") && open_depth() && make_target(0);
}
static bool stamps_open(Stamps *t) {
    VkQueryPoolCreateInfo info = { .sType = VK_STRUCTURE_TYPE_QUERY_POOL_CREATE_INFO, .queryType = VK_QUERY_TYPE_TIMESTAMP, .queryCount = MOST_PASSES };
    if (!vk.stamp_bits || !(vk.about.limits.timestampPeriod > 0)) return true;      // this chip has no clock: times() stays empty
    return vk_ok(vkCreateQueryPool(vk.device, &info, NULL, &t->pool), "making the clock");
}

bool frames_open(void) {
    VkCommandPoolCreateInfo own = { .sType = VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO, .flags = VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT, .queueFamilyIndex = vk.family };
    if (!vk_ok(vkCreateCommandPool(vk.device, &own, NULL, &pool), "making the recorder")) return false;
    VkCommandBufferAllocateInfo one = { .sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO, .commandPool = pool, .level = VK_COMMAND_BUFFER_LEVEL_PRIMARY, .commandBufferCount = 1 };
    VkFenceCreateInfo fence = { .sType = VK_STRUCTURE_TYPE_FENCE_CREATE_INFO };
    VkSemaphoreCreateInfo semaphore = { .sType = VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO };
    for (int i = 0; i < SLOTS; i++)
        if (!vk_ok(vkAllocateCommandBuffers(vk.device, &one, &slots[i].cmd), "making the recorder") ||
            !vk_ok(vkCreateFence(vk.device, &fence, NULL, &slots[i].fence), "making a signal") || !stamps_open(&slots[i].stamps)) return false;
    for (int i = 0; i < FRAMES_UNDER_WAY; i++)
        if (!vk_ok(vkAllocateCommandBuffers(vk.device, &one, &frames[i].cmd), "making the recorder") ||
            !vk_ok(vkCreateSemaphore(vk.device, &semaphore, NULL, &frames[i].acquired), "making a signal") || !stamps_open(&frames[i].stamps)) return false;
    if (!buffer_make(RING_BYTES, VK_BUFFER_USAGE_TRANSFER_SRC_BIT, FOR_WRITING, &ring.buffer, &ring.piece) ||
        !buffer_make(RING_BYTES, VK_BUFFER_USAGE_TRANSFER_DST_BIT, FOR_READING, &back.buffer, &back.piece)) return false;
    ranges_begin(&back.ranges, RING_BYTES);
    if (!thing_at(&about)) gfx_buffer(sizeof screen.told, &about);
    numbers[NUMBER_SCREEN] = about;
    if (vk.headless) {
        screen.format = VK_FORMAT_R8G8B8A8_UNORM;
        screen.turn = headless_turn;                    // tests: a display that is built in sideways
        screen.width = screen.turn & 1 ? headless_height : headless_width;
        screen.height = screen.turn & 1 ? headless_width : headless_height;
        return open_pass() && open_picture();
    }
    if (!open_surface() || !open_pass()) return false;
    screen_ready();                                     // may fail while the window is not visible yet; the next frame tries again
    return true;
}

void frames_close(void) {                               // the chip is idle
    frame_wait(serial - 1);
    for (int i = 0; i < FRAMES_UNDER_WAY; i++) {
        if (frames[i].acquired) vkDestroySemaphore(vk.device, frames[i].acquired, NULL);
        if (frames[i].stamps.pool) vkDestroyQueryPool(vk.device, frames[i].stamps.pool, NULL);
    }
    for (int i = 0; i < SLOTS; i++) {
        if (slots[i].fence) vkDestroyFence(vk.device, slots[i].fence, NULL);
        if (slots[i].stamps.pool) vkDestroyQueryPool(vk.device, slots[i].stamps.pool, NULL);
    }
    while (tickets.count) ticket_end(tickets.count - 1);
    bury(UINT64_MAX);
    if (vk.headless) {
        close_targets();
        if (screen.images[0]) vkDestroyImage(vk.device, screen.images[0], NULL);
    } else close_surface();
    if (screen_pass) vkDestroyRenderPass(vk.device, screen_pass, NULL);
    if (ring.buffer) vkDestroyBuffer(vk.device, ring.buffer, NULL);
    if (back.buffer) vkDestroyBuffer(vk.device, back.buffer, NULL);
    if (pool) vkDestroyCommandPool(vk.device, pool, NULL);
    free(back.ranges.free);
    free(tickets.list);
    free(dying.list);
    memset(slots, 0, sizeof slots); memset(frames, 0, sizeof frames); memset(&ring, 0, sizeof ring); memset(&back, 0, sizeof back);
    memset(&tickets, 0, sizeof tickets); memset(&dying, 0, sizeof dying); memset(&screen, 0, sizeof screen); memset(&order, 0, sizeof order);
    memset(&shown, 0, sizeof shown); memset(&gathering, 0, sizeof gathering);
    screen_pass = VK_NULL_HANDLE; pool = VK_NULL_HANDLE; pass_name[0] = 0;
    serial = 1; finished = 0; frame_number = 0;
}
