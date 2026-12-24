// native/platform/window.c (WS1): the window, everything a player can touch, and what the system tells the game.
// Behind another app nothing is drawn, but the loop goes on, ten times per second on a phone: long enough to save and to hand
// the world to another player. Android freezes the game when it likes.
// Goose side: src/host/host.goose. All places are in logical points, so 48 points are a finger's width everywhere.
#include "main.h"
#include <SDL3/SDL.h>
#include <SDL3/SDL_vulkan.h>
#include <math.h>

static SDL_Window *window;
static WindowInfo info = { .scale = 1, .hz = 60 };
static bool in_front = true, closing, caught;
static uint32_t surface_age, message_event;
static uint64_t last_poll;
static float frame_time = 1.0f / 60.0f;
static float wished = 60, display_hz = 60;             // pictures per second: what the player wants, and what the display shows
static uint64_t due;                                   // SDL_GetTicksNS when the next picture may begin

SDL_Window *window_get(void) { return window; }
bool window_in_front(void) { return window && in_front; }
uint32_t window_surface_age(void) { return surface_age; }
bool window_closing(void) { return closing; }

// ── What waits for the next poll ────────────────────────────────────────────────────────

static struct { char *text[32]; int count; } texts;     // paths and links of this frame's events
static char *opened[16];                                // before the window existed: the file the game was started with
static int opened_count;

static uint32_t keep_text(const char *text) {
    if (texts.count == 32) return 31;
    texts.text[texts.count] = SDL_strdup(text);
    return (uint32_t)texts.count++;
}
void host_event_text(uint32_t id, Out out) { if (id < (uint32_t)texts.count) out_text(out, texts.text[id]); }

void window_message(int what, int number, const char *text) {
    SDL_Event e = { .user = { .type = message_event, .code = what, .data1 = (void *)(intptr_t)number, .data2 = text ? SDL_strdup(text) : NULL } };
    if (message_event) SDL_PushEvent(&e);
    else if (text && opened_count < 16) opened[opened_count++] = e.user.data2;
}

static void add(Out out, RawEvent e) { out_add(out, &e, 1, sizeof e); }
static void add_text(Out out, const char *text) {
    add(out, (RawEvent){ .kind = SDL_strncasecmp(text, "agon://", 7) == 0 ? RAW_LINK : RAW_FILE, .bits = keep_text(text) });
}

// ── Size ────────────────────────────────────────────────────────────────────────────────

static void measure(void) {
    int w = 0, h = 0, pw = 0, ph = 0;
    SDL_GetWindowSize(window, &w, &h);
    SDL_GetWindowSizeInPixels(window, &pw, &ph);
    float scale = SDL_GetWindowDisplayScale(window);
    if (!(scale > 0.1f)) scale = 1;
    info.scale = scale;
    info.pixel_w = pw; info.pixel_h = ph;
    info.width = (float)pw / scale; info.height = (float)ph / scale;
    SDL_Rect safe = { 0, 0, w, h };
    SDL_GetWindowSafeArea(window, &safe);
    float to_points = w > 0 ? info.width / (float)w : 1;
    info.insets[0] = (float)safe.x * to_points;
    info.insets[1] = (float)safe.y * to_points;
    info.insets[2] = (float)(w - safe.x - safe.w) * to_points;
    info.insets[3] = (float)(h - safe.y - safe.h) * to_points;
    for (int i = 0; i < 4; i++) if (info.insets[i] < 0) info.insets[i] = 0;
    const SDL_DisplayMode *mode = SDL_GetCurrentDisplayMode(SDL_GetDisplayForWindow(window));
    display_hz = mode && mode->refresh_rate > 1 ? mode->refresh_rate : 60;
    int each = (int)(display_hz / wished + 0.1f);          // every picture stays for so many of the display's own; never fewer pictures than wished
    info.hz = display_hz / (float)(each > 1 ? each : 1);
#if defined(__ANDROID__)
    info.pc = false;
#else
    info.pc = true;
#endif
}
static float points(float window_units) { return window_units * SDL_GetWindowPixelDensity(window) / info.scale; }

void host_window(WindowInfo *out) { *out = info; }

