// tests/render/weak_test.goose (WS6): a picture on every chip (src/render/weak.goose). What the game notes about a chip and what it makes of that; sizes that
// follow the chip's limits; and a driver that gives up in the middle of a picture, twice: first the light with less of everything takes over, then the land that the
// processor draws. The picture with less has to show the same as the whole one. weak.png: the whole light, less of it, and the simplest one, one below the other.
import core from "../../src/core";     import host from "../../src/host";       import gfx from "../../src/gfx";
import data from "../../src/data";     import world from "../../src/world";     import solid from "../../src/solid";
import matter from "../../src/matter"; import logic from "../../src/logic";     import render from "../../src/render";
import setting from "../world/setting";
import std; import os; import vec; import math;

extern fn weak_driver(longest_ms: i32, memory: i32) = "weak_driver";
extern fn weak_memory() -> u64 = "weak_memory";
let WIDE: i32 = 240;     let HIGH: i32 = 400;
fn part(c: u32) -> f32 { return pow((c & 255) / 255.0, 2.2) as f32; }

// Some frames of whatever this step of the light draws, and the last of them as a picture
fn draw(r: render::Renderer&, w: world::World&, view: const core::View&, frames: i64, out: u8[>..]&) -> bool {
    let m = matter::Matter { .. };
    let c = logic::Circuit { .. };
    out.clear();
    var shot: u32 = 0;
    for i in 0..frames {
        gfx::frame_begin();
        if r.care.level < 2 { world::prepare_frame(w, view, core::PieceId { .. });  let s = render::frame(r, w, m, c, view, 0.05);  render::care_picture(r, s.gpu_ms); }
        else { for k in 0..40 { render::early_work(r, r.early, w, view, 0, 20.0); }  render::early_show(r.early); }
        if i == frames - 1 { shot = gfx::screenshot(); }
        gfx::frame_end();
    }
    return gfx::read(shot, out, true);
}
// The world and the picture after the driver gave up, as src/main/game.goose does it
fn again(r: render::Renderer&) {
    render::care_lost(r);
    world::limits(render::care_limits(r));
    render::make_again(r);
    r.sun.up = 38.0;
}
// How far two pictures are apart: the brightness of squares of 40 x 40 pixels, in numbers of the screen (0 to 255), half of the squares and the worst one
fn apart(a: const u8[:], b: const u8[:]) -> f64, f64 {
    var all: f64[>..] = [];
    for y in 0..HIGH / 40 { for x in 0..WIDE / 40 {
        var sums: f64[2] = [0.0; 2];
        for i in 0..40 { for j in 0..40 { let at = ((y * 40 + i) as i64 * WIDE + x * 40 + j) * 4; for k in 0..3 { sums[0] += a[at + k]; sums[1] += b[at + k]; } } }
        all.push(abs(sums[0] - sums[1]) / 4800.0);
    } }
    var worst: f64 = 0.0;  var sum: f64 = 0.0;
    for v in all { worst = max(worst, v); sum += v; }
    return sum / all.len, worst;
}

