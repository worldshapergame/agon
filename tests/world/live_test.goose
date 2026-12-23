// tests/world/live_test.goose (WS3): the picture while something happens: an eye that walks, turns, flies fast and jumps far away, and edits
// before it. Every frame is a real one: pages are made with the usual limits, and rays ask for the next. In every frame some rays are
// compared with the exact world. docs/plans/ws3-pages.md §6.
//   hole      nothing is seen where all exact rays around it meet matter
//   through   more than twice as far as all of them: a wall that is not there yet. Coarser than it should be is allowed for a moment
import vec;
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import world from "../../src/world";
import setting from "./setting";

let WIDE: i32 = 112;
let HIGH: i32 = 72;
var holes = 0;
var behind = 0;
var asked = 0;
var watched: i32 = -50;                          // the steps of the ray of this pixel are printed

fn far_to(w: const world::World&, at: core::FinePos, c: const setting::Camera&, x: f64, y: f64) -> f64 {       // exact, metres; -1: nothing
    let px = ((x + 0.5 - WIDE * 0.5) * c.angle) as f32;
    let py = ((y + 0.5 - HIGH * 0.5) * c.angle) as f32;
    let d = normalize(float3 { c.ahead[0] + c.right[0] * px - c.up[0] * py, c.ahead[1] + c.right[1] * px - c.up[1] * py, c.ahead[2] + c.right[2] * px - c.up[2] * py });
    let h, met = world::ray_from(w, at, d, 1.0e6);
    return if met { h.t } else { -1.0 };
}
fn one_frame(w: world::World&, at: core::FinePos, turn: f64, tilt: f64, number: i64, seen: setting::Seen&) {
    var c = setting::eye(at, turn, tilt, 60.0, WIDE, HIGH);
    let v = setting::view_of(at, c, 900);
    c.finest = watched;
    setting::show(w, v, c, 1, seen);
    for n in 0..12 {                           // other places in every frame
        let x = 3 + ((n * 37 + number * 11) % (WIDE - 6)) as i32;
        let y = 3 + ((n * 23 + number * 7) % (HIGH - 6)) as i32;
        var most = 0.0;
        var none = false;
        for k in 0..5 {
            let far = far_to(w, at, c, x + [0.0, -2.0, 2.0, -2.0, 2.0][k], y + [0.0, -2.0, -2.0, 2.0, 2.0][k]);
            if far < 0.0 { none = true; break; }
            if far > most { most = far; }
        }
        if none { continue; }
        asked += 1;
        let far = seen.far[y as i64 * WIDE + x];
        if far < 0.0 { holes += 1; if holes < 8 { print("      a hole in frame ", number, " at ", x, " ", y, ": exact ", most, " m"); } }
        else if far > 2.0 * most { behind += 1; if behind < 8 { print("      frame ", number, " at ", x, " ", y, " sees ", far, " m far, exact ", most, " m"); } }
    }
}
fn say(name: const u8[:]) {
    print("  ", name, ": ", asked, " rays, holes ", holes, ", too far ", behind, "; ", world::pages.done.asked, " asked for and ", world::pages.done.baked, " made in the last frame");
    assert(holes == 0);
    assert(behind * 500 <= asked);
    asked = 0;  behind = 0;
}