// ── Rhythm ──────────────────────────────────────────────────────────────────────────────
// Sixty even pictures look calmer than 120 of which some are late, and a phone stays cool. The wait is before the input is read, so the
// input is fresh.
float host_display_hz(void) { return display_hz; }
void window_tell_rate(void) {
    if (window && in_front) android_rate(SDL_GetPointerProperty(SDL_GetWindowProperties(window), SDL_PROP_WINDOW_ANDROID_WINDOW_POINTER, NULL), wished);
}
void host_wish_hz(float hz) {
    if (!(hz >= 20 && hz <= 1000) || hz == wished) return;
    wished = hz;
    due = 0;
    window_tell_rate();
}
static void keep_rhythm(void) {
    if (info.hz > display_hz * 0.9f) { due = 0; return; }  // the display itself sets the pace
    uint64_t step = (uint64_t)(0.997e9 / info.hz), now = SDL_GetTicksNS();      // a little early: then a display that has slowed down to this rate sets the pace too
    if (!due || now >= due + step) due = now;              // too late for this one: the rhythm begins again here
    else if (now < due) SDL_DelayNS(due - now);
    due += step;
}

// ── Fingers, pen, mouse ─────────────────────────────────────────────────────────────────

static SDL_FingerID fingers[10];
static struct { float x, y, pressure; bool down, eraser; } pen;
static struct { float x, y; uint8_t buttons; bool down; } mouse;

static int finger(SDL_FingerID id, bool begin) {        // 1 to 10, 0: unknown
    for (int i = 0; i < 10; i++) if (fingers[i] == id) return i + 1;
    if (begin) for (int i = 0; i < 10; i++) if (!fingers[i]) { fingers[i] = id; return i + 1; }
    return 0;
}

static void touch(Out out, const SDL_TouchFingerEvent *t) {
    bool up = t->type == SDL_EVENT_FINGER_UP || t->type == SDL_EVENT_FINGER_CANCELED;
    int id = finger(t->fingerID, t->type == SDL_EVENT_FINGER_DOWN);
    if (!id) return;
    add(out, (RawEvent){ .kind = t->type == SDL_EVENT_FINGER_DOWN ? RAW_POINTER_DOWN : up ? RAW_POINTER_UP : RAW_POINTER_MOVE,
                         .tool = 0, .id = id, .flags = t->type == SDL_EVENT_FINGER_CANCELED ? FLAG_CANCELLED : 0,
                         .v = { t->x * info.width, t->y * info.height, t->pressure } });
    if (up) fingers[id - 1] = 0;
}

static void pen_at(Out out, int kind, bool cancelled) {
    add(out, (RawEvent){ .kind = (uint8_t)kind, .tool = pen.eraser ? 2 : 1, .id = 11, .flags = cancelled ? FLAG_CANCELLED : 0,
                         .v = { pen.x, pen.y, pen.pressure } });
}

static void mouse_at(Out out, float wheel) {
    add(out, (RawEvent){ .kind = RAW_MOUSE, .bits = mouse.buttons, .v = { mouse.x, mouse.y, wheel } });
}
static void mouse_pointer(Out out, int kind, bool cancelled) {
    add(out, (RawEvent){ .kind = (uint8_t)kind, .tool = 3, .id = 0, .flags = cancelled ? FLAG_CANCELLED : 0, .v = { mouse.x, mouse.y, 1 } });
}

static void let_go(Out out) {                           // the game loses the screen: nothing stays pressed
    for (int i = 0; i < 10; i++)
        if (fingers[i]) { add(out, (RawEvent){ .kind = RAW_POINTER_UP, .id = i + 1, .flags = FLAG_CANCELLED }); fingers[i] = 0; }
    if (pen.down) { pen.down = false; pen_at(out, RAW_POINTER_UP, true); }
    if (mouse.down) { mouse.down = false; mouse_pointer(out, RAW_POINTER_UP, true); }
    mouse.buttons = 0;
}

void host_catch_mouse(bool on) {
    caught = on;
    if (window) SDL_SetWindowRelativeMouseMode(window, on);
}

// ── Keys and text ───────────────────────────────────────────────────────────────────────

