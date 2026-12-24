// tests/world/setting/through.goose (WS3): the world through pages, as the renderer sees it: pictures, what their rays met, and
// whether pages that are ready agree with the exact world.
import binary;
import core;
import gfx;
import vec;
import world;
namespace setting;

root struct Seen { rgba: u8[>..] = [], far: f32[>..] = [], recipe: f32[>..] = [], level: i32[>..] = [], looks: f64 = 0.0, samples: f64 = 0.0, light: f64 = 0.0, most: i64 = 0, cost: i64[>..] = [], tally: f64[16] = [0.0; 16] }        // per pixel; far: metres, -1: nothing; looks: how often a ray looked, light: and for its light

// The view of a camera at a place; the anchor lies `off` cells beside it, as in the game after the player walked a while.
fn view_of(at: core::FinePos, c: const Camera&, off: i64) -> core::View {
    var v = core::View { .. };
    v.anchor = core::CellPos { x: at.cell.x - off, y: at.cell.y + off / 3, z: at.cell.z + off / 2 };
    v.position = core::metres(at, v.anchor);
    v.forward = float3 { c.ahead[0], c.ahead[1], c.ahead[2] };
    v.up = float3 { c.up[0], c.up[1], c.up[2] };
    v.fov_y_rad = (2.0 * atan(c.angle as f64 * c.height * 0.5)) as f32;
    return v;
}
fn atan(x: f64) -> f64 {                       // only for the angle of a view
    var a = 0.0;
    for i in 0..60 { let t = core::exact_sin(a) / core::exact_cos(a); a = a - (t - x) / (1.0 + t * t); }
    return a;
}