fn main() {
    assert(gfx::init(true));
    var styles: setting::Named[>..] = [];
    setting::read_styles("../../../../mods/agon.base/terrain/hills.json", styles);
    var only: u8[>..] = [];
    let _ = env("AGON_ONLY", only);            // "moves", "rise", "jumps" or "edits": two can run side by side
    var seen = setting::Seen { .. };
    var w = world::World { .. };
    setting::name_all(w);
    setting::open(w, styles[0], 1);
    let ground = setting::ground_at(w, 0, 0, -2) / 16.0;

    if only.len == 0 || only == "moves" {
        for i in 0..25 {                       // running, 8 m/s
            let x = i * 0.133;
            one_frame(w, setting::place(x, setting::ground_at(w, (x * 16.0) as! i64, 0, -2) / 16.0 + 1.7, 0.0), 90.0, -6.0, i, seen);
        }
        say("running");
        for i in 0..25 { one_frame(w, setting::place(3.3, setting::ground_at(w, 53, 0, -2) / 16.0 + 1.7, 0.0), 90.0 + i * 14.4, -6.0, i, seen); }        // once around in less than half a second
        say("turning around");
        for i in 0..30 { one_frame(w, setting::place(i * 5.0, ground + 90.0, i * 2.0), 80.0, -14.0, i, seen); }              // 320 m/s
        say("flying fast");
    }
    if only.len == 0 || only == "rise" {
        for i in 0..25 {                       // ten times as high in every fifth frame
            let high = 2.0 * core::exact_exp(0.460517019 * i);
            one_frame(w, setting::place(0.0, ground + high, 0.0), 40.0, -35.0, i, seen);
        }
        say("up to 200 km in 25 frames");
    }
    if only.len == 0 || only == "jumps" {
        for i in 0..12 {                       // the first frame after a jump of up to 1,000,000 km
            setting::begin((i + 5) as u32);
            let far = [100.0, 1.0e4, 1.0e6, 1.0e9][i % 4];
            let x = setting::swing() * far;
            let z = setting::swing() * far;
            one_frame(w, setting::place(x, setting::ground_at(w, (x * 16.0) as! i64, (z * 16.0) as! i64, -2) / 16.0 + 1.7 + 30.0 * (i % 3), z), 360.0 * setting::unit(), -10.0, i, seen);
        }
        say("jumps");
    }

    if only.len == 0 || only == "edits" {      // what is built is in the very next frame, and so is what is taken away
        let at = setting::place(0.0, ground + 1.7, 0.0);
        let middle = HIGH as i64 / 2 * WIDE + WIDE / 2;
        var steps: u8[>..] = [];
        for n in 0..5 {
            let away = [0.4, 2.0, 12.0, 90.0, 900.0][n];               // a ball there, as large as 1/8 of the way to it
            let tilt = if n < 2 { 5.0 } else { 30.0 };                 // the first two before a hill, the others before the sky
            let c = setting::eye(at, 40.0, tilt, 60.0, WIDE, HIGH);
            for i in 0..20 { one_frame(w, at, 40.0, tilt, i, seen); }
            var level: i64 = 0;
            while setting::power(level) * 2.5 > away * 2.0 && level > -15 { level -= 1; }
            while setting::power(level) * 40.0 < away * 2.0 { level += 1; }
            let e = world::Edit { shape: world::EditShape.Ball { r: setting::fixed(away * 2.0 / setting::power(level)) }, level: level as i8, at: setting::place(c.ahead[0] * away, ground + 1.7 + c.ahead[1] * away, c.ahead[2] * away), recipe: 13, .. };
            let before = far_to(w, at, c, WIDE / 2, HIGH / 2);
            for round in 0..3 {
                world::add(w, core::EditId { id: (n + 1) as u32 }, e);
                if env("AGON_STEPS", steps) { watched = middle as! i32; }
                one_frame(w, at, 40.0, tilt, round, seen);
                let there = seen.far[middle];
                if round == 1 { assert(setting::check_pages(w, (n + 1) as u32, 500, false) == 0); }        // and every page tells the truth
                world::remove(w, core::EditId { id: (n + 1) as u32 });
                one_frame(w, at, 40.0, tilt, round, seen);
                let gone = seen.far[middle];
                if round == 0 { print("    a ball ", away, " m away: seen at ", there, " m in the next frame, and ", gone, " m when it is gone (exact ", before, ")"); }
                assert(there > away * 0.86 && there < away * 0.90);
                assert(if before < 0.0 { gone < 0.0 } else { gone > before * 0.97 && gone < before * 1.03 });
            }
        }
        say("building");
        for i in 0..90 { one_frame(w, at, 40.0, 5.0, i, seen); }
        say("standing still");
        assert(world::pages.done.asked < 60);  // hardly any work when nothing moves
    }
    print("alive");
}
