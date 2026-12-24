// src/matter/ties.goose (WS4): cloth, rope and wire: thin matter whose particles are tied to up to eight neighbours. The work is done in
// shaders/matter/ties.comp; here they get their numbers. docs/ARCHITECTURE.md §4.4.
import binary;
import gfx;
namespace matter;

let TIES: i32 = 16384;                         // so many tied particles; what comes after that is without threads
let TIE: i32 = 36;                             // whole numbers per row on the graphics chip: 9 x 4, layout.glsl
let TIE_SENT: i32 = 13;                        // these come from here: numbers + 1 of up to four others | how many times its length it may get, the pull at which it tears, recipe, how much of its last pull it begins with
                                               // | four more others | how much the air slows it
let TIED: i32 = 0x80000000 as! i32;
let ROUNDS: i32 = 10;                          // per step, an even number: the first only repeats a part of the last pull. More rounds: less stretch
let KEEPS_CLOTH: f64 = 0.7;                    // that part. Measured on cloths of 75 cm and 1 m: 0.8 still holds, with 0.9 they shake themselves to pieces
let KEEPS_ROPE: f64 = 0.5;
let LONG_THREAD: i32 = 4;                      // cloth and rope have a second kind of threads that reach over so many (8 is worse), rope a third that reaches over 16:
                                               // then a pull is known far away at once, and nothing gets long
let AIR_CLOTH: f64 = 0.01;                     // the air takes this share of its motion per step: a cloth falls no faster than about 2.7 m/s, and a hanging one stops swinging after a few seconds
let AIR_ROPE: f64 = 0.002;