var eye_at: gfx::Handle = gfx::Handle { .. };
var to_picture: gfx::Handle = gfx::Handle { .. };
var to_hits: gfx::Handle = gfx::Handle { .. };
var to_lines: gfx::Handle = gfx::Handle { .. };
var view_shader: gfx::Handle = gfx::Handle { .. };
var has_shader = false;
var to_try: gfx::Handle = gfx::Handle { .. };
let USUAL: f32[8] = [2.0, 1.0, 4.0, 1.0, 24.0, 0.0625, 1.0, 0.0];      // the numbers of trace.glsl that can be tried out
var tried: f32[8] = USUAL;
var room: i64 = 0;
fn open_view(pixels: i64) {
    if pixels <= room { return; }
    if room > 0 { gfx::destroy(eye_at); gfx::destroy(to_picture); gfx::destroy(to_hits); gfx::destroy(to_lines); gfx::destroy(to_try); }
    room = pixels;
    eye_at = gfx::buffer(512);
    to_try = gfx::buffer(32);
    to_picture = gfx::buffer((pixels * 4) as u64);
    to_hits = gfx::buffer(((pixels + 256) * 16) as u64);
    to_lines = gfx::buffer((64 + (pixels / 512 + 64) * 64 * 257 * 4) as u64);
}
// One frame of the game: pages, then the picture, whose rays ask for the pages of the next frame. The last one is read.
// A frame that nobody looks at, only for the pages it makes: much quicker.
fn go_on(w: world::World&, v: const core::View&, camera: const Camera&) {
    open_view(camera.width as i64 * camera.height);
    let zeroes: u8[64] = [0; 64];
    var thin = camera;
    thin.first_row = -1;
    gfx::frame_begin();
    gfx::write_buffer(to_lines, 0, zeroes);
    world::prepare_frame(w, v, core::PieceId { .. });
    look_through(thin);
    gfx::frame_end();
}
fn show(w: world::World&, v: const core::View&, camera: const Camera&, frames: i64, out: Seen&) {
    let pixels = camera.width as i64 * camera.height;
    open_view(pixels);
    var a: u32 = 0;
    var b: u32 = 0;
    var c: u32 = 0;
    let zeroes: u8[64] = [0; 64];
    for i in 0..frames {
        gfx::frame_begin();
        gfx::write_buffer(to_lines, 0, zeroes);
        world::prepare_frame(w, v, core::PieceId { .. });
        var thin = camera;                     // all but the last frame are quick ones: see view.comp
        if i < frames - 1 { thin.first_row = -1; }
        look_through(thin);
        if i == frames - 1 {
            gfx::barrier();
            a = gfx::read_later(to_picture, 0, (pixels * 4) as u64);
            b = gfx::read_later(to_hits, 0, ((pixels + 256) * 16) as u64);
            c = gfx::read_later(to_lines, 0, 64);
        }
        gfx::frame_end();
    }
    out.rgba.clear();
    assert(gfx::read(a, out.rgba, true));
    var bytes: u8[>..] = [];
    assert(gfx::read(b, bytes, true));
    out.far.clear();
    out.recipe.clear();
    out.level.clear();
    var looks = 0;
    var light = 0;
    var samples = 0;
    out.cost.clear();
    out.most = 0;
    for i in 0..pixels {
        let cost = binary::f32_of_bits(binary::u32le(bytes, i * 16 + 12)) as! i64;
        out.cost.push(cost);
        looks += cost % 256;
        samples += cost / 256 % 256;
        light += cost / 65536;
        if cost % 256 > out.most { out.most = cost % 256; }
        out.far.push(binary::f32_of_bits(binary::u32le(bytes, i * 16)));
        out.recipe.push(binary::f32_of_bits(binary::u32le(bytes, i * 16 + 4)));
        out.level.push(binary::f32_of_bits(binary::u32le(bytes, i * 16 + 8)) as! i32);
    }
    if camera.finest > 0 {                     // the steps of one ray
        for i in 0..160 {
            let at = (pixels + i) * 16;
            if i > 0 && binary::u32le(bytes, at) == 0 { break; }
            print("      step ", i, ": at ", binary::f32_of_bits(binary::u32le(bytes, at)), " m, level ", binary::f32_of_bits(binary::u32le(bytes, at + 4)), ", kind ", binary::f32_of_bits(binary::u32le(bytes, at + 8)), ", far ", binary::f32_of_bits(binary::u32le(bytes, at + 12)));
        }
    }
    bytes.clear();
    assert(gfx::read(c, bytes, true));
    for k in 0..16 { out.tally[k] = binary::u32le(bytes, k * 4); }
    out.looks = looks as f64 / pixels;
    out.light = light as f64 / pixels;
    out.samples = samples as f64 / pixels;
}
// What a ray costs when 16 of them run together, per pixel: see view.comp.
fn print_tally(s: const Seen&) {
    for k in 0..2 {
        let t = s.tally[k * 8 .. k * 8 + 8];
        let n = t[0] + 0.0001;
        print("  ", if k == 0 { "eye  " } else { "light" }, ": looks ", t[1] / n, ", waiting for the longest of 16: ", t[2] / n, "; lines of memory: levels ", t[3] / n, ", blocks ", t[4] / n, ", pages ", t[5] / n, "; samples ", t[6] / n, ", waiting ", t[7] / n);
    }
}
fn look_through(camera: const Camera&) {
    let one = [camera];
    gfx::put(gfx::AT_WORLD + 12, eye_at);
    gfx::put(gfx::AT_WORLD + 13, to_picture);
    gfx::put(gfx::AT_WORLD + 14, to_hits);
    gfx::put(gfx::AT_WORLD + 11, to_lines);
    gfx::put(gfx::AT_WORLD + 10, to_try);
    gfx::write_buffer(to_try, 0, bytes_of(tried));
    gfx::write_buffer(eye_at, 0, bytes_of(one));
    gfx::pass("view");
    if !has_shader { view_shader = gfx::compute("world/check/view.comp"); has_shader = true; }
    gfx::run(view_shader, [], ((camera.width + 7) / 8) as u32, ((camera.height + 7) / 8) as u32);
}

