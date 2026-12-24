// src/matter/brushes.goose (WS4): what tools, parts, hands and world code do to matter in one tick. The work itself: shaders/matter/brush.comp.
//
// A brush is a ball. `radius` counts cells of its own level (16+16 bits), so it can be as small as a grain or as large as a mountain.
//   Pour    fills the ball with `recipe`, only where there is room. `heat` in 1/256 K; 0: as warm as this material usually is.
//           `move`: its motion in 1/16384 m/s. `amount`: how much of the ball gets full, 65536 or 0: all of it
//   Take    takes away what is in the ball: only `recipe`, or everything when that is 0. `amount`: which share, as above
//   Turn    makes `recipe` of it, in the same room. `amount` as above
//   Heat    warmer by `heat` (1/256 K), below 0: colder. Never below 1 K     Charge  adds `charge`
//   Push    adds the motion `move` (1/16384 m/s), all of it in the middle, nothing at the rim
//   Pull    toward the middle with `amount` (1/16384 m/s); below 0: away from it
// What Pour makes of a solid is one piece: a body of its own, which lies on others and slides on them, and does not stick to them. Whoever goes on pouring the same
// material, with less than half a second between, and touches what was poured before, goes on with the same piece.
// They work in the order of the list, in the same tick. What is poured comes last: it goes where the others left room.
import binary;
import core;
import gfx;
import std;
namespace matter;

let L_ACTS: i32 = MOST * 7 + TIES * TIE / 4;                    // in link[]: behind what comes in and what is born
let BRUSHES: i64 = 4096;                       // in one tick
let POURS: i64 = 24576;                        // particles that may be poured in one tick; a larger ball is filled with coarser ones

