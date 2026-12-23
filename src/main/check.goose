// src/main/check.goose (WS1): the page "Check this phone": one tap, about a minute, a report that can be shared.
// Plan: docs/plans/ws1-check-this-phone.md. It lies beside the root program because `app` may not use `gfx` (§1). As long as
// there is no UI toolkit it draws itself with the simple letters of gfx.check.
import core;
import host;
import gfx;
import gfx.check;
import vec;
import std;
namespace check;

// The tests in their order; each has a row on the page.
let IDLE: i64 = -1;   let DEVICE: i64 = 0;   let EXACT: i64 = 1;   let ORDER: i64 = 2;   let FORMATS: i64 = 3;   let FILES: i64 = 4;
let WORLD: i64 = 5;   let SPEED: i64 = 6;   let MEMORY: i64 = 7;   let PICTURES: i64 = 8;   let DONE: i64 = 9;
let TICKS: i32 = 180;
let SPEED_SECONDS: i64 = 20;
let MEMORY_SECONDS: i64 = 2;

let WAITS: u8 = 0;   let RUNS: u8 = 1;   let FINE: u8 = 2;   let WRONG: u8 = 3;   let FACT: u8 = 4;
struct Row { name: u8[..16] = "", state: u8 = 0, text: u8[..40] = "" }
struct Asked { ticket: u32, tick: i32 }
struct Button { place: core::Rect, what: u8 }
let START: u8 = 1;   let STOP: u8 = 2;   let SHARE: u8 = 3;

var shown = false;
var step: i64 = -1;
var rows: Row[..9] = [];
var scene = gfx::CheckScene { .. };
var screen = gfx::CheckScreen { .. };
var memory = gfx::CheckMemory { .. };
var marks: gfx::CheckMark[>..] = [];
var details: u8[>..] = [];                     // lines of the report that have no place on the page
var asked: Asked[..8] = [];                    // states of the world that are on their way back
var pictures: f32[>..] = [];                   // milliseconds of each picture while the world test ran
var curve: f32[>..] = [];                      // the same in their order, for drawing
var seconds: f32[>..] = [];                    // full speed: milliseconds per tick in each second
var buttons: Button[..2] = [];
var pressed: u8 = 0;
var frames = 0;                                // since this test began
var begun: f64 = 0.0;                          // host::now_ms when this second of the test began
var count = 0;                                 // work in this second
var repeat: i32 = 1;                           // pieces of work in one picture
var gpu: f32 = 0.0;                            // milliseconds the chip needed for `gpu_count` pieces
var gpu_count = 0;
var last: f64 = 0.0;                           // host::now_ms of the picture before this one
var age: f32 = 0.0;
var behind: f32 = 0.0;

fn is_open() -> bool { return shown; }
fn open() {
    if shown { return; }
    shown = true;
    step = IDLE;
    gfx::check_scene_open(scene);
    gfx::check_screen_open(screen);
}
fn close() {
    if !shown { return; }
    shown = false;
    gfx::check_scene_close(scene);
    gfx::check_screen_close(screen);
    gfx::check_memory_close(memory);
}

// ── Taps and keys ───────────────────────────────────────────────────────────────────────

fn under(x: f32, y: f32) -> u8 {
    for b in buttons { if core::inside(b.place, x, y) { return b.what; } }
    return 0;
}
fn events(list: const host::Event[:]) -> bool { // true: the player leaves
    for &e in list {
        match e {
            PointerDown d => { pressed = under(d.p.x, d.p.y); },
            PointerUp u => {
                if !u.cancelled && pressed != 0 && under(u.p.x, u.p.y) == pressed { act(pressed); }
                pressed = 0;
            },
            Key k => {
                if k.down && !k.repeat && k.name == "enter" && buttons.len > 0 { act(buttons[0].what); }
                if k.down && !k.repeat && k.name == "esc" && leave() { return true; }
            },
            Back => { if leave() { return true; } },
            _ => {},
        }
    }
    return false;
}
fn leave() -> bool {                           // while it runs, going back only stops it
    if step == IDLE || step == DONE { return true; }
    step = IDLE;
    return false;
}
fn act(what: u8) {
    host::haptic(0.3, 10.0);
    if what == START { begin(); }
    if what == STOP { step = IDLE; }
    if what == SHARE { host::share_file("check.txt", "text/plain"); }
}