fn bits_of(x: f64) -> i32 { return binary::bits_of_f32(x as f32) as! i32; }
// Gives a number to one that waits to be born. false: there is none left.
fn tie_number(m: Matter&, born: i64, limit: f64, longest: f64, keeps: f64, air: f64) -> i32 {
    let had = m.births[born * WORDS + 27];
    if had < 0 { return had & 0x7fffffff; }
    let n = m.ties.len as i32 / TIE_SENT;
    if n >= TIES { return -1; }
    m.ties.append([0, 0, 0, 0,  bits_of(longest), bits_of(limit), m.births[born * WORDS + 25] & 0xffff, bits_of(keeps),  0, 0, 0, 0,  bits_of(air)]);
    m.births[born * WORDS + 27] = TIED | n;
    return n;
}
fn tie_free(m: const Matter&, a: i32) -> i64 { for k in 0..12 { if (k < 4 || k > 7) && m.ties[a as i64 * TIE_SENT + k] == 0 { return a as i64 * TIE_SENT + k; } }  return -1; }
// The pull at which a thread tears: what it takes in nature to stretch it as far as its stretch_limit. In the solver's units: motion of a particle
// full of water, in cells per step.
fn tears_at(r: const MaterialRecipe&, level: i32) -> f64 {
    let bulk: f64 = r.bulk_modulus;
    let shear: f64 = r.shear_modulus;
    let young = 9.0 * bulk * shear / (3.0 * bulk + shear);
    let u = speed_of(level);
    var stress: f64 = young * r.stretch_limit;
    if r.yield_stress > 0.0 { stress = least(stress, r.yield_stress); }      // a metal gives way long before that
    return 2.0 * stress / (1000.0 * u * u);
}
// The rounds of a step cannot hold every thread at its true length: under a sudden load it gets longer than in nature. Half as much again is
// allowed on top of its stretch_limit before that alone tears it.
fn longest_of(r: const MaterialRecipe&) -> f64 { return 1.5 + r.stretch_limit; }
// A thread between two that wait to be born and lie half a cell apart: a weight on a rope, a patch on a cloth. r: what the thread is made of.
// Rope reaches over 4 and 16 as well: then it carries much more before it gives way, because it is known at once along the rope who pulls.
// One short and four long threads cross every place of a cloth, so each one tears at a fifth. A weight hangs on four: that knot tears first.
fn tie_to_rope(m: Matter&, what: i64, rope: i64, step: i64, level: i32, r: const MaterialRecipe&) {     // a weight at its end; `step` leads along the rope
    tie_number(m, what, tears_at(r, level) * 0.2, longest_of(r), KEEPS_ROPE, 0.0);
    for k: i32 in 0..4 { tie(m, what, rope + step * k, tears_at(r, level) * 0.2, longest_of(r), k + 1, KEEPS_ROPE, AIR_ROPE); }
}
fn tie(m: Matter&, a: i64, b: i64, limit: f64, longest: f64, reach: i32, keeps: f64, air: f64) {
    let x = tie_number(m, a, limit, longest, keeps, air);
    let y = tie_number(m, b, limit, longest, keeps, air);
    if x < 0 || y < 0 { return; }
    let p = tie_free(m, x);
    let q = tie_free(m, y);
    if p >= 0 && q >= 0 { m.ties[p] = y + 1 | (reach - 1) << 16;  m.ties[q] = x + 1 | (reach - 1) << 16; }          // both ends or none
}
// A box of something thin: sheets across its shortest side, tied along the two others. One particle thick it is a cloth, one by one a rope.
fn ties_box(m: Matter&, first: i64, count: i32[3], limit: f64, longest: f64) {
    var thin = 1;
    if count[0] < count[thin] { thin = 0; }
    if count[2] < count[thin] { thin = 2; }
    let step: i64[3] = [count[1] as i64 * count[2], count[2], 1];
    let many = count[0] as i64 * count[1] * count[2];
    for a in 0..3 { if count[a] == many {                          // a rope
        for i in 0..many { for k: i32 in 0..3 { let reach = if k == 0 { 1 } else if k == 1 { LONG_THREAD } else { LONG_THREAD * 4 };  if i + reach < many { tie(m, first + i, first + i + reach, limit * 0.2, longest, reach, KEEPS_ROPE, AIR_ROPE); } } }
        return;
    } }
    for i in 0..count[0] { for j in 0..count[1] { for k in 0..count[2] {
        let p: i64[3] = [i, j, k];
        let me = first + i * step[0] + j * step[1] + k;
        for a in 0..3 { for q: i32 in 0..2 { let reach = if q == 0 { 1 } else { LONG_THREAD };  if a != thin && p[a] + reach < count[a] { tie(m, me, me + step[a] * reach, limit * 0.2, longest, reach, KEEPS_CLOTH, AIR_CLOTH); } } }
    } } }
}
fn ties_send(m: Matter&) {                     // the new rows; they come with their particles
    let count = m.ties.len as i32 / TIE_SENT;
    if m.ties_sent >= count { return; }
    var rows: i32[>..] = [];
    for n in m.ties_sent..(count + 63) / 64 * 64 { for k in 0..TIE { let from: i64 = if k < 8 { k } else if k >= 24 && k < 28 { k - 16 } else if k == 35 { 12 } else { -1 };  rows.push(if n < count && from >= 0 { m.ties[n * TIE_SENT + from] } else { 0 }); } }
    gfx::write_buffer(m.gpu.links, (MOST as u64 * 28 + m.ties_sent as u64 * TIE as u64) * 4, bytes_of(rows));
    m.ties_sent = count;
}
fn ties_pull(m: Matter&, p: Push) {            // after each step
    let g .= m.gpu;
    let many = groups_of(m.ties_sent);
    var push = p;
    gfx::run(g.tie[1], gfx::flat(push), many);
    gfx::barrier();
    for k: i32 in 0..ROUNDS {
        push.flag = k;
        gfx::run(g.tie[2], gfx::flat(push), many);
        gfx::barrier();
    }
    push.flag = p.flag;
    gfx::run(g.tie[3], gfx::flat(push), many);
    gfx::barrier();
}
