// tests/matter/solids_test.goose (WS4): one law, different numbers: what bends, stays bent, snaps, splits, tires and softens.
// Nine beams of the same soft matter, held at one end, 0.75 m long and 0.25 m thick, under a quarter of the usual
// weight (so that the textbook's formula for small bends counts). After three seconds the weight is switched off.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import world from "../../src/world";
import data from "../../src/data";
import solid from "../../src/solid";
import matter from "../../src/matter";
import std;
extern fn c_close() = "gfx_close";

let THICK: i32 = 8;                            // half cells
let LONG: i32 = 24;
let HOLD: i32 = 4;

struct Beam { name: u8[..32] = "", first: i32 = 0, count: i32 = 0, start: f64 = 0.0, sum: f64 = 0.0, times: i32 = 0, tip: f64 = 0.0, broken: i32 = 0, broke_at: i32 = -1, far: f64 = 0.0, after: f64 = 0.0, times2: i32 = 0, off_at: i32 = -1, cracked: i32 = 0, from: f64 = 0.0, to: f64 = 0.0 }

fn beam(m: matter::Matter&, all: Beam[>..]&, name: const u8[:], r: const matter::MaterialRecipe&, kelvin: f64) {
    let id = m.recipes.len as u32;
    m.recipes.push(r);
    m.recipes_new = true;
    let first = m.births.len as i32 / 28;
    let z = all.len as i64 * 14;
    let held = matter::place_box(m, 0, [0, 64, z], [HOLD, THICK, THICK], id, kelvin, [0.0; 3], true);
    let free = matter::place_box(m, 0, [HOLD as i64, 64, z], [LONG, THICK, THICK], id, kelvin);
    all.push(Beam { name: name, first: first + held, count: free, start: (64.0 + THICK * 0.5) / 32.0 });
}
fn base() -> matter::MaterialRecipe {
    return matter::MaterialRecipe { name: "test", rest_density: 625.0, shear_modulus: 60000.0, bulk_modulus: 100000.0, melt_start: 500.0, melt_end: 600.0, boil_start: 9000.0, boil_end: 9000.0 };
}