// ── The tests, one short piece of work per picture ──────────────────────────────────────

fn begin() {
    rows.clear();
    for name in ["Device", "Exact numbers", "Order of work", "Image formats", "Files", "Same world", "Full speed", "Memory", "Pictures"] {
        rows.push(Row { name: name });
    }
    details.clear();
    asked.clear();
    pictures.clear();
    curve.clear();
    seconds.clear();
    format(rows[DEVICE].text, gfx::device_info().name);
    rows[DEVICE].state = FACT;
    host::log(1, "the check begins");
    start(EXACT);
}
fn start(next: i64) {
    step = next;
    frames = 0;
    count = 0;
    repeat = 1;
    gpu = 0.0;
    gpu_count = 0;
    if step < DONE { rows[step].state = RUNS; }
}
fn result(fine: bool) {                        // what this test found, then the next one
    rows[step].state = if fine { FINE } else { WRONG };
    if rows[step].text.len == 0 { format(rows[step].text, if fine { "ok" } else { "WRONG" }); }
    start(step + 1);
}

fn work() {
    frames += 1;
    if frames < 3 && step != WORLD { return; }  // first show what will run: the short tests hold the picture for a moment
    if step == EXACT {
        let wrong = gfx::check_exact();
        if wrong > 0 { format(rows[EXACT].text, wrong, " numbers WRONG"); }
        result(wrong == 0);
    } else if step == ORDER {
        result(gfx::check_order());
    } else if step == FORMATS {
        var codes: i32[>..] = [];
        gfx::check_formats(codes);
        var missing = 0;
        var wrong = 0;
        for c in codes { if c == 1 { missing += 1; } if c > 1 { wrong += 1; } }
        format(details, "Image formats, flat and deep: ", codes, "\n");
        if wrong > 0 { format(rows[FORMATS].text, wrong, " of 18 WRONG"); }
        else if missing > 0 { format(rows[FORMATS].text, missing, " of 18 MISSING"); }
        result(wrong + missing == 0);
    } else if step == FILES {
        result(files());
    } else if step == WORLD { same_world(); }
    else if step == SPEED { full_speed(); }
    else if step == MEMORY { memory_speed(); }
}

fn files() -> bool {
    var text: u8[>..] = [];
    var back: u8[>..] = [];
    for i in 0..20000 { format(text, i * i % 1000, " "); }
    let start = host::now_ms();
    var fine = host::storage_write("check/from/one.txt", text) && host::storage_write("check/from/two/three.txt", "3");
    fine = host::zip_make("check/from", "check/both.zip") && host::zip_open("check/both.zip", "check/to", 1000000, 10) && fine;
    fine = host::storage_read("check/to/one.txt", back) && back == text && fine;
    fine = host::storage_time("check/to/two/three.txt") != 0 && host::storage_remove("check") && fine;
    format(details, "Files: ");
    format_flt(details, host::now_ms() - start, 1);
    format(details, " ms\n");
    back.clear();
    return host::storage_read("assets/docs/version.txt", back) && back.len > 0 && fine;      // what comes with the game
}

