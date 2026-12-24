// tests/world/setting/sharp.goose (WS3): how sharp the picture is while the eye moves, at the size of the phone's picture and with the phone's limits.
// The last picture on the way is compared with the same one after standing still there: how many pixels had to do with coarser cells, and how
// far are the colors off? No list may be missing, and the cells may not get much wider than they should be (docs/plans/ws3-pages.md §3).
// For world/sharp, sharp_balls, sharp_fly and sharp_high: a test for each, so that none comes close to the 120 seconds a test may take.
import core;
import gfx;
import host;
import os;
import world;
import .random;
import .setting;
import .through;
namespace setting;

let PHONE_WIDE: i32 = 1200;
let PHONE_HIGH: i32 = 540;

struct Way { name: u8[..32] = "", frames: i64 = 40, turn: f64 = 0.0, tilt: f64 = -6.0, high: f64 = 1.7, by: f64 = 0.0, spin: f64 = 0.0, balls: i64 = 0 }     // balls: so many of 8 to 70 cm in the air around the way, each in a block of its own; by: metres in a frame; spin: degrees in a frame

fn way_at(w: const world::World&, g: const Way&, i: i64) -> core::FinePos {
    let x = core::exact_sin(g.turn * 0.0174532925) * g.by * i;
    let z = -core::exact_cos(g.turn * 0.0174532925) * g.by * i;
    return place(x, ground_at(w, (x * 16.0) as! i64, (z * 16.0) as! i64, if g.high < 1000.0 { -2 } else { 4 }) / 16.0 + g.high, z);
}

// usual: the one that runs without AGON_ONLY.
fn sharp_on_the_way(usual: const u8[:]) {
    assert(gfx::init(true));
    var styles: Named[>..] = [];
    read_styles("../../../../mods/agon.base/terrain/hills.json", styles);
    var only: u8[>..] = [];
    let _ = env("AGON_ONLY", only);
    let ways: Way[6] = [
        Way { name: "balls", turn: 40.0, by: 0.133, balls: 6000, .. },
        Way { name: "run", turn: 40.0, by: 0.133, .. },
        Way { name: "turn", turn: 40.0, spin: 2.0, .. },
        Way { name: "fly", turn: 40.0, tilt: -14.0, high: 90.0, by: 5.3, .. },
        Way { name: "high", turn: 40.0, tilt: -20.0, high: 2000.0, by: 60.0, spin: 0.5, .. },
        Way { name: "space", turn: 40.0, tilt: -35.0, high: 20000.0, by: 600.0, spin: 0.5, .. }];
    for &g in ways {
        if only.len > 0 && only != g.name || only.len == 0 && usual != g.name { continue; }
        var w = world::World { .. };
        name_all(w);
        open(w, styles[0], 1);
        world::limits(world::Limits { .. });
        begin(7);
        for i in 0..g.balls {
            let x = swing() * 120.0;
            let z = swing() * 120.0;
            let r = 0.08 + 0.6 * unit() * unit();
            let e = world::Edit { op: world::EditOp.Add, shape: world::EditShape.Ball { r: fixed(r * 16.0) }, level: 0, at: place(x, ground_at(w, (x * 16.0) as! i64, (z * 16.0) as! i64, -2) / 16.0 + 1.0 + 24.0 * unit(), z), recipe: (1 + i % 12) as! u32, .. };
            world::add(w, core::EditId { id: (i + 1) as! u32 }, e);
        }
        world::pages.sharp = 2.0;
        var seen = Seen { .. };
        var missing: u32 = 0;
        var most_lists: u32 = 0;
        world::pages.counts = [0; 8];
        print(g.name, ": frame, sharpness, pages asked for, made, bricks missing, seen lately");
        for i in 0..g.frames {
            let at = way_at(w, g, i);
            let c = eye(at, g.turn + g.spin * i, g.tilt, 60.0, PHONE_WIDE, PHONE_HIGH);
            let v = view_of(at, c, 900);
            if i == g.frames - 1 { show(w, v, c, 1, seen); } else { go_on(w, v, c); }
            if i % 10 != 9 && i > 1 { continue; }
            print("  ", i, ": ", world::pages.sharp, ", ", world::pages.done.asked, ", ", world::pages.done.baked, ", ", world::pages.counts[4] - missing, ", ", world::pages.swept[0], " bricks, ", world::pages.swept[1], " lists"); most_lists = if world::pages.swept[1] > most_lists { world::pages.swept[1] } else { most_lists };
            missing = world::pages.counts[4];
        }
        // The last picture on the way, and the same one after standing still there.
        var name: u8[..48] = "";
        name.append(g.name);
        name.append(".png");
        assert(host::png_write(name, seen.rgba, PHONE_WIDE, PHONE_HIGH));
        let sharp = world::pages.sharp;
        world::pages.finest_sharp = sharp;
        var levels: i32[>..] = [];             // copies: `let` would only be another name for them
        var colors: u8[>..] = [];
        for l in seen.level { levels.push(l); }
        for b in seen.rgba { colors.push(b); }
        let at = way_at(w, g, g.frames - 1);
        let c = eye(at, g.turn + g.spin * (g.frames - 1), g.tilt, 60.0, PHONE_WIDE, PHONE_HIGH);
        let v = view_of(at, c, 900);
        for i in 0..12 {                       // the same sharpness, so that only what was missing makes a difference
            world::pages.sharp = sharp;
            if i == 11 { show(w, v, c, 1, seen); } else { go_on(w, v, c); }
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
        assert(coarser[1] * part < 10.0 && off < 3 * 3 * levels.len);
        name.clear();
        name.append(g.name);
        name.append("-still.png");
        assert(host::png_write(name, seen.rgba, PHONE_WIDE, PHONE_HIGH));
    }
}
