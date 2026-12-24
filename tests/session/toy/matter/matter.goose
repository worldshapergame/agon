// tests/session/toy/matter (WS8): grains that fall, warm each other and come to rest, loose pieces that fall and break. Whole numbers only.
// Results come four ticks later. See ../README.md.
import vec;
import std;
import core;
import data;
import world;
import solid;
import binary;
namespace matter;

struct MaterialRecipe { name: u8[..32] = "", rest_density: f32 = 1000.0, viscosity: f32 = 0.001, heat_capacity: f32 = 4186.0 }
enum BrushKind { Pour, Take, Turn, Heat, Charge, Push, Pull }
struct Brush {
    kind: BrushKind = BrushKind.Pour, at: core::FinePos = core::FinePos { .. }, radius: i32 = 0, level: i8 = 0, amount: i32 = 0, recipe: u32 = 0,
    heat: i32 = 0, charge: i32 = 0, move: i32[3] = [0; 3],
}
root struct Acts { brushes: Brush[>..] = [], joints: solid::Joint[>..] = [] }
enum Sensing { Heat, Light, Fill, Pressure, Near, Whole }
struct Sense {
    id: u32 = 0, on: core::PieceId = core::PieceId { .. }, at: core::FinePos = core::FinePos { .. },
    to: core::FinePos = core::FinePos { .. }, what: Sensing = Sensing.Heat, reach: i32 = 0,
}
struct Reading { id: u32 = 0, value: i32 = 0 }
enum Event {
    Phase { at: core::CellPos, recipe: u32, was: u8, now: u8 }, Fire { at: core::CellPos, recipe: u32 },
    Hit { at: core::CellPos, recipe: u32, force: f32 }, Broke { at: core::CellPos, recipe: u32, size: f32 },
}
root struct Late {
    readings: Reading[>..] = [], bricks: world::Brick[>..] = [], events: Event[>..] = [],
    moved: solid::Moved[>..] = [], bent: solid::Bent[>..] = [], broken: solid::Broken[>..] = [],
}
struct Sample { recipe: u32 = 0, solid: bool = false, temperature: f32 = 0.0, potential: f32 = 0.0, fill: f32 = 0.0, pressure: f32 = 0.0, speed: float3 = float3 { 0.0, 0.0, 0.0 } }

struct Grain { x: i64 = 0, y: i64 = 0, z: i64 = 0, vy: i32 = 0, heat: i32 = 75000, charge: i32 = 0, recipe: u32 = 0, still: i32 = 0 }
struct Result { tick: i64 = 0, kind: u8 = 0, id: u32 = 0, at: core::FinePos = core::FinePos { .. }, value: i64 = 0 }     // 0 reading, 1 brick, 2 event, 3 moved, 4 broken, 5 bent
struct Sum { tick: i64 = -1, value: u64 = 0 }

root struct Matter {
    awake: i32 = 0, recipes: MaterialRecipe[>..] = [], grains: Grain[>..<] = [], results: Result[>..<] = [], sums: Sum[16] = [Sum { .. }; 16],
    budget: i32 = 0, calls: i64 = 0, asked: i64 = 0, shot: u8[>..] = [], steps: i64 = 0,
}
var mute = false;                                                   // writes nothing, like the game up to 0.0.27
var slow = 0;                                                       // every so many calls the answer is still on its way

fn create(m: Matter&, most_awake: i32) {
    m.recipes.clear();  m.grains.clear();  m.results.clear();  m.budget = most_awake;  m.asked = 0;  m.shot.clear();  m.awake = 0;  m.steps = 0;
    for &s in m.sums { s = Sum { .. }; }
    for name in ["water", "sand", "granite", "honey"] { m.recipes.push(MaterialRecipe { name: name, .. }); }
}
fn reload(m: Matter&, d: const data::Store&) {}
let none = MaterialRecipe { .. };
fn recipe(m: const Matter&, id: u32) -> const MaterialRecipe& { if id >= m.recipes.len { return none; }  return m.recipes[id]; }
fn find(m: const Matter&, name: const u8[:]) -> u32, bool { for &r, i in m.recipes { if r.name == name { return i as! u32, true; } }  return 0, false; }
fn describe(r: const MaterialRecipe&, field: const u8[:]) -> data::Field { return data::Field { .. }; }
fn new_recipe(m: Matter&, like: u32, name: const u8[:]) -> u32 {
    var r = if like < m.recipes.len { m.recipes[like] } else { MaterialRecipe { .. } };
    r.name = name[..min(name.len, 32)];
    m.recipes.push(r);
    return (m.recipes.len - 1) as! u32;
}
fn set_value(m: Matter&, recipe: u32, field: u16, value: f64) { if recipe < m.recipes.len { data::set(m.recipes[recipe], field, value); } }

