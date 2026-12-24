// src/matter/matter.goose (WS4): the contract of docs/ARCHITECTURE.md §10.2. How it works inside: solver.goose, recipes.goose.
import vec;
import core;
import data;
import solid;
import world;
import .solver;
import .recipes;
import .materials;
import .ties;
import .scenes;
import .sea;
import .saves;
import .brushes;
import .hands;
import .land;
import .loose;
import .feel;
import .light;
import .probe;
namespace matter;

let no_materialrecipe = MaterialRecipe { .. };

struct Particle {         // awake matter: whole numbers only (§2.3), equal on every device; 8 particles fill a cell
    pos: i32[3],          // in its region, cells, 11+20 bits
    move: i32[3],         // motion per step of 1/360 s (this is the velocity)
    grad: i32[9],         // how that motion changes from place to place
    shape: i32[6],        // remembered stretch (symmetric, mean 1)
    volume: i32,          // current / rest volume
    heat: i32,            // temperature, 1/256 K
    charge: i32,
    mass: i32,            // 16+16, relative to water in one particle
    kind: u32,            // recipe (16 bits) | region: its place in the list of awake regions (16 bits)
    wear: u32,            // damage (16 bits) | age in ticks (10 bits) | how long it has been calm here (5 bits) | held in place (1 bit)
}                         // 27 words = 108 bytes; about 40 bytes when compressed for saving and sending

struct Share { recipe: u32 = 0, share: f32 = 0.0 }
struct Reaction { with: u32 = 0, above: f32 = 0.0, into: u32 = 0, heat: f32 = 0.0 }
struct MaterialRecipe {
    name: u8[..32] = "", color: u8[4] = [128, 128, 128, 255], tags: u8[..64] = "",
    rest_density: f32 = 1000.0, molar_mass: f32 = 0.018,
    shear_modulus: f32 = 0.0, bulk_modulus: f32 = 2.2e9, yield_stress: f32 = 0.0, friction_angle: f32 = 0.0,
    cohesion: f32 = 0.0, damage_threshold: f32 = 0.0, toughness: f32 = 0.0, fatigue: f32 = 0.0, grain: f32 = 0.0,
    bend_stiffness: f32 = 0.0, stretch_limit: f32 = 0.0,
    viscosity: f32 = 0.001, plastic_viscosity: f32 = 0.0, fiber_dir: f32[3] = [1.0, 0.0, 0.0], anisotropy: f32 = 0.0,
    heat_capacity: f32 = 4186.0, conductivity: f32 = 0.6, emissivity: f32 = 0.95, thermal_expansion: f32 = 0.0002,
    melt_start: f32 = 273.15, melt_end: f32 = 273.15, latent_heat_melt: f32 = 334000.0,
    boil_start: f32 = 373.15, boil_end: f32 = 373.15, latent_heat_vapor: f32 = 2.26e6,
    ignition_temperature: f32 = 0.0, burn_heat: f32 = 0.0, ambient_emissivity: f32 = 0.0,
    burns_to: Share[..4] = [], reacts: Reaction[..4] = [],
    conductivity_e: f32 = 0.0, permittivity: f32 = 1.0, breakdown_field: f32 = 3.0e6, carrier_heat: f32 = 0.0,
    albedo: f32[3] = [0.5; 3], reflectance: f32[8] = [0.0; 8], metalness: f32 = 0.0, roughness: f32 = 0.5, ior: f32 = 1.33,
    absorption: f32[8] = [0.0; 8], scatter: f32[8] = [0.0; 8], anisotropy_g: f32 = 0.0,
}

