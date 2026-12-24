// tests/matter/clear_test.goose (WS4): what the picture asks matter for. Where the sun stands: the same as in the renderer, to the last digit. How see-through a thing is:
// any material can be made so, and one block of granite is, while it lies there: a lamp behind it shines through, and it stays as heavy and as hard as before.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import data from "../../src/data";
import solid from "../../src/solid";
import world from "../../src/world";
import matter from "../../src/matter";
import std;
import .files;
extern fn c_close() = "gfx_close";

fn place(x: f64, y: f64, z: f64) -> core::FinePos {                // metres
    var p = core::FinePos { .. };
    let all: f64[3] = [x * 16.0, y * 16.0, z * 16.0];
    var cell: i64[3] = [0; 3];
    for a in 0..3 { cell[a] = matter::whole_below(all[a]) as! i64;  p.sub[a] = ((all[a] - cell[a]) * 32768.0) as! i16; }
    p.cell = core::CellPos { x: cell[0], y: cell[1], z: cell[2] };
    return p;
}
fn cells(r: f64) -> i32 { return (r * 16.0 * 65536.0) as! i32; }
fn go(m: matter::Matter&, tick: i64, senses: const matter::Sense[:], brushes: const matter::Brush[:]) -> i32 {
    let w = world::World { .. };
    var acts = matter::Acts { .. };
    acts.brushes.append(brushes);
    var late = matter::Late { .. };
    gfx::frame_begin();
    while !matter::late(m, tick, late) { gfx::flush(); }
    matter::step(m, w, tick, acts, senses, 10000);
    gfx::frame_end();
    return if late.readings.len > 0 { late.readings[0].value } else { -1 };
}
let NOTHING: matter::Brush[0] = [];

