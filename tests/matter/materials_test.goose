// tests/matter/materials_test.goose (WS4): the 21 materials of the base game, read from mods/agon.base/matter/*.json, and what each one does.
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

enum Kind { Solid, Thin, Grains, Liquid, Gas }
struct One {
    name: u8[..16] = "", kind: Kind = Kind.Solid, kelvin: f64 = 293.0, id: u32 = 0, x: i64 = 0, z: i64 = 0, first: i32 = 0, count: i32 = 0,
    mass: i64 = 0, wide: f64 = 0.0, top: f64 = 0.0, middle: f64 = 0.0, cracked: i32 = 0, left: i32 = 0,
}
fn all_of(out: One[>..]&) {
    for n in ["granite", "glass", "ice", "wood", "ember", "rubber", "iron", "copper", "cork"] { out.push(One { name: n }); }
    for n in ["cloth", "rope", "wire"] { out.push(One { name: n, kind: Kind.Thin }); }
    for n in ["soil", "sand", "ash", "gravel", "grass", "snow"] { out.push(One { name: n, kind: Kind.Grains }); }
    for n in ["water", "oil", "lava"] { out.push(One { name: n, kind: Kind.Liquid }); }
    for n in ["steam", "air", "plasma", "smoke"] { out.push(One { name: n, kind: Kind.Gas }); }
    for &o in out {
        if o.name == "ice" || o.name == "snow" { o.kelvin = 250.0; }
        if o.name == "lava" { o.kelvin = 1600.0; }
        if o.name == "steam" { o.kelvin = 420.0; }
        if o.name == "air" { o.kelvin = 500.0; }
        if o.name == "smoke" { o.kelvin = 600.0; }
        if o.name == "plasma" { o.kelvin = 6000.0; }
    }
}
// What the files say about a few of them, so that a reader that skips something is caught.
fn values_right(m: const matter::Matter&) {
    let i, there = matter::find(m, "wood");
    let e, _ = matter::find(m, "ember");
    let s, _ = matter::find(m, "smoke");
    let a, _ = matter::find(m, "ash");
    let c, _ = matter::find(m, "copper");
    let r, _ = matter::find(m, "rope");
    let p, _ = matter::find(m, "plasma");
    let wood .= m.recipes[i];
    assert(there && wood.name == "Wood" && wood.shear_modulus == 7.0e8 && wood.ignition_temperature > 573.14 && wood.ignition_temperature < 573.16);
    assert(wood.color[0] == 0x9c && wood.color[1] == 0x6b && wood.color[2] == 0x3c && wood.color[3] == 0xff);
    assert(wood.burns_to.len == 2 && wood.burns_to[0].recipe == e && wood.burns_to[0].share == 0.25 && wood.burns_to[1].recipe == s);
    assert(m.recipes[e].burns_to[0].recipe == a && m.recipes[r].burns_to[1].recipe == s);          // rope is like cloth
    assert(m.recipes[c].melt_start == 1356.0 && m.recipes[c].boil_start == 2835.0 && m.recipes[c].emissivity == 0.6);              // copper is like iron
    assert(m.recipes[p].boil_start == 0.0 && m.recipes[p].molar_mass > 0.0289 && m.recipes[p].color[0] == 0xb7);   // plasma is like air
    // The land names these (mods/agon.base/terrain), the picture dresses them (light/ground.json): each has a number of its own, and none has 0, which is air to the world
    var seen: u32[>..] = [0];
    for n in ["granite", "soil", "sand", "grass", "gravel", "snow", "water"] {
        let k, known = matter::find(m, n);
        assert(known);
        for old in seen { assert(old != k); }
        seen.push(k);
    }
    let snow, _ = matter::find(m, "snow");  let water, _ = matter::find(m, "water");  let grass, _ = matter::find(m, "grass");  let soil, _ = matter::find(m, "soil");
    assert(m.recipes[snow].reacts.len == 1 && m.recipes[snow].reacts[0].with == snow && m.recipes[snow].reacts[0].into == water && m.recipes[grass].burns_to[0].recipe == soil);
    // See-through are water, ice and glass, and nothing else. What a metre takes: the renderer's numbers (src/render/optics.goose)
    for &r, i in m.recipes { assert(matter::lets_light(r) == (r.name == "Water" || r.name == "Ice" || r.name == "Glass") || i == 0); }
    let glass, _ = matter::find(m, "glass");
    assert(m.recipes[water].absorption[7] == 0.312 as f32 && m.recipes[glass].absorption[3] == 3.7469 as f32 && m.recipes[glass].roughness == 0.0);
    let again, by_title = matter::find(m, "Wood");
    assert(by_title && again == i);
}
// The numbers the solver works with, on all sizes of cells: none runs away, none is more than a step can hold.
fn numbers_right(m: const matter::Matter&) {
    for &r in m.recipes { for level: i32 in 0..matter::LEVELS {
        let n = matter::resolve(m.recipes, r, level + matter::LOWEST, m.rules.heat_speed);
        for x, i in n { if i != 26 && i != 27 { assert(x == x && abs(x) < 1.0e20); } }                                      // 26, 27: numbers of recipes, as bits
        assert(n[1] >= 0.0 && n[1] <= 1.5 && n[2] > 0.0 && n[2] <= 3.0);                       // shape, press
        // flow: a liquid's is a share. For a solid it says how it springs (law.glsl): above 0 its springing dies out, below 0 it jumps back like rubber
        assert(if r.shear_modulus > 0.0 { n[3] >= -2.6 && n[3] <= 4.0 } else { n[3] >= 0.0 && n[3] <= 1.0 });
        assert((n[1] > 0.0) == (r.shear_modulus > 0.0) && n[20] >= 0.0 && n[24] <= 1.0);
    } }
}

