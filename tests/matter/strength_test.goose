// tests/matter/strength_test.goose (WS4): blocks of 25 cm fall on flat ground and on an edge of stone, from heights that they stand in nature and from heights that
// break them. The strengths are real ones: glass 45 MPa at 70 GPa (EN 572), so 0.00064 of its length; granite 18 MPa at 61 GPa, 0.0003; ice 0.0004; wood 0.019
// along its fibre and a fifth of that across it. Glass stands 25 cm and cracks on an edge from the height of a table. Flat on hard ground it cracks from half a metre:
// a blow presses with density x speed of sound x speed, and 44 MPa are reached at 3.1 m/s (law.glsl, blow); from 1 m it lies there in pieces. Wood stands 3 m and
// splits from 15 m. Granite chips from 1 m and breaks from 5 m. Iron bends before it cracks.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import world from "../../src/world";
import data from "../../src/data";
import solid from "../../src/solid";
import matter from "../../src/matter";
import std;
import .files;
extern fn c_close() = "gfx_close";

struct Drop { name: const u8[:], high: f64, edge: bool, least: i32, most: i32, pieces: i32 = 0 }               // at least and at most so many of its 512 bits are cracked at the end, and it lies in so many pieces (0: any number)
let DROPS: const Drop[22] = [
    Drop { name: "glass", high: 0.25, edge: false, least: 0, most: 0 },
    Drop { name: "glass", high: 0.75, edge: false, least: 128, most: 384 },
    Drop { name: "glass", high: 2.0, edge: false, least: 256, most: 512 },
    Drop { name: "glass", high: 0.25, edge: true, least: 0, most: 51 },
    Drop { name: "glass", high: 0.75, edge: true, least: 51, most: 512 },
    Drop { name: "glass", high: 2.0, edge: true, least: 128, most: 512 },
    Drop { name: "wood", high: 1.0, edge: false, least: 0, most: 0 },
    Drop { name: "wood", high: 3.0, edge: false, least: 0, most: 51 },
    Drop { name: "wood", high: 15.0, edge: false, least: 256, most: 512 },
    Drop { name: "wood", high: 1.0, edge: true, least: 0, most: 0 },
    Drop { name: "wood", high: 3.0, edge: true, least: 0, most: 51 },
    Drop { name: "wood", high: 15.0, edge: true, least: 256, most: 512 },
    Drop { name: "granite", high: 1.0, edge: false, least: 0, most: 256 },
    Drop { name: "granite", high: 5.0, edge: false, least: 256, most: 512 },
    Drop { name: "granite", high: 0.25, edge: true, least: 0, most: 51 },
    Drop { name: "granite", high: 1.0, edge: true, least: 51, most: 512 },
    Drop { name: "ice", high: 0.25, edge: false, least: 0, most: 51 },
    Drop { name: "ice", high: 1.0, edge: false, least: 51, most: 512 },
    Drop { name: "ice", high: 1.0, edge: true, least: 128, most: 512 },
    Drop { name: "iron", high: 5.0, edge: true, least: 0, most: 0 },
    Drop { name: "glass", high: 0.5, edge: false, least: 16, most: 128 },                       // a crack
    Drop { name: "glass", high: 1.0, edge: false, least: 192, most: 448, pieces: 3 },           // it breaks
];
// Bits that are whole and lie side by side (less than one and a half bits apart) are one piece. One bit alone is a splinter: a piece has eight or more.
fn pieces_of(at: const f64[3][512]&, bad: const bool[512]&) -> i32 {
    var seen: bool[512] = bad;  var line: i64[>..] = [];  var pieces: i32 = 0;
    for i in 0..512 {
        if seen[i] { continue; }
        line.clear();  line.push(i);  seen[i] = true;
        var k: i64 = 0;
        while k < line.len {
            let p = at[line[k]];  k += 1;
            for j in 0..512 {
                if seen[j] { continue; }
                let x = p[0] - at[j][0];  let y = p[1] - at[j][1];  let z = p[2] - at[j][2];
                if x * x + y * y + z * z < 0.0022 { seen[j] = true;  line.push(j); }
            }
        }
        if line.len >= 8 { pieces += 1; }
    }
    return pieces;
}
fn main() {
    var rows: data::Row<matter::MaterialRecipe>[>..] = [];
    assert(gfx::init(true) && files::read("assets/base/matter", rows));
    var m = matter::Matter { .. };
    matter::create(m, 20000);
    matter::materials_take(m, rows);
    matter::ground_box(m, [-1.0, -1.0, -1.0], [11.0, 0.0, 9.0]);
    for i: i64 in 0..DROPS.len {
        // an edge: the top of a wall of stone, a quarter of a metre high and 6 cm wide, under the middle of the block
        if DROPS[i].edge { let x = (i % 5) as f64 * 2.0;  let z = (i / 5) as f64 * 2.0;  matter::ground_box(m, [x + 0.09375, 0.0, z - 0.25], [x + 0.15625, 0.25, z + 0.5]); }
        let id, there = matter::find(m, DROPS[i].name);
        let at: i64[3] = [i % 5 * 64, (DROPS[i].high * 32.0 + 0.5) as! i64 + (if DROPS[i].edge { 8 } else { 0 }), i / 5 * 64];     // half cells: two metres apart
        assert(there && matter::place_box(m, 0, at, [8, 8, 8], id, if DROPS[i].name == "ice" { 250.0 } else { 293.0 }) == 512);
    }
    matter::births_mark(m);
    var bits: matter::Bit[>..] = [];
    var words: i32[>..] = [];
    for t: i64 in 0..150 { assert(matter::tick_whole(m, t, false).faults == 0); }
    matter::look(m, bits, words);
    var cracked: i32[22] = [0; 22];  var middle: f64[22] = [0.0; 22];  var wide: f64[22] = [0.0; 22];
    var at: f64[3][512][22] = [[[0.0; 3]; 512]; 22];  var bad: bool[512][22] = [[true; 512]; 22];
    for p in bits {
        let i = p.mark / 512;
        middle[i] += p.at[1] / 5.12;
        wide[i] = matter::most(wide[i], matter::most(abs(p.at[0] - (i % 5) as f64 * 2.0 - 0.125), abs(p.at[2] - (i / 5) as f64 * 2.0 - 0.125)));
        at[i][p.mark % 512] = p.at;  bad[i][p.mark % 512] = p.damage > 0.99;
        if p.damage > 0.99 { cracked[i] += 1; }
    }
    var right = true;
    for d, i in DROPS {
        let pieces = pieces_of(at[i], bad[i]);
        print("  ", d.name, " from ", d.high, if d.edge { " m on an edge: " } else { " m: " }, cracked[i], " of 512 cracked (right: ", d.least, " to ", d.most, "), pieces ", pieces, ", middle at ", middle[i], " cm");
        if cracked[i] < d.least || cracked[i] > d.most || pieces < d.pieces { right = false; }
    }
    assert(right);
    matter::solver_close(m);
    c_close();                                 // or a shader that is still being built in the background is cut off
}