// Seconds from noon to noon, time of day at the start, tick; then where the renderer (WS6) puts the sun: tests/render/spectral_test.goose, "the sun of a day"
fn sun_right() {
    var m = matter::Matter { .. };
    assert(m.rules.day_length == 1200.0 && m.rules.day_start == 0.35);           // as in mods/agon.base/rules/world.json
    var worst = 0.0;
    for row in [
        [1200.0, 0.35, 0.0, 0.8090169943749475, 0.509036960455127, 0.29389262614623657],
        [1200.0, 0.35, 1.0, 0.8089656973547685, 0.5090980999546991, 0.2939279250527726],
        [1200.0, 0.35, 7000.0, 0.3255681544571569, 0.8188431062190855, 0.4727592877996585],
        [1200.0, 0.35, 30000.0, -0.9945218953682734, -0.09052430460833609, -0.05226423163382654],
        [1200.0, 0.35, 123457.0, 0.39530504031022073, -0.7954875510207566, -0.45927495171883015],
        [1200.0, 0.9, 0.0, -0.5877852522924732, -0.7006292692220366, -0.4045084971874738],
        [1200.0, 0.9, 30000.0, 0.913545457642601, 0.3522442655536469, 0.20336832153790013],
        [600.0, 0.0, 7000.0, 0.9396926207859084, -0.2961981327260238, -0.17101007166283438],
        [600.0, 0.0, 123457.0, 0.4294080598373299, 0.7821167039579547, 0.45155528956782814],
        [0.0, 0.5, 0.0, 6.123233995736766e-17, 0.8660254037844386, 0.5000000000000001],
        [0.0, 0.5, 7000.0, 6.123233995736766e-17, 0.8660254037844386, 0.5000000000000001],
    ] {
        m.rules.day_length = row[0];  m.rules.day_start = row[1];
        let way = matter::sun_way(m, row[2] as! i64);
        for a in 0..3 { worst = matter::most(worst, abs(way[a] - row[3 + a])); }
    }
    print("the sun: 33 numbers of the renderer, the farthest is ", worst, " off");
    assert(worst == 0.0);
}
// What is left of the light behind a block: straight on, at the eight wavelengths
fn left(r: const matter::MaterialRecipe&, deep: f64) -> f64[8] {
    var out: f64[8] = [0.0; 8];
    for i in 0..8 { out[i] = core::exact_exp(-(r.absorption[i] as f64 + r.scatter[i]) * deep); }
    return out;
}
fn numbers_right(m: const matter::Matter&) {
    for name in ["granite", "iron", "wood", "rubber", "snow"] {
        let id, there = matter::find(m, name);
        assert(there && !matter::lets_light(m.recipes[id]));
        var r = m.recipes[id];
        r.color = [200, 30, 40, 255];                                              // red
        matter::see_through(r, 1.0);                                               // crystal, full saturation
        let ruby = left(r, 0.25);
        assert(matter::lets_light(r) && r.metalness == 0.0 && abs(ruby[7] - 1.0) < 0.0001 && ruby[4] < 0.03);        // its own colour whole, the others hardly
        assert(r.rest_density == m.recipes[id].rest_density && r.shear_modulus == m.recipes[id].shear_modulus && r.color[0] == 200);
        matter::see_through(r, 0.5);
        let milk = left(r, 0.25);
        assert(matter::lets_light(r) && abs(milk[7] - 0.5) < 0.0001);
        matter::see_through(r, 1.0, 0.0);                                          // no hue
        for v in left(r, 0.25) { assert(abs(v - 1.0) < 0.0001); }
        assert(matter::lets_light(r));                                             // it takes nothing, but its tags say so
        matter::see_through(r, 0.0);
        assert(!matter::lets_light(r) && !matter::has_tag(r, "clear") && r.tags == m.recipes[id].tags);
        if name == "granite" { print("granite in red, as crystal, lets through 25 cm of it, violet to red: ", ruby);  print("  half see-through: ", milk); }
    }
    // What is clear from the start can be set too: half, whole and not at all
    for name in ["glass", "water", "ice"] {
        let id, there = matter::find(m, name);
        assert(there && matter::lets_light(m.recipes[id]));
        var r = m.recipes[id];
        r.color = [200, 30, 40, 255];
        matter::see_through(r, 0.5);
        assert(matter::lets_light(r) && abs(left(r, 0.25)[7] - 0.5) < 0.0001);
        matter::see_through(r, 0.0);
        assert(!matter::lets_light(r) && !matter::has_tag(r, "clear"));
        matter::see_through(r, 1.0);
        assert(matter::lets_light(r) && matter::has_tag(r, "clear") && abs(left(r, 0.25)[7] - 1.0) < 0.0001 && left(r, 0.25)[4] < 0.03);
        assert(r.ior == m.recipes[id].ior && r.rest_density == m.recipes[id].rest_density);
        print(name, " in red: half see-through, closed and crystal again");
    }
}
fn main() {
    sun_right();
    var rows: data::Row<matter::MaterialRecipe>[>..] = [];
    assert(files::read("assets/base/matter", rows) && gfx::init(true));
    var m = matter::Matter { .. };
    matter::create(m, 10000);
    matter::materials_take(m, rows);
    numbers_right(m);
    var r = m.rules;
    r.day_start = 0.0;  r.day_length = 0.0;    // midnight
    matter::set_rules(m, r);
    let granite, _ = matter::find(m, "granite");
    // A closed black room; in its middle a wall of two halves: a block of granite, 50 cm wide, and ground around it. The lamp is on one side, the sensor on the other
    var coal = matter::MaterialRecipe { name: "coal", color: [5, 5, 5, 255] };
    let black = matter::recipe_new(m, coal, "coal");
    matter::ground_box(m, [-3.0, -1.0, -2.0], [3.0, 2.0, 2.0], black);
    matter::ground_box(m, [-2.5, 0.0, -0.25], [2.5, 0.5, 0.25], black, world::EditOp.Remove);
    let count = matter::place_box(m, 0, [-4, 0, -8], [8, 16, 16], granite, 293.0);
    matter::lamp_set(m, matter::Lamp { id: 1, at: place(-1.5, 0.25, 0.0), lumens: 1000.0 });
    let eye = [matter::Sense { id: 1, at: place(1.5, 0.25, 0.0), what: matter::Sensing.Light, reach: cells(0.05) }];
    var t: i64 = 0;
    var before = 0;
    while t < 90 { before = go(m, t, eye, NOTHING);  t += 1; }
    var bits: matter::Bit[>..] = [];  var words: i32[>..] = [];
    matter::look(m, bits, words);
    var mass: i64 = 0;  var high = 0.0;
    for b in bits { mass += b.mass;  high += b.at[1] / bits.len; }
    // This block alone becomes see-through
    var clear = m.recipes[granite];
    matter::see_through(clear, 1.0);
    let crystal = matter::recipe_new(m, clear, "granite, see-through");
    go(m, t, eye, [matter::Brush { kind: matter::BrushKind.Turn, at: place(0.0, 0.25, 0.0), radius: cells(1.0), recipe: crystal }]);
    t += 1;
    var after = 0;
    while t < 150 { after = go(m, t, eye, NOTHING);  t += 1; }
    matter::look(m, bits, words);
    var mass2: i64 = 0;  var high2 = 0.0;  var turned = 0;  var cracked = 0;
    for b in bits { mass2 += b.mass;  high2 += b.at[1] / bits.len;  if b.recipe == crystal { turned += 1; }  if b.damage > 0.99 { cracked += 1; } }
    let free = 1000.0 / 12.566370614359172 / 9.0;                                  // 1,000 lumen, 3 m away
    print("a lamp behind a block of granite: ", before / 256.0, " lux; the same block made see-through: ", after / 256.0, " lux (without a block ", free, ")");
    print("  ", turned, " of ", count, " bits turned; mass ", mass, " -> ", mass2, "; middle ", high * 100.0, " -> ", high2 * 100.0, " cm; cracked ", cracked);
    assert(before >= 0 && before / 256.0 < 0.1 && abs(after / 256.0 - free) < 0.05 * free);
    assert(turned == count && mass == mass2 && abs(high - high2) < 0.0005 && cracked == 0);
    assert(!matter::lets_light(m.recipes[granite]));                               // the others stay as they are
    matter::solver_close(m);
    c_close();
}
