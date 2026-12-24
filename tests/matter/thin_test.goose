// tests/matter/thin_test.goose (WS4): boards and panes one bit thick, 50 x 50 x 3 cm. In the air nothing happens to them; they come to lie on the ground, not in it;
// and what falls flat breaks from the height that its strength says. (Before 2026-12-24 every such board flew apart by itself within nine ticks.)
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import data from "../../src/data";
import solid from "../../src/solid";
import world from "../../src/world";
import matter from "../../src/matter";
import std;
import .files;
extern fn c_close() = "gfx_close";

struct Board { name: const u8[:] = "", high: f64 = 0.0, least: i32 = 0, most: i32 = 0 }     // height in metres; how many of its 256 bits may crack
let BOARDS: Board[16] = [
    Board { name: "glass", high: 0.05, least: 0, most: 0 },
    Board { name: "glass", high: 0.25, least: 0, most: 0 },
    Board { name: "glass", high: 2.0, least: 128, most: 256 },                     // a pane that falls flat from 2 m breaks
    Board { name: "wood", high: 0.75, least: 0, most: 0 },
    Board { name: "wood", high: 3.0, least: 0, most: 25 },
    Board { name: "granite", high: 0.25, least: 0, most: 0 },
    Board { name: "granite", high: 2.0, least: 128, most: 256 },
    Board { name: "ice", high: 0.05, least: 0, most: 0 },
    Board { name: "iron", high: 3.0, least: 0, most: 0 },
    // These fall from 8 m and are looked at in the air
    Board { name: "wood", high: 8.0, least: 0, most: 0 },
    Board { name: "iron", high: 8.0, least: 0, most: 0 },
    Board { name: "copper", high: 8.0, least: 0, most: 0 },
    Board { name: "rubber", high: 8.0, least: 0, most: 0 },
    Board { name: "glass", high: 8.0, least: 0, most: 0 },
    Board { name: "snow", high: 8.0, least: 0, most: 0 },
    Board { name: "ice", high: 8.0, least: 0, most: 0 },
];
let LAND = 9;                                  // so many of them land

fn main() {
    var rows: data::Row<matter::MaterialRecipe>[>..] = [];
    assert(gfx::init(true) && files::read("assets/base/matter", rows));
    var m = matter::Matter { .. };
    matter::create(m, 10000);
    matter::materials_take(m, rows);
    matter::ground_box(m, [-1.0, -1.0, -1.0], [9.0, 0.0, 9.0]);
    for i: i64 in 0..16 {
        let id, there = matter::find(m, BOARDS[i].name);
        assert(there && matter::place_box(m, 0, [i % 4 * 64, (BOARDS[i].high * 32.0 + 0.5) as! i64, i / 4 * 64], [16, 1, 16], id, if BOARDS[i].name == "ice" || BOARDS[i].name == "snow" { 250.0 } else { 293.0 }) == 256);
    }
    matter::births_mark(m);
    var bits: matter::Bit[>..] = [];  var words: i32[>..] = [];
    for t: i64 in 0..150 {
        assert(matter::tick_whole(m, t, false).faults == 0);
        if t != 59 && t != 149 { continue; }
        matter::look(m, bits, words);
        var cracked: i32[16] = [0; 16];  var wide: f64[16] = [0.0; 16];  var middle: f64[16] = [0.0; 16];  var off: f64[16] = [0.0; 16];
        for p in bits {
            let i = p.mark / 256;
            middle[i] += p.at[1] / 2.56;
            off[i] = matter::most(off[i], abs(p.volume - 1.0));
            wide[i] = matter::most(wide[i], matter::most(abs(p.at[0] - (i % 4) as f64 * 2.0 - 0.25), abs(p.at[2] - (i / 4) as f64 * 2.0 - 0.25)) * 100.0);
            if p.damage > 0.99 { cracked[i] += 1; }
        }
        for i in 0..16 {
            if t == 59 && i >= LAND {
                print("after 1 s in the air: ", BOARDS[i].name, ": half as wide as ", wide[i], " cm (right 23.4), volume off by ", off[i], ", cracked ", cracked[i]);
                assert(abs(wide[i] - 23.4375) < 0.05 && off[i] < 0.001 && cracked[i] == 0);
            }
            if t == 149 && i < LAND {
                print(BOARDS[i].name, " flat from ", BOARDS[i].high, " m: ", cracked[i], " of 256 cracked (right: ", BOARDS[i].least, " to ", BOARDS[i].most, "), lies at ", middle[i], " cm, half as wide as ", wide[i], " cm");
                assert(cracked[i] >= BOARDS[i].least && cracked[i] <= BOARDS[i].most);
                if BOARDS[i].most == 0 { assert(abs(middle[i] - 1.5625) < 0.1 && abs(wide[i] - 23.4375) < 0.3); }            // half the distance of two bits, to a millimetre
            }
        }
    }
    matter::solver_close(m);
    c_close();
}