fn same_world() {
    if frames == 1 { gfx::check_scene_begin(scene); }
    let now = host::now_ms();                  // the frame time of the game stops at 100 ms
    if frames > 4 { pictures.push((now - last) as f32); }
    last = now;
    if scene.tick < TICKS {
        gfx::pass("matter");
        gfx::check_scene_tick(scene);
        if gfx::check_scene_known(scene.tick) != 0 { asked.push(Asked { ticket: gfx::check_scene_ask(scene), tick: scene.tick }); }
    }
    var i = 0;
    while i < asked.len {
        var bytes: u8[>..] = [];
        if gfx::read(asked[i].ticket, bytes, false) {
            let hash = gfx::check_scene_hash(bytes);
            let fine = hash == gfx::check_scene_known(asked[i].tick);
            format(details, "Tick ", asked[i].tick, ": ");
            format_uint(details, hash, 16, 16, '0');
            format(details, if fine { " ok\n" } else { " WRONG\n" });
            if !fine && rows[WORLD].text.len == 0 { format(rows[WORLD].text, "WRONG at tick ", asked[i].tick); }
            remove_at(asked, i);
        } else { i += 1; }
    }
    if scene.tick < TICKS || asked.len > 0 { return; }
    let fine = rows[WORLD].text.len == 0;
    if fine { format(rows[WORLD].text, "ok, ", TICKS, " ticks"); }
    var passes: gfx::PassTime[>..] = [];
    gfx::times(passes);
    if passes.len > 0 {
        format(details, "Milliseconds of the chip in one picture:");
        for p in passes { format(details, " ", p.name, " "); format_flt(details, p.ms, 2); }
        format(details, "\n");
    }
    curve.append(pictures);
    pictures.sort();
    if pictures.len > 0 {
        format_flt(rows[PICTURES].text, share(0.5), 1);
        format(rows[PICTURES].text, " ms, slowest ");
        format_flt(rows[PICTURES].text, share(0.99), 1);
        format(details, "Pictures, milliseconds: shortest ");
        format_flt(details, share(0.0), 1);
        format(details, ", half ");
        format_flt(details, share(0.5), 1);
        format(details, ", 99 of 100 ");
        format_flt(details, share(0.99), 1);
        format(details, ", longest ");
        format_flt(details, share(1.0), 1);
        format(details, "\n");
    }
    rows[PICTURES].state = FACT;
    result(fine);
}
fn share(part: f32) -> f32 { return pictures[((pictures.len - 1) * part) as! i64]; }

// Pieces of work as fast as the chip can. True once per second, with the milliseconds that one piece took.
fn measure(name: const u8[:], enough: f32) -> bool, f32 {
    let now = host::now_ms();
    if frames == 3 { begun = now; count = 0; gpu = 0.0; gpu_count = 0; }
    if now - begun < 1000.0 || count == 0 {
        var passes: gfx::PassTime[>..] = [];
        gfx::times(passes);                    // of a picture before this one: right as long as `repeat` stays the same
        if count > repeat * 4 { for p in passes { if p.name == name { gpu += p.ms; gpu_count += repeat; } } }
        count += repeat;
        return false, 0.0;
    }
    let one = if gpu_count > 0 && gpu > 0.0 { gpu / gpu_count } else { ((now - begun) / count) as f32 };
    repeat = clamp((enough / max(one, 0.01)) as! i32, 1, 64);        // long enough that the chip never waits for the display
    begun = now;
    count = 0;
    gpu = 0.0;
    gpu_count = 0;
    return true, one;
}
fn full_speed() {
    let done, one = measure("matter", 35.0);
    if done { seconds.push(one); }
    // Heat needs time to show. A chip that is far too slow anyway has another problem, so it may stop early.
    let slow = seconds.len >= 4 && seconds[seconds.len - 1] > 40.0;
    if seconds.len < SPEED_SECONDS && !slow {
        gfx::pass("matter");
        for i in 0..repeat { gfx::check_scene_tick(scene); }
        rows[SPEED].text.clear();
        format(rows[SPEED].text, seconds.len, " of ", SPEED_SECONDS, " s");
        return;
    }
    format(details, "Full speed, milliseconds per tick in each second:");
    for s in seconds { format(details, " "); format_flt(details, s, 2); }
    format(details, "\n");
    rows[SPEED].text.clear();                  // the first second still wakes the chip up
    format_flt(rows[SPEED].text, seconds[min(1, seconds.len - 1)], 2);
    format(rows[SPEED].text, " ms, at the end ");
    format_flt(rows[SPEED].text, seconds[seconds.len - 1], 2);
    format(details, "Particles 25536, 6 steps in each tick; for 60 pictures per second a tick has 16.7 ms together with everything else\n");
    rows[SPEED].state = FACT;
    seconds.clear();
    start(MEMORY);
}
fn memory_speed() {
    if frames == 3 { gfx::check_memory_open(memory); }
    let done, one = measure("memory", 30.0);
    if done { seconds.push(one); }
    if seconds.len < MEMORY_SECONDS {
        gfx::pass("memory");
        gfx::check_memory_run(memory, repeat);
        return;
    }
    gfx::check_memory_close(memory);
    format_flt(rows[MEMORY].text, gfx::CHECK_MEMORY * 32.0 / 1000000.0 / max(seconds[seconds.len - 1], 0.001), 1);
    format(rows[MEMORY].text, " GB per second");
    rows[MEMORY].state = FACT;
    step = DONE;
    var text: u8[>..] = [];
    report(text);
    host::storage_write("check.txt", text);
    host::log(1, "the check is done: check.txt");
}