fn place_in(rows: const data::Row<matter::MaterialRecipe>[:], name: const u8[:]) -> u32 { for i in 0..rows.len { if rows[i].name == name { return i as u32; } }  return 0xffff; }
// A file is changed while the world runs: other order of the rows, a new material, one that is gone, and granite that melts at 200 K.
fn reload_right(rows: const data::Row<matter::MaterialRecipe>[:]) {
    var m = matter::Matter { .. };
    matter::materials_take(m, rows);
    let granite, _ = matter::find(m, "granite");
    let wood, _ = matter::find(m, "wood");
    let smoke, _ = matter::find(m, "smoke");
    let air, _ = matter::find(m, "air");
    matter::create(m, 1000);
    matter::ground_box(m, [-1.0, -1.0, -1.0], [2.0, 0.0, 2.0]);
    matter::place_box(m, 0, [8, 0, 8], [6, 6, 6], granite, 293.0);
    var t: i64 = 0;
    var work = matter::Work { .. };
    while t < 240 && work.asleep == 0 { work = matter::tick_whole(m, t, false);  t += 1; }
    let slept = work.asleep;
    let fell_asleep = t;

    var other: data::Row<matter::MaterialRecipe>[>..] = [];
    for i in 0..rows.len {                     // back to front, without air
        let k = rows.len - 1 - i;
        if rows[k].name != "air" { other.push(rows[k]); }
    }
    other.insert_at(3, data::Row<matter::MaterialRecipe> { name: "honey", from: 1, value: matter::MaterialRecipe { name: "Honey", viscosity: 10.0 } });
    for &row in other {
        if row.name == "granite" { row.value.melt_start = 200.0;  row.value.melt_end = 201.0; }
        for &b in row.value.burns_to { b.recipe = place_in(other, rows[b.recipe].name); }
        for &x in row.value.reacts { x.with = place_in(other, rows[x.with].name);  x.into = place_in(other, rows[x.into].name); }
    }
    matter::materials_take(m, other);
    let honey, there = matter::find(m, "honey");
    assert(there && honey == 26 && m.recipes.len == 27);                                 // the new one is the last
    let a, _ = matter::find(m, "granite");
    let b, _ = matter::find(m, "wood");
    let c, still = matter::find(m, "air");
    assert(a == granite && b == wood && still && c == air && m.recipes[b].burns_to[1].recipe == smoke);       // everybody kept its number; air stays for those made of it
    var bits: matter::Bit[>..] = [];
    var words: i32[>..] = [];
    work = matter::tick_whole(m, t, false);
    let woken = work.awake;
    for k in 1..60 { work = matter::tick_whole(m, t + k, false); }
    matter::look(m, bits, words);
    var top = 0.0;
    for q in bits { top = matter::most(top, q.at[1]); }
    print("a block of granite fell asleep after ", fell_asleep, " ticks (", slept, " of 216); after the file changed ", woken, " are awake, and a second later it is ", top * 100.0, " cm high (was 17)");
    assert(slept == 216 && woken == 216 && top < 0.1);
    matter::materials_take(m, other);          // the same again changes nothing, and wakes nobody
    assert(!m.recipes_new && m.stirs.len == 0);
    matter::solver_close(m);
}

