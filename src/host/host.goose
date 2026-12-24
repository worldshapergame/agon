// src/host/host.goose (WS1): window, input, files, haptics: the only door to the operating system.
// Contract: docs/ARCHITECTURE.md §8.1. The C side is native/platform/, declared in native/abi.h.
// Above this package nothing differs between a phone and a PC.
import vec;
import core;
namespace host;

struct Pointer { id: i32 = 0, x: f32 = 0.0, y: f32 = 0.0, pressure: f32 = 1.0, tool: u8 = 0 }   // logical points; finger, pen, eraser, mouse
struct Gyro { rate: float3, gravity: float3, t_ms: f64 }
enum Event {
    PointerDown { p: Pointer },
    PointerMove { p: Pointer },
    PointerUp { p: Pointer, cancelled: bool },
    Mouse { x: f32, y: f32, buttons: u8, wheel: f32 },
    Key { name: u8[..16], down: bool, repeat: bool, held: u8 },   // held: Shift, Ctrl, Alt
    Pad { axis: f32[6], buttons: u32 },
    Gyro { g: Gyro },
    Back,
    Focus { focused: bool },
    Resize { width: f32, height: f32 },
    Refresh { hz: f32 },
    File { text: u32 },                        // opened with Agon, shared to it, picked, or dropped on the window
    Link { text: u32 },                        // agon://join/...
    Network { kind: u8 },                      // none, Wi-Fi, mobile, cable; changed while running
}

// What the numbers in events mean. One rule: the left mouse button is a pointer like a finger, so tools need no
// second case for it. `Mouse` comes for every movement and every button, also while nothing is pressed.
let FINGER: u8 = 0;   let PEN: u8 = 1;   let ERASER: u8 = 2;   let MOUSE: u8 = 3;            // Pointer.tool
let MOUSE_POINTER: i32 = 0;                    // Pointer.id of the left mouse button; fingers are 1 to 10, the pen is 11
let LEFT: u8 = 1;   let RIGHT: u8 = 2;   let MIDDLE: u8 = 4;   let SIDE_BACK: u8 = 8;   let SIDE_FORWARD: u8 = 16;   // Mouse.buttons
let SHIFT: u8 = 1;   let CTRL: u8 = 2;   let ALT: u8 = 4;                                   // Key.held
// Key names are what the key prints without Shift: "a", "7", "[", and for the others: "space" "enter" "esc" "tab"
// "backspace" "delete" "insert" "home" "end" "page_up" "page_down" "left" "right" "up" "down" "shift" "ctrl" "alt"
// "f1" to "f12". They follow the place on the keyboard for letters, so W A S D stay together on every layout.
// Pad.axis: left x, left y, right x, right y (-1 to 1, y down), left trigger, right trigger (0 to 1). Pad.buttons, from
// bit 0: A B X Y, back, guide, start, left stick, right stick, left shoulder, right shoulder, up, down, left, right.
let OFFLINE: u8 = 0;   let WIFI: u8 = 1;   let MOBILE: u8 = 2;   let CABLE: u8 = 3;           // Network.kind

// Names of files. "worlds/dune.agon" lies in Agon's own folder. "assets/..." is what came with the game, read only:
// assets/base/ (mods/agon.base), assets/docs/, assets/sdk/, assets/examples/. The path of an opened file can be read as it is.
// Gyro: rate in radians per second, gravity in metres per second squared, unsmoothed, in the axes of the screen as it
// is held now: x right, y up, z towards the player.

