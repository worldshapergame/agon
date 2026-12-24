// tests/world/liquid_test.goose (WS3): what is solid and what is a liquid: `distance` goes through water to the ground below it, and `liquid` says which one is
// at a place. A pool that can be calculated by hand, then many random things, where every answer is checked with the recipe that is there.
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import world from "../../src/world";
import setting from "./setting";

let WATER: u32 = 4;
let OIL: u32 = 5;
let STONE: u32 = 1;
let WOOD: u32 = 2;
var failed = 0;
fn must(what: const u8[:], good: bool) { if !good { failed += 1; if failed < 20 { print("  WRONG: ", what); } } }
fn near_to(a: f64, b: f64) -> bool { return a - b < 0.0005 && b - a < 0.0005; }                    // metres: half a millimetre

var number: u32 = 0;
fn box(w: world::World&, op: world::EditOp, x: f64, y: f64, z: f64, a: f64, b: f64, c: f64, recipe: u32) {     // middle and half sizes in metres
    number += 1;
    let e = world::Edit { op: op, shape: world::EditShape.Block { half: [setting::fixed(a * 16.0), setting::fixed(b * 16.0), setting::fixed(c * 16.0)], r: 0 }, at: setting::place(x, y, z), recipe: recipe, .. };
    world::add(w, core::EditId { id: number }, e);
}
fn metres_to_solid(w: const world::World&, x: f64, y: f64, z: f64) -> f64 { return world::distance(w, setting::place(x, y, z)) / 65536.0 * 0.0625; }
fn is_there(w: const world::World&, name: const u8[:], x: f64, y: f64, z: f64, free: f64, recipe: u32) {
    let d = metres_to_solid(w, x, y, z);
    let r = world::liquid(w, setting::place(x, y, z));
    let good = near_to(d, free) && r == recipe;
    print("  ", name, ": ", d, " m to what is solid, liquid ", r, if good { "" } else { "   WRONG" });
    must(name, good);
}

// Flat ground at y = 0. A pool of 8 x 8 m, 3 m deep, water up to 0.5 m below the rim. The distance is never more than the real one; at these
// places it is the real one.
fn pool() {
    var w = world::World { .. };
    world::create(w, 0, 1);
    box(w, world::EditOp.Remove, 0.0, 7.0, 0.0, 4.0, 10.0, 4.0, 0);
    box(w, world::EditOp.Add, 0.0, -1.75, 0.0, 4.0, 1.25, 4.0, WATER);
    let at = setting::place(0.0, -1.0, 0.0);
    let dry = metres_to_solid(w, 0.0, -1.0, 0.0);
    let none = world::liquid(w, at);
    print("nobody said that water is a liquid: ", dry, " m, liquid ", none);
    must("then it is solid", near_to(dry, -0.5) && none == 0);
    world::liquid_recipes(w, [WATER, OIL]);
    is_there(w, "in the air above it", 0.0, -0.2, 0.0, 2.8, 0);
    is_there(w, "1 m below the rim", 0.0, -1.0, 0.0, 2.0, WATER);
    is_there(w, "near the bottom", 1.0, -2.9, 1.0, 0.1, WATER);
    is_there(w, "near a wall", 3.8, -1.5, 0.0, 0.2, WATER);
    is_there(w, "in the ground beside it", 4.5, -1.0, 0.0, -0.5, 0);
    is_there(w, "beside it, on the grass", 5.0, 0.4, 0.0, 0.4, 0);
    // A wooden raft floats in it; a stone lies on the bottom; a bubble of air; oil on the water in one half.
    box(w, world::EditOp.Add, -2.0, -0.5, -2.0, 1.0, 0.1, 1.0, WOOD);
    box(w, world::EditOp.Add, 2.0, -2.8, 2.0, 0.2, 0.2, 0.2, STONE);
    box(w, world::EditOp.Remove, 2.0, -1.5, -2.0, 0.3, 0.3, 0.3, 0);
    box(w, world::EditOp.Add, 2.0, -0.4, 0.0, 2.0, 0.1, 4.0, OIL);
    is_there(w, "on the raft", -2.0, -0.3, -2.0, 0.1, 0);
    is_there(w, "in the raft", -2.0, -0.45, -2.0, -0.05, 0);
    is_there(w, "below the raft", -2.0, -0.9, -2.0, 0.3, WATER);
    is_there(w, "above the stone", 2.0, -2.0, 2.0, 0.6, WATER);
    is_there(w, "in the bubble", 2.0, -1.5, -2.0, 1.5, 0);
    is_there(w, "in the oil", 2.0, -0.4, 0.0, 2.0, OIL);
    is_there(w, "in the water below the oil", 2.0, -0.6, 0.0, 2.0, WATER);
    // Water in the same place as the ground takes its place, as every newer thing does.
    box(w, world::EditOp.Add, 20.0, 0.0, 0.0, 2.0, 1.0, 2.0, WATER);
    is_there(w, "a block of water half in the ground", 20.0, -0.5, 0.0, 0.5, WATER);
    // Painting changes what it is: a block of stone becomes a block of oil, and one of water becomes stone.
    box(w, world::EditOp.Add, 40.0, 5.0, 0.0, 1.0, 1.0, 1.0, STONE);
    box(w, world::EditOp.Paint, 40.0, 6.0, 0.0, 3.0, 1.0, 3.0, OIL);
    is_there(w, "stone painted with oil", 40.0, 5.7, 0.0, 0.7, OIL);
    is_there(w, "the stone below that", 40.0, 4.7, 0.0, -0.3, 0);
    box(w, world::EditOp.Add, 60.0, 5.0, 0.0, 1.0, 1.0, 1.0, WATER);
    box(w, world::EditOp.Paint, 60.0, 6.0, 0.0, 3.0, 1.0, 3.0, STONE);
    is_there(w, "water painted with stone", 60.0, 5.7, 0.0, -0.3, 0);
    is_there(w, "the water below that", 60.0, 4.7, 0.0, 0.3, WATER);
}