fn report(out: u8[>..]&) {
    format(out, "Agon ");
    core::version(out);
    format(out, ", ");
    host::date(host::clock(), out);
    format(out, "\n");
    host::device_name(out);
    format(out, "\n", gfx::device_info().name, ", ");
    gfx::driver(out);
    format(out, "\nMemory of the chip ", gfx::device_info().memory / 1048576, " MB, exact: ", if gfx::is_exact() { "yes" } else { "NO, plays alone" }, "\nScreen ");
    let w, h = host::pixel_size();
    format(out, w, " x ", h, " pixels, ");
    format_flt(out, host::scale(), 2);
    format(out, " per point, ");
    format_flt(out, host::refresh_hz(), 0);
    format(out, " Hz\n\n");
    for r in rows { format(out, r.name, ": ", r.text, "\n"); }
    format(out, "\n", details);
}

// ── The page ────────────────────────────────────────────────────────────────────────────

let WHITE: u32 = 0xfff4f1ee;   let GREY: u32 = 0xffb0a69c;   let GREEN: u32 = 0xff8fdc7a;   let RED: u32 = 0xff5a5cff;
let BLUE: u32 = 0xffe58a2e;    let DARK: u32 = 0xc8140f0b;

fn frame(dt: f32) {                            // one step of the tests and the picture; between frame_begin and frame_end
    age += dt;
    gfx::check_scene_use(scene);
    let live = step == IDLE || step == DONE;
    if live {                                  // the scene plays in its true speed, again and again
        behind = min(behind + dt * 60.0, 2.0);
        gfx::pass("matter");
        while behind >= 1.0 {
            if scene.tick >= 600 { gfx::check_scene_begin(scene); }
            gfx::check_scene_tick(scene);
            behind -= 1.0;
        }
    } else { work(); }

    let all = host::screen();
    let edges = host::safe_insets();           // left, top, right, bottom
    let left = max(edges.x, 20.0);
    let right = all.w - max(edges.z, 20.0);
    let top = max(edges.y + 8.0, 20.0);
    let bottom = all.h - max(edges.w + 4.0, 20.0);
    let wide = all.w > all.h;
    let end = if wide { min(right, left + 330.0) } else { right };              // where the column with the text ends
    marks.clear();
    buttons.clear();

    // From below: buttons, then the rows, then the scene has the rest.
    let phone = !host::is_pc();
    var y = bottom - 50.0;
    if step == DONE {
        let half = (end - left - 12.0) / 2.0;
        button(core::Rect { x: left, y: y, w: half, h: 50.0 }, SHARE, if phone { "Share" } else { "Show the file" }, true);
        button(core::Rect { x: left + half + 12.0, y: y, w: half, h: 50.0 }, START, "Again", false);
    } else if step == IDLE {
        button(core::Rect { x: left, y: y, w: end - left, h: 50.0 }, START, if phone { "Check this phone" } else { "Check this computer" }, true);
        centred(left, end, y - 22.0, 8.0, GREY, "One minute. Nothing leaves this device.");
        y -= 30.0;
    } else { button(core::Rect { x: left, y: y, w: end - left, h: 50.0 }, STOP, "Stop", false); }
    if step != IDLE {
        let title = top + 43.0;
        let line = clamp((y - title - 28.0) / rows.len, 14.0, if wide { 22.0 } else { 25.0 });
        y -= 24.0 + line * rows.len;
        gfx::check_box(marks, left - 10.0, y, end - left + 20.0, line * rows.len + 10.0, 12.0, DARK);
        for i in 0..rows.len { row(rows[i], left, end, y + 5.0 + line * (i + 0.5) - 4.0); }
        y -= 8.0;
    }
    heading(left, end, top);
    if curve.len > 0 { draw_curve(if wide { end + 24.0 } else { left }, right, if wide { bottom } else { y }); }

    // The scene stands in the space that is left, as large as it fits.
    let from = if wide { float2 { end, 0.0 } } else { float2 { 0.0, top + 50.0 } };
    let space = if wide { float2 { all.w - end, all.h } } else { float2 { all.w, max(y - top - 50.0, 40.0) } };
    let point = min(space.x / 47.0, space.y / 40.0);                            // of a cell
    let middle = float2 { (from.x + space.x * 0.5) / all.w, (from.y + space.y * 0.5) / all.h };
    gfx::pass("picture");
    gfx::check_view(screen, scene, middle, 0.75 + 0.35 * sin(age * 0.15), min(all.w, all.h) / max(point, 0.1));
    gfx::check_show(screen, marks);
}

