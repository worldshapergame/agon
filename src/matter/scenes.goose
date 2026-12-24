// src/matter/scenes.goose (WS4): matter placed by hand: for tests, for "Check this phone", and for world code later.
import core;
import gfx;
import world;
namespace matter;

struct Bit {                                   // one particle as decimals in SI units, for tests and pictures
    at: f64[3] = [0.0; 3], speed: f64[3] = [0.0; 3], level: i32 = 0, recipe: u32 = 0, kelvin: f64 = 0.0, mass: i32 = 0,
    volume: f64 = 1.0, damage: f64 = 0.0, shape: f64[6] = [1.0, 1.0, 1.0, 0.0, 0.0, 0.0], slot: i32 = 0,
    mark: i32 = 0,                             // births_mark: the only way to know a particle again. Its slot changes whenever they are sorted
}

// A box full of matter at rest. `at` and `count` in half cells of the level: one particle each.
// Returns how many particles it made. `still`: held in place, as if it were fixed to something.
let HELD: i32 = 0x80000000 as! i32;
fn place_box(m: Matter&, level: i32, at: i64[3], count: i32[3], recipe: u32, kelvin: f64, speed: f64[3] = [0.0; 3], still: bool = false, piece: i32 = 0) -> i32 {       // piece: solids with different ones are two bodies (layout.glsl)
    let r = m.recipes[recipe];
    if beside_water(r) && m.pieces == 0 { m.pieces = 1; }
    if piece > m.pieces { m.pieces = piece; }                          // the next one that is poured gets another number
    let mass = half_up(r.rest_density as f64 / 1000.0 * 65536.0);
    let u = 16777216.0 / speed_of(level);
    let move: i32[3] = [half_up(speed[0] * u), half_up(speed[1] * u), half_up(speed[2] * u)];
    let heat = half_up(kelvin * 256.0);
    let extra = if r.anisotropy > 0.0 && r.stretch_limit <= 0.0 { fibre_of(r.fiber_dir) } else { 0 };
    let first = m.births.len / WORDS;
    var key = core::RegionKey { level: level as i8 };
    var slot: i32 = -1;
    for i in 0..count[0] { for j in 0..count[1] { for k in 0..count[2] {
        let p: i64[3] = [at[0] + i, at[1] + j, at[2] + k];
        let here = core::RegionKey { x: p[0] >> 9, y: p[1] >> 9, z: p[2] >> 9, level: level as i8 };
        if slot < 0 || !same_region(here, key) {
            key = here;
            slot = area_need(m, key, m.now + 120);
            area_around(m, key, 0x7ffffff, 0xff, m.now + 120);
            if level < LOWEST + LEVELS - 1 { area_around(m, area_up(key), 0x7ffffff, 0, m.now + 120); }   // it may be too fine for this place
        }
        var x: i32[3] = [0; 3];
        for a in 0..3 { x[a] = (p[a] & 511) as i32 * 524288 + 262144; }
        // Small flaws from its place: without them a rod would break everywhere at once.
        let flaw = if r.damage_threshold > 0.0 { (core::rand(m.seed, 0, core::CellPos { x: p[0], y: p[1], z: p[2] }, 0x666c6177) & 2047) as i32 } else { 0 };
        let age: i32 = 22;                     // it may join and split in 8 ticks: until then the processor knows which regions that needs
        m.births.append([x[0], x[1], x[2], ONE,   move[0], move[1], move[2], heat,   0, 0, 0, 0,   0, 0, 0, 0,   0, 0, 0, 0,   ONE, ONE, ONE, 0,
            mass, slot << 16 | (recipe as i32) | piece_bits(piece), flaw | age << 16 | (if still { HELD } else { 0 }), extra]);
    } } }
    if r.stretch_limit > 0.0 { ties_box(m, first, count, tears_at(r, level), longest_of(r)); }
    return count[0] * count[1] * count[2];
}
// One tick from beginning to end, with its results. Only for tests and "Check this phone": it waits for the graphics chip.
fn tick_whole(m: Matter&, tick: i64, hash: bool) -> Work {
    var work = Work { .. };
    gfx::frame_begin();
    m.now = tick;
    tick_run(m, tick, hash);
    assert(tick_result(m, tick, true, work));
    gfx::frame_end();
    return work;
}
fn half_up(x: f64) -> i32 { return if x < 0.0 { (x - 0.5) as! i32 } else { (x + 0.5) as! i32 }; }
fn fibre_of(d: f32[3]) -> i32 {
    let one = core::exact_rsq(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]);
    var bits: i32 = 0;
    for i: i32 in 0..3 { bits = bits | (half_up(d[i] * one * 511.0) & 1023) << (10 * i); }
    return bits;
}

