// src/matter/probe.goose (WS4): what is there at one place: probe(), for screen, sound and world code. The answer comes at once, from a copy of
// all matter that is a few ticks old. The graphics chip hands it over in every fourth tick (shaders/matter/feel.comp, pass 5): four words for each
// particle, awake or asleep. It counts from the fourth tick after its own on, on every device alike, so world code may build on it. So it is
// 4 to 7 ticks old. Where all matter rests nothing is calculated, and the last copy stays right.
//
// Of the cell (6 cm) that is asked for:
//   recipe, solid  what fills most of it. In solid ground: that of the ground
//   fill           how much of it is full, 0 to 1. Particles lie where they lie: in still water it says 0.8 to 1
//   temperature, pressure, speed    of what is in it, each particle as much as it fills. Nothing there: still air
//   potential      always 0 until matter carries electricity (WS5)
// Coarser particles than that fill the cells around them too; of finer ones all in the cell count.
import core;
import gfx;
import world;
namespace matter;

let TELLS: i64 = 4;                            // in every so many-th tick
struct Told { tick: i64 = -1, first: i64 = 0, count: i64 = 0 }     // a copy that is not valid yet; first, count: words in told_later

fn told_most(m: const Matter&, tick: i64) -> i32 {                 // so many particles fit; everybody knows this number
    let one = m.loads[(tick + 12) % 16];
    if one.tick != tick - 4 { return 2 * MOST; }                   // the first ticks of a world
    let have: i64 = one.particles;
    return least(2.0 * MOST, have + have / 4 + 4096 + m.births.len / WORDS + m.poured) as! i32;
}
fn told_run(m: Matter&, push: Push, most: i32) -> u32 {            // after the last pass of a tick
    if most == 0 { return 0; }
    let g .= m.gpu;
    gfx::write_buffer(g.links, L_TOLD as u64 * 16, bytes_of([0 as u32, most as! u32, 0, 0]));
    var p = push;
    p.step = 0;
    gfx::run_indirect(g.feel[5], gfx::flat(p), g.work, W_ARGS * 4);
    p.step = 1;
    if m.rests && m.sleeps { gfx::run(g.feel[5], gfx::flat(p), MOST as! u32 / 64); }
    return gfx::read_later(g.links, L_TOLD as u64 * 16, (1 + most) as u64 * 16);
}
fn told_read(m: Matter&, tick: i64, bytes: const u8[:]) {          // it has arrived; valid only later
    if bytes.len < 16 { return; }
    let count = word(bytes, 0) as i64;
    if count > bytes.len / 16 - 1 { return; }                      // too many: the older copy stays. Which are missing would depend on the device
    m.told.push(Told { tick: tick, first: m.told_later.len, count: count });
    for i in 4..4 + count * 4 { m.told_later.push(word(bytes, i)); }
}
fn told_follow(m: Matter&, upto: i64) {        // what counts from now on
    var take: i64 = -1;
    for i in 0..m.told.len { if m.told[i].tick <= upto { take = i; } }
    if take < 0 { return; }
    let t = m.told[take];
    m.mirror_tick = t.tick;
    m.mirror_rows.clear();
    m.mirror_rows.append(m.told_later[t.first..t.first + t.count * 4]);
    m.mirror_keys.clear();
    for &a in m.areas { m.mirror_keys.push(a.key); }               // a region stays for a second after its last matter left, so these are still theirs
    mirror_index(m);
    var later: Told[>..] = [];
    var words: u32[>..] = [];
    for i in take + 1..m.told.len {
        let u = m.told[i];
        later.push(Told { tick: u.tick, first: words.len, count: u.count });
        words.append(m.told_later[u.first..u.first + u.count * 4]);
    }
    m.told.clear();  m.told_later.clear();
    for u in later { m.told.push(u); }
    m.told_later.append(words);
}
fn mirror_clear(m: Matter&) { m.told.clear();  m.told_later.clear();  m.mirror_tick = -1;  m.mirror_rows.clear();  m.mirror_keys.clear();  m.mirror_heads.clear();  m.mirror_nexts.clear(); }
fn mirror_place(key: u32) -> i64 { return ((key as u64 * 2654435769) as! u32 >> 19) as i64; }        // 8192 lists
fn mirror_index(m: Matter&) {
    m.mirror_heads.clear();  m.mirror_nexts.clear();
    for i in 0..8192 { m.mirror_heads.push(-1); }
    for i in 0..m.mirror_rows.len / 4 { let h = mirror_place(m.mirror_rows[i * 4]);  m.mirror_nexts.push(m.mirror_heads[h]);  m.mirror_heads[h] = i as! i32; }
}
fn longer(x: u32) -> i64 { return (x & 2047) as i64 << ((x >> 11) & 31); }              // feel.comp: briefly
root struct Adds { fill: i64 = 0, heat: i64 = 0, press: i64 = 0, speed: i64[3] = [0; 3], kinds: u32[>..] = [], fills: i64[>..] = [] }
fn mirror_add(m: const Matter&, i: i64, s: Adds&) {
    let a = m.mirror_rows[i * 4 + 1];  let b = m.mirror_rows[i * 4 + 2];  let c = m.mirror_rows[i * 4 + 3];
    let fill = (a >> 17) as i64;
    s.fill += fill;
    s.heat += fill * longer(b & 0xffff);
    let press = ((b >> 16) & 1023) as i64 << ((b >> 26) & 31);
    s.press += fill * (if (b >> 31) != 0 { -press } else { press });
    for k in 0..3 { s.speed[k] += fill * (((((c >> ((k * 9) as! u32)) & 511) as i64 ^ 256) - 256) << (c >> 27)); }
    let kind = a & 0x1ffff;                    // recipe, and whether it is solid
    for k in 0..s.kinds.len { if s.kinds[k] == kind { s.fills[k] += fill;  return; } }
    s.kinds.push(kind);  s.fills.push(fill);
}
fn mirror_cell(m: const Matter&, key: u32, s: Adds&) {             // everything in one cell of a region
    var i = m.mirror_heads[mirror_place(key)];
    while i >= 0 { if m.mirror_rows[i as i64 * 4] == key { mirror_add(m, i, s); }  i = m.mirror_nexts[i]; }
}
fn ground_in(m: const Matter&, at: core::CellPos) -> bool, u32 {   // is the middle of this cell in solid ground, and of what? The same short list as walls.glsl until WS3's distance is there
    let inside, recipe = shapes_in(m.shapes, [at.x + 0.5, at.y + 0.5, at.z + 0.5]);
    return inside, recipe;
}
fn shapes_in(all: const world::Edit[:], at: f64[3]) -> bool, u32 {
    var inside = false;
    var recipe: u32 = 0;
    for &e in all {
        let unit = cell_of_level(e.level) * 16.0 / 65536.0;
        var p: f64[3] = [at[0] - e.at.cell.x - e.at.sub[0] / 32768.0, at[1] - e.at.cell.y - e.at.sub[1] / 32768.0, at[2] - e.at.cell.z - e.at.sub[2] / 32768.0];
        var long: f64 = 0.0;
        for x in e.turn.q { long += (x as f64) * x; }
        let one = 1.0 / sqrt(most(long, 1.0));
        let q: f64[4] = [e.turn.q[0] * one, e.turn.q[1] * one, e.turn.q[2] * one, e.turn.q[3] * one];
        let t: f64[3] = [2.0 * (q[2] * p[1] - q[1] * p[2]), 2.0 * (q[0] * p[2] - q[2] * p[0]), 2.0 * (q[1] * p[0] - q[0] * p[1])];       // turned back, as in walls.glsl
        p = [p[0] + q[3] * t[0] + q[2] * t[1] - q[1] * t[2], p[1] + q[3] * t[1] + q[0] * t[2] - q[2] * t[0], p[2] + q[3] * t[2] + q[1] * t[0] - q[0] * t[1]];
        var hit = false;
        match e.shape {
            Ball b => { let r = b.r * unit;  hit = p[0] * p[0] + p[1] * p[1] + p[2] * p[2] < r * r; },
            Block b => { hit = abs(p[0]) < b.half[0] * unit && abs(p[1]) < b.half[1] * unit && abs(p[2]) < b.half[2] * unit; },
            Tube b => { let r = b.r * unit;  let over = most(abs(p[1]) - b.half_len * unit, 0.0);  hit = p[0] * p[0] + over * over + p[2] * p[2] < r * r; },
            _ => {},
        }
        if !hit { continue; }
        inside = e.op != world::EditOp.Remove;
        if inside { recipe = e.recipe; }
    }
    return inside, recipe;
}
fn mirror_probe(m: const Matter&, at: core::CellPos) -> Sample {
    var s = Adds { .. };
    var full: f64 = 0.0;                       // of the cell that was asked for, in 1/2048
    for a in 0..m.mirror_keys.len {            // the region of every level in which this cell lies
        let k = m.mirror_keys[a];
        let level: i32 = k.level;
        let fine: u32 = if level < 0 { (-level) as! u32 } else { 0 };                // a cell here is so many times halved there
        let x = if level < 0 { at.x << fine } else { at.x >> level };
        let y = if level < 0 { at.y << fine } else { at.y >> level };
        let z = if level < 0 { at.z << fine } else { at.z >> level };
        if x >> 8 != k.x || y >> 8 != k.y || z >> 8 != k.z || m.mirror_rows.len == 0 { continue; }
        let before = s.fill;
        let first = (a as! u32) << 24 | ((x & 255) as! u32) << 16 | ((y & 255) as! u32) << 8 | (z & 255) as! u32;
        let side: u32 = 1 << fine;
        for i in 0..side { for j in 0..side { for n in 0..side { mirror_cell(m, first + (i << 16) + (j << 8) + n, s); } } }
        full += (s.fill - before) as f64 / (side as f64 * side * side);
    }
    var out = Sample { temperature: m.rules.air_temperature as f32 };
    if s.fill > 0 {
        var best: i64 = 0;
        for k in 1..s.kinds.len { if s.fills[k] > s.fills[best] || (s.fills[k] == s.fills[best] && s.kinds[k] < s.kinds[best]) { best = k; } }
        out.recipe = s.kinds[best] & 0xffff;
        out.solid = (s.kinds[best] & 0x10000) != 0;
        out.fill = least(full / 2048.0, 1.0) as f32;
        out.temperature = (s.heat as f64 / s.fill / 256.0) as f32;
        out.pressure = (s.press as f64 / s.fill) as f32;
        out.speed = float3 { (s.speed[0] as f64 / s.fill / 1024.0) as f32, (s.speed[1] as f64 / s.fill / 1024.0) as f32, (s.speed[2] as f64 / s.fill / 1024.0) as f32 };
        return out;
    }
    let ground, what = ground_in(m, at);
    if ground { out.solid = true;  out.fill = 1.0;  out.recipe = what; }
    return out;
}
