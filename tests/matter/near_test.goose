// tests/matter/near_test.goose (WS4): when somebody changes the world, matter asks for its ground again, but only near the change (ground_follow in src/matter/land.goose).
// A basin of granite with water and sand stands on the hills.
// First: does it ever miss a brick? Edits of every kind at random beside, in and through the basin: balls, blocks, tubes, rings, strokes, soft ones, flat ones, some on pieces, some grow, some are
// taken away. After each, all bricks are asked again with force. The ground and the walls of every brick must be the same, bit for bit.
// Then: what does it save? The same basin twice from the same start, with the same digging right beside it in every tick: once every brick is asked, as it was before, once only those near.
// Both must end in the same state, to the last bit.
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import matter from "../../src/matter";
import solid from "../../src/solid";
import world from "../../src/world";
import setting from "../world/setting";
import std;
import .files;
extern fn c_close() = "gfx_close";

let DIGS: i32 = 32;  let CHANGES: i32 = 63;
let PART: i64 = 128;  let ONE_LAND: i64 = 333 * 16;  let ONE_WALLS: i64 = 512 * 32;            // bytes of a brick
var rows: data::Row<matter::MaterialRecipe>[>..] = [];
var styles: setting::Named[>..] = [];
var id: u32 = 0;  var high: f64 = 0.0;