static const char *key_name(SDL_Scancode code, char *one) {
    if (code >= SDL_SCANCODE_A && code <= SDL_SCANCODE_Z) { one[0] = (char)('a' + (code - SDL_SCANCODE_A)); one[1] = 0; return one; }
    if (code >= SDL_SCANCODE_1 && code <= SDL_SCANCODE_9) { one[0] = (char)('1' + (code - SDL_SCANCODE_1)); one[1] = 0; return one; }
    if (code >= SDL_SCANCODE_F1 && code <= SDL_SCANCODE_F12) { SDL_snprintf(one, 8, "f%d", code - SDL_SCANCODE_F1 + 1); return one; }
    if (code >= SDL_SCANCODE_KP_1 && code <= SDL_SCANCODE_KP_9) { one[0] = (char)('1' + (code - SDL_SCANCODE_KP_1)); one[1] = 0; return one; }
    switch (code) {
    case SDL_SCANCODE_0: case SDL_SCANCODE_KP_0: return "0";
    case SDL_SCANCODE_RETURN: case SDL_SCANCODE_KP_ENTER: return "enter";
    case SDL_SCANCODE_ESCAPE: return "esc";
    case SDL_SCANCODE_BACKSPACE: return "backspace";
    case SDL_SCANCODE_TAB: return "tab";
    case SDL_SCANCODE_SPACE: return "space";
    case SDL_SCANCODE_MINUS: case SDL_SCANCODE_KP_MINUS: return "-";
    case SDL_SCANCODE_EQUALS: return "=";
    case SDL_SCANCODE_KP_PLUS: return "+";
    case SDL_SCANCODE_KP_MULTIPLY: return "*";
    case SDL_SCANCODE_LEFTBRACKET: return "[";
    case SDL_SCANCODE_RIGHTBRACKET: return "]";
    case SDL_SCANCODE_BACKSLASH: case SDL_SCANCODE_NONUSHASH: return "\\";
    case SDL_SCANCODE_NONUSBACKSLASH: return "<";
    case SDL_SCANCODE_SEMICOLON: return ";";
    case SDL_SCANCODE_APOSTROPHE: return "'";
    case SDL_SCANCODE_GRAVE: return "`";
    case SDL_SCANCODE_COMMA: return ",";
    case SDL_SCANCODE_PERIOD: case SDL_SCANCODE_KP_PERIOD: return ".";
    case SDL_SCANCODE_SLASH: case SDL_SCANCODE_KP_DIVIDE: return "/";
    case SDL_SCANCODE_INSERT: return "insert";
    case SDL_SCANCODE_DELETE: return "delete";
    case SDL_SCANCODE_HOME: return "home";
    case SDL_SCANCODE_END: return "end";
    case SDL_SCANCODE_PAGEUP: return "page_up";
    case SDL_SCANCODE_PAGEDOWN: return "page_down";
    case SDL_SCANCODE_LEFT: return "left";
    case SDL_SCANCODE_RIGHT: return "right";
    case SDL_SCANCODE_UP: return "up";
    case SDL_SCANCODE_DOWN: return "down";
    case SDL_SCANCODE_LSHIFT: case SDL_SCANCODE_RSHIFT: return "shift";
    case SDL_SCANCODE_LCTRL: case SDL_SCANCODE_RCTRL: return "ctrl";
    case SDL_SCANCODE_LALT: case SDL_SCANCODE_RALT: return "alt";
    default: return NULL;
    }
}

static struct { char *text; size_t len, room; bool on, changed; } typing;

static void type(const char *text, size_t len) {
    if (typing.len + len + 1 > typing.room) {
        size_t room = (typing.len + len + 1) * 2;
        char *bigger = SDL_realloc(typing.text, room);
        if (!bigger) return;
        typing.text = bigger; typing.room = room;
    }
    for (size_t i = 0; i < len; i++) if ((unsigned char)text[i] >= 32 || text[i] == '\n') typing.text[typing.len++] = text[i];
    typing.text[typing.len] = 0;
    typing.changed = true;
}
static void type_back(void) {
    if (!typing.len) return;
    do typing.len--; while (typing.len && ((unsigned char)typing.text[typing.len] & 0xC0) == 0x80);      // one whole letter
    typing.text[typing.len] = 0;
    typing.changed = true;
}

void host_keyboard(bool on, Bytes start) {
    if (on) { typing.len = 0; type((const char *)start.data, (size_t)start.len); typing.changed = false; }
    typing.on = on;
    if (!window) return;
    if (on) SDL_StartTextInput(window); else SDL_StopTextInput(window);
}
bool host_typed(Out out) {
    out_bytes(out, typing.text, (int64_t)typing.len);
    bool changed = typing.changed;
    typing.changed = false;
    return changed;
}