// All particles as they are now. Waits for the graphics chip: only for tests and pictures.
fn look(m: Matter&, out: Bit[>..]&, words: i32[>..]&) {
    out.clear();
    words.clear();
    var count: i32 = 0;
    for part: i32 in 0..2 {                    // the list of particles, and behind it those that sleep
        var bytes: u8[>..] = [];
        assert(gfx::read(gfx::read_later(m.gpu.work, (if part == 0 { W_COUNT } else { W_SLEEP + 1 }) as u64 * 4, 4), bytes, true));
        let some = word(bytes, 0) as i32;
        if some == 0 { continue; }
        bytes.clear();
        assert(gfx::read(gfx::read_later(m.gpu.state, part as u64 * MOST as u64 * 112, (some as u64 + 15) / 16 * 1792), bytes, true));
        for i in 0..some as i64 { for k in 0..7 { for c in 0..4 { words.push(word(bytes, ((i >> 4) * 112 + k * 16 + (i & 15)) * 4 + c) as! i32); } } }   // layout.glsl: value_of
        count += some;
    }
    for i in 0..count {
        let s = i as i64 * WORDS;
        if words[s + 24] <= 0 { continue; }
        let kind = words[s + 25] as! u32;
        let key = m.areas[kind >> 16 & 255].key;
        var b = Bit { level: key.level, recipe: kind & 0xfff, kelvin: words[s + 7] / 256.0, mass: words[s + 24], slot: i };
        let h = cell_of_level(b.level);
        let corner: i64[3] = [key.x, key.y, key.z];
        for a in 0..3 {
            b.at[a] = (corner[a] * 256.0 + words[s + a] / 1048576.0) * h;
            b.speed[a] = words[s + 4 + a] / 16777216.0 * speed_of(b.level);
            b.shape[a] = words[s + 20 + a] / 4194304.0;
        }
        b.mark = words[s + 23];
        b.shape[3] = words[s + 11] / 4194304.0;
        b.shape[4] = words[s + 15] / 4194304.0;
        b.shape[5] = words[s + 19] / 4194304.0;
        b.volume = words[s + 3] / 4194304.0;
        b.damage = (words[s + 26] & 0xffff) / 65536.0;
        out.push(b);
    }
}
// A block of ground, given by its corners in metres.
fn ground_box(m: Matter&, lo: f64[3], hi: f64[3], recipe: u32 = 0, op: world::EditOp = world::EditOp.Add) {
    var e = world::Edit { op: op, recipe: recipe };
    var half: i32[3] = [0; 3];
    var middle: i64[3] = [0; 3];
    for a in 0..3 { half[a] = half_up((hi[a] - lo[a]) * 0.5 * 16.0 * 65536.0); middle[a] = half_up((hi[a] + lo[a]) * 0.5 * 16.0 * 32768.0); }
    e.shape = world::EditShape.Block { half: half, r: 0 };
    e.at = core::FinePos { cell: core::CellPos { x: middle[0] >> 15, y: middle[1] >> 15, z: middle[2] >> 15 }, sub: [(middle[0] & 32767) as i16, (middle[1] & 32767) as i16, (middle[2] & 32767) as i16] };
    m.shapes.push(e);
    m.recipes_new = true;
    m.ground_new = true;
    stir(m, [lo[0] * 16.0, lo[1] * 16.0, lo[2] * 16.0], [hi[0] * 16.0, hi[1] * 16.0, hi[2] * 16.0]);
}

