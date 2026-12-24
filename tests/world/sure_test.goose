// tests/world/sure_test.goose (WS3): how far a place is at least from every surface (`steep` and `free` of Mix): rays and pages leap that far.
// Random edits of all kinds, also Flatten; places in the ball that was said to be free are looked at one by one.
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import world from "../../src/world";
import setting from "./setting";

fn value(w: const world::World&, s: const world::Spot&, level: i32, detail: i32) -> world::Mix {
    let f = world::frame_of(s, level, detail);
    world::ask_in(w, f);
    let p = world::way(f, s);
    return world::mixed(w, world::asked, p);
}
fn main() {
    var wrong: i64 = 0;
    var places: i64 = 0;
    for seed in 0..14 {
        for n in 0..3 {
            setting::begin((n + 31 + seed * 100) as u32);
            var w = world::World { .. };
            world::create(w, 0, 1);
            setting::pieces = if seed < 8 { 0 } else { 3 };            // the last ones with pieces
            setting::open_pieces(w);
            let about = [0.2, 3.0, 40.0][n];
            let middle = world::moved(world::Spot { .. }, [0, (about * 32768.0) as! i64, 0]);
            for i in 0..60 {
                var one = setting::Drawn { .. };
                setting::any_edit(middle, about * (0.02 + setting::unit()), setting::within(5), setting::any_op(true), i % 3 == 0, one);
                setting::put(w, core::EditId { id: (i + 1) as u32 }, one);
            }
            var deepest = 0.0;
            for i in 0..1500 {
                let page = ([-7, -4, 0][n] + setting::within(4)) as i32;              // level of the cells of a page; a block has cells 8 times as wide
                let level = page + 3;
                let s = setting::near(middle, about * 2.5, about * 2.0, about * 2.5);
                let m = value(w, s, level, page);
                if m.d <= 0.0 { continue; }
                var sure = m.d / m.steep;
                if m.free < sure { sure = m.free; }
                if sure > 4.0 { sure = 4.0; }
                if sure < 0.5 { continue; }
                for k in 0..60 {
                    let r = sure * 0.995 * world::cells(level);
                    let x = setting::swing();
                    let y = setting::swing();
                    let z = setting::swing();
                    let long = sqrt(x * x + y * y + z * z);
                    if long > 1.0 || long < 0.05 { continue; }
                    let at = world::moved(s, [(x / long * r * 32768.0) as! i64, (y / long * r * 32768.0) as! i64, (z / long * r * 32768.0) as! i64]);
                    let there = value(w, at, level, page);
                    places += 1;
                    if there.d < -0.02 {
                        wrong += 1;
                        if -there.d > deepest { deepest = -there.d; }
                        if wrong < 6 {
                            print("   seed ", seed, " size ", n, " level ", page, ": says ", sure, " cells, matter there ", there.d, "; d ", m.d, " steep ", m.steep, " free ", m.free);
                        }
                        break;
                    }
                }
            }
            if deepest > 0.0 { print("  seed ", seed, " size ", n, ": deepest ", deepest); }
        }
    }
    print(places, " places in air that was called free, ", wrong, " times there was matter");
    assert(wrong == 0);
}