static void key(Out out, const SDL_KeyboardEvent *k) {
    if (k->scancode == SDL_SCANCODE_AC_BACK) { if (k->down) add(out, (RawEvent){ .kind = RAW_BACK }); return; }
    if (typing.on && k->down) {
        if (k->scancode == SDL_SCANCODE_BACKSPACE) type_back();
        if (k->scancode == SDL_SCANCODE_V && (k->mod & (SDL_KMOD_CTRL | SDL_KMOD_GUI))) {
            char *pasted = SDL_GetClipboardText();
            if (pasted) type(pasted, strlen(pasted));
            SDL_free(pasted);
        }
    }
    char one[8];
    const char *name = key_name(k->scancode, one);
    if (!name) return;
    RawEvent e = { .kind = RAW_KEY, .flags = (uint8_t)((k->down ? FLAG_DOWN : 0) | (k->repeat ? FLAG_REPEAT : 0)),
                   .held = (uint8_t)((k->mod & SDL_KMOD_SHIFT ? 1 : 0) | (k->mod & SDL_KMOD_CTRL ? 2 : 0) | (k->mod & SDL_KMOD_ALT ? 4 : 0)) };
    TEXT_SET(e.name, name);
    add(out, e);
}

// ── Gamepad ─────────────────────────────────────────────────────────────────────────────

static SDL_Gamepad *pad;
static struct { float axis[6]; uint32_t buttons; } pad_now;

static void look_at_pad(Out out) {                      // one event per frame with everything, when something changed
    if (!pad) return;
    static const SDL_GamepadAxis axes[6] = { SDL_GAMEPAD_AXIS_LEFTX, SDL_GAMEPAD_AXIS_LEFTY, SDL_GAMEPAD_AXIS_RIGHTX, SDL_GAMEPAD_AXIS_RIGHTY,
                                             SDL_GAMEPAD_AXIS_LEFT_TRIGGER, SDL_GAMEPAD_AXIS_RIGHT_TRIGGER };
    RawEvent e = { .kind = RAW_PAD };
    bool changed = false;
    for (int i = 0; i < 6; i++) {
        e.v[i] = SDL_clamp((float)SDL_GetGamepadAxis(pad, axes[i]) / 32767.0f, -1.0f, 1.0f);
        changed |= fabsf(e.v[i] - pad_now.axis[i]) > 0.004f;
    }
    for (int i = 0; i < 15; i++) e.bits |= (uint32_t)SDL_GetGamepadButton(pad, (SDL_GamepadButton)i) << i;     // same order
    if (!changed && e.bits == pad_now.buttons) return;
    for (int i = 0; i < 6; i++) pad_now.axis[i] = e.v[i];
    pad_now.buttons = e.bits;
    add(out, e);
}

// ── Gyroscope ───────────────────────────────────────────────────────────────────────────

static SDL_Sensor *gyro, *accel;
static float gravity[3];

void host_gyro(bool on) {
    if (gyro) SDL_CloseSensor(gyro);
    if (accel) SDL_CloseSensor(accel);
    gyro = accel = NULL;
    if (!on || !SDL_InitSubSystem(SDL_INIT_SENSOR)) return;
    int count = 0;
    SDL_SensorID *ids = SDL_GetSensors(&count);
    for (int i = 0; i < count; i++) {
        SDL_SensorType t = SDL_GetSensorTypeForID(ids[i]);
        if (t == SDL_SENSOR_GYRO && !gyro) gyro = SDL_OpenSensor(ids[i]);
        if (t == SDL_SENSOR_ACCEL && !accel) accel = SDL_OpenSensor(ids[i]);
    }
    SDL_free(ids);
}

// The sensors speak in the axes of the device; the game wants those of the screen as it is held now: x right, y up.
static void upright(const float *in, float *out) {
    float x = in[0], y = in[1];
    switch (SDL_GetCurrentDisplayOrientation(SDL_GetDisplayForWindow(window))) {
    case SDL_ORIENTATION_LANDSCAPE: out[0] = -y; out[1] = x; break;
    case SDL_ORIENTATION_LANDSCAPE_FLIPPED: out[0] = y; out[1] = -x; break;
    case SDL_ORIENTATION_PORTRAIT_FLIPPED: out[0] = -x; out[1] = -y; break;
    default: out[0] = x; out[1] = y; break;
    }
    out[2] = in[2];
}

