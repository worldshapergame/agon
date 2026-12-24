// src/gfx/gfx.goose (WS1): the graphics chip for every other package. Contract: docs/ARCHITECTURE.md §5.2.
// A thin recorder over native/vk/ (native/vk/vk.h). The recorder of the current frame is part of this package.
//
// Order. Work runs in the order in which it is recorded. Two `run` that touch the same data need a `barrier` between
// them. Copies need none: write_buffer, write_texture and read_later put the barrier they need themselves. So does the
// screen: what is recorded between screen_begin and frame_end (a list for the UI, a late calculation) is finished before
// the first `draw`. Vertex and fragment shaders only read, so their buffers are `readonly`.
import core;
import host;
namespace gfx;

struct Handle { index: u32 = 0, generation: u32 = 0 }  // checked: debug builds report use after free
enum Format { Rgba8, Rgb10a2, Rgba16f, Rg11b10f, Rg16f, R16f, R32f, R32ui, Rgba32ui }
struct TextureInfo { width: u32 = 1, height: u32 = 1, depth: u32 = 1, format: Format = Format.Rgba16f }
struct DeviceInfo { name: u8[..64] = "", vendor: u32 = 0, driver: u32 = 0, discrete: bool = false, memory: u64 = 0,
    free: u64 = 0, largest_buffer: u64 = 0, largest_piece: u64 = 0,      // bytes: what the driver would still give (0: it does not say), what one shader may see of a buffer, what one request may ask for
    group: u32 = 0, shared: u32 = 0, side_2d: u32 = 0, side_3d: u32 = 0,                // calls in a workgroup, bytes they share, pixels along the side of a picture and of a cube
}
struct PassTime { name: u8[..24] = "", ms: f32 = 0.0 }

// Where the numbers of a package begin; the same names are in shaders/common/bindings.glsl.
let AT_WORLD: u32 = 0;   let AT_MATTER: u32 = 16;   let AT_PICTURE: u32 = 32;   let AT_UI: u32 = 48;   let AT_MOD: u32 = 56;

extern fn c_init(headless: bool, width: u32, height: u32, turn: u32) -> bool = "gfx_init";
extern fn c_is_exact() -> bool = "gfx_is_exact";
extern fn c_device_info(out: DeviceInfo&) = "gfx_device_info";
extern fn c_driver(out: u8[>..]&) = "gfx_driver";
extern fn c_surface_size(width: u32&, height: u32&) = "gfx_surface_size";
extern fn c_buffer(bytes: u64, out: Handle&) = "gfx_buffer";
extern fn c_texture(width: u32, height: u32, depth: u32, format: u32, out: Handle&) = "gfx_texture";
extern fn c_compute(shader: const u8[:], push_bytes: u32, out: Handle&) = "gfx_compute";
extern fn c_graphics(vert: const u8[:], frag: const u8[:], push_bytes: u32, out: Handle&) = "gfx_graphics";
extern fn c_graphics_deep(vert: const u8[:], frag: const u8[:], push_bytes: u32, out: Handle&) = "gfx_graphics_deep";
extern fn c_graphics_soft(vert: const u8[:], frag: const u8[:], push_bytes: u32, out: Handle&) = "gfx_graphics_soft";
extern fn c_deep_screen(red: f32, green: f32, blue: f32) = "gfx_deep_screen";
extern fn c_compute_from_spirv(spirv: const u8[:], push_bytes: u32, out: Handle&) = "gfx_compute_from_spirv";
extern fn c_is_ready(pipeline: const Handle&, worked: bool&) -> bool = "gfx_is_ready";
extern fn c_destroy(what: const Handle&) = "gfx_destroy";
extern fn c_put(number: u32, what: const Handle&) = "gfx_put";
extern fn c_write_buffer(buf: const Handle&, offset: u64, data: const u8[:]) = "gfx_write_buffer";
extern fn c_write_texture(tex: const Handle&, data: const u8[:]) = "gfx_write_texture";
extern fn c_read_later(buf: const Handle&, offset: u64, bytes: u64) -> u32 = "gfx_read_later";
extern fn c_read(ticket: u32, out: u8[>..]&, wait: bool) -> bool = "gfx_read";
extern fn c_frame_begin() = "gfx_frame_begin";
extern fn c_renewals() -> u32 = "gfx_renewals";
extern fn c_pass(name: const u8[:]) = "gfx_pass";
extern fn c_run(p: const Handle&, push: const u8[:], x: u32, y: u32, z: u32) = "gfx_run";
extern fn c_run_indirect(p: const Handle&, push: const u8[:], args: const Handle&, offset: u64) = "gfx_run_indirect";
extern fn c_barrier() = "gfx_barrier";
extern fn c_flush() = "gfx_flush";
extern fn c_screen_begin() = "gfx_screen_begin";
extern fn c_draw(p: const Handle&, push: const u8[:], vertices: u32, instances: u32, first: u32) = "gfx_draw";
extern fn c_frame_end() = "gfx_frame_end";
extern fn c_times(out: PassTime[>..]&) = "gfx_times";
extern fn c_screenshot() -> u32 = "gfx_screenshot";

// Without a window: the picture that stands in for the screen, as the player sees it, and how many quarter turns its
// display is built in sideways, as in a phone. Set them before init.
var headless_width: u32 = 1280;
var headless_height: u32 = 720;
var headless_turn: u32 = 0;