fn main() {
    // What was noted, and what comes of it. The numbers of `weak` are those of the base game's file.
    var d = data::Store { .. };
    let base = data::Source { id: "agon.base", version: "0.0.3", dir: "assets/base" };
    let alone = [base];
    data::open(d, alone, "");
    for &p in data::problems(d) { print(p.file, " line ", p.line, ": ", p.text, "\n"); }
    assert(data::problems(d).len == 0);
    gfx::headless_width = WIDE as! u32;
    gfx::headless_height = HIGH as! u32;
    assert(gfx::init(true));
    let chip = gfx::device_info();
    print(chip.name, ": ", chip.memory / 1048576, " MB, a buffer of ", chip.largest_buffer / 1048576, " MB, ", chip.group, " calls in a group, pictures of ", chip.side_2d, ", cubes of ", chip.side_3d, "\n");
    assert(chip.memory > 0 && chip.largest_buffer >= 134217728 && chip.largest_piece > 0 && chip.group >= 128 && chip.shared >= 16384 && chip.side_2d >= 4096 && chip.side_3d >= 256);
    fn begun_with(d: const data::Store&, head: const u8[:], same: bool) -> i64 {
        var first = render::Renderer { .. };
        render::care_begin(first, d, "");
        assert(first.care.level == 0 && first.low.short_side == 540 && first.low.extras == 0 && first.weak.pages == 250);
        var notes: u8[>..] = [];
        format(notes, head, "\n", if same { first.care.driver } else { "another driver" });
        var second = render::Renderer { .. };
        render::care_begin(second, d, notes);
        assert(second.care.level == 0 || second.care.why.len > 0);
        return second.care.level;
    }
    assert(begun_with(d, "0 held", true) == 0 && begun_with(d, "1 held", true) == 1 && begun_with(d, "2 held", true) == 2);
    assert(begun_with(d, "0 begun", true) == 1 && begun_with(d, "1 begun", true) == 2 && begun_with(d, "2 begun", true) == 2);
    assert(begun_with(d, "2 held", false) == 0 && begun_with(d, "x", true) == 0 && begun_with(d, "", true) == 0);

    // A chip is known to be good after enough pictures; a slow one after a few that took it long. Then the next start keeps the whole light
    fn known_after(ms: f32) -> i64 {
        var r = render::Renderer { .. };
        for i in 1..200 { if render::care_picture(r, ms) == 1 { return i; } }
        return 0;
    }
    assert(known_after(10.0) == 60 && known_after(100.0) == 15 && known_after(1250.0) == 6 && known_after(0.0) == 60);

    // A cold start is slow on every chip, so its pictures do not count: only 30 slow ones one after the other in a warm game are a step down
    {
        var r = render::Renderer { .. };
        r.weak.software = 1;                                                        // (the driver of this test has no chip, and would not be judged)
        for i in 0..200 { assert(render::care_picture(r, 700.0) != 2); }
        assert(r.care.level == 0 && r.care.cold == 200 && r.care.longest == 200 && r.care.slowest == 700.0 && r.care.slow == 0);
        r.care.warm = true;
        for i in 0..29 { assert(render::care_picture(r, 700.0) != 2); }
        render::care_picture(r, 20.0);
        for i in 0..29 { assert(render::care_picture(r, 700.0) != 2); }
        assert(r.care.level == 0 && render::care_picture(r, 700.0) == 2 && r.care.level == 1);
        var lost = render::Renderer { .. };
        render::care_lost(lost);                                                    // a chip that gives up counts always
        assert(lost.care.level == 1);
    }

    // Whoever leaves before the chip could show anything changes nothing: the next start tries the same light again. After some pictures, or after a real loss, there is a result
    fn left_after(d: const data::Store&, head: const u8[:], pictures: i64, lost: bool) -> u8[>..], bool {
        var r = render::Renderer { .. };
        render::care_begin(r, d, "");
        var notes: u8[>..] = [];
        if head.len > 0 { format(notes, head, "\n", r.care.driver); }
        var now = render::Renderer { .. };
        render::care_begin(now, d, notes);
        render::care_notes(now, true);
        for i in 0..pictures { render::care_picture(now, 10.0); }
        if lost { render::care_lost(now);  render::care_notes(now, false); }
        let left = render::care_left(now);
        let first, rest, more = split_once(left, '\n');
        assert(left.len == 0 || more && rest == now.care.driver);
        var out: u8[>..] = [];
        out.append(first);
        return out, now.care.crashed;
    }
    fn is_left(d: const data::Store&, head: const u8[:], pictures: i64, lost: bool, want: const u8[:], crashed: bool) {
        let note, had = left_after(d, head, pictures, lost);
        if note != want || had != crashed { print("left after ", pictures, " pictures with '", head, "': '", note, "'\n"); assert(false); }
    }
    is_left(d, "", 0, false, "", false);                     // a new phone, left while the land loads: nothing is known, the whole light again
    is_left(d, "", 5, false, "", false);
    is_left(d, "", 6, false, "0 held", false);
    is_left(d, "0 held", 0, false, "0 held", false);
    is_left(d, "", 2, true, "1 held", false);                // the chip really gave up
    is_left(d, "0 begun", 0, false, "0 begun", true);        // the start before crashed, and this one was too short to know better
    is_left(d, "0 begun", 9, false, "1 held", true);
    is_left(d, "1 begun", 0, false, "1 begun", true);        // two crashes one after the other: the card with the log comes

    // The whole light
    var styles: setting::Named[>..] = [];
    setting::read_styles("../../../../mods/agon.base/terrain/hills.json", styles);
    var w = world::World { .. };
    setting::name_all(w);
    for &s in styles { if s.key == "hills" { setting::open(w, s, 1); } }
    var r = render::Renderer { follows_day: false, .. };
    render::care_begin(r, d, "");
    render::reload(r, d);
    r.sun.up = 38.0;
    r.low.short_side = 120;                                                         // this picture is small: a quarter of the pixels here too
    for c in setting::COLORS { r.look_list.push(render::look_matt(float3 { part(c.rgb >> 16), part(c.rgb >> 8), part(c.rgb) })); }
    world::limits(render::care_limits(r));
    let most = world::pages.limits.bricks;
    assert(render::create(r, WIDE, HIGH));
    let ground = setting::ground_at(w, 0, 0, -2) / 16.0;
    let at = setting::place(0.0, ground + 1.7, 0.0);
    let camera = setting::eye(at, 220.0, -4.0, 60.0, WIDE, HIGH);
    let view = setting::view_of(at, camera, 1600);
    var whole: u8[>..] = [];   var less: u8[>..] = [];   var simple: u8[>..] = [];
    var start = clock();
    assert(draw(r, w, view, 40, whole));
    // Warm: all shaders are made, the land near the eye was looked at, and 10 seconds have passed since; the clock begins anew if one of these is not so
    r.weak.settle = 10.0;
    assert(!render::care_warm(r, false, 1000.0) && !render::care_warm(r, true, 2000.0) && !render::care_warm(r, true, 11900.0) && !r.care.warm);
    assert(!render::care_warm(r, false, 11950.0) && !render::care_warm(r, true, 12000.0) && !render::care_warm(r, true, 21900.0));
    r.lean = true;                                                                  // some shaders are still to come
    assert(!render::care_warm(r, true, 22100.0));
    r.lean = false;
    assert(!render::care_warm(r, true, 23000.0) && render::care_warm(r, true, 33000.0) && r.care.warm && !render::care_warm(r, true, 34000.0) && r.care.warm);
    r.care.warm = false;  r.care.ready_at = 0.0;
    print("the whole light: ", r.inner[0], " x ", r.inner[1], ", 40 pictures in ", round((clock() - start) * 10.0) / 10.0, " s, ", weak_memory() / 1048576, " MB\n");
    assert(r.care.level == 0 && !render::care_broken(r) && gfx::renewals() == 0);

    // The driver gives up in the middle of a picture: nothing may take longer than a millisecond. The chip that comes back has 512 MB
    weak_driver(1, 512);
    draw(r, w, view, 1, less);
    weak_driver(0, 512);
    gfx::frame_begin();
    assert(gfx::renewals() == 1);
    again(r);
    gfx::frame_end();
    assert(r.care.level == 1 && r.inner[0] < WIDE / 2 && world::pages.limits.bricks < most && world::pages.limits.pages == 250);
    start = clock();
    assert(draw(r, w, view, 40, less));
    print("less of everything: ", r.inner[0], " x ", r.inner[1], ", 40 pictures in ", round((clock() - start) * 10.0) / 10.0, " s, ", weak_memory() / 1048576, " MB\n");
    assert(gfx::device_info().memory == 536870912 && gfx::device_info().side_3d == 512 && !render::care_broken(r) && gfx::renewals() == 1);
    let mean, worst = apart(whole, less);
    print("beside the whole light: squares of 40 are ", round(mean * 10.0) / 10.0, " of 255 apart, the worst ", round(worst * 10.0) / 10.0, "\n");
    assert(mean < 6.0 && worst < 25.0);                                             // the same land, the same sky, the same light

    // And once more: now the processor draws, and the chip only shows it. Not much work, so it holds
    weak_driver(1, 512);
    draw(r, w, view, 1, simple);
    weak_driver(200, 512);
    gfx::frame_begin();
    assert(gfx::renewals() == 2);
    again(r);
    gfx::frame_end();
    assert(r.care.level == 2 && !world::pages.ready);
    start = clock();
    assert(draw(r, w, view, 12, simple));
    while !gfx::is_ready(r.early.pipeline) { }
    assert(draw(r, w, view, 3, simple));
    let far, farthest = apart(whole, simple);
    print("the simplest picture: ", r.early.size[0], " x ", r.early.size[1], ", ", weak_memory() / 1048576, " MB; squares of 40 are ", round(far * 10.0) / 10.0, " of 255 beside the whole light, the worst ", round(farthest * 10.0) / 10.0, "\n");
    assert(gfx::renewals() == 2 && far < 60.0);
    var all: u8[>..] = [];
    all.append(whole);  all.append(less);  all.append(simple);
    assert(host::png_write("weak.png", all, WIDE, 3 * HIGH));

    // A chip with almost no memory: what does not fit is missing, and that is seen before a picture is tried. One step down each time, and the last one always works
    weak_driver(0, 64);
    r.care.level = 0;
    r.frame = 0;
    gfx::frame_begin();
    let tight = render::care_limits(r);
    gfx::frame_end();
    print("notes: ", render::care_notes(r, true));
    assert(tight.bricks <= most);
}
