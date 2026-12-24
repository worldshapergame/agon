// tests/matter/brush_test.goose (WS4): the seven brushes, each on its own scene, and that their order, sleepers and the ground count.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import world from "../../src/world";
import data from "../../src/data";
import solid from "../../src/solid";
import matter from "../../src/matter";
import std;
extern fn c_close() = "gfx_close";

let NOBODY: matter::Sense[..1] = [];
fn go(m: matter::Matter&, tick: i64, brushes: const matter::Brush[:]) -> matter::Work {
    let w = world::World { .. };
    var acts = matter::Acts { .. };
    acts.brushes.append(brushes);
    var late = matter::Late { .. };
    var work = matter::Work { .. };
    gfx::frame_begin();
    while !matter::late(m, tick, late) { gfx::flush(); }
    matter::step(m, w, tick, acts, NOBODY, 10000);
    if m.began >= 0 { assert(matter::tick_result(m, tick, true, work)); }
    gfx::frame_end();
    assert(work.faults == 0);
    return work;
}
fn place(x: f64, y: f64, z: f64) -> core::FinePos {                // metres
    var p = core::FinePos { .. };
    let all: f64[3] = [x * 16.0, y * 16.0, z * 16.0];
    var cell: i64[3] = [0; 3];
    for a in 0..3 { cell[a] = matter::whole_below(all[a]) as! i64;  p.sub[a] = ((all[a] - cell[a]) * 32768.0) as! i16; }
    p.cell = core::CellPos { x: cell[0], y: cell[1], z: cell[2] };
    return p;
}
fn cells(r: f64) -> i32 { return (r * 16.0 * 65536.0) as! i32; }   // metres, in cells of level 0
struct Seen { count: i32 = 0, mass: i64 = 0, kelvin: f64 = 0.0, at: f64[3] = [0.0; 3], speed: f64[3] = [0.0; 3], low: f64 = 1000.0 }
fn see(m: matter::Matter&, recipe: i32, lo: f64[3] = [-1000.0; 3], hi: f64[3] = [1000.0; 3]) -> Seen {
    var bits: matter::Bit[>..] = [];  var words: i32[>..] = [];
    matter::look(m, bits, words);
    var s = Seen { .. };
    for b in bits {
        if (recipe >= 0 && b.recipe != recipe as! u32) || b.at[0] < lo[0] || b.at[1] < lo[1] || b.at[2] < lo[2] || b.at[0] > hi[0] || b.at[1] > hi[1] || b.at[2] > hi[2] { continue; }
        s.count += 1;  s.mass += b.mass;  s.kelvin += b.kelvin;
        for a in 0..3 { s.at[a] += b.at[a];  s.speed[a] += b.speed[a]; }
        s.low = matter::least(s.low, b.at[1]);
    }
    if s.count > 0 { s.kelvin /= s.count;  for a in 0..3 { s.at[a] /= s.count;  s.speed[a] /= s.count; } }
    return s;
}
fn fresh(m: matter::Matter&) {
    matter::create(m, 10000);
    for name in ["water", "rubber", "stone", "sand"] { m.recipes.push(matter::test_recipe(name)); }
    m.recipes[0].tags = "liquid";
    matter::ground_box(m, [-4.0, -1.0, -4.0], [8.0, 0.0, 8.0]);
}
fn main() {
    assert(gfx::init(true));
    let none: matter::Brush[..1] = [];

    // Pour: into a world without matter; half of the ball lies in the ground and stays out. Again in the next tick: there is no room left.
    var m = matter::Matter { .. };
    fresh(m);
    let pour = matter::Brush { kind: matter::BrushKind.Pour, at: place(1.0, 0.0, 1.0), radius: cells(0.25), recipe: 3 };
    go(m, 0, [pour]);
    let one = see(m, 3);
    go(m, 1, [pour]);
    let two = see(m, 3);
    let right = 0.5 * 4.18879 * 4.0 * 4.0 * 4.0 * 8.0;                                // half a ball of four cells, eight particles in each
    print("pour: ", one.count, " particles of sand in half a ball of 25 cm (right: ", right, "), lowest at ", one.low * 100.0, " cm, ", one.kelvin, " K; poured again in the next tick: ", two.count);
    assert(abs(one.count - right) < 0.06 * right && one.low > 0.0 && two.count - one.count < one.count / 12);
    // The same place and tick twice, and a ball as wide as a house: coarser particles, but the same amount
    let big = matter::Brush { kind: matter::BrushKind.Pour, at: place(1.0, 40.0, 1.0), radius: 80 * 65536, level: 1, recipe: 0, move: [16384, 0, 0] };
    go(m, 2, [big, big]);
    var bits: matter::Bit[>..] = [];  var words: i32[>..] = [];
    matter::look(m, bits, words);
    var all = 0.0;  var count = 0;  var fast = 0.0;  var level = 0;
    for b in bits { if b.recipe == 0 { all += b.mass / 65536.0 * matter::cell_of_level(b.level) * matter::cell_of_level(b.level) * matter::cell_of_level(b.level) / 8.0;  count += 1;  fast += b.speed[0];  level = b.level; } }
    print("pour, 20 m wide, twice in one tick: ", count, " particles of level ", level, ", ", all, " m3 of water (right: ", 4.18879 * 1000.0, "), ", fast / count, " m/s sideways (right: 1)");
    assert(abs(all - 4188.79) < 0.03 * 4188.79 && abs(fast / count - 1.0) < 0.01 && count < 9000);
    matter::solver_close(m);

    // Take: exactly what is missing afterwards is what was counted. Only one material, and a share of it.
    var t = matter::Matter { .. };
    fresh(t);
    matter::place_box(t, 0, [0, 0, 0], [16, 8, 16], 3, 293.0);
    matter::place_box(t, 0, [0, 8, 0], [16, 8, 16], 1, 293.0);
    for k in 0..4 { go(t, k, none); }
    let sand = see(t, 3);  let rubber = see(t, 1);
    go(t, 4, [matter::Brush { kind: matter::BrushKind.Take, at: place(0.25, 0.25, 0.25), radius: cells(0.15), recipe: 3 }]);
    let sand2 = see(t, 3);  let rubber2 = see(t, 1);
    let took = matter::taken_mass(t, 0, 3);
    print("take: sand ", sand.mass, " -> ", sand2.mass, " units, counted as taken ", took, "; rubber ", rubber.mass, " -> ", rubber2.mass);
    assert(sand.mass - sand2.mass == took && took > 0 && rubber.mass == rubber2.mass);
    go(t, 5, [matter::Brush { kind: matter::BrushKind.Take, at: place(0.25, 0.25, 0.25), radius: cells(2.0), amount: 16384 }]);
    let rest = see(t, -1);
    print("take a quarter of everything: ", sand2.count + rubber2.count, " -> ", rest.count, " particles");
    assert(sand2.mass + rubber2.mass + took - rest.mass == matter::taken_mass(t, 0) && abs(rest.count as f64 / (sand2.count + rubber2.count) - 0.75) < 0.04);
    // Turn: the same room full of stone. Then in one tick, in the order of the list: turned into water, and all water taken.
    let whole = see(t, 1);
    go(t, 6, [matter::Brush { kind: matter::BrushKind.Turn, at: place(0.25, 0.25, 0.25), radius: cells(2.0), recipe: 2 }]);
    let stone = see(t, 2);  let left = see(t, 1);
    print("turn: ", rest.count, " particles of rubber and sand -> ", stone.count, " of stone, ", stone.mass as f64 / stone.count / 65536.0, " times as heavy as water (right: 2.6), rubber left ", left.count);
    assert(stone.count == rest.count && left.count == 0 && whole.count > 0 && abs(stone.mass as f64 / stone.count / 65536.0 - 2.6) < 0.01);
    go(t, 7, [matter::Brush { kind: matter::BrushKind.Turn, at: place(0.25, 0.25, 0.25), radius: cells(2.0), recipe: 0, amount: 32768 }, matter::Brush { kind: matter::BrushKind.Take, at: place(0.25, 0.25, 0.25), radius: cells(2.0), recipe: 2 }]);
    let water = see(t, 0);  let none_left = see(t, 2);
    print("turn half into water and take all stone, in one tick: ", water.count, " of water, ", none_left.count, " of stone");
    assert(none_left.count == 0 && abs(water.count as f64 / stone.count - 0.5) < 0.05);
    matter::solver_close(t);

    // Heat, charge, push, pull: on a stone that sleeps. It wakes, and does what it should.
    var s = matter::Matter { .. };
    fresh(s);
    matter::place_box(s, 0, [0, 0, 0], [8, 8, 8], 1, 293.0);
    var slept = 0;
    for k in 0..200 { let work = go(s, k, none);  slept = work.asleep; }
    let before = see(s, 1);
    let middle = place(0.125, 0.125, 0.125);
    go(s, 200, [matter::Brush { kind: matter::BrushKind.Heat, at: middle, radius: cells(1.0), heat: 100 * 256 }, matter::Brush { kind: matter::BrushKind.Charge, at: middle, radius: cells(1.0), charge: 1234 }]);
    let hot = see(s, 1);
    matter::look(s, bits, words);
    var charged = 0;
    for b in bits { if b.mark == 1234 { charged += 1; } }
    print("heat: ", slept, " of ", before.count, " slept; ", before.kelvin, " K -> ", hot.kelvin, " K (right: + 100); charge: ", charged, " particles have 1234");
    assert(slept == before.count && abs(hot.kelvin - before.kelvin - 100.0) < 1.5 && charged == before.count);
    let up = go(s, 201, [matter::Brush { kind: matter::BrushKind.Push, at: middle, radius: cells(4.0), move: [0, 3 * 16384, 0] }]);
    for k in 202..212 { go(s, k, none); }
    print("push it up with 3 m/s: after 11 ticks its lowest drop is at ", see(s, 1).low * 100.0, " cm");
    assert(up.awake == 512 && see(s, 1).low > 0.2);
    matter::solver_close(s);
    // In the air nothing else disturbs: push and pull to the number
    var f = matter::Matter { .. };
    fresh(f);
    matter::place_box(f, 0, [0, 64, 0], [8, 8, 8], 1, 293.0);
    for k in 0..3 { go(f, k, none); }
    let was = see(f, 1);
    let there = place(was.at[0], was.at[1], was.at[2]);
    go(f, 3, [matter::Brush { kind: matter::BrushKind.Push, at: there, radius: cells(4.0), move: [2 * 16384, 3 * 16384, 0] }]);
    let pushed = see(f, 1);
    print("push with 2 m/s sideways and 3 up in the air: ", was.speed[0], " and ", was.speed[1], " -> ", pushed.speed[0], " and ", pushed.speed[1], " m/s after one tick (right: 2 and ", was.speed[1] + 3.0 - 0.1635, ")");
    assert(abs(pushed.speed[0] - 2.0) < 0.03 && abs(pushed.speed[1] - was.speed[1] - 2.8365) < 0.05);
    go(f, 4, [matter::Brush { kind: matter::BrushKind.Pull, at: place(pushed.at[0] - 1.0, pushed.at[1], pushed.at[2]), radius: cells(2.0), amount: 10 * 16384 }]);
    let back = see(f, 1);
    print("pull with 10 m/s from 1 m away, half the radius: ", pushed.speed[0], " -> ", back.speed[0], " m/s (right: ", pushed.speed[0] - 10.0 * 0.5 * 0.75, ")");
    assert(abs(back.speed[0] - pushed.speed[0] + 3.75) < 0.1);
    matter::solver_close(f);
    c_close();                                 // or a shader that is still being built in the background is cut off
}