fn late(m: Matter&, tick: i64, out: Late&, wait: bool = false) -> bool {
    m.calls += 1;
    if slow > 0 && m.calls % slow == 0 { return false; }
    for &r in m.results {
        if r.tick != tick - core::LATE { continue; }
        match r.kind {
            0 => { out.readings.push(Reading { id: r.id, value: r.value as! i32 }); },
            1 => { var b = world::Brick { at: r.at.cell, order: r.id, .. };  for &k, i in b.kind { k = (r.value >> (i % 8 * 8)) as! u8; }  out.bricks.push(b); },
            2 => { out.events.push(Event.Hit { at: r.at.cell, recipe: r.id, force: r.value }); },
            3 => { out.moved.push(solid::Moved { id: core::PieceId { id: r.id }, at: r.at, .. }); },
            4 => { out.broken.push(solid::Broken { from: core::PieceId { id: r.id }, cells: world::PickedBrick { cells: [r.value as! u64; 8], .. }, at: r.at, rough: 3, seed: r.id, .. }); },
            _ => { out.bent.push(solid::Bent { id: core::PieceId { id: r.id }, how: world::Block { cell: r.value as! u16, wear: 5, .. }, .. }); },
        }
    }
    m.results.retain() { it.tick > tick - core::LATE };
    return true;
}
// One tick: brushes, gravity, warmth from grain to grain by their order in space, rest after a while; loose pieces fall to y = 0.
fn step(m: Matter&, w: const world::World&, tick: i64, acts: const Acts&, senses: const Sense[:], most_awake: i32) {
    m.steps += 1;
    for &b in acts.brushes {
        let r = max(b.radius >> 16, 1) as i64;
        match b.kind {
            Pour => {
                for i in 0..min(b.amount >> 16, 8) + 1 {
                    if m.grains.len as i32 >= most_awake { break; }
                    let k = core::rand(1, tick, b.at.cell, i as! u32) as i64;
                    m.grains.push(Grain { x: b.at.cell.x + k % r, y: b.at.cell.y + (k >> 8) % r, z: b.at.cell.z + (k >> 16) % r, recipe: b.recipe, .. });
                }
            },
            Take => { var n = min(b.amount >> 16, 8) + 1;  let all = m.grains.len;  for i in 0..all { let k = all - 1 - i;  if n > 0 && near(m.grains[k], b, r) && m.grains[k].recipe == b.recipe { m.grains.remove_at(k);  n -= 1; } } },
            Heat => { for &g in m.grains { if near(g, b, r) { g.heat += b.heat; } } },
            Charge => { for &g in m.grains { if near(g, b, r) { g.charge += b.charge; } } },
            Push => {
                for &g in m.grains { if near(g, b, r) { g.vy += b.move[1] >> 8;  g.still = 0; } }
                for &t in w.things { if t.id > 16 && t.p.loose && abs(t.p.at.cell.x - b.at.cell.x) < 64 && abs(t.p.at.cell.z - b.at.cell.z) < 64 { m.results.push(Result { tick: tick, kind: if b.amount > 1000000 && w.things.len < 300 { 4 } else { 5 }, id: t.id, at: t.p.at, value: b.amount % 512 }); } }
            },
            _ => {},
        }
    }
    let gravity: i32 = 3;
    var warm: i64 = 0;
    for &g in m.grains { warm += g.heat; }
    let mean = if m.grains.len > 0 { (warm / m.grains.len) as i32 } else { 0 };
    for &g in m.grains {
        g.vy -= gravity;
        g.y += g.vy >> 3;
        g.heat += (mean - g.heat) / 16;
        if g.y <= 0 { if g.vy < -20 { m.results.push(Result { tick: tick, kind: 2, id: g.recipe, at: core::FinePos { cell: core::CellPos { x: g.x, y: 0, z: g.z }, .. }, value: -g.vy }); }  g.y = 0;  g.vy = 0;  g.still += 1; }
        if g.still == 90 {
            let at = core::CellPos { x: g.x & -8, y: 0, z: g.z & -8 };
            m.results.push(Result { tick: tick, kind: 1, id: g.recipe, at: core::FinePos { cell: at, .. }, value: g.x * 31 + g.z * 7 + g.heat });
        }
    }
    m.grains.retain() { it.still < 90 };
    for &t in w.things {
        if t.id <= 16 || !t.p.loose { continue; }
        var at = t.p.at;
        for &j in acts.joints { if j.b.id == t.id { at.cell.x += clamp((j.at.cell.x - at.cell.x) / 4, -3, 3);  at.cell.y += clamp((j.at.cell.y - at.cell.y) / 4 + 2, -3, 3);  at.cell.z += clamp((j.at.cell.z - at.cell.z) / 4, -3, 3); } }
        at.cell.y = max(at.cell.y - 1, 0);
        if at.cell.x != t.p.at.cell.x || at.cell.y != t.p.at.cell.y || at.cell.z != t.p.at.cell.z { m.results.push(Result { tick: tick, kind: 3, id: t.id, at: at, .. }); }
    }
    for &q in senses { var h: i64 = 0;  for &g in m.grains { if abs(g.x - q.at.cell.x) < 32 && abs(g.z - q.at.cell.z) < 32 { h += g.heat; } }  m.results.push(Result { tick: tick, kind: 0, id: q.id, value: h & 0x7fffffff, .. }); }
    m.awake = m.grains.len as! i32;
    m.sums[tick % 16] = Sum { tick: tick, value: whole_hash(m) };
}
fn near(g: const Grain&, b: const Brush&, r: i64) -> bool { return abs(g.x - b.at.cell.x) <= r * 4 && abs(g.y - b.at.cell.y) <= r * 4 && abs(g.z - b.at.cell.z) <= r * 4; }
fn whole_hash(m: const Matter&) -> u64 {
    var h: u64 = 5;
    for &g in m.grains { h += hash_combine(hash_combine(::hash(g.x), ::hash(g.y)), hash_combine(::hash(g.z) ^ ::hash(g.vy as i64 << 20), ::hash(g.heat) ^ ::hash(g.charge as i64 << 9) ^ ::hash(g.recipe as i64 << 40) ^ ::hash(g.still as i64 << 50))); }
    for &r in m.recipes { h = hash_combine(h, ::hash(r.name[..]) ^ ::hash(r.viscosity) ^ ::hash(r.rest_density)); }
    return h;
}
fn hash(m: Matter&, tick: i64) -> u64, bool {
    let s = m.sums[tick % 16];
    if s.tick == tick { return s.value, true; }
    return 0, false;
}