// ── Recipes of the tests and reference scenes ──────────────────────────────────────────────────────────
// They stand here and not in mods/agon.base/matter, because a reference scene must keep its numbers when somebody changes
// a material of the game.
fn test_recipe(name: const u8[:]) -> MaterialRecipe {
    var r = MaterialRecipe { name: name, melt_start: 5000.0, melt_end: 5100.0, boil_start: 9000.0, boil_end: 9000.0, latent_heat_melt: 0.0 };
    if name == "water" { r = MaterialRecipe { name: "water" }; }
    if name == "rubber" { r.rest_density = 625.0; r.shear_modulus = 60000.0; r.bulk_modulus = 100000.0; r.melt_start = 500.0; r.melt_end = 600.0; }
    if name == "sand" { r.rest_density = 1600.0; r.shear_modulus = 1.0e7; r.bulk_modulus = 2.0e7; r.friction_angle = 34.0; r.heat_capacity = 830.0; r.conductivity = 0.3; }
    if name == "wood" {
        r.rest_density = 600.0; r.shear_modulus = 6.0e8; r.bulk_modulus = 8.0e8; r.damage_threshold = 0.01; r.toughness = 1000.0; r.anisotropy = 0.7;
        r.heat_capacity = 1700.0; r.conductivity = 0.15; r.emissivity = 0.9; r.ignition_temperature = 573.0; r.burn_heat = 1.5e7;
    }
    if name == "char" {
        r.rest_density = 150.0; r.shear_modulus = 1.0e8; r.bulk_modulus = 1.0e8; r.damage_threshold = 0.01; r.toughness = 50.0;
        r.heat_capacity = 1000.0; r.conductivity = 0.08; r.emissivity = 0.95;
    }
    if name == "smoke" { r.rest_density = 1.2; r.shear_modulus = 0.0; r.bulk_modulus = 1.4e5; r.molar_mass = 0.029; r.boil_start = 0.0; r.heat_capacity = 1000.0; r.conductivity = 0.03; r.viscosity = 0.00002; }
    if name == "stone" {
        r.rest_density = 2600.0; r.shear_modulus = 2.0e10; r.bulk_modulus = 4.0e10; r.damage_threshold = 0.0002; r.toughness = 150.0; r.friction_angle = 45.0;
        r.heat_capacity = 790.0; r.conductivity = 2.8; r.melt_start = 1500.0; r.melt_end = 1600.0;
    }
    return r;
}
// Mass of one recipe, or of all (-1), that became air: burned, boiled away, smoke that cooled. In units of level 0. Waits.
fn air_mass(m: Matter&, level: i32, recipe: i32 = -1) -> i64 {
    var bytes: u8[>..] = [];
    assert(gfx::read(gfx::read_later(m.gpu.work, W_AIR as u64 * 4, 1024 * 24 * 4), bytes, true));
    var sum: i64 = 0;
    for r: i32 in 0..RESTS { if recipe < 0 || r == recipe { sum += word(bytes, (r * LEVELS + level - LOWEST) as i64); } }
    return sum;
}