static void sensor(Out out, const SDL_SensorEvent *s) {
    if (accel && s->which == SDL_GetSensorID(accel)) { upright(s->data, gravity); return; }
    if (!gyro || s->which != SDL_GetSensorID(gyro)) return;
    RawEvent e = { .kind = RAW_GYRO, .t_ms = (double)s->sensor_timestamp / 1e6 };
    upright(s->data, e.v);
    for (int i = 0; i < 3; i++) e.v[3 + i] = gravity[i];
    add(out, e);
}

// ── Start, events, end ──────────────────────────────────────────────────────────────────

#ifndef __ANDROID__
static void last_size(int *w, int *h) {                 // of the window, in points: src/app/ keeps it in device.txt
    char path[1100];
    size_t bytes = 0;
    int width = 0, height = 0;
    if (!files_path((Bytes){ (const uint8_t *)"device.txt", 10 }, false, path, sizeof path)) return;
    char *text = files_load(path, &bytes);
    char *line = text ? strstr(text, "window ") : NULL;
    if (line && (line == text || line[-1] == '\n') && SDL_sscanf(line, "window %d %d", &width, &height) == 2 && width >= 320 && height >= 320 && width <= 16384 && height <= 16384) {
        *w = width;
        *h = height;
    }
    SDL_free(text);
}
#endif

bool host_init(void) {
    if (window) return true;
#ifdef AGON_SANDBOX
    SDL_SetHint(SDL_HINT_ORIENTATIONS, "Portrait PortraitUpsideDown");       // the tray and its buttons are made for one hand
#else
    SDL_SetHint(SDL_HINT_ORIENTATIONS, "LandscapeLeft LandscapeRight Portrait PortraitUpsideDown");
#endif
    SDL_SetHint(SDL_HINT_ANDROID_TRAP_BACK_BUTTON, "1");
    SDL_SetHint(SDL_HINT_ANDROID_BLOCK_ON_PAUSE, "0");    // else the game stops before it can save, and players are left without a host
    SDL_SetHint(SDL_HINT_TOUCH_MOUSE_EVENTS, "0");        // every kind of pointer arrives once, as what it is
    SDL_SetHint(SDL_HINT_MOUSE_TOUCH_EVENTS, "0");
    SDL_SetHint(SDL_HINT_PEN_MOUSE_EVENTS, "0");
    SDL_SetHint(SDL_HINT_PEN_TOUCH_EVENTS, "0");
    SDL_SetHint(SDL_HINT_VIDEO_ALLOW_SCREENSAVER, "0");   // the screen stays on while playing
    SDL_SetAppMetadata("Agon", NULL, "com.brainiac.agon");
    if (!SDL_Init(SDL_INIT_VIDEO)) {
        char text[300];
        SDL_snprintf(text, sizeof text, "Agon cannot open a window: %s", SDL_GetError());
        host_problem(text);
        return false;
    }
    if (!SDL_Vulkan_LoadLibrary(NULL)) {                 // before the window, which needs it: so that the reason is said
        host_logf(2, "%s", SDL_GetError());
        host_problem("Agon needs Vulkan, and this device has no Vulkan driver. On a PC, installing the newest driver of the graphics card usually helps.");
        return false;
    }
    SDL_InitSubSystem(SDL_INIT_GAMEPAD);
    message_event = SDL_RegisterEvents(1);
    files_open();
    log_open(files_folder());
    int w = 1280, h = 720;
    SDL_WindowFlags flags = SDL_WINDOW_VULKAN | SDL_WINDOW_RESIZABLE | SDL_WINDOW_HIGH_PIXEL_DENSITY;
#ifdef __ANDROID__
    flags |= SDL_WINDOW_FULLSCREEN;
#else
    const char *size = SDL_getenv("AGON_WINDOW");         // "1080x2400": tests, and looking at the phone's layout on a PC
    SDL_DisplayID display = SDL_GetPrimaryDisplay();
    float scale = SDL_GetDisplayContentScale(display);
    last_size(&w, &h);
    if (scale > 0) { w = (int)((float)w * scale); h = (int)((float)h * scale); }
    if (size) SDL_sscanf(size, "%dx%d", &w, &h);
#endif
    window = SDL_CreateWindow("Agon", w, h, flags);
    if (!window) {
        char text[300];
        SDL_snprintf(text, sizeof text, "Agon cannot open a window: %s", SDL_GetError());
        host_problem(text);
        return false;
    }
#ifndef __ANDROID__
    float unit = SDL_GetWindowDisplayScale(window) / SDL_GetWindowPixelDensity(window);      // of a point, in the units of the window
    SDL_SetWindowMinimumSize(window, (int)(320 * unit), (int)(320 * unit));
#endif
    measure();
    last_poll = SDL_GetTicksNS();
    host_logf(1, "window %d x %d pixels, %.2f pixels per point, %.0f Hz, video %s, files in %s", info.pixel_w, info.pixel_h, info.scale, info.hz,
              SDL_GetCurrentVideoDriver(), files_folder());
    window_message(MESSAGE_NETWORK, -1, NULL);
    desktop_register();
    return true;
}