// How an event comes from C: flat, so that C never needs to know how Goose stores an enum.
struct RawEvent {
    kind: u8 = 0, tool: u8 = 0, flags: u8 = 0, held: u8 = 0,
    id: i32 = 0, bits: u32 = 0, v: f32[6] = [0.0; 6], t_ms: f64 = 0.0, name: u8[..16] = "",
}
struct Window {                                // size and nature of the screen, asked once per frame
    width: f32 = 0.0, height: f32 = 0.0, scale: f32 = 1.0, hz: f32 = 60.0,
    insets: f32[4] = [0.0; 4], pixel_w: i32 = 0, pixel_h: i32 = 0, pc: bool = false,
}
extern fn c_init() -> bool = "host_init";
extern fn c_poll(out: RawEvent[>..]&) = "host_poll";
extern fn c_event_text(id: u32, out: u8[>..]&) = "host_event_text";
extern fn c_window(out: Window&) = "host_window";
extern fn c_frame_time() -> f32 = "host_frame_time";
extern fn c_wish_hz(hz: f32) = "host_wish_hz";
extern fn c_display_hz() -> f32 = "host_display_hz";
extern fn c_now_ms() -> f64 = "host_now_ms";
extern fn c_clock() -> i64 = "host_clock";
extern fn c_date(time: i64, out: u8[>..]&) = "host_date";
extern fn c_haptic(strength: f32, ms: f32) = "host_haptic";
extern fn c_gyro(on: bool) = "host_gyro";
extern fn c_catch_mouse(on: bool) = "host_catch_mouse";
extern fn c_full_screen(on: bool) = "host_full_screen";
extern fn c_keyboard(on: bool, start: const u8[:]) = "host_keyboard";
extern fn c_typed(out: u8[>..]&) -> bool = "host_typed";
extern fn c_storage_read(name: const u8[:], out: u8[>..]&) -> bool = "host_storage_read";
extern fn c_storage_write(name: const u8[:], data: const u8[:]) -> bool = "host_storage_write";
extern fn c_storage_write_later(name: const u8[:], data: const u8[:]) = "host_storage_write_later";
extern fn c_storage_list(dir: const u8[:], out: u8[>..]&) -> i32 = "host_storage_list";
extern fn c_storage_time(name: const u8[:]) -> i64 = "host_storage_time";
extern fn c_storage_path(name: const u8[:], out: u8[>..]&) -> bool = "host_storage_path";
extern fn c_storage_remove(name: const u8[:]) -> bool = "host_storage_remove";
extern fn c_storage_move(from: const u8[:], to: const u8[:]) -> bool = "host_storage_move";
extern fn c_share_file(name: const u8[:], mime: const u8[:]) = "host_share_file";
extern fn c_download(name: const u8[:], as_name: const u8[:], mime: const u8[:]) -> bool = "host_download";
extern fn c_pick_file() = "host_pick_file";
extern fn c_zip_make(dir: const u8[:], file: const u8[:]) -> bool = "host_zip_make";
extern fn c_zip_open(file: const u8[:], dir: const u8[:], most_bytes: i64, most_files: i32) -> bool = "host_zip_open";
extern fn c_png_read(name: const u8[:], out: u8[>..]&, size: int2&) -> bool = "host_png_read";
extern fn c_png_write(name: const u8[:], rgba: const u8[:], width: i32, height: i32) -> bool = "host_png_write";
extern fn c_clipboard_set(text: const u8[:]) = "host_clipboard_set";
extern fn c_clipboard_get(out: u8[>..]&) = "host_clipboard_get";
extern fn c_compile(job: const u8[:], dir: const u8[:]) -> i32 = "host_compile";
extern fn c_compile_done(id: i32, messages: u8[>..]&, worked: bool&) -> bool = "host_compile_done";
extern fn c_device_name(out: u8[>..]&) = "host_device_name";
extern fn c_log(level: i32, msg: const u8[:]) = "host_log";
extern fn c_close_app() = "host_close_app";
extern fn c_leave() = "host_leave";

var window = Window { .. };                    // as of the last poll

fn init() -> bool {
    if !c_init() { return false; }
    c_window(window);
    return true;
}
var later: Event[>..] = [];                    // what waits for the next picture