fn main() {
    assert(gfx::init(true));
    var m = matter::Matter { .. };
    matter::create(m, 10000);
    m.rules.gravity = 9.81 / 4.0;
    matter::ground_box(m, [-4.0, -1.0, -4.0], [8.0, 0.0, 12.0]);
    var all: Beam[>..] = [];
    var r = base();
    beam(m, all, "elastic", r, 293.0);
    r = base();  r.yield_stress = 8000.0;
    beam(m, all, "yields", r, 293.0);
    // How far a flawless piece stretches. At the wall, where the stress is up to three times the mean, that is reached at 0.05, 0.3 and 0.12 (recipes.goose, peak).
    r = base();  r.damage_threshold = 0.145;  r.toughness = 10.0;
    beam(m, all, "brittle", r, 293.0);
    r = base();  r.damage_threshold = 0.9;  r.toughness = 20.0;  r.anisotropy = 0.75;
    beam(m, all, "fibre along", r, 293.0);
    r.fiber_dir = [0.0, 1.0, 0.0];
    beam(m, all, "fibre across", r, 293.0);
    r = base();  r.damage_threshold = 0.356;  r.toughness = 20.0;
    beam(m, all, "strong", r, 293.0);
    r.fatigue = 0.6;
    beam(m, all, "tires", r, 293.0);
    r = base();
    beam(m, all, "half molten", r, 550.0);
    r = base();  r.damage_threshold = 0.145;  r.toughness = 10.0;  r.anisotropy = 0.6;
    beam(m, all, "splinters", r, 293.0);
    matter::births_mark(m);
    let start = host::now_ms();
    var bits: matter::Bit[>..] = [];
    var words: i32[>..] = [];
    var ticks = 220;
    for t in 0..ticks {
        if t == 150 { m.rules.gravity = 0.0; }       // no more load: what was elastic goes back
        let work = matter::tick_whole(m, t, false);
        if work.faults != 0 { print("FAULTS ", work.faults, " in tick ", t); assert(false); }
        if t % 4 == 3 {
            matter::look(m, bits, words);
            for &b in all {
                var top: f64 = 0.0;  var n = 0;  var broken: i32 = 0;  var far: f64 = 0.0;
                for bit in bits {
                    let i = bit.mark - b.first;
                    if i < 0 || i >= b.count { continue; }
                    if i >= b.count - THICK * THICK { top += bit.at[1]; n += 1; }
                    if bit.damage > 0.99 { broken += 1; }
                    far = matter::most(far, bit.at[0]);
                }
                b.tip = top / n - b.start;
                b.broken = broken;
                b.far = far;
                if broken > 0 && b.broke_at < 0 { b.broke_at = t as i32; }
                if b.tip < -0.5 && b.off_at < 0 {              // it came off: where is the crack, and how long is it?
                    b.off_at = t as i32;  b.cracked = broken;  b.from = 100.0;  b.to = 0.0;
                    for bit in bits {
                        let i = bit.mark - b.first;
                        if i < 0 || i >= b.count || bit.damage <= 0.99 { continue; }
                        let x = i / (THICK * THICK) / 32.0;    // where it was when the beam was whole
                        b.from = matter::least(b.from, x);  b.to = matter::most(b.to, x);
                    }
                }
                if t >= 40 && t < 150 { b.sum += b.tip; b.times += 1; }
                if t >= 160 { b.after += b.tip; b.times2 += 1; }
            }
        }
        if t == 149 || t == 219 {
            print("tick ", t + 1);
            for b in all { print("    ", b.name, ": tip ", b.tip * 100.0, " cm, mean ", if b.times > 0 { b.sum / b.times * 100.0 } else { 0.0 }, " cm, broken ", b.broken, " of ", b.count, " since tick ", b.broke_at, ", reaches ", b.far * 100.0, " cm, without weight ", if b.times2 > 0 { b.after / b.times2 * 100.0 } else { 0.0 }, " cm; off at tick ", b.off_at, " with ", b.cracked, " broken, from ", b.from * 100.0, " to ", b.to * 100.0, " cm"); }
        }
    }
    print(ticks, " ticks in ", host::now_ms() - start, " ms");
    matter::solver_close(m);

    let e = 9.0 * 100000.0 * 60000.0 / (3.0 * 100000.0 + 60000.0);
    let long = LONG / 32.0;  let thick = THICK / 32.0;
    let theory = -0.25 * (1.5 * 625.0 * 9.81 * long * long * long * long / (e * thick * thick) + 625.0 * 9.81 * long * long / (2.0 * 0.8333 * 60000.0));
    print("theory for the elastic beam: ", theory * 100.0, " cm");
    var sag: f64[9] = [0.0; 9];  var after: f64[9] = [0.0; 9];
    for b, i in all { sag[i] = b.sum / b.times;  after[i] = b.after / b.times2; }
    assert(sag[0] < theory * 0.85 && sag[0] > theory * 1.15);           // bends as the textbook says,
    assert(after[0] > sag[0] * 0.15 && all[0].broken == 0);             // and goes back
    assert(sag[1] < sag[0] * 1.3 && after[1] < sag[1] * 0.2);           // a part of the bend stays
    assert(all[2].off_at > 0 && all[2].from < 0.02 && all[2].to < 0.25);// brittle: comes off, and the crack is at the root
    assert(all[3].broken == 0 && all[4].off_at > 0);                    // the same wood: along the fibre it holds, across it breaks
    assert(all[5].broken == 0 && all[6].off_at > all[2].off_at);        // tires: holds at first, breaks later
    assert(sag[7] < sag[0] * 1.6 && after[7] > sag[7] * 0.2);           // half molten: softer
    c_close();                                 // or a shader that is still being built in the background is cut off
}
