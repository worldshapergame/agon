// tests/matter/water_test.goose (WS4): four basins of 75 x 37.5 cm, each with 25 cm of water. One is left alone and keeps its
// level. Into one half as much again falls from above: it splashes, and then stands half as high again. One has a low edge
// and gets the same: it spills. In one a block is built across, 25 cm high: the water makes room and rises by what the block takes.
// Known limit: a layer thinner than a cell (6 cm on this level) builds up no pressure. So water stands up to one cell above an edge.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import world from "../../src/world";
import data from "../../src/data";
import solid from "../../src/solid";
import matter from "../../src/matter";
import std;
extern fn c_close() = "gfx_close";

let WATER: u32 = 0;
struct Basin { name: u8[..24] = "", edge: f64 = 0.0, level: f64 = 0.0, middle: f64 = 0.0, inside: i32 = 0, outside: i32 = 0, high: f64 = 0.0, fast: f64 = 0.0, count: i32 = 0 }

fn main() {
    assert(gfx::init(true));
    var m = matter::Matter { .. };
    matter::create(m, 10000);
    m.recipes.push(matter::test_recipe("water"));
    matter::ground_box(m, [-3.0, -1.0, -3.0], [4.0, 0.0, 9.0]);
    var all: Basin[>..] = [];
    let edges: f64[4] = [0.75, 0.75, 0.3125, 0.75];
    let names: u8[..24][4] = ["left alone", "poured in", "low edge", "a block is built"];
    for i in 0..4 {
        let z = i * 1.5;  let e = edges[i];
        matter::ground_box(m, [-0.125, 0.0, z - 0.125], [0.0, e, z + 0.5]);           // four walls, 12.5 cm thick
        matter::ground_box(m, [0.75, 0.0, z - 0.125], [0.875, e, z + 0.5]);
        matter::ground_box(m, [-0.125, 0.0, z - 0.125], [0.875, e, z]);
        matter::ground_box(m, [-0.125, 0.0, z + 0.375], [0.875, e, z + 0.5]);
        if i == 2 {                            // a wider tray that catches what spills
            matter::ground_box(m, [-0.75, 0.0, z - 0.625], [-0.5, 0.5, z + 1.0]);
            matter::ground_box(m, [1.25, 0.0, z - 0.625], [1.5, 0.5, z + 1.0]);
            matter::ground_box(m, [-0.75, 0.0, z - 0.625], [1.5, 0.5, z - 0.4375]);
            matter::ground_box(m, [-0.75, 0.0, z + 0.8125], [1.5, 0.5, z + 1.0]);
        }
        all.push(Basin { name: names[i], edge: e });
        matter::place_box(m, 0, [0, 0, i * 48], [24, 8, 12], WATER, 293.0);
    }
    matter::place_box(m, 0, [4, 24, 48 + 2], [16, 9, 8], WATER, 293.0);               // 1152 particles, half of what is there
    matter::place_box(m, 0, [4, 12, 96 + 2], [16, 9, 8], WATER, 293.0);
    var bits: matter::Bit[>..] = [];
    var words: i32[>..] = [];
    var first: i64 = 0;
    let start = host::now_ms();
    let ticks = 260;
    for t in 0..ticks {
        if t == 60 { matter::ground_box(m, [0.25, 0.0, 4.5 - 0.0625], [0.5, 0.25, 4.5 + 0.4375]); }
        let work = matter::tick_whole(m, t, false);
        if work.faults != 0 { print("FAULTS ", work.faults, " in tick ", t); assert(false); }
        if t % 5 != 4 && t != 0 { continue; }
        matter::look(m, bits, words);
        var mass: i64 = matter::air_mass(m, 0);
        for b in bits { mass += b.mass; }
        if t == 0 { first = mass; }
        assert(mass == first);
        for &b, i in all {
            var top: f64[12 * 6] = [0.0; 12 * 6];                                     // highest water in every column of one cell
            b.inside = 0;  b.outside = 0;  b.middle = 0.0;  b.fast = 0.0;  b.count = 0;
            for bit in bits {
                let z = bit.at[2] - i * 1.5;
                if z < -0.5 || z > 0.9 { continue; }
                b.count += 1;
                let x = bit.at[0];
                if x < -0.03 || x > 0.78 || z < -0.03 || z > 0.405 { b.outside += 1; continue; }
                let c = clamp((x * 16.0) as! i32, 0, 11) * 6 + clamp((z * 16.0) as! i32, 0, 5);
                b.inside += 1;  b.middle += bit.at[1];
                if bit.at[1] > top[c] { top[c] = bit.at[1]; }
                b.high = matter::most(b.high, bit.at[1]);
                let fall = bit.speed[1] + 9.81 / 360.0;                               // the weight of the next step is in it already
                b.fast += sqrt(bit.speed[0] * bit.speed[0] + fall * fall + bit.speed[2] * bit.speed[2]);
            }
            b.middle = b.middle / b.inside;  b.fast = b.fast / b.inside;
            for c in 1..12 * 6 {                                                      // from low to high
                let h = top[c];  var k = c;
                while k > 0 && top[k - 1] > h { top[k] = top[k - 1];  k -= 1; }
                top[k] = h;
            }
            b.level = (top[35] + top[36]) * 0.5 + 1.0 / 64.0;                         // the column in the middle: a few drops that lie on the rim,
                                                                                      // 40 cm higher, must not count. The surface lies a quarter of a cell above the middle of a drop
        }
        if t == 0 || t == 19 || t == 59 || t == 129 || t == ticks - 1 {
            print("tick ", t + 1, "  mass ", mass, " (", mass - first, " units off)");
            for b in all { print("    ", b.name, ": surface ", b.level * 100.0, " cm, twice the mean height ", b.middle * 200.0, " cm, highest drop so far ", b.high * 100.0, " cm, inside ", b.inside, ", outside ", b.outside, ", mean speed ", b.fast * 100.0, " cm/s"); }
        }
    }
    print(ticks, " ticks in ", host::now_ms() - start, " ms");
    matter::solver_close(m);
    assert(abs(all[0].level - 0.25) < 0.01 && all[0].inside == 24 * 8 * 12);          // the level stays, no drop is missing (one from the block's splash may lie beside it)
    assert(abs(all[1].level - 0.375) < 0.015 && all[1].high > 0.5);                   // splashes, and rises by what came in
    assert(all[2].outside > 70 && all[2].level < 0.3125 + 0.0625);                    // spills over the edge, down to the last cell
    let right = (0.1875 * all[3].inside / 2304.0 + 0.0625) / 0.75;                    // what splashed out is missing; the block takes a third of the basin
    print("with the block the water should stand ", right * 100.0, " cm high; it stands ", all[3].level * 100.0, " cm high");
    assert(all[3].inside > 2050 && abs(all[3].level - right) < 0.025);                // it rises by 8.3 cm if nothing is lost. Drops lie 3.1 cm apart: the surface is no finer than that
    c_close();                                 // or a shader that is still being built in the background is cut off
}
