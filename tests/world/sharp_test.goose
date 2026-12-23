// tests/world/sharp_test.goose (WS3): how sharp the picture is while the eye moves, at the size of the phone's picture and with the phone's limits.
// The last picture on the way is compared with the same one after standing still there: how many pixels had to do with coarser cells, and how
// far are the colors off? No list may be missing, and the cells may not get much wider than they should be (docs/plans/ws3-pages.md §3).
// AGON_ONLY="turn", "fly", "high", "balls": one of them; "run", "space": two more.
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import world from "../../src/world";
import setting from "./setting";

let WIDE: i32 = 1200;
let HIGH: i32 = 540;

struct Go { name: u8[..32] = "", frames: i64 = 60, turn: f64 = 0.0, tilt: f64 = -6.0, high: f64 = 1.7, by: f64 = 0.0, spin: f64 = 0.0, balls: i64 = 0 }     // balls: so many of 8 to 70 cm in the air around the way, each in a block of its own; by: metres in a frame; spin: degrees in a frame

fn place_of(w: const world::World&, g: const Go&, i: i64) -> core::FinePos {
    let x = core::exact_sin(g.turn * 0.0174532925) * g.by * i;
    let z = -core::exact_cos(g.turn * 0.0174532925) * g.by * i;
    return setting::place(x, setting::ground_at(w, (x * 16.0) as! i64, (z * 16.0) as! i64, if g.high < 1000.0 { -2 } else { 4 }) / 16.0 + g.high, z);
}

fn main() {
    assert(gfx::init(true));
    var styles: setting::Named[>..] = [];
    setting::read_styles("../../../../mods/agon.base/terrain/hills.json", styles);
    var only: u8[>..] = [];
    let _ = env("AGON_ONLY", only);
    let ways: Go[6] = [
        Go { name: "balls", turn: 40.0, by: 0.133, balls: 6000, .. },
        Go { name: "run", turn: 40.0, by: 0.133, .. },
        Go { name: "turn", turn: 40.0, spin: 2.0, frames: 60, .. },
        Go { name: "fly", turn: 40.0, tilt: -14.0, high: 90.0, by: 5.3, .. },
        Go { name: "high", turn: 40.0, tilt: -20.0, high: 2000.0, by: 60.0, spin: 0.5, .. },
        Go { name: "space", turn: 40.0, tilt: -35.0, high: 20000.0, by: 600.0, spin: 0.5, .. }];
    for &g in ways {
        if only.len > 0 && only != g.name || only.len == 0 && (g.name == "run" || g.name == "space") { continue; }
        var w = world::World { .. };
        setting::name_all(w);
        setting::open(w, styles[0], 1);
        world::limits(world::Limits { .. });
        setting::begin(7);
        for i in 0..g.balls {
            let x = setting::swing() * 120.0;
            let z = setting::swing() * 120.0;
            let r = 0.08 + 0.6 * setting::unit() * setting::unit();
            let e = world::Edit { op: world::EditOp.Add, shape: world::EditShape.Ball { r: setting::fixed(r * 16.0) }, level: 0, at: setting::place(x, setting::ground_at(w, (x * 16.0) as! i64, (z * 16.0) as! i64, -2) / 16.0 + 1.0 + 24.0 * setting::unit(), z), recipe: (1 + i % 12) as! u32, .. };
            world::add(w, core::EditId { id: (i + 1) as! u32 }, e);
        }
        world::pages.sharp = 2.0;
        var seen = setting::Seen { .. };
        var missing: u32 = 0;
        var most_lists: u32 = 0;
        world::pages.counts = [0; 8];
        print(g.name, ": frame, sharpness, pages asked for, made, bricks missing, seen lately");
        for i in 0..g.frames {
            let at = place_of(w, g, i);
            let c = setting::eye(at, g.turn + g.spin * i, g.tilt, 60.0, WIDE, HIGH);
            let v = setting::view_of(at, c, 900);
            if i == g.frames - 1 { setting::show(w, v, c, 1, seen); } else { setting::go_on(w, v, c); }
            if i % 10 != 9 && i > 1 { continue; }
            print("  ", i, ": ", world::pages.sharp, ", ", world::pages.done.asked, ", ", world::pages.done.baked, ", ", world::pages.counts[4] - missing, ", ", world::pages.swept[0], " bricks, ", world::pages.swept[1], " lists"); most_lists = if world::pages.swept[1] > most_lists { world::pages.swept[1] } else { most_lists };
            missing = world::pages.counts[4];
        }
        // The last picture on the way, and the same one after standing still there.
        var name: u8[..48] = "";
        name.append(g.name);
        name.append(".png");
        assert(host::png_write(name, seen.rgba, WIDE, HIGH));
        let sharp = world::pages.sharp;
        world::pages.finest_sharp = sharp;
        var levels: i32[>..] = [];             // copies: `let` would only be another name for them
        var colors: u8[>..] = [];
        for l in seen.level { levels.push(l); }
        for b in seen.rgba { colors.push(b); }
        let at = place_of(w, g, g.frames - 1);
        let c = setting::eye(at, g.turn + g.spin * (g.frames - 1), g.tilt, 60.0, WIDE, HIGH);
        let v = setting::view_of(at, c, 900);
        for i in 0..12 {                       // the same sharpness, so that only what was missing makes a difference
            world::pages.sharp = sharp;
            if i == 11 { setting::show(w, v, c, 1, seen); } else { setting::go_on(w, v, c); }
        }
        world::pages.finest_sharp = 1.4;
        var coarser: i64[4] = [0; 4];
        var all: i64 = 0;
        var off: i64 = 0;
        for k in 0..levels.len {
            for n in 0..3 { let d = seen.rgba[k * 4 + n] as i64 - colors[k * 4 + n]; off += if d < 0 { -d } else { d }; }
            if levels[k] < 0 || seen.level[k] < 0 { continue; }
            all += 1;
            for n in 0..4 { if levels[k] > seen.level[k] + n { coarser[n] += 1; } }
        }
        let part = 100.0 / (if all == 0 { 1 } else { all });
        print("  lists missing: ", world::pages.counts[5], ", bricks missing: ", world::pages.counts[4]);
        print("  coarser than after standing still by 1, 2, 3, 4 levels or more: ", coarser[0] * part, " ", coarser[1] * part, " ", coarser[2] * part, " ", coarser[3] * part, " % of the pixels; colors ", off / 3.0 / levels.len, " of 255 off; now ", world::pages.done.baked, " made in a frame");
        assert(world::pages.counts[5] == 0 && sharp < 2.5);
        assert(coarser[1] * part < 5.0 && off < 3 * 3 * levels.len);
        name.clear();
        name.append(g.name);
        name.append("-still.png");
        assert(host::png_write(name, seen.rgba, WIDE, HIGH));
    }
}