fn has_tag(r: const MaterialRecipe&, tag: const u8[:]) -> bool {
    var from: i64 = 0;
    for i in 0..r.tags.len + 1 { if i == r.tags.len || r.tags[i] == ' ' { if r.tags[from..i] == tag { return true; }  from = i + 1; } }
    return false;
}
// As warm as this material usually is: lava flows, ice is not water.
fn usual_heat(r: const MaterialRecipe&, air: f64) -> f64 {
    if r.boil_start <= 0.0 { return air; }
    if has_tag(r, "liquid") { return if r.melt_end as f64 >= air { r.melt_end * 1.05 } else { air }; }
    return if r.shear_modulus > 0.0 && r.melt_start as f64 <= air { r.melt_start - 10.0 } else { air };
}
fn brushes_take(m: Matter&, tick: i64, all: const Brush[:]) {
    m.acts.clear();
    m.poured = 0;
    m.brushes = 0;
    if all.len == 0 { return; }
    let before = m.births.len;
    let known = if tick >= 4 { m.loads[(tick - 4) % 16].particles } else { 0 };                // every device knows this number, and only this one
    for i in 0..4 { push_whole(m.acts, 0); }
    for b, i in all {
        if i >= BRUSHES || b.radius <= 0 || b.level < LOWEST || b.level >= LOWEST + LEVELS { continue; }
        let h = cell_of_level(b.level) * 16.0;                     // in cells of level 0
        let r = b.radius / 65536.0 * h;
        let at: f64[3] = [b.at.cell.x + b.at.sub[0] / 32768.0, b.at.cell.y + b.at.sub[1] / 32768.0, b.at.cell.z + b.at.sub[2] / 32768.0];
        let known_recipe = b.recipe as i64 < m.recipes.len;
        if (b.kind == BrushKind.Pour || b.kind == BrushKind.Turn) && !known_recipe { continue; }
        let share = if b.amount <= 0 || b.amount > 65536 || b.kind == BrushKind.Push || b.kind == BrushKind.Pull || b.kind == BrushKind.Heat || b.kind == BrushKind.Charge { 65536 } else { b.amount };
        stir(m, [at[0] - r - 2.0 * h, at[1] - r - 2.0 * h, at[2] - r - 2.0 * h], [at[0] + r + 2.0 * h, at[1] + r + 2.0 * h, at[2] + r + 2.0 * h]);
        for a in 0..3 { push_real(m.acts, (at[a] - (if a == 0 { m.origin.x } else if a == 1 { m.origin.y } else { m.origin.z })) as f32); }
        push_real(m.acts, r as f32);
        push_whole(m.acts, match b.kind { Pour => 0, Take => 1, Turn => 2, Heat => 3, Charge => 4, Push => 5, Pull => 6 });
        push_whole(m.acts, if b.kind == BrushKind.Take && b.recipe == 0 { -1 } else { b.recipe as! i32 });
        push_whole(m.acts, share);
        push_whole(m.acts, b.heat);
        if b.kind == BrushKind.Pull { push_real(m.acts, (b.amount / 16384.0) as f32);  push_whole(m.acts, 0);  push_whole(m.acts, 0); }
        else { for x in b.move { push_real(m.acts, (x / 16384.0) as f32); } }
        push_whole(m.acts, b.charge);
        let recipe .= matter::recipe(m, b.recipe);
        push_real(m.acts, (recipe.rest_density * 65536.0 / 1000.0 / 125.0 * 1000.0 / 65536.0) as f32);
        push_whole(m.acts, if recipe.anisotropy > 0.0 { fibre_of(recipe.fiber_dir) } else { 0 });
        push_real(m.acts, (1.0 / r) as f32);
        push_whole(m.acts, 0);
        m.brushes += 1;
        if b.kind == BrushKind.Pour && known + POURS < MOST - 12288 { pour(m, b, at, r, share, m.brushes, all[..i]); }
    }
    m.poured = ((m.births.len - before) / WORDS) as! i32;
}
fn push_whole(out: u32[>..]&, x: i32) { out.push(x as! u32); }
struct Stroke { tick: i64 = 0, at: f64[3] = [0.0; 3], r: f64 = 0.0, recipe: u32 = 0, piece: i32 = 0 }
let GOES_ON: i64 = 30;                         // ticks
let GRAINS: i32 = 1;                           // all sand and gravel that is poured (layout.glsl): in water it has a motion of its own. Pieces begin with 2
let PIECES: i32 = 4095;                        // numbers for them; after that they come again (layout.glsl: piece_of)
fn stroke_piece(m: Matter&, recipe: u32, at: f64[3], r: f64, h: f64) -> i32 {
    let what = matter::recipe(m, recipe);
    let grains = what.friction_angle > 0.0 && what.yield_stress == 0.0 && what.damage_threshold == 0.0;
    if beside_water(what) && m.pieces == 0 { m.pieces = 1; }
    if grains && what.rest_density <= 1030.0 { return 0; }                               // snow floats: it goes with the water. With a motion of its own it would sink, water does not lift grains there
    if grains { if m.pieces == 0 { m.pieces = GRAINS; }  return GRAINS; }
    if what.shear_modulus <= 0.0 || what.stretch_limit > 0.0 { return 0; }               // water and cloth
    var piece: i32 = 0;
    var stay: Stroke[>..] = [];
    for &s in m.strokes {
        if s.tick + GOES_ON < m.now { continue; }
        stay.push(s);
        let near = s.r + r + h;                // the newest one counts
        if s.recipe == recipe && (s.at[0] - at[0]) * (s.at[0] - at[0]) + (s.at[1] - at[1]) * (s.at[1] - at[1]) + (s.at[2] - at[2]) * (s.at[2] - at[2]) <= near * near { piece = s.piece; }
    }
    if piece == 0 { piece = next_piece(m);  m.pieces = piece; }
    if stay.len < 256 { stay.push(Stroke { tick: m.now, at: at, r: r, recipe: recipe, piece: piece }); }
    m.strokes = copy(stay);
    return piece;
}
// Oil and other liquids that are not as heavy as water: where they meet water, slow drops have to get past each other (IS_BESIDE in layout.glsl). The solver looks for such places as
// soon as there is anything with a number.
fn beside_water(r: const MaterialRecipe&) -> bool { return r.shear_modulus <= 0.0 && r.rest_density > 100.0 && (r.rest_density < 970.0 || r.rest_density > 1030.0); }
fn next_piece(m: const Matter&) -> i32 { return if m.pieces >= PIECES || m.pieces <= GRAINS { GRAINS + 1 } else { m.pieces + 1 }; }
fn piece_bits(piece: i32) -> i32 { return (piece & 15) << 12 | (piece >> 4 & 255) << 24; }
fn pour(m: Matter&, b: const Brush&, at: f64[3], r: f64, share: i32, after: i32, earlier: const Brush[:]) {
    let recipe = matter::recipe(m, b.recipe);
    let room = least(8192.0, POURS - m.births.len / WORDS);
    if room < 1.0 { return; }
    var level: i32 = b.level;
    loop {                                     // eight particles fill a cell
        let k = r / (cell_of_level(level) * 16.0);
        if 33.51 * k * k * k <= room || level >= LOWEST + LEVELS - 1 { break; }
        level += 1;
    }
    let half = cell_of_level(level) * 8.0;     // half a cell of that level, in cells of level 0
    let kelvin = if b.heat > 0 { b.heat / 256.0 } else { usual_heat(recipe, m.rules.air_temperature) };
    let u = 16777216.0 / speed_of(level) / 16384.0;
    var move: i32[3] = [0; 3];
    for a in 0..3 { move[a] = half_up(most(-0.9 * 16777216.0, least(0.9 * 16777216.0, b.move[a] * u))); }
    let extra = if recipe.anisotropy > 0.0 { fibre_of(recipe.fiber_dir) } else { 0 };
    let mass = half_up(recipe.rest_density as f64 / 1000.0 * 65536.0);
    var lo: i64[3] = [0; 3];  var hi: i64[3] = [0; 3];
    for a in 0..3 { lo[a] = whole_below((at[a] - r) / half) as! i64;  hi[a] = whole_below((at[a] + r) / half) as! i64 + 1; }
    var some = false;
    let piece = stroke_piece(m, b.recipe, at, r, half * 2.0);
    for i in lo[0]..hi[0] { for j in lo[1]..hi[1] { for k in lo[2]..hi[2] {
        let p: f64[3] = [(i + 0.5) * half, (j + 0.5) * half, (k + 0.5) * half];
        if !inside(p, at, r) || (core::rand(m.seed, m.now, core::CellPos { x: i, y: j, z: k }, 0x706f7572) & 65535) as i32 >= share { continue; }
        var twice = false;                     // another brush of this tick fills this place already
        for e in earlier {
            if e.kind != BrushKind.Pour || e.radius <= 0 { continue; }
            twice = twice || inside(p, [e.at.cell.x + e.at.sub[0] / 32768.0, e.at.cell.y + e.at.sub[1] / 32768.0, e.at.cell.z + e.at.sub[2] / 32768.0], e.radius / 65536.0 * cell_of_level(e.level) * 16.0);
        }
        if !twice { pour_one(m, level, [i, j, k], move, half_up(kelvin * 256.0), mass, b.recipe, extra, after, recipe.damage_threshold > 0.0, piece);  some = true; }
    } } }
    // A ball smaller than a particle is one particle.
    if !some && share == 65536 && 4.0 * r < 4.0 * half { pour_one(m, level, [whole_below(at[0] / half) as! i64, whole_below(at[1] / half) as! i64, whole_below(at[2] / half) as! i64], move, half_up(kelvin * 256.0), mass, b.recipe, extra, after, recipe.damage_threshold > 0.0, piece); }
}
fn inside(p: f64[3], at: f64[3], r: f64) -> bool { return (p[0] - at[0]) * (p[0] - at[0]) + (p[1] - at[1]) * (p[1] - at[1]) + (p[2] - at[2]) * (p[2] - at[2]) <= r * r; }
fn pour_one(m: Matter&, level: i32, p: i64[3], move: i32[3], heat: i32, mass: i32, recipe: u32, extra: i32, after: i32, brittle: bool, piece: i32) {
    let key = core::RegionKey { x: p[0] >> 9, y: p[1] >> 9, z: p[2] >> 9, level: level as! i8 };
    var slot = area_find(m, key);
    if slot < 0 || m.areas[slot].last < m.now + 120 {
        slot = area_need(m, key, m.now + 120);
        area_around(m, key, 0x7ffffff, 0xff, m.now + 120);
        if level < LOWEST + LEVELS - 1 { area_around(m, area_up(key), 0x7ffffff, 0, m.now + 120); }
    }
    var x: i32[3] = [0; 3];
    for a in 0..3 { x[a] = (p[a] & 511) as i32 * 524288 + 262144; }
    let flaw = if brittle { (core::rand(m.seed, 0, core::CellPos { x: p[0], y: p[1], z: p[2] }, 0x666c6177) & 2047) as i32 } else { 0 };
    m.births.append([x[0], x[1], x[2], ONE,   move[0], move[1], move[2], heat,   0, 0, 0, 0,   0, 0, 0, 0,   0, 0, 0, 0,   ONE, ONE, ONE, after,
        mass, slot << 16 | (recipe as! i32) | piece_bits(piece), flaw | 22 << 16, extra]);
}
fn brushes_send(m: Matter&, came: i32) {
    m.acts[0] = m.brushes as! u32;  m.acts[1] = (came - m.poured) as! u32;  m.acts[2] = came as! u32;
    gfx::write_buffer(m.gpu.links, L_ACTS as u64 * 16, bytes_of(m.acts));
}
fn brushes_run(m: Matter&, push: Push) {       // when every particle knows its brick, before the steps
    let g .= m.gpu;
    for k in 0..(if m.poured > 0 { 3 } else { 1 }) { gfx::run_indirect(g.brush[k], gfx::flat(push), g.work, W_ARGS * 4);  gfx::barrier(); }
    m.brushes = 0;  m.poured = 0;
}
// Mass that brushes took away so far, of one recipe or of all (-1), in units of that level (65,536: a particle full of water). Waits.
fn taken_mass(m: Matter&, level: i32, recipe: i32 = -1) -> i64 {
    var bytes: u8[>..] = [];
    assert(gfx::read(gfx::read_later(m.gpu.work, W_TOOK as u64 * 4, 1024 * 24 * 8), bytes, true));
    var all: i64 = 0;
    for r: i32 in 0..RESTS { if recipe < 0 || r == recipe { let k = ((r * LEVELS + level - LOWEST) * 2) as i64;  all += word(bytes, k) as i64 | (word(bytes, k + 1) as i64) << 32; } }
    return all;
}