fn heading(left: f32, end: f32, top: f32) {
    var version: u8[>..] = [];
    core::version(version);
    let x = gfx::check_text(marks, left, top, 22.0, WHITE, "Agon", true);
    gfx::check_text(marks, x + 8.0, top + 13.0, 9.0, GREY, version);
    let d = gfx::device_info();
    var name: u8[..64] = "";                   // cut where the line ends
    for c in d.name { if gfx::check_width(8.0, name) < end - left - 12.0 { name.push(c); } }
    gfx::check_text(marks, left, top + 37.0, 8.0, GREY, name);
}
fn centred(left: f32, end: f32, y: f32, height: f32, colour: u32, text: const u8[:], bold: bool = false) {
    gfx::check_text(marks, (left + end - gfx::check_width(height, text)) / 2.0, y, height, colour, text, bold);
}
fn button(place: core::Rect, what: u8, text: const u8[:], strong: bool) {
    let down = pressed == what;
    gfx::check_box(marks, place.x, place.y, place.w, place.h, 14.0, if down { 0xffb06a1c } else if strong { BLUE } else { 0xe03a312a });
    centred(place.x, place.x + place.w, place.y + 20.0, 10.0, WHITE, text, strong);
    buttons.push(Button { place: place, what: what });
}
fn row(r: Row, left: f32, end: f32, y: f32) {
    let colour = if r.state == FINE { GREEN } else if r.state == WRONG { RED } else if r.state == WAITS { GREY } else { WHITE };
    gfx::check_text(marks, left, y, 8.0, if r.state == WAITS { GREY } else { WHITE }, r.name);
    let text = if r.state == RUNS && r.text.len == 0 { "..." } else { r.text[..] };
    gfx::check_text(marks, end - gfx::check_width(8.0, text), y, 8.0, colour, text);
}
// How long each picture took, one bar for each; the line is one refresh of the display.
fn draw_curve(left: f32, right: f32, bottom: f32) {
    let one = 1000.0 / host::refresh_hz();
    let tall = 44.0;
    var most = one * 2.0;
    for ms in curve { most = max(most, ms); }
    let width = (right - left) / curve.len;
    for i in 0..curve.len {
        let h = max(curve[i] / most * tall, 1.0);
        gfx::check_box(marks, left + width * i, bottom - h, max(width - 0.5, 0.5), h, 0.0, if curve[i] > one * 1.5 { 0xff4a9cff } else { 0xffa8c890 });
    }
    gfx::check_box(marks, left, bottom - one / most * tall, right - left, 1.0, 0.0, 0x80ffffff);
}
