// tests/matter/hold_test.goose (WS4): what a hand holds stays where it is held, follows the hand, and falls when it is let go (src/matter/hands.goose).
// Blocks of 25 cm. Three hang in the air: wood (9.4 kg), granite (41 kg), iron (123 kg), the last one held by a corner. A fourth, of granite, is held a little above the
// ground, and pushes a block of wood that lies there. Later all are let go; and one that fell and went to sleep is taken up again. And a world that is saved while hands
// hold goes on in the same way after it was loaded.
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

let HOLDS: i64 = 180;                          // three seconds in the air
let CARRY: i64 = 60;                           // then one second in which the hands go half a metre
let LET: i64 = HOLDS + CARRY + 30;             // here all hands let go
let AGAIN: i64 = LET + 180;                    // here the first one is taken up again
let LAST: i64 = AGAIN + 90;
let NAMES: const u8[:][5] = ["wood", "granite", "iron", "granite", "wood"];
let AT: i64[3][5] = [[0, 48, 0], [32, 48, 0], [64, 48, 0], [0, 1, 64], [9, 0, 64]];        // lowest corner, in half cells: 32 are a metre
fn place(p: f64[3]) -> core::FinePos {         // metres
    var o = core::FinePos { .. };
    var cell: i64[3] = [0; 3];
    for a in 0..3 { cell[a] = matter::whole_below(p[a] * 16.0) as! i64;  o.sub[a] = ((p[a] * 16.0 - cell[a]) * 32768.0) as! i16; }
    o.cell = core::CellPos { x: cell[0], y: cell[1], z: cell[2] };
    return o;
}
fn hand(piece: u32, at: f64[3], on: f64[3]) -> solid::Joint {
    return solid::Joint { b: core::PieceId { id: piece }, kind: solid::JointKind.Hand, at: place([at[0] + on[0], at[1] + on[1], at[2] + on[2]]), to: place(on) };
}
fn go(m: matter::Matter&, t: i64, acts: const matter::Acts&) -> matter::Work {
    let w = world::World { .. };
    var work = matter::Work { .. };  var late = matter::Late { .. };
    gfx::frame_begin();
    while !matter::late(m, t, late) { gfx::flush(); }
    matter::step(m, w, t, acts, [], 20000);
    assert(matter::tick_result(m, t, true, work));
    gfx::frame_end();
    assert(work.faults == 0);
    return work;
}
fn far(a: f64[3], b: f64[3]) -> f64 { return sqrt((a[0] - b[0]) * (a[0] - b[0]) + (a[1] - b[1]) * (a[1] - b[1]) + (a[2] - b[2]) * (a[2] - b[2])); }
fn main() {
    var rows: data::Row<matter::MaterialRecipe>[>..] = [];
    assert(gfx::init(true) && files::read("assets/base/matter", rows));
    var m = matter::Matter { .. };
    matter::create(m, 20000);
    matter::materials_take(m, rows);
    matter::ground_box(m, [-1.0, -1.0, -1.0], [4.0, 0.0, 4.0]);
    var begins: f64[3][5] = [[0.0; 3]; 5];     // where the middle of each block begins
    for i: i64 in 0..5 {
        let id, there = matter::find(m, NAMES[i]);
        assert(there && matter::place_box(m, 0, AT[i], [8, 8, 8], id, 293.0, [0.0; 3], false, i as! i32 + 1) == 512);
        for a in 0..3 { begins[i][a] = (AT[i][a] + 4) / 32.0; }
    }
    matter::births_mark(m);
    var bits: matter::Bit[>..] = [];  var words: i32[>..] = [];
    var middle: f64[3][5] = begins;  var from: f64[3][5] = begins;  var goal: f64[3][5] = begins;
    var strays: f64[4] = [0.0; 4];  var turned: f64[4] = [0.0; 4];  var lags: f64[4] = [0.0; 4];  var after: f64[4] = [0.0; 4];  var fell: f64[3] = [0.0; 3];
    var again = 0.0;  var cracked = 0;  var slept = 0;
    var saved: u8[>..] = [];  var hashes: u64[>..] = [];  var same = 0;
    for t in 0..LAST {
        var acts = matter::Acts { .. };
        if t < LET {
            let gone = 0.5 * (if t < HOLDS { 0.0 } else if t < HOLDS + CARRY { (t - HOLDS + 1) as f64 / CARRY } else { 1.0 });
            for i in 0..4 { goal[i] = begins[i];  if i == 3 { goal[i][0] += gone; } else { goal[i][2] += gone; } }
            for i in 0..4 { acts.joints.push(hand(i as! u32 + 1, goal[i], if i == 2 { [0.125, 0.125, -0.125] } else { [0.0; 3] })); }
        }
        if t == AGAIN { goal[0] = middle[0]; }
        if t >= AGAIN { if t < AGAIN + CARRY { goal[0][1] += 0.5 / CARRY; }  acts.joints.push(hand(1, goal[0], [0.0; 3])); }
        let work = go(m, t, acts);
        hashes.push(work.hash);
        if t == HOLDS - 31 { gfx::frame_begin();  while !matter::write(m, saved) { gfx::flush(); }  gfx::frame_end(); }
        if t == AGAIN - 1 { slept = work.asleep; }
        let shows = t < 30 || (t >= HOLDS && t < LET) || t % 10 == 9 || t == AGAIN - 1 || t == LET + 17 || t == LET + 16;
        if !shows { continue; }
        matter::look(m, bits, words);
        middle = [[0.0; 3]; 5];  cracked = 0;
        for p in bits { for a in 0..3 { middle[p.mark / 512][a] += p.at[a] / 512.0; }  if p.damage > 0.99 { cracked += 1; } }
        if t < LET { for i in 0..4 {
            let off = far(middle[i], goal[i]) * 1000.0;
            if t < HOLDS { strays[i] = matter::most(strays[i], off); }
            else if t < HOLDS + CARRY { lags[i] = matter::most(lags[i], off); }
            after[i] = off;
        } }
        if t == LET - 1 {
            from = middle;
            for p in bits {                    // is each bit still on the same side, and as far from the middle?
                let i = p.mark / 512;
                if i > 3 { continue; }
                let n = p.mark % 512;
                let is: f64[3] = [p.at[0] - middle[i][0], p.at[1] - middle[i][1], p.at[2] - middle[i][2]];
                turned[i] = matter::most(turned[i], far(is, [(n / 64 - 3.5) / 32.0, (n / 8 % 8 - 3.5) / 32.0, (n % 8 - 3.5) / 32.0]) * 1000.0);
            }
        }
        if t == LET + 17 { for i in 0..3 { fell[i] = (from[i][1] - middle[i][1]) * 100.0; } }                    // 0.3 s
        if t == LAST - 1 { again = far(middle[0], goal[0]) * 1000.0; }
        if t == HOLDS - 1 { print("held for 3 s: at most so far from the hand, mm: wood, granite, iron, granite: ", strays); }
        if t < LET { assert(cracked == 0); }
        if t == LET - 1 { print("carried 0.5 m in 1 s: behind the hand at most, mm: ", lags, "; half a second later: ", after);  print("  a bit moved in its block, at most, mm: ", turned, "; the wood was pushed ", (middle[4][0] - begins[4][0]) * 100.0, " cm"); }
        if t == LET + 17 { print("0.3 s after letting go they fell, cm (44.1 is right): ", fell); }
        if t == LET - 1 {
            for i in 0..4 { assert(strays[i] < 0.5 && after[i] < 0.5 && lags[i] < (if i == 2 { 20.0 } else { 3.0 }) && turned[i] < (if i == 3 { 3.0 } else { 0.5 })); }
            assert(abs((middle[4][0] - begins[4][0]) * 100.0 - 48.0) < 4.0);       // 3 cm lay between them, and it slides on a little
        }
        if t == LET + 17 { for i in 0..3 { assert(abs(fell[i] - 44.15) < 0.3); } }
        if t == AGAIN - 1 { for i in 0..4 { assert(abs(middle[i][1] - 0.125) < 0.01); }  assert(slept as i64 == bits.len); }
        if t == AGAIN - 1 { print("on the ground, middles at, cm (12.5 is right): ", [middle[0][1] * 100.0, middle[1][1] * 100.0, middle[2][1] * 100.0, middle[3][1] * 100.0], "; asleep ", slept, " of ", bits.len); }
    }
    print("taken up again and lifted by 0.5 m: ", again, " mm from the hand, middle at ", middle[0][1] * 100.0, " cm; the granite beside it at ", middle[1][1] * 100.0, "; cracked ", cracked);
    assert(again < 0.5 && middle[0][1] > 0.6 && middle[1][1] < 0.14);
    var n = matter::Matter { .. };
    matter::create(n, 20000);
    matter::materials_take(n, rows);
    matter::ground_box(n, [-1.0, -1.0, -1.0], [4.0, 0.0, 4.0]);
    assert(matter::read(n, saved));
    var acts = matter::Acts { .. };
    for i in 0..4 { acts.joints.push(hand(i as! u32 + 1, begins[i], if i == 2 { [0.125, 0.125, -0.125] } else { [0.0; 3] })); }
    for t in HOLDS - 30..HOLDS { if go(n, t, acts).hash == hashes[t] { same += 1; } }
    print("saved while hands held them, and loaded: ", same, " of 30 ticks are the same");
    assert(same == 30);
    matter::solver_close(n);
    matter::solver_close(m);
    c_close();
}