// Random hard-edged things of solid and liquid stuff on top of each other. What the recipe says at a place decides whether it is solid. The
// distance must have the right sign, and nothing solid may be nearer than it says.
fn random() {
    var one = setting::Drawn { .. };
    var n = world::Near { .. };
    var asked = 0;
    var kinds: i64[3] = [0; 3];
    var wrong_sign = 0;
    var too_far = 0;
    var wrong_liquid = 0;
    for round in 0..40 {
        setting::begin(500 + round as! u32);
        var w = world::World { .. };
        world::create(w, 0, 1);
        world::liquid_recipes(w, [WATER, OIL]);
        let middle = setting::any_place(1000000);
        for i in 0..14 {
            setting::any_edit(middle, 20.0 + setting::unit() * 20.0, setting::within(5), setting::any_op(false), false, one);
            one.e.recipe = [WATER, OIL, STONE, WOOD][setting::within(4)];
            setting::put(w, core::EditId { id: (i + 1) as u32 }, one);
        }
        for i in 0..400 {
            let s = setting::near(middle, 40.0, 25.0, 40.0);
            let firm, all, recipe = world::look_solid(w, s, 0, 0);
            let is_solid = all < 0.0 && !world::flows(w, recipe);
            asked += 1;
            kinds[if all >= 0.0 { 0 } else if is_solid { 1 } else { 2 }] += 1;
            if size(firm) > 0.001 && size(all) > 0.001 && (firm < 0.0) != is_solid { wrong_sign += 1; }
            let r = world::liquid(w, world::fine_of(s));
            if size(firm) > 0.001 && size(all) > 0.001 && (r != 0) != (all < 0.0 && !is_solid) || r != 0 && r != recipe { wrong_liquid += 1; }
            // Places a little nearer than the distance must be of the same kind.
            for k in 0..6 {
                let reach = size(firm) * 0.98 * 32768.0;
                let to = world::moved(s, [(setting::swing() * 0.57 * reach) as! i64, (setting::swing() * 0.57 * reach) as! i64, (setting::swing() * 0.57 * reach) as! i64]);
                let f2, a2, r2 = world::look_solid(w, to, 0, 0);
                if size(a2) > 0.001 && size(f2) > 0.001 && (a2 < 0.0 && !world::flows(w, r2)) != is_solid { too_far += 1; }
            }
        }
    }
    print("random: ", asked, " places (", kinds[0], " air, ", kinds[1], " solid, ", kinds[2], " liquid): wrong side ", wrong_sign, ", something nearer than it says ", too_far, " of ", asked * 6, ", wrong liquid ", wrong_liquid);
    must("random places", wrong_sign == 0 && too_far == 0 && wrong_liquid == 0 && kinds[1] > 1000 && kinds[2] > 1000);
}
fn size(x: f32) -> f64 { return if x < 0.0 { -x } else { x }; }

// Without liquids nothing may be different, and it may not cost more.
fn plain() {
    var one = setting::Drawn { .. };
    var w = world::World { .. };
    world::create(w, 0, 1);
    setting::begin(3);
    for i in 0..300 {
        setting::any_edit(setting::near(world::Spot { .. }, 300.0, 20.0, 300.0), 10.0 + setting::unit() * 40.0, setting::within(5), setting::any_op(true), true, one);
        one.e.recipe = STONE;
        setting::put(w, core::EditId { id: (i + 1) as u32 }, one);
    }
    var before: i32[>..] = [];
    var different = 0;
    var took: f64[2] = [0.0; 2];
    for pass in 0..2 {
        if pass == 1 { world::liquid_recipes(w, [WATER, OIL]); }
        setting::begin(8);
        let from = host::now_ms();
        for i in 0..20000 {
            let d = world::distance(w, world::fine_of(setting::near(world::Spot { .. }, 300.0, 40.0, 300.0)));
            if pass == 0 { before.push(d); } else if before[i] != d { different += 1; }
        }
        took[pass] = (host::now_ms() - from) / 20.0;
    }
    print("without liquids nearby: ", different, " of 20000 distances differ; ", took[0], " us for one before, ", took[1], " us with a list of liquids");
    must("the same without liquids", different == 0);
}

fn main() {
    pool();
    random();
    plain();
    assert(failed == 0);
    print("solid and liquid");
}