static int SDLCALL ask_network(void *nothing) {          // may take some milliseconds on a PC, so never in a frame
    (void)nothing;
    window_message(MESSAGE_NETWORK, android_network(), NULL);
    return 0;
}

void host_poll(Out out) {
    if (in_front) keep_rhythm();
    for (int i = 0; i < texts.count; i++) SDL_free(texts.text[i]);
    texts.count = 0;
    for (int i = 0; i < opened_count; i++) { add_text(out, opened[i]); SDL_free(opened[i]); }
    opened_count = 0;
    desktop_look();
    static int network = -1;
    static uint64_t asked;
    if (!info.pc) { if (network < 0) { network = android_network(); add(out, (RawEvent){ .kind = RAW_NETWORK, .bits = (uint32_t)network }); } }
    else if (!asked || SDL_GetTicks() - asked > 5000) {
        asked = SDL_GetTicks();
        SDL_DetachThread(SDL_CreateThread(ask_network, "network", NULL));
    }

    WindowInfo before = info;
    SDL_Event e;
    while (SDL_PollEvent(&e)) switch (e.type) {
        case SDL_EVENT_QUIT: case SDL_EVENT_WINDOW_CLOSE_REQUESTED: case SDL_EVENT_TERMINATING: closing = true; break;
        // A phone shows another app, and later this one again. SDL puts the events that are called so (WILL_ENTER_BACKGROUND, DID_ENTER_FOREGROUND) into no queue,
        // only watchers get them (SDL_SendAppEvent). These two come through the queue at the same moments. (WS6)
        case SDL_EVENT_WINDOW_MINIMIZED: case SDL_EVENT_WINDOW_HIDDEN:
            if (!info.pc && in_front) { let_go(out); add(out, (RawEvent){ .kind = RAW_FOCUS }); }
            in_front = false;
            break;
        case SDL_EVENT_WINDOW_RESTORED: case SDL_EVENT_WINDOW_SHOWN: case SDL_EVENT_WINDOW_MAXIMIZED:
            if (!info.pc && !in_front) {
                surface_age++;                               // Android took the old surface away
                add(out, (RawEvent){ .kind = RAW_FOCUS, .flags = FLAG_FOCUSED });
            }
            in_front = true;
            break;
        case SDL_EVENT_WINDOW_FOCUS_LOST:
            if (info.pc) { let_go(out); add(out, (RawEvent){ .kind = RAW_FOCUS }); }
            break;
        case SDL_EVENT_WINDOW_FOCUS_GAINED:
            if (info.pc) add(out, (RawEvent){ .kind = RAW_FOCUS, .flags = FLAG_FOCUSED });
            break;
        case SDL_EVENT_FINGER_DOWN: case SDL_EVENT_FINGER_UP: case SDL_EVENT_FINGER_MOTION: case SDL_EVENT_FINGER_CANCELED:
            touch(out, &e.tfinger);
            break;
        case SDL_EVENT_PEN_DOWN: case SDL_EVENT_PEN_UP:
            pen.down = e.type == SDL_EVENT_PEN_DOWN;
            if (pen.down) pen.eraser = e.ptouch.eraser;
            pen.x = points(e.ptouch.x); pen.y = points(e.ptouch.y);
            if (pen.down && !(pen.pressure > 0)) pen.pressure = 1;
            pen_at(out, pen.down ? RAW_POINTER_DOWN : RAW_POINTER_UP, false);
            break;
        case SDL_EVENT_PEN_MOTION:
            pen.x = points(e.pmotion.x); pen.y = points(e.pmotion.y);
            if (pen.down) pen_at(out, RAW_POINTER_MOVE, false);
            break;
        case SDL_EVENT_PEN_AXIS: if (e.paxis.axis == SDL_PEN_AXIS_PRESSURE) pen.pressure = e.paxis.value; break;
        case SDL_EVENT_MOUSE_MOTION:
            if (caught) { mouse.x += points(e.motion.xrel); mouse.y += points(e.motion.yrel); }
            else { mouse.x = points(e.motion.x); mouse.y = points(e.motion.y); }
            mouse_at(out, 0);
            if (mouse.down) mouse_pointer(out, RAW_POINTER_MOVE, false);
            break;
        case SDL_EVENT_MOUSE_BUTTON_DOWN: case SDL_EVENT_MOUSE_BUTTON_UP: {
            static const uint8_t bits[6] = { 0, 1, 4, 2, 8, 16 };       // SDL: left, middle, right, side, side
            uint8_t bit = e.button.button < 6 ? bits[e.button.button] : 0;
            if (!caught) { mouse.x = points(e.button.x); mouse.y = points(e.button.y); }
            mouse.buttons = (uint8_t)(e.button.down ? mouse.buttons | bit : mouse.buttons & ~bit);
            mouse_at(out, 0);
            if (bit == 1 && e.button.down != mouse.down) {
                mouse.down = e.button.down;
                mouse_pointer(out, mouse.down ? RAW_POINTER_DOWN : RAW_POINTER_UP, false);
            }
            break;
        }
        case SDL_EVENT_MOUSE_WHEEL: mouse_at(out, e.wheel.direction == SDL_MOUSEWHEEL_FLIPPED ? -e.wheel.y : e.wheel.y); break;
        case SDL_EVENT_KEY_DOWN: case SDL_EVENT_KEY_UP: key(out, &e.key); break;
        case SDL_EVENT_TEXT_INPUT: if (typing.on) type(e.text.text, strlen(e.text.text)); break;
        case SDL_EVENT_GAMEPAD_ADDED: if (!pad) pad = SDL_OpenGamepad(e.gdevice.which); break;
        case SDL_EVENT_GAMEPAD_REMOVED:
            if (pad && e.gdevice.which == SDL_GetGamepadID(pad)) {
                SDL_CloseGamepad(pad); pad = NULL;
                add(out, (RawEvent){ .kind = RAW_PAD });
                SDL_zero(pad_now);
            }
            break;
        case SDL_EVENT_SENSOR_UPDATE: sensor(out, &e.sensor); break;
        case SDL_EVENT_DROP_FILE: if (e.drop.data) add_text(out, e.drop.data); break;
        default:
            if (e.type != message_event || !message_event) break;
            if (e.user.code == MESSAGE_BACK) add(out, (RawEvent){ .kind = RAW_BACK });
            if (e.user.code == MESSAGE_FILE && e.user.data2) add_text(out, e.user.data2);
            if (e.user.code == MESSAGE_NETWORK) {
                int kind = (int)(intptr_t)e.user.data1;
                if (kind >= 0 && kind != network) { network = kind; add(out, (RawEvent){ .kind = RAW_NETWORK, .bits = (uint32_t)kind }); }
            }
            SDL_free(e.user.data2);
            break;
        }
    look_at_pad(out);
    measure();
    if (info.pixel_w != before.pixel_w || info.pixel_h != before.pixel_h || info.scale != before.scale)
        add(out, (RawEvent){ .kind = RAW_RESIZE, .v = { info.width, info.height } });
    if (info.hz != before.hz) add(out, (RawEvent){ .kind = RAW_REFRESH, .v = { info.hz } });

    uint64_t now = SDL_GetTicksNS();
    double seconds = (double)(now - last_poll) / 1e9;
    last_poll = now;
    frame_time = seconds < 0.0005 ? 0.0005f : seconds > 0.1 ? 0.1f : (float)seconds;
}