// ── Reference scenes ─────────────────────────────────────────────────────────────────────────────────
// Small worlds without a world. After a number of ticks each has one hash that must be the same on every device: phone, PC,
// any driver. tests/matter/reference and the page "Check this phone" run them.
let SCENES: i32 = 3;
fn scene_name(scene: i32) -> const u8[:] { return if scene == 0 { "water, rubber and sand in a box" } else if scene == 1 { "fire, steam and a breaking beam" } else { "water across cells of three sizes" }; }
fn scene_build(m: Matter&, scene: i32) {
    if scene == 0 {
        for name in ["water", "rubber", "sand"] { m.recipes.push(test_recipe(name)); }
        ground_box(m, [-1.0, -1.0, -1.0], [2.0, 0.0, 2.0]);
        ground_box(m, [-1.0, -1.0, -1.0], [0.0, 2.0, 2.0]);
        ground_box(m, [1.0, -1.0, -1.0], [2.0, 2.0, 2.0]);
        ground_box(m, [-1.0, -1.0, -1.0], [2.0, 2.0, 0.0]);
        ground_box(m, [-1.0, -1.0, 1.0], [2.0, 2.0, 2.0]);
        // a slope in one corner: walls that lie askew
        ground_box(m, [0.7, -0.4, 0.0], [1.3, 0.3, 1.0]);
        m.shapes[m.shapes.len - 1].turn = core::Turn { q: [0, 0, 6270, 15137] };
        place_box(m, 0, [0, 0, 0], [12, 20, 32], 0, 293.0);
        place_box(m, 0, [14, 12, 4], [8, 8, 8], 2, 293.0);
        place_box(m, 0, [14, 24, 18], [8, 8, 8], 1, 293.0, [0.5, -1.0, 0.25]);
    }
    if scene == 1 {
        for name in ["water", "wood", "char", "smoke", "stone", "rubber"] { m.recipes.push(test_recipe(name)); }
        m.recipes[1].burns_to.push(Share { recipe: 2, share: 0.25 });
        m.recipes[1].burns_to.push(Share { recipe: 3, share: 0.75 });
        m.recipes[5].damage_threshold = 0.05;  m.recipes[5].toughness = 10.0;
        ground_box(m, [-2.0, -1.0, -2.0], [3.0, 0.0, 4.0]);
        for k in 0..3 { for j in 0..3 { if k == 1 { place_box(m, 0, [4 + j * 5, 2, 0], [2, 2, 12], 1, 700.0); } else { place_box(m, 0, [4, k * 2, j * 5], [12, 2, 2], 1, 700.0); } } }
        place_box(m, 0, [0, 0, 0], [4, 6, 12], 4, 1500.0);
        place_box(m, 0, [0, 0, 24], [12, 2, 12], 4, 1500.0);
        place_box(m, 0, [0, 2, 24], [12, 4, 12], 0, 370.0);
        place_box(m, 0, [0, 30, 60], [4, 6, 6], 5, 293.0, [0.0; 3], true);
        place_box(m, 0, [4, 30, 60], [20, 6, 6], 5, 293.0);
    }
    if scene == 2 {
        m.recipes.push(test_recipe("water"));
        ground_box(m, [-1.0, -1.0, -1.0], [6.0, 0.0, 2.0]);
        ground_box(m, [-1.0, -1.0, -1.0], [0.0, 3.0, 2.0]);
        ground_box(m, [4.0, -1.0, -1.0], [6.0, 3.0, 2.0]);
        ground_box(m, [-1.0, -1.0, -1.0], [6.0, 3.0, 0.0]);
        ground_box(m, [-1.0, -1.0, 0.5], [6.0, 3.0, 2.0]);
        m.finest = 0.5;
        m.eyes.push(Eye { at: core::CellPos { x: -20, y: 5, z: 4 }, look: [1.0, 0.0, 0.0] });
        place_box(m, 0, [0, 0, 0], [40, 24, 16], 0, 293.0);
    }
}
fn births_mark(m: Matter&) {                   // numbers everything that waits to be born, from 0 on. The number lies in the charge, which nothing calculates with yet
    for i in 0..m.births.len / WORDS { m.births[i * WORDS + 23] = i as! i32; }
}
fn births_mix(m: Matter&) {                    // the same particles in another order
    var all: i32[>..] = [];
    let n = m.births.len / WORDS;
    var step = 7919;
    while n % step == 0 { step += 2; }
    for i in 0..n { let from = (i * step + 13) % n * WORDS;  for k in 0..WORDS { all.push(m.births[from + k]); } }
    m.births.clear();
    for x in all { m.births.push(x); }
}
// The hash of a reference scene after some ticks. 0: something went wrong. Waits; takes a second or so on a phone.
fn check(scene: i32, ticks: i32) -> u64 {
    var m = Matter { .. };
    create(m, 10000);
    let work = check_in(m, scene, ticks, false);
    solver_close(m);
    return if work.faults != 0 { 0 } else { work.hash };
}
// The same with a solver that exists already; what was in it is gone. mixed: the particles come in another order.
fn check_in(m: Matter&, scene: i32, ticks: i32, mixed: bool) -> Work {
    solver_empty(m);
    m.recipes.clear();  m.shapes.clear();  m.eyes.clear();  m.sources.clear();
    m.recipes_new = true;  m.ground_new = true;
    m.finest = 1.0;  m.budget = 1.0;  m.rules = Rules { .. };  m.now = 0;
    scene_build(m, scene);
    if mixed { births_mix(m); }
    var work = Work { .. };
    for t in 0..ticks { work = tick_whole(m, t, t == ticks - 1); }
    return work;
}

// ── For the page "Check this phone" ─────────────────────────────────────────────────────────────