// The state at the first call; the answer comes some calls later, as from a graphics chip.
fn write(m: Matter&, out: u8[>..]&) -> bool {
    if mute { return true; }
    if m.asked == 0 {
        m.shot.clear();
        binary::write_u32le(m.shot, m.recipes.len as! u32);
        for &r in m.recipes { world::store(m.shot, r); }
        binary::write_u32le(m.shot, m.grains.len as! u32);
        for &g in m.grains { world::store(m.shot, g); }
        binary::write_u32le(m.shot, m.results.len as! u32);
        for &r in m.results { world::store(m.shot, r); }
        binary::write_i64le(m.shot, m.steps);
        for &s in m.sums { world::store(m.shot, s); }
    }
    m.asked += 1;
    if m.asked <= slow { return false; }
    m.asked = 0;
    out.append(m.shot);
    return true;
}
fn read(m: Matter&, from: const u8[:]) -> bool {
    var r = binary::reader(from);
    m.recipes.clear();  m.grains.clear();  m.results.clear();  m.asked = 0;
    let a, x = binary::read_u32le(r);
    if !x || a > 100000 { return false; }
    for i in 0..a { var v = MaterialRecipe { .. };  if !world::take(r, v) { return false; }  m.recipes.push(v); }
    let b, y = binary::read_u32le(r);
    if !y || b > 10000000 { return false; }
    for i in 0..b { var v = Grain { .. };  if !world::take(r, v) { return false; }  m.grains.push(v); }
    let c, z = binary::read_u32le(r);
    if !z || c > 10000000 { return false; }
    for i in 0..c { var v = Result { .. };  if !world::take(r, v) { return false; }  m.results.push(v); }
    let n, q = binary::read_i64le(r);
    if !q { return false; }
    m.steps = n;
    for &s in m.sums { if !world::take(r, s) { return false; } }
    m.awake = m.grains.len as! i32;
    return true;
}
fn probe(m: const Matter&, w: const world::World&, at: core::CellPos) -> Sample { return Sample { .. }; }