fn init(headless: bool) -> bool { return c_init(headless, headless_width, headless_height, headless_turn); }   // device, and swapchain for the host's window
fn is_exact() -> bool { return c_is_exact(); }  // false: this chip does not promise equal rounding, so this device plays alone (§5.1, §11)
fn device_info() -> DeviceInfo { var d = DeviceInfo { .. }; c_device_info(d); return d; }
fn driver(out: u8[>..]&) { c_driver(out); }     // name and version of the driver in words, for reports
fn surface_size() -> u32, u32 {                // native pixels, as the player sees the screen, however the display is turned
    var w: u32 = 0;
    var h: u32 = 0;
    c_surface_size(w, h);
    return w, h;
}

fn buffer(bytes: u64) -> Handle { var h = Handle { .. }; c_buffer(bytes, h); return h; }          // storage, indirect and vertex use alike; begins as zeroes
fn texture(info: TextureInfo) -> Handle {      // read with filtering and written by shaders alike; begins as zeroes
    var h = Handle { .. };
    c_texture(info.width, info.height, info.depth, format_number(info.format), h);
    return h;
}
fn compute(shader: const u8[:], push_bytes: u32 = 0) -> Handle {            // "world/bake.comp", from the embedded shaders
    var h = Handle { .. };
    c_compute(shader, push_bytes, h);
    return h;
}
fn graphics(vert: const u8[:], frag: const u8[:], push_bytes: u32 = 0) -> Handle {
    var h = Handle { .. };
    c_graphics(vert, frag, push_bytes, h);
    return h;
}
// The same with depth: of two things that are drawn at one pixel the nearer one stays (gl_Position.z from 0 to 1), and nothing shines through. Only for a program that asked
// for it with `deep_screen` before `init`: src/main/sandbox.goose. The game itself has no depth buffer, it draws one picture and the UI.
fn graphics_deep(vert: const u8[:], frag: const u8[:], push_bytes: u32 = 0) -> Handle {
    var h = Handle { .. };
    c_graphics_deep(vert, frag, push_bytes, h);
    return h;
}
// Smoke and soft edges in the same screen: hidden behind what `graphics_deep` drew before it, blended over the rest like `graphics`, and it hides nothing itself.
fn graphics_soft(vert: const u8[:], frag: const u8[:], push_bytes: u32 = 0) -> Handle {
    var h = Handle { .. };
    c_graphics_soft(vert, frag, push_bytes, h);
    return h;
}
fn deep_screen(red: f32, green: f32, blue: f32) { c_deep_screen(red, green, blue); }             // and the colour of the background
fn compute_from_spirv(spirv: const u8[:], push_bytes: u32 = 0) -> Handle {  // for mods; built in the background
    var h = Handle { .. };
    c_compute_from_spirv(spirv, push_bytes, h);
    return h;
}
fn is_ready(pipeline: Handle) -> bool, bool {                               // finished; worked
    var worked = false;
    let finished = c_is_ready(pipeline, worked);
    return finished, worked;
}
fn destroy(what: Handle) { c_destroy(what); }  // after the last frame that uses it
fn put(number: u32, what: Handle) { c_put(number, what); }                  // from now on shaders find it under this number of bindings.glsl

fn write_buffer(buf: Handle, offset: u64, data: const u8[:]) { c_write_buffer(buf, offset, data); }     // through the staging ring
fn write_texture(tex: Handle, data: const u8[:]) { c_write_texture(tex, data); }                        // the whole picture, without gaps
fn read_later(buf: Handle, offset: u64, bytes: u64) -> u32 { return c_read_later(buf, offset, bytes); } // ticket for what the buffer holds at this point
fn read(ticket: u32, out: u8[>..]&, wait: bool) -> bool { return c_read(ticket, out, wait); }           // false: not there yet; wait: only for a due tick, saving, tests

fn frame_begin() { c_frame_begin(); }          // waits for a free frame slot, starts recording
// How often the graphics driver gave up and frame_begin opened the chip again (§5.1). Every handle still works then, and what
// only the processor wrote is there. What shaders calculated is empty, and old tickets of read_later never come.
fn renewals() -> u32 { return c_renewals(); }
fn pass(name: const u8[:]) { c_pass(name); }   // names and times what follows
fn run(p: Handle, push: const u8[:], x: u32, y: u32 = 1, z: u32 = 1) { c_run(p, push, x, y, z); }       // groups
fn run_indirect(p: Handle, push: const u8[:], args: Handle, offset: u64) { c_run_indirect(p, push, args, offset); }   // the GPU decides how many
fn barrier() { c_barrier(); }                  // what follows sees everything before it; about 10 microseconds on a phone
fn flush() { c_flush(); }                      // hands over what is recorded so far: catching up, tests
fn screen_begin() { c_screen_begin(); }        // the one render pass: final picture, then UI
fn draw(p: Handle, push: const u8[:], vertices: u32, instances: u32 = 1, first: u32 = 0) { c_draw(p, push, vertices, instances, first); }
fn frame_end() { c_frame_end(); }              // ends the render pass, submits, presents; resizes or recreates if needed
fn times(out: PassTime[>..]&) { c_times(out); }                             // GPU time per pass of a finished frame
fn screenshot() -> u32 { return c_screenshot(); }                           // ticket for this frame's finished screen: RGBA, upright, surface_size()

fn format_number(f: Format) -> u32 {
    return match f {
        Rgba8 => 0, Rgb10a2 => 1, Rgba16f => 2, Rg11b10f => 3, Rg16f => 4, R16f => 5, R32f => 6, R32ui => 7, Rgba32ui => 8,
    };
}
// The bytes of a flat struct, for `push`: gfx::run(p, gfx::flat(mine), 8, 8). Its fields lie one after the other without
// gaps, as in a `layout(push_constant) uniform` block whose vec3 and vec4 start at multiples of 16.
fn flat<T>(value: T) -> u8[..128] {
    let one = [value];
    var out: u8[..128] = [];
    out.append(bytes_of(one));
    return out;
}
