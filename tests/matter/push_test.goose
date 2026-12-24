// tests/matter/push_test.goose (WS4): two blocks of 25 cm stand side by side on the ground, and one is pushed against the other. "Pieces do not push each other" and "all weigh
// the same" were what a player saw. Here is what has to be so: whoever is hit moves on, and what moves how far follows from the real weights. The first block comes with
// 2 m/s from 3 cm away. A block of granite (41 kg) throws a block of wood (9 kg) far ahead; the wood does not move the granite. Nobody goes through the other one.
// Then the weights: one block of each solid is weighed bit by bit, and it has to be its volume times what the material weighs in nature.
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

let PAIRS: i32 = 7;
let COMES: const u8[:][7] = ["wood", "granite", "wood", "iron", "granite", "rubber", "granite"];
let STANDS: const u8[:][7] = ["wood", "wood", "granite", "wood", "granite", "wood", "wood"];
// Solids of the base game and what a cubic metre of them weighs in nature, in kg. Tables: Kaye and Laby; wood: between spruce (450) and beech (720), dry; sand, soil: heaped, with the air between the grains
let WEIGHED: const u8[:][10] = ["wood", "ice", "rubber", "granite", "iron", "copper", "glass", "ember", "soil", "sand"];
let NATURE: const f64[10] = [600.0, 917.0, 1100.0, 2650.0, 7870.0, 8960.0, 2500.0, 150.0, 1500.0, 1600.0];
fn main() {
    var rows: data::Row<matter::MaterialRecipe>[>..] = [];
    assert(gfx::init(true) && files::read("assets/base/matter", rows));
    var m = matter::Matter { .. };
    matter::create(m, 20000);
    matter::materials_take(m, rows);
    for i: i64 in 0..PAIRS {
        let z = i * 32;                          // half cells: a metre apart
        matter::ground_box(m, [-1.0, -0.5, z / 32.0 - 0.375], [4.0, 0.0, z / 32.0 + 0.625]);
        let a, there = matter::find(m, COMES[i]);  let b, too = matter::find(m, STANDS[i]);
        assert(there && too);
        let gap: i64 = if i == 6 { 0 } else { 2 };                                     // the last pair touches from the start: then it is a push and no blow
        matter::place_box(m, 0, [0, 0, z], [8, 8, 8], a, 293.0, [2.0, 0.0, 0.0], false, 2 * i as i32 + 1);
        matter::place_box(m, 0, [8 + gap, 0, z], [8, 8, 8], b, 293.0, [0.0; 3], false, 2 * i as i32 + 2);
    }
    matter::births_mark(m);
    var bits: matter::Bit[>..] = [];  var words: i32[>..] = [];
    var x: f64[2][7] = [[0.0; 2]; 7];  var kg: f64[2][7] = [[0.0; 2]; 7];
    var nearest: f64[7] = [99.0; 7];             // the least that was ever between the middles of two blocks, cm. 25 is right: then they touch
    var cracked: i32[7] = [0; 7];  var fast: f64[7] = [0.0; 7];
    for t in 0..90 {
        assert(matter::tick_whole(m, t, false).faults == 0);
        if t % 3 != 2 { continue; }
        matter::look(m, bits, words);
        x = [[0.0; 2]; 7];  kg = [[0.0; 2]; 7];  cracked = [0; 7];  fast = [0.0; 7];
        for p in bits {
            let i = p.mark / 1024;  let k = p.mark % 1024 / 512;
            x[i][k] += p.at[0] / 5.12;  kg[i][k] += p.mass / 65536.0 * 0.030517578125;
            fast[i] += abs(p.speed[0]) / 1024.0;
            if p.damage > 0.99 { cracked[i] += 1; }
        }
        for i in 0..PAIRS { nearest[i] = matter::least(nearest[i], x[i][1] - x[i][0]); }
    }
    var went: f64[2][7] = [[0.0; 2]; 7];
    for i in 0..PAIRS {
        went[i] = [x[i][0] - 12.5, x[i][1] - (if i == 6 { 37.5 } else { 43.75 })];
        print("  ", COMES[i], " (", kg[i][0], " kg) against ", STANDS[i], " (", kg[i][1], " kg)", if i == 6 { ", touching from the start" } else { "" }, ": the first went ", went[i][0], " cm, the other ", went[i][1], " cm; never nearer than ", nearest[i], " cm; still moves ", fast[i], " m/s; cracked ", cracked[i]);
    }
    matter::solver_close(m);
    weigh(rows);
    // Whoever is hit moves, nobody goes through (their middles stay a block apart; in the blow the two together give way by up to 1 cm, measured), nothing breaks, and all of it comes to rest.
    for i in 0..PAIRS { assert(nearest[i] > 23.5 && cracked[i] == 0 && fast[i] < 0.01); }
    assert(went[0][1] > 12.0 && went[0][1] > 1.5 * went[0][0] && went[4][1] > 2.0);                                      // equal ones: the other one takes over most of the motion
    assert(went[1][1] > 25.0 && went[1][0] > 8.0 && went[3][1] > 45.0 && went[6][1] > 40.0);    // granite and iron throw the wood far ahead and go on
    assert(went[2][1] < 1.0);                                                           // a block of wood does not move a block of granite
    assert(went[3][1] > went[1][1] && went[1][1] > went[5][1] && went[5][1] > went[0][1]);      // the heavier the first, the farther goes the wood
    c_close();
}

// One block of 25 cm of each solid, and what it weighs after a tick.
fn weigh(rows: data::Row<matter::MaterialRecipe>[>..]&) {
    var m = matter::Matter { .. };
    matter::create(m, 12000);
    matter::materials_take(m, rows);
    for i: i64 in 0..10 {
        let id, there = matter::find(m, WEIGHED[i]);
        assert(there && matter::place_box(m, 0, [i * 16, 0, 0], [8, 8, 8], id, 270.0) == 512);
    }
    matter::births_mark(m);
    assert(matter::tick_whole(m, 0, false).faults == 0);
    var bits: matter::Bit[>..] = [];  var words: i32[>..] = [];
    matter::look(m, bits, words);
    var kg: f64[10] = [0.0; 10];
    for p in bits { kg[p.mark / 512] += p.mass / 65536.0 * 0.030517578125; }
    print("a block of 25 cm, kg:");
    for i in 0..10 { print("  ", WEIGHED[i], " ", kg[i], " (", kg[i] * 64.0, " kg in a cubic metre, in nature ", NATURE[i], ")"); assert(abs(kg[i] * 64.0 - NATURE[i]) < 0.001 * NATURE[i]); }
    matter::solver_close(m);
}