// The hash that every device must get from check(scene, 40). Proven on two graphics drivers: docs/status/ws4.md.
fn check_known(scene: i32) -> u64 { return if scene == 0 { 0x431812c8839a51e5 } else if scene == 1 { 0x64aef7d148180cb8 } else { 0x876f94700bc02f38 }; }
// What matter really costs on this device: water, fire and solids at once, about 3,800 particles. Call cost_start once, then
// cost_run(m, 8, 8), cost_run(m, 16, 8) and so on, and measure the time around each: divided by 8 it is the time of one tick.
fn cost_start(m: Matter&) {
    cost_build(m, true, true, true, true);
    for t in 0..8 { tick_whole(m, t, false); }     // shaders and regions get ready
}
fn cost_run(m: Matter&, from: i64, count: i32) -> Work {               // the chip gets all of them together, so waiting for results hardly counts
    var work = Work { .. };
    gfx::frame_begin();
    for t in from..from + count { m.now = t;  tick_run(m, t, false); }
    for t in from..from + count { assert(tick_result(m, t, true, work)); }
    gfx::frame_end();
    return work;
}
// recipes: 0 water, 1 wood, 2 char, 3 smoke, 4 stone, 5 sand, 6 rubber, 7 a brittle beam
fn cost_build(m: Matter&, water: bool, fire: bool, solids: bool, small: bool) {
    solver_empty(m);
    m.recipes.clear();  m.shapes.clear();  m.eyes.clear();  m.sources.clear();
    m.recipes_new = true;  m.ground_new = true;
    ground_box(m, [-4.0, -1.0, -4.0], [8.0, 0.0, 12.0]);
    ground_box(m, [-0.5, 0.0, -0.5], [2.5, 1.0, 0.0]);                 // a tray, 2 m x 0.5 m
    ground_box(m, [-0.5, 0.0, 0.5], [2.5, 1.0, 1.0]);
    ground_box(m, [-0.5, 0.0, -0.5], [0.0, 1.0, 1.0]);
    ground_box(m, [2.0, 0.0, -0.5], [2.5, 1.0, 1.0]);
    for name in ["water", "wood", "char", "smoke", "stone", "sand", "rubber", "wood"] { m.recipes.push(test_recipe(name)); }
    var wood: MaterialRecipe& = &m.recipes[1];
    wood.burns_to.push(Share { recipe: 2, share: 0.25 });
    wood.burns_to.push(Share { recipe: 3, share: 0.75 });
    m.recipes[7] = MaterialRecipe { name: "beam", rest_density: 625.0, shear_modulus: 60000.0, bulk_modulus: 100000.0, damage_threshold: 0.05, toughness: 10.0, melt_start: 500.0, melt_end: 600.0, boil_start: 9000.0, boil_end: 9000.0 };
    if water {                                 // a pond with a column that falls into it
        place_box(m, 0, [0, 0, 0], [(if small { 13 } else { 64 }) as i32, 4, 16], 0, 293.0);
        place_box(m, 0, [0, 4, 0], [(if small { 7 } else { 16 }) as i32, if small { 6 } else { 16 }, 16], 0, 293.0);
    }
    if fire {                                  // two piles of sticks beside glowing stone
        for n in 0..(if small { 1 } else { 2 }) {
            let z = 48 + n * 32;
            place_box(m, 0, [0, 0, z], [4, 6, 8], 4, 1400.0);
            for k in 0..3 { for j in 0..3 {
                if k == 1 { place_box(m, 0, [4 + j * 5, 2, z], [2, 2, 12], 1, 600.0); }
                else { place_box(m, 0, [4, k * 2, z + j * 5], [12, 2, 2], 1, 600.0); }
            } }
        }
    }
    if solids {                                // a beam that breaks, rubber and stone that fall, a block of sand
        let n: i32 = if small { 4 } else { 8 };  let c: i32 = if small { 5 } else { 10 };
        place_box(m, 0, [40, 32, 48], [4 as i32, n, n], 7, 293.0, [0.0; 3], true);
        place_box(m, 0, [44, 32, 48], [24 as i32, n, n], 7, 293.0);
        place_box(m, 0, [40, 20, 70], [c, c, c], 6, 293.0);
        place_box(m, 0, [60, 0, 70], [c, c, c], 5, 293.0);
        place_box(m, 0, [40, 6, 90], [n, n, n], 4, 293.0);
    }
}