// What matter has to know of the item "world" in the data folder rules/: mods/agon.base/rules/world.json. The defaults are
// those of the base game. A mod changes them there; a running world changes them with set_rules (the command Rule).
struct Rules {
    gravity: f64 = 9.81, air_temperature: f64 = 293.15,          // m/s2, downward; K, of still air
    // Heat runs so many times faster than in nature, so that fires and melting happen at playing speed. Everything about heat has
    // this one factor, so things also cool so many times faster: with two different ones no fire would ever go out, or none would start.
    heat_speed: f64 = 60.0,
    // The sun: seconds from noon to noon (0: it stands still), and the time of day at tick 0 (0 midnight, 0.5 noon). Only light sensors need it: light.goose
    day_length: f64 = 1200.0, day_start: f64 = 0.35,
    // The endless sea: everything below this height that is not ground (m; far below everything: there is none). Its swell: height from
    // trough to crest and length (m), where it runs to (degrees, from +x to +z). Its warmth (K).
    sea_level: f64 = -1.0e9, sea_waves: f64 = 0.0, sea_wave_length: f64 = 24.0, sea_wave_direction: f64 = 0.0, sea_temperature: f64 = 288.15,
}
fn describe(r: const Rules&, field: const u8[:]) -> data::Field {
    if field == "gravity" { return data::Field { unit: data::Unit.MetrePerSecond2, lo: -100.0, hi: 1000.0, group: "World", help: "How hard everything is pulled down" }; }
    if field == "air_temperature" { return data::Field { unit: data::Unit.Kelvin, lo: 1.0, hi: 10000.0, group: "World", help: "Warmth of still air" }; }
    if field == "heat_speed" { return data::Field { lo: 0.0, hi: 1000.0, log_scale: true, group: "World", help: "Fires, melting and cooling are so many times faster than in nature" }; }
    if field == "day_length" { return data::Field { unit: data::Unit.Second, lo: 0.0, hi: 1.0e9, group: "World", help: "From noon to noon; 0: the sun stands still" }; }
    if field == "day_start" { return data::Field { lo: 0.0, hi: 1.0, group: "World", help: "Time of day when a world is new: 0 midnight, 0.5 noon" }; }
    if field == "sea_level" { return data::Field { unit: data::Unit.Metre, group: "Sea", help: "Everything below is sea that never drains" }; }
    if field == "sea_waves" { return data::Field { unit: data::Unit.Metre, lo: 0.0, hi: 100.0, group: "Sea", help: "Height of its waves, from trough to crest" }; }
    if field == "sea_wave_length" { return data::Field { unit: data::Unit.Metre, lo: 0.1, hi: 10000.0, log_scale: true, group: "Sea", help: "From one crest to the next" }; }
    if field == "sea_wave_direction" { return data::Field { unit: data::Unit.Degree, lo: -360.0, hi: 360.0, group: "Sea", help: "Where the waves run to, from +x towards +z" }; }
    if field == "sea_temperature" { return data::Field { unit: data::Unit.Kelvin, lo: 1.0, hi: 10000.0, group: "Sea", help: "Warmth of its water" }; }
    return data::Field { .. };
}

