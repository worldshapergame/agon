// tests/matter/thin_ground_test.goose (WS4): how thin may something be that somebody builds, and still hold water? Open boxes in the real world, 30 cm wide inside, their walls and floors from
// 12.5 cm down to 1.6 cm, each thickness at three places between the lines of the grid. Water is poured into each. After one and a half seconds: how much of it is still inside?
// src/matter/land.goose, shaders/matter/land.comp, bricks.comp.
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

let THICK: f64[6] = [0.125, 0.09, 0.0625, 0.045, 0.03, 0.016];           // m
let BESIDE: f64[3] = [0.0, 0.021, 0.043];                                // m, on every axis
var m = matter::Matter { .. };  var w = world::World { .. };  var acts = matter::Acts { .. };  var now: i64 = 0;
var id: u32 = 0;
fn build(at: f64[3], half: f64[3], recipe: u32, op: world::EditOp) {
    id += 1;
    let e = world::Edit { op: op, shape: world::EditShape.Block { half: [setting::fixed(half[0] * 16.0), setting::fixed(half[1] * 16.0), setting::fixed(half[2] * 16.0)], r: 0 },
        at: setting::place(at[0], at[1], at[2]), recipe: recipe, .. };
    world::add(w, core::EditId { id: id }, e);
}
fn main() {
    var rows: data::Row<matter::MaterialRecipe>[>..] = [];
    assert(gfx::init(true) && files::read("assets/base/matter", rows));
    var bits: matter::Bit[>..] = [];  var words: i32[>..] = [];
    matter::create(m, 40000);
    matter::materials_take(m, rows);
    let water, a = matter::find(m, "water");  let stone, b = matter::find(m, "granite");
    assert(a && b);
    var styles: setting::Named[>..] = [];
    setting::read_styles("../../../../mods/agon.base/terrain/hills.json", styles);
    for i in 0..setting::COLORS.len { let one, known = matter::find(m, setting::COLORS[i].name);  world::material(w, setting::COLORS[i].name, if known { one } else { stone }); }
    setting::open(w, styles[0], 1);
    let high = setting::ground_at(w, 0, 0, -2) / 16.0 + 20.0;            // in the air: what gets through falls away
    for t, i in THICK { for o, k in BESIDE {
        let x = i * 2.0 + o;  let y = high + o;  let z = k * 2.0 + o;    // the middle of the floor inside
        build([x, y + (0.4 - t) * 0.5, z], [0.15 + t, (0.4 + t) * 0.5, 0.15 + t], stone, world::EditOp.Add);
        build([x, y + 0.3, z], [0.15, 0.3, 0.15], stone, world::EditOp.Remove);
        acts.brushes.push(matter::Brush { kind: matter::BrushKind.Pour, at: setting::place(x, y + 0.16, z), radius: (0.11 * 16.0 * 65536.0) as! i32, level: 0, recipe: water, .. });
    } }
    var inside: i64[18] = [0; 18];  var all: i64[18] = [0; 18];
    for n in 0..90 {
        gfx::frame_begin();
        var out = matter::Late { .. };
        while !matter::late(m, now, out) { gfx::flush(); }
        matter::step(m, w, now, acts, [], 0);
        gfx::frame_end();
        acts.brushes.clear();
        now += 1;
        if m.fault != 0 { print("FAULT ", m.fault, " in tick ", now);  assert(false); }
    }
    matter::look(m, bits, words);
    for p in bits {
        let i = matter::whole_below((p.at[0] + 1.0) / 2.0) as! i64;  let k = matter::whole_below((p.at[2] + 1.0) / 2.0) as! i64;
        if i < 0 || i > 5 || k < 0 || k > 2 { continue; }
        all[i * 3 + k] += 1;
        let x = p.at[0] - i * 2.0 - BESIDE[k];  let y = p.at[1] - high - BESIDE[k];  let z = p.at[2] - k * 2.0 - BESIDE[k];
        if abs(x) < 0.155 && abs(z) < 0.155 && y > -0.005 && y < 0.4 { inside[i * 3 + k] += 1; }
    }
    print(bits.len, " bits in all, ", bits.len / 18, " were poured into each box");
    var thinnest = 1.0;  var held = true;
    for t, i in THICK {
        print("walls of ", t * 100.0, " cm: still inside, at the three places: ", inside[i * 3], ", ", inside[i * 3 + 1], ", ", inside[i * 3 + 2]);
        for k in 0..3 { if inside[i * 3 + k] * 18 < bits.len { held = false; } }
        if held { thinnest = t; }
    }
    print("the thinnest that holds everything at every place: ", if thinnest < 1.0 { thinnest * 100.0 } else { 0.0 }, " cm");
    matter::solver_close(m);
    c_close();
}