fn main() {
    // 1. From the files into the matter, through the data layer if it is there
    let dir = [data::Source { id: "agon.base", version: "0.0.3", dir: "assets/base" }];
    var rows: data::Row<matter::MaterialRecipe>[>..] = [];
    assert(files::read("assets/base/matter", rows));
    var d = data::Store { .. };
    let real = data::open(d, dir, "") && data::version(d, "matter") > 0;
    var m = matter::Matter { .. };
    if real { matter::reload(m, d); } else { matter::materials_take(m, rows); }
    print(if real { "read by the data layer: " } else { "the data layer is only a stand-in here, so the reader of the tests read: " }, m.recipes.len, " materials");
    assert(rows.len == 25 && m.recipes.len == 26 && m.names.len == 26);              // 25 materials; number 0 is nobody's
    values_right(m);
    numbers_right(m);
    if real {                                                      // both readers say the same
        for &p in data::problems(d) { if starts_with(p.file, "matter/") { print("problem: ", p.file, " ", p.line, ": ", p.text);  assert(false); } }
        var other = matter::Matter { .. };
        matter::materials_take(other, rows);
        for &n, i in m.names { let k, there = matter::find(other, n);  assert(there);  var x = other.recipes[k];  var y = m.recipes[i];  x.burns_to.clear();  y.burns_to.clear();  x.reacts.clear();  y.reacts.clear();  assert(x == y); }
        let field, known = data::field_of<matter::MaterialRecipe>("viscosity");
        assert(known);
        let w, _ = matter::find(m, "water");
        matter::set_value(m, w, field, 0.5);
        assert(m.recipes[w].viscosity == 0.5 && m.recipes_new);
        matter::set_value(m, w, field, 0.001);
        let f = matter::describe(m.recipes[w], "bulk_modulus");
        assert(f.unit == data::Unit.Pascal);
    }

    // 2. A block of each, 25 cm wide, falls 6 cm. What does it do in a second?
    var all: One[>..] = [];
    all_of(all);
    assert(all.len == 25 && gfx::init(true));
    reload_right(rows);
    matter::create(m, 20000);
    matter::ground_box(m, [-2.0, -1.0, -2.0], [16.0, 0.0, 10.0]);
    for i in 0..8 { matter::ground_box(m, [i * 2.0 - 1.125, 0.0, -1.0], [i * 2.0 - 0.875, 0.5, 7.0]); }     // walls between them, half a metre high
    for i in 0..5 { matter::ground_box(m, [-1.0, 0.0, i * 2.0 - 1.125], [13.0, 0.5, i * 2.0 - 0.875]); }
    for &o, i in all {
        let id, there = matter::find(m, o.name);
        assert(there);
        o.id = id;  o.x = i % 7 * 64;  o.z = i / 7 * 64;           // half cells: two metres apart
        o.first = m.births.len as i32 / 28;
        o.count = matter::place_box(m, 0, [o.x - 4, 2, o.z - 4], [8, 8, 8], id, o.kelvin);
        o.mass = o.count as i64 * matter::half_up(m.recipes[id].rest_density as f64 / 1000.0 * 65536.0);
    }
    matter::births_mark(m);
    var bits: matter::Bit[>..] = [];
    var words: i32[>..] = [];
    let start = host::now_ms();
    let ticks: i64 = 72;
    for t in 0..ticks {
        let work = matter::tick_whole(m, t, false);
        if work.faults != 0 { print("FAULTS ", work.faults, " in tick ", t); }
        assert(work.faults == 0);
    }
    print(ticks, " ticks with ", all.len * 512, " particles in ", host::now_ms() - start, " ms");
    matter::look(m, bits, words);
    var mass: i64[26] = [0; 26];
    for b in bits { mass[b.recipe] += b.mass; }
    for &o in all {
        for b in bits { if b.mark >= o.first && b.mark < o.first + o.count {
            o.left += 1;
            o.middle += b.at[1];
            o.top = matter::most(o.top, b.at[1]);
            o.wide = matter::most(o.wide, matter::most(abs(b.at[0] - o.x / 32.0), abs(b.at[2] - o.z / 32.0)));
            if b.damage > 0.99 { o.cracked += 1; }
        } }
        o.middle = if o.left > 0 { o.middle / o.left } else { 0.0 };
        let air = matter::air_mass(m, 0, o.id as! i32);
        let kind: const u8[:] = match o.kind { Solid => "solid", Thin => "thin", Grains => "grains", Liquid => "liquid", Gas => "gas" };
        print("    ", o.name, " (", kind, "): half width ", o.wide * 100.0, " cm (was 10.9), top ", o.top * 100.0, " cm (was 29.7), middle ", o.middle * 100.0, ", cracked ", o.cracked, ", ", o.left, " of ", o.count, " left, mass ", mass[o.id], " + ", air, " of ", o.mass);
        assert(mass[o.id] + air == o.mass && o.left > 0);                                   // to the last unit; what cooled down to air is counted
        if matter::has_tag(m.recipes[o.id], "metal") { assert(o.cracked == 0); }              // metal rings, it does not crack from 6 cm
        match o.kind {
            Solid => { assert(o.left == o.count && o.wide < 0.14 && abs(o.top - 0.234375) < 0.01); }, // still a block, and it lies on the ground: the uppermost bits at 7.5 x 3.125 cm
            Thin => { assert(o.left == o.count && o.wide < 0.20); },                         // a pile of sheets: soft, but it holds together
            Grains => {
                assert(o.left == o.count);
                // Soil sticks together with 4 kPa: such a wall stands up to 4 x 4000 / (1500 x 9.81) x tan(45 + 16 degrees) = 2 m, so a block of 22 cm keeps its shape
                if m.recipes[o.id].cohesion > 0.0 { assert(o.wide < 0.14 && o.top > 0.2); }
                else { assert(o.wide > 0.14 && o.wide < 0.35 && o.top > 0.1); }              // a heap: neither a block nor a puddle
            },
            Liquid => { assert(o.left == o.count && o.wide > 0.4 && o.middle < 0.03); },     // a puddle
            Gas => { assert(o.top > 0.6 && o.middle > 0.3); },                               // it rises
        }
    }
    matter::solver_close(m);
    c_close();                                 // or a shader that is still being built in the background is cut off
}