// Drains queued events. A picture knows one touch: a finger that comes down after another one went up waits for the next picture, with all that follows.
// When a picture takes long, two quick taps come together. Then the second one would move the first one away, and both would be lost.
fn poll(out: Event[>..]&) {
    var raw: RawEvent[>..] = [];
    c_poll(raw);
    c_window(window);
    var all: Event[>..] = [];
    all.append(later);
    later.clear();
    for &e in raw { translate(e, all); }
    var ended = false;  var waits = false;
    for &e in all {
        var stays = false;
        match e {
            PointerUp p => { ended = true; },
            PointerDown p => { waits = waits || ended; },
            File f => { stays = true; },         // its text is gone after the next poll
            Link l => { stays = true; },
            _ => {},
        }
        if waits && !stays { later.push(e); } else { out.push(e); }
    }
}
fn translate(e: const RawEvent&, out: Event[>..]&) {
    let p = Pointer { id: e.id, x: e.v[0], y: e.v[1], pressure: e.v[2], tool: e.tool };
    match e.kind {
        1 => { out.push(Event.PointerDown { p: p }); },
        2 => { out.push(Event.PointerMove { p: p }); },
        3 => { out.push(Event.PointerUp { p: p, cancelled: e.flags & 1 != 0 }); },
        4 => { out.push(Event.Mouse { x: e.v[0], y: e.v[1], buttons: e.bits as! u8, wheel: e.v[2] }); },
        5 => { out.push(Event.Key { name: e.name, down: e.flags & 1 != 0, repeat: e.flags & 2 != 0, held: e.held }); },
        6 => { out.push(Event.Pad { axis: e.v, buttons: e.bits }); },
        7 => {
            let g = Gyro {
                rate: float3 { e.v[0], e.v[1], e.v[2] }, gravity: float3 { e.v[3], e.v[4], e.v[5] }, t_ms: e.t_ms,
            };
            out.push(Event.Gyro { g: g });
        },
        8 => { out.push(Event.Back); },
        9 => { out.push(Event.Focus { focused: e.flags & 1 != 0 }); },
        10 => { out.push(Event.Resize { width: e.v[0], height: e.v[1] }); },
        11 => { out.push(Event.Refresh { hz: e.v[0] }); },
        12 => { out.push(Event.File { text: e.bits }); },
        13 => { out.push(Event.Link { text: e.bits }); },
        14 => { out.push(Event.Network { kind: e.bits as! u8 }); },
        _ => {},
    }
}
fn event_text(id: u32, out: u8[>..]&) { c_event_text(id, out); }         // path or link of a File or Link event, until the next poll
fn frame_time() -> f32 { return c_frame_time(); }                        // clamped seconds
fn now_ms() -> f64 { return c_now_ms(); }
fn clock() -> i64 { return c_clock(); }                                  // the time of day, in the unit of storage_time (nanoseconds since 1970)
fn date(time: i64, out: u8[>..]&) { c_date(time, out); }                 // "2026-12-23 14:05", where the player is
fn screen() -> core::Rect { return core::Rect { x: 0.0, y: 0.0, w: window.width, h: window.height }; }   // logical points
fn pixel_size() -> i32, i32 { return window.pixel_w, window.pixel_h; }
fn scale() -> f32 { return window.scale; }                               // pixels per logical point
fn safe_insets() -> float4 {                                             // left, top, right, bottom (points)
    return float4 { window.insets[0], window.insets[1], window.insets[2], window.insets[3] };
}
fn refresh_hz() -> f32 { return window.hz; }                             // pictures per second now: the display's own rate or a whole part of it
fn wish_hz(hz: f32) { c_wish_hz(hz); }                                   // what the player wants (60 without a word): never fewer, and evenly
fn display_hz() -> f32 { return c_display_hz(); }
fn is_pc() -> bool { return window.pc; }
fn haptic(strength: f32, ms: f32) { c_haptic(strength, ms); }
fn gyro(on: bool) { c_gyro(on); }
fn catch_mouse(on: bool) { c_catch_mouse(on); }                          // PC: endless mouse movement for looking around: x and y go on past the edges
fn full_screen(on: bool) { c_full_screen(on); }                          // PC; a phone always fills its screen
fn keyboard(on: bool, start: const u8[:] = "") { c_keyboard(on, start); }
fn typed(out: u8[>..]&) -> bool { return c_typed(out); }                 // on-screen keyboard or real one: the whole text; true: it changed since the last call
fn storage_read(name: const u8[:], out: u8[>..]&) -> bool { return c_storage_read(name, out); }
fn storage_write(name: const u8[:], data: const u8[:]) -> bool { return c_storage_write(name, data); }
fn storage_write_later(name: const u8[:], data: const u8[:]) { c_storage_write_later(name, data); }     // copies, writes in the background
fn storage_list(dir: const u8[:], out: u8[>..]&) -> i32 { return c_storage_list(dir, out); }            // names, one per line; folders end in "/"
fn storage_time(name: const u8[:]) -> i64 { return c_storage_time(name); }                              // last change, for hot reload; 0: not there
fn storage_path(name: const u8[:], out: u8[>..]&) -> bool { return c_storage_path(name, out); }          // the whole path, for code that opens its files itself (session); makes the folder
fn storage_remove(name: const u8[:]) -> bool { return c_storage_remove(name); }                         // only inside Agon's own folder; a folder with everything in it
fn storage_move(from: const u8[:], to: const u8[:]) -> bool { return c_storage_move(from, to); }        // another name or folder, both inside Agon's own; never over a file that is there
fn share_file(name: const u8[:], mime: const u8[:]) { c_share_file(name, mime); }                       // Android share sheet; PC: shows the file in its folder
fn download(name: const u8[:], as_name: const u8[:], mime: const u8[:]) -> bool { return c_download(name, as_name, mime); }      // a copy into the Downloads folder of this phone or PC
fn pick_file() { c_pick_file(); }                                        // system file picker; answer: Event.File
fn zip_make(dir: const u8[:], file: const u8[:]) -> bool { return c_zip_make(dir, file); }              // a folder as .agonmod or .agonpack
fn zip_open(file: const u8[:], dir: const u8[:], most_bytes: i64, most_files: i32) -> bool {            // checked names: never outside dir
    return c_zip_open(file, dir, most_bytes, most_files);
}
fn png_read(name: const u8[:], out: u8[>..]&) -> i32, i32 {              // RGBA; 0, 0: not readable
    var size = int2 { 0, 0 };
    if !c_png_read(name, out, size) { return 0, 0; }
    return size.x, size.y;
}
fn png_write(name: const u8[:], rgba: const u8[:], width: i32, height: i32) -> bool { return c_png_write(name, rgba, width, height); }
fn clipboard_set(text: const u8[:]) { c_clipboard_set(text); }
fn clipboard_get(out: u8[>..]&) { c_clipboard_get(out); }
fn compile(job: const u8[:], dir: const u8[:]) -> i32 { return c_compile(job, dir); }                   // starts agonc, a program of its own: "code", "shader" or "patch"
fn compile_done(id: i32, messages: u8[>..]&) -> bool, bool {             // finished; worked
    var worked = false;
    let finished = c_compile_done(id, messages, worked);
    return finished, worked;
}
fn device_name(out: u8[>..]&) { c_device_name(out); }
fn log(level: i32, msg: const u8[:]) { c_log(level, msg); }              // 0: detail, 1: information, 2: warning, 3: error
fn close_app() { c_close_app(); }
fn leave() { c_leave(); }                                                // phone: back to the home screen, the game stays where it is; PC: nothing