root struct Matter {
    awake: i32 = 0,                            // particles that are awake, four ticks ago
    lean: bool = false,                        // set before `create`: only the shaders of a small scene of its own (solver_lean)
    // private from here
    gpu: Solver = Solver { .. }, going_on: Late1[16] = [Late1 { .. }; 16], last: Work = Work { .. }, fault: u32 = 0,
    recipes: MaterialRecipe[>..] = [], recipes_new: bool = true, names: u8[..48][>..] = [] /* of the items in matter/, by recipe number: a saved world must keep them */,
    areas: Area[>..] = [], areas_new: bool = true, origin: core::CellPos = core::CellPos { .. },
    births: i32[>..] = [], ties: i32[>..] = [] /* cloth and rope: ties.goose */, ties_sent: i32 = 0, shapes: world::Edit[>..] = [], ground_new: bool = true,
    eyes: Eye[>..] = [], sources: Source[>..] = [], finest: f32 = 1.0, budget: f32 = 1.0,
    limit: i32 = 0 /* particle steps per tick, 0: none */, loads: Load[16] = [Load { .. }; 16], begun: bool = false,
    rules: Rules = Rules { .. }, seed: u64 = 0, now: i64 = 0,
    rests: bool = true /* false: nothing ever rests */, sleeps: bool = true /* false: it is held but stays in the list; for tests, the result is the same */, stirs: Stir[>..] = [], runs: i32 = 0 /* ticks that were calculated */, changed: i64 = -1 /* tick of the last command that matter at rest feels */, quiet: i64 = -1 /* since this tick nothing is awake; -1: something is */,
    looked: f64[>..] = [], rules_were: f64[8] = [0.0; 8], last_share: i32 = 0, last_less: i32 = 0,
    windows: Window[>..] = [], swell: f64 = 0.0 /* m, follows the rule sea_waves slowly */,
    began: i64 = -1 /* the first tick with matter */, steady: bool = false /* ticks come from step: results count four ticks later, never earlier */, needs: Need[>..] = [], came: u8[>..] = [] /* news that came with a saved world */,
    strokes: Stroke[>..] = [], pieces: i32 = 0 /* what was poured last, and how many solids got a number of their own: brushes.goose */,
    acts: u32[>..] = [], brushes: i32 = 0, poured: i32 = 0,       // brushes of this tick (brushes.goose), and particles they pour
    hands: u32[>..] = [],                      // what is held in this tick: hands.goose
    // loose pieces of the world that are matter now, what the chip said about them and is not used yet; how many of `shapes`, the last ones, are ground that was found around them: loose.goose
    loose: Loose[>..] = [], heard: Heard[>..] = [], shapes_near: i64 = 0,
    // the ground is that of the world (land.goose); the state of the world that matter knows: its number, the number of its newest edit, the sum of its edits
    land: bool = false, world_is: u64 = 0, world_orders: i64 = 0, world_sum: u64 = 0,
    // Which part of the ground has to be asked again (land.goose). Not saved: who reads a saved world asks everything once
    ground_near: bool = false, asks: Box[>..] = [], known: Known[>..] = [], knows: bool = false, ground_asked: i32 = 0 /* bricks that asked in the last tick that is known, new ones too */, known_seed: u64 = 0, known_style: u64 = 0,
    // sensors of this tick, those whose answers are on their way, answers and events that `late` has not given out yet (feel.goose)
    senses: u32[>..] = [], sense_count: i32 = 0, asked: Asked[>..] = [], felt: Felt[>..] = [], happened: Happened[>..] = [], listens: bool = true /* events */, lights: i32[>..] = [] /* the light sensors that this tick calculates */, lit: Lit[>..] = [], shone: Shone[>..] = [] /* all of them, and what they said last: light.goose */,
    lit_by: f64[>..] = [], lit_since: i64 = 0 /* since then neither matter, sun nor sky changed */, light_runs: i64 = 0 /* light sensors calculated so far: what they cost */, lamps: Lamp[>..] = [] /* by id: light.goose */,
    // what probe() looks into, and copies that count only later (probe.goose)
    tells: bool = true /* false: probe finds nothing; saves the copy */, mirror_tick: i64 = -1, mirror_rows: u32[>..] = [], mirror_heads: i32[>..] = [], mirror_nexts: i32[>..] = [], mirror_keys: core::RegionKey[>..] = [], told: Told[>..] = [], told_later: u32[>..] = [],
    // a save under way (saves.goose): of which tick, how often it was asked for, its first two parts, tickets, answers
    save_open: bool = false, save_tick: i64 = -1, save_asked: i32 = 0, save_head: u8[>..] = [], save_news: u8[>..] = [], save_count: u32 = 0,
    save_state: u32 = 0, save_work: u32 = 0, save_top: u32 = 0, save_state_is: u8[>..] = [], save_work_is: u8[>..] = [], save_top_is: u8[>..] = [], save_rows: u32[>..] = [], save_rows_is: u8[>..] = [],
}
enum BrushKind { Pour, Take, Turn, Heat, Charge, Push, Pull }
struct Brush {                                                   // one action on matter, whole numbers
    kind: BrushKind = BrushKind.Pour, at: core::FinePos = core::FinePos { .. },
    radius: i32 = 0, level: i8 = 0, amount: i32 = 0, recipe: u32 = 0,   // radius in cells of that level, 16+16 bits
    heat: i32 = 0, charge: i32 = 0, move: i32[3] = [0; 3],
}
root struct Acts { brushes: Brush[>..] = [], joints: solid::Joint[>..] = [] }   // of one tick: from tools, parts, hands and world code
enum Sensing { Heat, Light, Fill, Pressure, Near, Whole }        // Whole: is the wire along this line still in one piece
struct Sense {
    id: u32 = 0, on: core::PieceId = core::PieceId { .. }, at: core::FinePos = core::FinePos { .. },
    to: core::FinePos = core::FinePos { .. }, what: Sensing = Sensing.Heat, reach: i32 = 0,
}
struct Reading { id: u32 = 0, value: i32 = 0 }
enum Event {
    Phase { at: core::CellPos, recipe: u32, was: u8, now: u8 },
    Fire { at: core::CellPos, recipe: u32 },
    Hit { at: core::CellPos, recipe: u32, force: f32 },
    Broke { at: core::CellPos, recipe: u32, size: f32 },         // metres: from a snapped twig to a mountainside
}
root struct Late {                                               // what the GPU found out in one tick
    readings: Reading[>..] = [], bricks: world::Brick[>..] = [], events: Event[>..] = [],
    moved: solid::Moved[>..] = [], bent: solid::Bent[>..] = [], broken: solid::Broken[>..] = [],
}
struct Sample {
    recipe: u32 = 0, solid: bool = false, temperature: f32 = 0.0, potential: f32 = 0.0, fill: f32 = 0.0,
    pressure: f32 = 0.0, speed: float3 = float3 { 0.0, 0.0, 0.0 },
}

