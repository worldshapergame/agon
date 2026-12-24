// tests/matter/ground_test.goose (WS4): what is poured lies on the real world. A landscape with hills, a basin that somebody built on it, a hole that somebody digs, all through matter::step as
// in the game. Water and sand are poured on a slope, and water into the basin; then a wall of the basin is taken away. For every bit the test asks the world how far the ground is.
// src/matter/land.goose, shaders/matter/land.comp.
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

var m = matter::Matter { .. };  var w = world::World { .. };  var acts = matter::Acts { .. };  var now: i64 = 0;
var granite: u32 = 0;  var bits: matter::Bit[>..] = [];  var words: i32[>..] = [];
fn ticks(n: i64) {
    for i in 0..n {
        gfx::frame_begin();
        var out = matter::Late { .. };
        while !matter::late(m, now, out) { gfx::flush(); }
        matter::step(m, w, now, acts, [], 0);
        gfx::frame_end();
        acts.brushes.clear();
        now += 1;
        assert(m.fault == 0);
    }
}
fn pour(at: f64[3], r: f64, recipe: u32) { acts.brushes.push(matter::Brush { kind: matter::BrushKind.Pour, at: setting::place(at[0], at[1], at[2]), radius: (r * 16.0 * 65536.0) as! i32, level: 0, recipe: recipe, .. }); }
fn build(id: u32, at: f64[3], half: f64[3], op: world::EditOp) {
    let e = world::Edit { op: op, shape: world::EditShape.Block { half: [setting::fixed(half[0] * 16.0), setting::fixed(half[1] * 16.0), setting::fixed(half[2] * 16.0)], r: 0 },
        at: setting::place(at[0], at[1], at[2]), recipe: granite, .. };
    world::add(w, core::EditId { id: id }, e);
}
struct Seen { count: i64 = 0, deepest: f64 = 1.0e9, buried: i64 = 0, near: i64 = 0, middle: f64[3] = [0.0; 3], low: f64 = 1.0e9, high: f64 = -1.0e9, fast: f64 = 0.0 }
fn look(recipe: u32, lo: f64[3], hi: f64[3]) -> Seen {           // of the bits of a material in a box: how deep in the ground is the deepest (cm), how many are more than 3 cm deep; how many lie within 10 cm of the ground
    var s = Seen { .. };
    matter::look(m, bits, words);
    for p in bits {
        if p.recipe != recipe || p.at[0] < lo[0] || p.at[0] > hi[0] || p.at[1] < lo[1] || p.at[1] > hi[1] || p.at[2] < lo[2] || p.at[2] > hi[2] { continue; }
        let spot = world::spot_of(setting::place(p.at[0], p.at[1], p.at[2]));
        let far = world::far(w, spot, true) * 6.25;
        s.count += 1;  s.deepest = matter::least(s.deepest, far);
        if far < -3.0 { s.buried += 1; }
        if far < 10.0 { s.near += 1; }
        for a in 0..3 { s.middle[a] += p.at[a]; }
        s.low = matter::least(s.low, p.at[1]);  s.high = matter::most(s.high, p.at[1]);
        s.fast = matter::most(s.fast, sqrt(p.speed[0] * p.speed[0] + p.speed[1] * p.speed[1] + p.speed[2] * p.speed[2]));
    }
    for a in 0..3 { s.middle[a] = s.middle[a] / s.count; }
    return s;
}
fn ground(x: f64, z: f64) -> f64 { return setting::ground_at(w, (x * 16.0) as! i64, (z * 16.0) as! i64, -2) / 16.0; }
fn main() {
    var rows: data::Row<matter::MaterialRecipe>[>..] = [];
    assert(gfx::init(true) && files::read("assets/base/matter", rows));
    matter::create(m, 40000);
    matter::materials_take(m, rows);
    let water, a = matter::find(m, "water");  let sand, b = matter::find(m, "sand");
    let stone, c = matter::find(m, "granite");
    assert(a && b && c);
    granite = stone;
    var styles: setting::Named[>..] = [];
    setting::read_styles("../../../../mods/agon.base/terrain/hills.json", styles);
    for i in 0..setting::COLORS.len { let id, known = matter::find(m, setting::COLORS[i].name);  world::material(w, setting::COLORS[i].name, if known { id } else { granite }); }        // the numbers of matter, as in the game
    setting::open(w, styles[0], 1);
    // Where is it steep, and where flat? Within 40 m, over one metre
    var steep: f64[2] = [0.0; 2];  var flat: f64[2] = [0.0; 2];  var most: f64 = -1.0;  var least: f64 = 1.0e9;
    for i in -20..21 { for k in -20..21 {
        let x = i * 2.0;  let z = k * 2.0;
        let by = abs(ground(x + 0.5, z) - ground(x - 0.5, z)) + abs(ground(x, z + 0.5) - ground(x, z - 0.5));
        if by > most && by < 0.7 { most = by;  steep = [x, z]; }
        if by < least { least = by;  flat = [x, z]; }
    } }
    let g = ground(steep[0], steep[1]);  let f = ground(flat[0], flat[1]);
    print("steep place ", steep, " at ", g, " m, rises by ", most, "; flat place ", flat, " at ", f, " m, rises by ", least);
    // A basin on the flat place: 1.5 m wide, walls of 25 cm, inside 1 m x 1 m, 50 cm deep; its floor 25 cm above the ground
    let y = f + 0.375;
    build(1, [flat[0], y, flat[1]], [0.75, 0.4375, 0.75], world::EditOp.Add);
    build(2, [flat[0], y + 0.1875, flat[1]], [0.5, 0.25, 0.5], world::EditOp.Remove);
    pour([flat[0], y + 0.3, flat[1]], 0.25, water);
    pour([steep[0], g + 0.4, steep[1]], 0.2, water);
    pour([steep[0], g + 0.4, steep[1] + 3.0], 0.2, sand);
    let here: f64[3] = [flat[0] - 1.0, f - 5.0, flat[1] - 1.0];  let there: f64[3] = [flat[0] + 1.0, f + 5.0, flat[1] + 1.0];
    let lo: f64[3] = [steep[0] - 30.0, g - 30.0, steep[1] - 30.0];  let hi: f64[3] = [steep[0] + 30.0, g + 30.0, steep[1] + 30.0];
    for n in 0..4 {
        ticks(30);
        let q = look(sand, lo, hi);  let r = look(water, here, there);
        var all = look(water, lo, hi);
        var shown = 0;  var over = 0;  var under = 0;
        for p in bits {
            if p.recipe != water || abs(p.at[0] - steep[0]) > 30.0 || abs(p.at[2] - steep[1]) > 30.0 { continue; }
            let spot = world::spot_of(setting::place(p.at[0], p.at[1], p.at[2]));
            let far = world::far(w, spot, true) * 6.25;
            if far > -5.0 { continue; }
            let d2, r2 = world::look(w, spot, 0, 0);  let d0, r0 = world::look(w, spot, -2, -2);
            let high = ground(p.at[0], p.at[2]);
            if p.at[1] > high { over += 1; } else { under += 1; }
            shown += 1;
            if shown % 40 == 1 { print("     at ", p.at, " far ", far, " cm; level 0: ", d2 * 6.25, " cm recipe ", r2, ", finer ", d0 * 1.5625, " recipe ", r0, "; over the land ", (p.at[1] - high) * 100.0, " cm; speed ", p.speed); }
        }
        print("  deeper than 5 cm: ", shown, "; ", over, " above the land without stones, ", under, " below it");
        print("tick ", now, ": sand ", q.count, " bits, ", q.buried, " in the ground, deepest ", q.deepest, " cm, ", q.near, " within 10 cm of it, middle ", q.middle, ", fastest ", q.fast,
            " m/s; water in the basin ", r.count, ", from ", (r.low - y) * 100.0, " to ", (r.high - y) * 100.0, " cm over its middle; water in all ", all.count, ", ", all.buried, " in the ground, deepest ", all.deepest, " cm, ", all.near, " near it, fastest ", all.fast);
    }
    matter::solver_close(m);
    c_close();
}
