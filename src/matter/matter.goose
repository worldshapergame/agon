// src/matter/matter.goose (WS4): the contract of docs/ARCHITECTURE.md §10.2. How it works inside: solver.goose, recipes.goose.
import vec;
import core;
import data;
import solid;
import world;
import .solver;
import .recipes;
import .scenes;
import .sea;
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
    // The endless sea: everything below this height that is not ground (m; far below everything: there is none). Its swell: height from
    // trough to crest and length (m), where it runs to (degrees, from +x to +z). Its warmth (K).
    sea_level: f64 = -1.0e9, sea_waves: f64 = 0.0, sea_wave_length: f64 = 24.0, sea_wave_direction: f64 = 0.0, sea_temperature: f64 = 288.15,
}
fn describe(r: const Rules&, field: const u8[:]) -> data::Field {
    if field == "gravity" { return data::Field { unit: data::Unit.MetrePerSecond2, lo: -100.0, hi: 1000.0, group: "World", help: "How hard everything is pulled down" }; }
    if field == "air_temperature" { return data::Field { unit: data::Unit.Kelvin, lo: 1.0, hi: 10000.0, group: "World", help: "Warmth of still air" }; }
    if field == "heat_speed" { return data::Field { lo: 0.0, hi: 1000.0, log_scale: true, group: "World", help: "Fires, melting and cooling are so many times faster than in nature" }; }
    if field == "sea_level" { return data::Field { unit: data::Unit.Metre, group: "Sea", help: "Everything below is sea that never drains" }; }
    if field == "sea_waves" { return data::Field { unit: data::Unit.Metre, lo: 0.0, hi: 100.0, group: "Sea", help: "Height of its waves, from trough to crest" }; }
    if field == "sea_wave_length" { return data::Field { unit: data::Unit.Metre, lo: 0.1, hi: 10000.0, log_scale: true, group: "Sea", help: "From one crest to the next" }; }
    if field == "sea_wave_direction" { return data::Field { unit: data::Unit.Degree, lo: -360.0, hi: 360.0, group: "Sea", help: "Where the waves run to, from +x towards +z" }; }
    if field == "sea_temperature" { return data::Field { unit: data::Unit.Kelvin, lo: 1.0, hi: 10000.0, group: "Sea", help: "Warmth of its water" }; }
    return data::Field { .. };
}

root struct Matter {
    awake: i32 = 0,                            // particles that are awake, four ticks ago
    // private from here
    gpu: Solver = Solver { .. }, going_on: Late1[16] = [Late1 { .. }; 16], last: Work = Work { .. }, fault: u32 = 0,
    recipes: MaterialRecipe[>..] = [], recipes_new: bool = true,
    areas: Area[>..] = [], areas_new: bool = true, origin: core::CellPos = core::CellPos { .. },
    births: i32[>..] = [], shapes: world::Edit[>..] = [], ground_new: bool = true,
    eyes: Eye[>..] = [], sources: Source[>..] = [], finest: f32 = 1.0, budget: f32 = 1.0,
    limit: i32 = 0 /* particle steps per tick, 0: none */, loads: Load[16] = [Load { .. }; 16], begun: bool = false,
    rules: Rules = Rules { .. }, seed: u64 = 0, now: i64 = 0,
    rests: bool = true /* false: nothing ever rests */, sleeps: bool = true /* false: it is held but stays in the list; for tests, the result is the same */, stirs: Stir[>..] = [], runs: i32 = 0 /* ticks that were calculated */, changed: i64 = -1 /* tick of the last command that matter at rest feels */, quiet: i64 = -1 /* since this tick nothing is awake; -1: something is */,
    looked: f64[>..] = [], rules_were: f64[8] = [0.0; 8], last_share: i32 = 0, last_less: i32 = 0,
    windows: Window[>..] = [], swell: f64 = 0.0 /* m, follows the rule sea_waves slowly */,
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
    var rows: data::Row<Rules>[>..] = [];
    if data::table(d, "rules", rows) { for &row in rows { if row.name == "world" { set_rules(m, row.value); } } }
}
fn set_rules(m: Matter&, r: Rules) { m.rules = r;  m.recipes_new = true;  stir_all(m); }                     // [session] from the next tick on
fn recipe(m: const Matter&, id: u32) -> const MaterialRecipe& { return if id < m.recipes.len as u32 { m.recipes[id] } else { no_materialrecipe }; }
fn find(m: const Matter&, name: const u8[:]) -> u32, bool {
    for i in 0..m.recipes.len { if m.recipes[i].name == name { return i as u32, true; } }
    return 0, false;
}
fn describe(r: const MaterialRecipe&, field: const u8[:]) -> data::Field { return data::Field { .. }; }   // unit, range, help (§13)

fn new_recipe(m: Matter&, like: u32, name: const u8[:]) -> u32 {    // [session]
    var r = MaterialRecipe { .. };
    if like < m.recipes.len as u32 { r = m.recipes[like]; }
    r.name = name;
    m.recipes.push(r);
    m.recipes_new = true;
    stir_all(m);
    return m.recipes.len as u32 - 1;
}
fn set_value(m: Matter&, recipe: u32, field: u16, value: f64) { }   // [session] SI value; every device rounds it alike
fn late(m: Matter&, tick: i64, out: Late&) -> bool {
    if !m.begun || tick < 4 { return true; }
    var work = Work { .. };
    let there = m.loads[(tick - 4) % 16].tick == tick - 4 || tick_result(m, tick - 4, false, work);
    m.awake = m.loads[(tick - 4) % 16].awake;
    return there;
}              // [session] what the GPU found out in tick - LATE; false: still on the way
fn step(m: Matter&, w: const world::World&, tick: i64, acts: const Acts&, senses: const Sense[:], most_awake: i32) {     // [session] six steps of 1/360 s, solids too
    if m.births.len == 0 && !m.begun { return; }                    // there never was any matter: it costs nothing
    m.begun = true;
    m.now = tick;
    m.limit = most_awake * 6;                  // a particle of the size of a cell of 6 cm acts six times in a tick
    budget_follow(m, tick);
    tick_run(m, tick, true);
}
fn write(m: Matter&, out: u8[>..]&) -> bool { return true; }                     // awake and parked matter, solids in motion; false: still on the way from the GPU
fn read(m: Matter&, from: const u8[:]) -> bool { return true; }                  // [session]
fn hash(m: Matter&, tick: i64) -> u64, bool {                       // of an earlier tick; false: not there yet
    var work = Work { .. };
    if tick < 0 { return 0, false; }
    tick_result(m, tick, false, work);
    let one = m.loads[tick % 16];
    return if one.tick == tick { one.hash } else { 0 }, one.tick == tick;
}

fn probe(m: const Matter&, w: const world::World&, at: core::CellPos) -> Sample { return Sample { .. }; }   // for screen, sound and world code, a few ticks old