// ── Do pages say the truth? ─────────────────────────────────────────────────────────────

let WHAT: u8[..40][16] = ["places in baked pages", "corners that differ", "between corners > 0.3 cells off", "largest difference there, 1/1000", "wrong recipe at a corner",
    "places in free pages", "matter there", "how deep, 1/1000", "places in solid pages", "air there", "how far, 1/1000", "places in free blocks", "matter there", "places in solid blocks", "air there", "free page says too much"];
var found_at: gfx::Handle = gfx::Handle { .. };
var checking = false;
// Returns how many places are wrong: matter in what is called free, air in what is called solid, corners with another value.
fn check_pages(w: world::World&, seed: u32, groups: u32, show_levels: bool) -> i64 {
    if !checking { found_at = gfx::buffer(512 * 4 + 16 + 64 * 32); checking = true; }
    let zeroes: u8[516 * 4] = [0; 516 * 4];
    gfx::put(gfx::AT_WORLD + 14, found_at);
    gfx::frame_begin();
    world::feed(w);
    gfx::write_buffer(found_at, 0, zeroes);
    let one = [seed];
    gfx::run(gfx::compute("world/check/pages.comp", 4), bytes_of(one), groups);
    gfx::barrier();
    let ticket = gfx::read_later(found_at, 0, 512 * 4 + 16 + 64 * 32);
    gfx::frame_end();
    var got: u8[>..] = [];
    assert(gfx::read(ticket, got, true));
    var sum: i64[16] = [0; 16];
    for level in 0..32 { for k in 0..16 {
        let n = binary::u32le(got, (level * 16 + k) * 4) as i64;
        if k == 3 || k == 7 || k == 10 { if n > sum[k] { sum[k] = n; } } else { sum[k] += n; }
    } }
    if show_levels {
        for level in 0..32 {
            var any = false;
            for k in 0..16 { if binary::u32le(got, (level * 16 + k) * 4) > 0 { any = true; } }
            if !any { continue; }
            print("    level ", level, ":");
            for k in 0..16 { let n = binary::u32le(got, (level * 16 + k) * 4); if n > 0 { print("        ", n, " ", WHAT[k]); } }
        }
    }
    print("  baked ", sum[0], ": corners off ", sum[1], ", recipes off ", sum[4], ", between ", sum[2], " (most ", sum[3], "/1000); free pages ", sum[5], ": matter ", sum[6], " (", sum[7], "/1000), too much ", sum[15],
        "; solid pages ", sum[8], ": air ", sum[9], " (", sum[10], "/1000); free blocks ", sum[11], ": matter ", sum[12], "; solid blocks ", sum[13], ": air ", sum[14]);
    let wrong = sum[1] + sum[6] + sum[9] + sum[12] + sum[14];
    var shown: i64[16] = [0; 16];
    for i in 0..64 {
        if i >= binary::u32le(got, 2048) { break; }
        let at = 2064 + i * 32;
        let what = binary::f32_of_bits(binary::u32le(got, at + 4)) as! i64;
        if what < 0 || what > 15 || shown[what] >= 3 || what == 2 { continue; }
        shown[what] += 1;
        print("      level ", binary::f32_of_bits(binary::u32le(got, at)), " ", WHAT[what], ": says ", binary::f32_of_bits(binary::u32le(got, at + 8)), " is ", binary::f32_of_bits(binary::u32le(got, at + 12)),
            " at ", binary::f32_of_bits(binary::u32le(got, at + 16)), " ", binary::f32_of_bits(binary::u32le(got, at + 20)), " ", binary::f32_of_bits(binary::u32le(got, at + 24)), " word ", binary::u32le(got, at + 28));
    }
    return wrong;
}

// ── What is in the windows ──────────────────────────────────────────────────────────────