float host_frame_time(void) { return frame_time; }
double host_now_ms(void) { return (double)SDL_GetTicksNS() / 1e6; }
int64_t host_clock(void) {
    SDL_Time now = 0;
    SDL_GetCurrentTime(&now);
    return now;
}
void host_date(int64_t time, Out out) {
    SDL_DateTime d;
    char text[32];
    if (!SDL_TimeToDateTime(time, &d, true)) return;
    SDL_snprintf(text, sizeof text, "%04d-%02d-%02d %02d:%02d", d.year, d.month, d.day, d.hour, d.minute);
    out_text(out, text);
}

void host_haptic(float strength, float ms) {
    if (!(strength > 0)) return;
#ifdef __ANDROID__
    (void)ms;                                            // the phone's maker knows best how long a good click is
    android_haptic(strength);
#else
    if (pad) SDL_RumbleGamepad(pad, (Uint16)(SDL_min(strength, 1) * 65535), (Uint16)(SDL_min(strength, 1) * 65535), (Uint32)SDL_clamp(ms, 1, 1000));
#endif
}

void host_full_screen(bool on) { if (window) SDL_SetWindowFullscreen(window, on); }

void host_clipboard_set(Bytes text) {
    char *copy = SDL_malloc((size_t)text.len + 1);
    if (!copy) return;
    memcpy(copy, text.data, (size_t)text.len);
    copy[text.len] = 0;
    SDL_SetClipboardText(copy);
    SDL_free(copy);
}
void host_clipboard_get(Out out) {
    char *text = SDL_GetClipboardText();
    if (text) out_text(out, text);
    SDL_free(text);
}