fn build(w: world::World&, at: f64[3], half: f64[3], recipe: u32, op: world::EditOp) {
    id += 1;
    let e = world::Edit { op: op, shape: world::EditShape.Block { half: [setting::fixed(half[0] * 16.0), setting::fixed(half[1] * 16.0), setting::fixed(half[2] * 16.0)], r: 0 },
        at: setting::place(at[0], at[1], at[2]), recipe: recipe, .. };
    world::add(w, core::EditId { id: id }, e);
}
root struct Seen { slots: i64[>..] = [], keys: u32[>..] = [], sums: u64[>..] = [] }      // of a brick: where it lies in the memory, which it is, and one number for all of its ground and walls
// One tick. seen: also the ground and walls of all bricks that are alive in it.
fn tick(m: matter::Matter&, w: const world::World&, now: i64&, acts: matter::Acts&, seen: Seen&, look: bool = false) -> f64 {
    let from = host::now_ms();
    gfx::frame_begin();
    var out = matter::Late { .. };
    while !matter::late(m, now, out) { gfx::flush(); }
    matter::step(m, w, now, acts, [], 0);
    let done = gfx::read_later(m.gpu.work, matter::W_ASKED as u64 * 4, 4);
    var a: u32 = 0;  var b: u32[32] = [0; 32];                           // the walls are 44 MB: in 16 parts, one after the other
    if look { a = gfx::read_later(m.gpu.bricks, 0, 2048 * 160);  
        for k in 0..16 {
            b[k] = gfx::read_later(m.gpu.walls, (k * PART * ONE_WALLS) as u64, (PART * ONE_WALLS) as u64);
            b[16 + k] = gfx::read_later(m.gpu.walls, (2048 * ONE_WALLS + k * PART * ONE_LAND) as u64, (PART * ONE_LAND) as u64);
        }
    }
    gfx::frame_end();
    var raw: u8[>..] = [];
    assert(gfx::read(done, raw, true));
    let took = host::now_ms() - from;
    asked = matter::word(raw, 0) as i32;
    if look {
        var bricks: u8[>..] = [];  var walls: u8[>..] = [];  var lands: u8[>..] = [];
        assert(gfx::read(a, bricks, true));
        seen.slots.clear();  seen.keys.clear();  seen.sums.clear();
        for k in 0..16 {
            walls.clear();  lands.clear();
            assert(gfx::read(b[k], walls, true) && gfx::read(b[16 + k], lands, true));
            for i in 0..PART {
                let slot = k * PART + i;
                if slot == 0 || matter::word(bricks, slot * 40 + 1) != (now + 1) as u32 { continue; }
                seen.slots.push(slot);  seen.keys.push(matter::word(bricks, slot * 40));
                var sum: u64 = 1;
                for n in 0..ONE_WALLS / 4 { sum = world::mixed(sum, matter::word(walls, i * ONE_WALLS / 4 + n)); }
                for n in 0..ONE_LAND / 4 { sum = world::mixed(sum, matter::word(lands, i * ONE_LAND / 4 + n)); }
                seen.sums.push(sum);
            }
        }
    }
    acts.brushes.clear();
    now += 1;
    if m.fault != 0 { print("FAULT ", m.fault, " in tick ", now);  assert(false); }
    return took;
}
var asked: i32 = 0;  var idle = Seen { .. };
fn compare(a: const Seen&, b: const Seen&, both: i64&) -> i64 {          // how many bricks that are in both differ
    var differ = 0;  both = 0;
    for slot, i in a.slots { for other, k in b.slots { if other == slot && a.keys[i] == b.keys[k] { both += 1;  if a.sums[i] != b.sums[k] { differ += 1; } } } }
    return differ;
}
fn open(m: matter::Matter&, w: world::World&, now: i64&) {               // the basin: 60 x 60 cm inside, 40 cm high, walls of 12 cm, with water and sand in it
    id = 0;  now = 0;
    matter::create(m, 40000);
    matter::materials_take(m, rows);
    let water, a = matter::find(m, "water");  let stone, b = matter::find(m, "granite");  let sand, c = matter::find(m, "sand");
    assert(a && b && c);
    for i in 0..setting::COLORS.len { let one, known = matter::find(m, setting::COLORS[i].name);  world::material(w, setting::COLORS[i].name, if known { one } else { stone }); }
    setting::open(w, styles[0], 1);
    high = setting::ground_at(w, 0, 0, -2) / 16.0 + 0.2;
    build(w, [0.0, high, 0.0], [0.42, 0.4, 0.42], stone, world::EditOp.Add);
    build(w, [0.0, high + 0.3, 0.0], [0.3, 0.3, 0.3], stone, world::EditOp.Remove);
    var acts = matter::Acts { .. };
    acts.brushes.push(matter::Brush { kind: matter::BrushKind.Pour, at: setting::place(0.0, high + 0.32, 0.0), radius: (0.25 * 16.0 * 65536.0) as! i32, level: 0, recipe: water, .. });
    for n in 0..30 { tick(m, w, now, acts, idle); }
    acts.brushes.push(matter::Brush { kind: matter::BrushKind.Pour, at: setting::place(0.0, high + 0.45, 0.0), radius: (0.15 * 16.0 * 65536.0) as! i32, level: 0, recipe: sand, .. });
    for n in 0..20 { tick(m, w, now, acts, idle); }
}
fn misses() {
    var m = matter::Matter { .. };  var w = world::World { .. };  var acts = matter::Acts { .. };  var now: i64 = 0;
    open(m, w, now);
    setting::begin(77);
    setting::pieces = 2;
    setting::open_pieces(w);
    var one = setting::Drawn { .. };
    var before = Seen { .. };  var after = Seen { .. };  var forced = Seen { .. };
    var missed = 0;  var changed = 0;  var asks = 0;  var bricks = 0;  var compared = 0;  var none = 0;
    let water, known = matter::find(m, "water");
    for i in 0..5 { for k in 0..5 { if i != 2 || k != 2 {                // puddles all around, 1.1 m apart: many bricks that most changes do not touch
        let x = (i - 2) * 18;  let z = (k - 2) * 18;
        acts.brushes.push(matter::Brush { kind: matter::BrushKind.Pour, at: setting::place(x / 16.0, setting::ground_at(w, x, z, -2) / 16.0 + 0.25, z / 16.0), radius: (0.12 * 16.0 * 65536.0) as! i32, level: 0, recipe: water, .. });
    } } }
    for n in 0..12 { tick(m, w, now, acts, idle); }
    m.ground_new = true;
    tick(m, w, now, acts, before, true);
    for n in 0..CHANGES {
        let about = [0.6, 1.2, 2.5, 5.0, 1.0, 2.0, 9.0][n % 7];            // cells of level 0: 4 cm to 56 cm
        let what = n % 9;
        if what == 3 { world::remove(w, core::EditId { id: id - 1 }); }                       // the one before the last is taken away
        else if what > 6 { for i in 0..(if what == 7 { 2 } else { 30 }) { world::stroke_point(w, core::EditId { id: id }, one.points[i % one.points.len]); } }        // the last one, a stroke, grows
        else {
            id += 1;
            let x = (setting::within(5) - 2) * 18 + setting::within(9) - 4;  let z = (setting::within(5) - 2) * 18 + setting::within(9) - 4;        // beside a puddle or the basin
            let middle = world::Spot { cell: [x, matter::whole_below(setting::ground_at(w, x, z, -2)) as! i64, z], sub: [0; 3] };
            setting::any_edit(middle, about, if what == 6 { 4 } else { n % 5 }, setting::any_op(true), n % 2 == 0, one);
            one.e.recipe = (1 + setting::within(20)) as u32;             // one that matter knows
            setting::pieces = if what == 6 { 0 } else { 2 };
            setting::put(w, core::EditId { id: id }, one);
        }
        tick(m, w, now, acts, after, true);
        asks += asked;  bricks += after.slots.len;
        m.ground_new = true;
        tick(m, w, now, acts, forced, true);
        var both = 0;
        let bad = compare(after, forced, both);
        compared += both;
        if bad > 0 { print("edit ", n, ": ", bad, " bricks were missed, of ", both, "; asked ", asked);  missed += bad; }
        let moved = compare(before, forced, both);
        changed += moved;
        if moved == 0 { none += 1; }
        before.slots = copy(forced.slots);  before.keys = copy(forced.keys);  before.sums = copy(forced.sums);
    }
    // A soft ball beside a puddle, and an older ball farther away that is taken away: the fillet between them changes, so the soft ball itself has to be asked again
    let stone, there = matter::find(m, "granite");
    var soft = 0;  var soft_missed = 0;
    for k in 0..4 {
        let x = [-36, -18, 18, 36][k];  let z = 18;
        let y = matter::whole_below(setting::ground_at(w, x, z, -2)) as! i64 + 1;
        for i in 0..2 {
            id += 1;
            let e = world::Edit { op: world::EditOp.Add, shape: world::EditShape.Ball { r: setting::fixed(3.0) },
                at: core::FinePos { cell: core::CellPos { x: x + (if i == 0 { 16 } else { 3 }), y: y + 1, z: z }, .. }, blend: if i == 0 { 0 } else { setting::fixed(14.0) }, recipe: stone, .. };
            world::add(w, core::EditId { id: id }, e);
        }
        m.ground_new = true;
        tick(m, w, now, acts, before, true);
        world::remove(w, core::EditId { id: id - 1 });
        tick(m, w, now, acts, after, true);
        m.ground_new = true;
        tick(m, w, now, acts, forced, true);
        var both = 0;
        soft_missed += compare(after, forced, both);  soft += compare(before, forced, both);
    }
    print("a soft ball whose older neighbour is taken away, four times: ", soft, " bricks came out differently, ", soft_missed, " missed");
    assert(soft_missed == 0 && soft > 0);
    print(CHANGES, " changes at random: ", bricks, " bricks in all, ", asks, " asked again, ", changed, " came out differently, ", missed, " missed; ", none, " changes touched no brick; compared ", compared);
    matter::solver_close(m);
    assert(missed == 0 && changed > 100 && asks * 2 < bricks);
}
fn dig(all: bool, state: u64&) -> f64 {
    var m = matter::Matter { .. };  var w = world::World { .. };  var acts = matter::Acts { .. };  var now: i64 = 0;
    open(m, w, now);
    for n in 0..4 { tick(m, w, now, acts, idle); }
    var plain = 0.0;  for n in 0..12 { plain += tick(m, w, now, acts, idle) / 12.0; }
    var took = 0.0;  var worst = 0.0;  var asks = 0;  var most = 0;
    for n in 0..DIGS {                                                   // a hole of 10 cm in the ground, close to the foot of the basin, all around it
        let turn = n * 6.283185307 / DIGS;
        build(w, [cos(turn) * 0.6, high - 0.22, sin(turn) * 0.6], [0.05, 0.05, 0.05], 0, world::EditOp.Remove);
        if all { m.ground_new = true; }
        let ms = tick(m, w, now, acts, idle);
        took += ms / DIGS;  worst = matter::most(worst, ms);
        asks += asked;  if asked > most { most = asked; }
    }
    for n in 0..6 { tick(m, w, now, acts, idle); }
    let last = m.loads[(now - 6) % 16];
    assert(last.tick == now - 6);
    state = last.hash;
    print(if all { "every brick asked, as before: " } else { "only those near the hole: " }, "asked ", asks as f64 / DIGS, " bricks per tick, most ", most, ", of ", m.last.bricks, "; here ", took, " ms per tick, worst ", worst, "; without digging ", plain, "; particles ", m.last.particles);
    if !all { assert(asks * 2 < DIGS * m.last.bricks); }                 // measured: 12 of 36
    matter::solver_close(m);
    return took - plain;
}
fn main() {
    assert(gfx::init(true) && files::read("assets/base/matter", rows));
    setting::read_styles("../../../../mods/agon.base/terrain/hills.json", styles);
    misses();
    setting::pieces = 0;
    var a: u64 = 0;  var b: u64 = 0;
    let before = dig(true, a);  let after = dig(false, b);
    print("asking the ground costs here ", before, " ms in a tick with digging before, ", after, " now; states ", a, " and ", b);
    assert(a == b && a != 0);
    c_close();
}