fn words_of(from: gfx::Handle, at: i64, count: i64, out: u8[>..]&) {
    gfx::frame_begin();
    let ticket = gfx::read_later(from, (at * 4) as u64, (count * 4) as u64);
    gfx::frame_end();
    assert(gfx::read(ticket, out, true));
}
fn census() {
    var windows: u8[>..] = [];
    var lists: u8[>..] = [];
    var head: u8[>..] = [];
    words_of(world::pages.memory, 0, 1024, head);
    words_of(world::pages.memory, 3072, 32 * 32768, windows);
    words_of(world::pages.memory, 1051648, world::pages.limits.lists as i64 * 1024, lists);
    print("  asked for: blocks ", binary::u32le(head, 36 * 4) - binary::u32le(head, 35 * 4), ", pages ", binary::u32le(head, 44 * 4) - binary::u32le(head, 43 * 4),
        "; ready: bricks ", binary::u32le(head, 80 * 4), " taken ", binary::u32le(head, 81 * 4), ", lists ", binary::u32le(head, 88 * 4), " taken ", binary::u32le(head, 89 * 4),
        "; missing: bricks ", binary::u32le(head, 104 * 4), ", lists ", binary::u32le(head, 105 * 4));
    var used: i64[4] = [0; 4];                 // blocks with a list, baked pages; of both: those that were seen lately
    let now = binary::u32le(head, 0);
    var owners: u8[>..] = [];
    var records: u8[>..] = [];
    words_of(world::pages.memory, binary::u32le(head, 16), world::pages.limits.lists as i64 * 2, owners);
    words_of(world::pages.memory, binary::u32le(head, 12), world::pages.limits.bricks as i64 * 64, records);
    for level in 0..32 {
        var b: i64[6] = [0; 6];                // nothing, free, solid, list, waiting, stale
        var p: i64[6] = [0; 6];
        for i in 0..32768 {
            let word = binary::u32le(windows, (level * 32768 + i) * 4);
            let kind = (word >> 28) & 3;
            b[kind] += 1;
            if word >> 31 != 0 { b[4] += 1; }
            if (word >> 30) & 1 != 0 { b[5] += 1; }
            if kind != 3 { continue; }
            let list = word & 0xffffff;
            used[0] += 1;
            if now - binary::u32le(owners, (list * 2 + 1) * 4) < 16 { used[2] += 1; }
            for k in 0..512 {
                let page = binary::u32le(lists, (list * 1024 + k * 2) * 4);
                p[(page >> 28) & 3] += 1;
                if (page >> 28) & 3 == 3 { used[1] += 1; if now - binary::u32le(records, ((page & 0x3ffff) * 64 + 5) * 4) < 16 { used[3] += 1; } }
                if page >> 31 != 0 { p[4] += 1; }
                if (page >> 30) & 1 != 0 { p[5] += 1; }
            }
        }
        if b[0] == 32768 && b[4] == 0 || level > 17 && b[4] + p[4] < 9 { continue; }
        print("    level ", level, ": blocks: free ", b[1], ", solid ", b[2], ", with a list ", b[3], ", waiting ", b[4], ", stale ", b[5],
            "; pages: unknown ", p[0], ", free ", p[1], ", solid ", p[2], ", baked ", p[3], ", waiting ", p[4], ", stale ", p[5]);
    }
    print("  in use: lists ", used[0], ", seen lately ", used[2], "; bricks ", used[1], ", seen lately ", used[3]);
}
// Asks for the pages of a view, and compares places in them with the exact world. For world/pages and world/pages_edits.
var pages_wrong: i64 = 0;
fn look_and_check(name: const u8[:], w: world::World&, at: core::FinePos, turn: f64, tilt: f64) {
    let c = eye(at, turn, tilt, 60.0, 112, 72);
    var seen = Seen { .. };
    let v = view_of(at, c, 700);
    show(w, v, c, 14, seen);
    print("  ", name, ":");
    pages_wrong += check_pages(w, next(), 1500, false);
}