fn create(m: Matter&, most_awake: i32) { if !m.gpu.open { solver_open(m); } }          // sizes the buffers for this device
fn reload(m: Matter&, d: const data::Store&) {                      // matter/ recipes, and what rules/ says about matter
    var all: data::Row<MaterialRecipe>[>..] = [];
    if data::table(d, "matter", all) { materials_take(m, all); }
    var rows: data::Row<Rules>[>..] = [];
    if data::table(d, "rules/world", rows) { for &row in rows { if row.name == "world" { set_rules(m, row.value); } } }
}
fn set_rules(m: Matter&, r: Rules) { m.rules = r;  m.recipes_new = true;  stir_all(m); }                     // [session] from the next tick on
fn recipe(m: const Matter&, id: u32) -> const MaterialRecipe& { return if id < m.recipes.len as u32 { m.recipes[id] } else { no_materialrecipe }; }
fn find(m: const Matter&, name: const u8[:]) -> u32, bool {
    for i in 0..m.names.len { if m.names[i].len > 0 && m.names[i] == name { return i as u32, true; } }       // "water", as the files call it
    for i in 0..m.recipes.len { if m.recipes[i].name == name { return i as u32, true; } }                     // "Water", as people read it
    return 0, false;
}
// describe(MaterialRecipe): unit, range, help (§13): materials.goose

fn new_recipe(m: Matter&, like: u32, name: const u8[:]) -> u32 {    // [session]
    var r = MaterialRecipe { .. };
    if like < m.recipes.len as u32 { r = m.recipes[like]; }
    r.name = name;
    m.recipes.push(r);
    m.recipes_new = true;
    stir_all(m);
    return m.recipes.len as u32 - 1;
}
fn set_value(m: Matter&, recipe: u32, field: u16, value: f64) {     // [session] SI value; every device rounds it alike
    if recipe >= m.recipes.len as u32 { return; }
    data::set(m.recipes[recipe], field, value);
    m.recipes_new = true;
    stir_all(m);
}
fn late(m: Matter&, tick: i64, out: Late&) -> bool {
    let of = tick - 4;
    if of < 0 { return true; }
    if m.began >= 0 && of >= m.began {
        var work = Work { .. };
        if m.loads[of % 16].tick != of && !tick_result(m, of, false, work) { return false; }
        m.awake = m.loads[of % 16].awake;
    } else { senses_read(m, of, ""); }                              // there was no matter: sensors feel the air
    told_follow(m, of);
    loose_follow(m, of);
    late_give(m, of, out);
    loose_tell(m, out);
    return true;
}              // [session] what the GPU found out in tick - LATE; false: still on the way
fn step(m: Matter&, w: const world::World&, tick: i64, acts: const Acts&, senses: const Sense[:], most_awake: i32) {     // [session] six steps of 1/360 s, solids too
    m.now = tick;
    m.limit = most_awake * STEPS;                  // a particle of the size of a cell of 6 cm acts six times in a tick
    m.steady = true;
    if m.begun { budget_follow(m, tick);  areas_follow(m, tick); }
    told_follow(m, tick - 5);                  // the same for who never asks for `late`
    brushes_take(m, tick, acts.brushes);
    loose_follow(m, tick - 5);
    land_follow(m, w);
    loose_take(m, w, acts.joints);
    hands_take(m, w, acts.joints);
    senses_take(m, tick, senses);
    if m.births.len == 0 && !m.begun { m.hands.clear();  return; }                    // there never was any matter: it costs nothing
    tick_run(m, tick, true);
}
// awake and parked matter. Call it again until it says true: it is the state of the first call. false: still on the way from the GPU
fn write(m: Matter&, out: u8[>..]&) -> bool { return save_write(m, out); }
fn read(m: Matter&, from: const u8[:]) -> bool { return save_read(m, from); }    // [session] false: damaged, and m stays as it was
fn hash(m: Matter&, tick: i64) -> u64, bool {                       // of an earlier tick; false: not there yet
    var work = Work { .. };
    if tick < 0 { return 0, false; }
    if m.began < 0 || tick < m.began { return 0, true; }                 // there was no matter
    tick_result(m, tick, false, work);
    let one = m.loads[tick % 16];
    return if one.tick == tick { one.hash } else { 0 }, one.tick == tick;
}

fn probe(m: const Matter&, w: const world::World&, at: core::CellPos) -> Sample { return mirror_probe(m, at); }   // for screen, sound and world code, 4 to 7 ticks old: probe.goose