static void SDLCALL picked(void *nothing, const char *const *files, int filter) {      // may come from another thread
    (void)nothing; (void)filter;
    for (int i = 0; files && files[i]; i++) window_message(MESSAGE_FILE, 0, files[i]);
}
void host_pick_file(void) {
#ifdef __ANDROID__
    SDL_ShowOpenFileDialog(picked, NULL, window, NULL, 0, NULL, false);        // Android knows no file type for .agon files
#else
    static const SDL_DialogFileFilter filters[] = { { "Agon", "agon;agonmod;agonpack" }, { "*", "*" } };
    SDL_ShowOpenFileDialog(picked, NULL, window, filters, 2, NULL, false);
#endif
}

void host_share_file(Bytes name, Bytes mime) {
    char path[1024], file[512], kind[128];
    if (!files_path(name, false, path, sizeof path)) return;
    SDL_snprintf(file, sizeof file, "%.*s", (int)name.len, name.data);
    SDL_snprintf(kind, sizeof kind, "%.*s", (int)mime.len, mime.data);
    if (strncmp(file, "assets/", 7) == 0 || !SDL_GetPathInfo(path, NULL)) {
        host_complain("cannot share '%s': there is no such file in Agon's folder", file);
        return;
    }
#if defined(__ANDROID__)
    android_share(file, kind);
#else
    desktop_show(path);
#endif
}

// A copy of a file of Agon's folder, where a player looks for it: in Downloads. `as`: its name there; if that is taken, it gets a number
bool host_download(Bytes name, Bytes as, Bytes mime) {
    char path[1024], file[256], kind[128];
    if (!files_path(name, false, path, sizeof path) || !SDL_GetPathInfo(path, NULL)) return false;
    SDL_snprintf(file, sizeof file, "%.*s", (int)as.len, as.data);
    SDL_snprintf(kind, sizeof kind, "%.*s", (int)mime.len, mime.data);
    if (!file[0] || SDL_strpbrk(file, "/\\:")) return false;
#if defined(__ANDROID__)
    return android_download(path, file, kind);
#else
    const char *folder = SDL_GetUserFolder(SDL_FOLDER_DOWNLOADS), *dot = SDL_strrchr(file, '.');
    if (!folder) { host_logf(2, "this PC has no Downloads folder: %s", SDL_GetError()); return false; }
    char to[1400];
    int stem = dot ? (int)(dot - file) : (int)SDL_strlen(file);
    for (int n = 1; n < 100; n++) {
        if (n == 1) SDL_snprintf(to, sizeof to, "%s%s", folder, file);
        else SDL_snprintf(to, sizeof to, "%s%.*s (%d)%s", folder, stem, file, n, dot ? dot : "");
        if (SDL_GetPathInfo(to, NULL)) continue;
        if (SDL_CopyFile(path, to)) return true;
        host_logf(2, "no copy in %s: %s", folder, SDL_GetError());
        return false;
    }
    return false;
#endif
}

void host_close_app(void) { closing = true; }            // the main loop ends the program after this frame
void host_leave(void) {
#ifdef __ANDROID__
    android_leave();
#endif
}

void window_quit(void) {
    if (pad) SDL_CloseGamepad(pad);
    host_gyro(false);
    if (window) SDL_DestroyWindow(window);
    window = NULL;
    files_close();
#ifdef __ANDROID__
    android_finish();
#endif
    SDL_Quit();
}
