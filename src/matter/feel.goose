// src/matter/feel.goose (WS4): what sensors want to know, and events: what happened that somebody could hear or see. shaders/matter/feel.comp.
// Both arrive with `late`, four ticks after their tick, on every device alike.
//
// Readings, whole numbers. `at` is the middle of a ball, `reach` its radius (cells of level 0, 16+16 bits). They notice matter that is awake or asleep:
//   Heat      mean temperature in it, 1/256 K; without matter: that of the air
//   Fill      how much of it is full, 65536: all
//   Pressure  mean pressure, pascal; below 0: it is being pulled apart
//   Near      how near the nearest thing is that is no gas: 65536 at the middle, 0: nothing within reach
//   Whole     65536 if solid matter lies along the whole line from `at` to `to`, no farther from it than `reach`; else 0. Looks at up to 128 parts of the line
//   Light     how bright it is there, 1/256 lux: light.goose. What is nearer than `reach` is not seen. Renewed every 16 ticks, no reading before the first
// `on`: places on moving pieces need WS5's pieces; until then every place counts as one in the world.
//
// Events are added up per brick of 8 x 8 x 8 cells, so a splash is one event. Strongest first; at most 256 per tick.
//   Hit    something lost more than 1 m/s within the tick; force in newton, all of it together
//   Broke  size in metres of all that broke there       Fire   something burned out there       Phase  0 solid, 1 liquid, 2 gas
import binary;
import core;
import gfx;
import std;
namespace matter;

let SENSES: i64 = 1024;                        // in one tick
let EVENTS: i64 = 1024;                        // that the chip can report
let EVENTS_OUT: i64 = 256;                     // that are handed on
let L_SENSES: i32 = L_ACTS + 1 + 4096 * 4;     // in link[]: layout.glsl
let L_FELT: i32 = L_SENSES + 1 + 2048;
let L_EVENTS: i32 = L_FELT + 2048;

struct Asked { tick: i64 = 0, id: u32 = 0, what: i32 = 0, parts: i32 = 0, fresh: bool = true }             // of a tick whose answers are on their way. fresh: false: a light sensor that repeats its last answer
struct Felt { tick: i64 = 0, id: u32 = 0, value: i32 = 0 }                               // an answer that nobody has fetched yet
struct Happened { tick: i64 = 0, kind: i32 = 0, recipe: u32 = 0, at: core::CellPos = core::CellPos { .. }, value: f32 = 0.0 }

fn senses_take(m: Matter&, tick: i64, all: const Sense[:]) {
    m.senses.clear();  m.lights.clear();
    m.sense_count = least(all.len, SENSES) as! i32;
    let matter_ = m.begun || m.births.len > 0;
    if matter_ { lights_turn(m, tick, all[..m.sense_count]); }
    var j: i64 = 0;
    m.asked.drop_before(tick - 32);
    if all.len == 0 { return; }
    for x in [m.sense_count, 0, 0, 0] { push_whole(m.senses, x); }
    for s in all[..m.sense_count] {
        let a: f64[3] = [s.at.cell.x + s.at.sub[0] / 32768.0, s.at.cell.y + s.at.sub[1] / 32768.0, s.at.cell.z + s.at.sub[2] / 32768.0];
        let b: f64[3] = [s.to.cell.x + s.to.sub[0] / 32768.0, s.to.cell.y + s.to.sub[1] / 32768.0, s.to.cell.z + s.to.sub[2] / 32768.0];
        let o: f64[3] = [m.origin.x, m.origin.y, m.origin.z];
        for i in 0..3 { push_real(m.senses, (a[i] - o[i]) as f32); }
        push_real(m.senses, most(s.reach / 65536.0, 0.001) as f32);
        for i in 0..3 { push_real(m.senses, (b[i] - o[i]) as f32); }
        let long = sqrt((b[0] - a[0]) * (b[0] - a[0]) + (b[1] - a[1]) * (b[1] - a[1]) + (b[2] - a[2]) * (b[2] - a[2]));
        let parts = most(1.0, least(128.0, long * 2.0)) as! i32;
        let what: i32 = match s.what { Heat => 0, Light => 1, Fill => 2, Pressure => 3, Near => 4, Whole => 5 };
        push_whole(m.senses, what | parts << 8);
        var fresh = true;
        if what == 1 && matter_ { fresh = m.lit[j].last == tick;  j += 1; }
        m.asked.push(Asked { tick: tick, id: s.id, what: what, parts: parts, fresh: fresh });
    }
    for i in 0..m.sense_count * 8 { m.senses.push(0); }            // the answers begin at 0
}
fn drop_before(all: Asked[>..]&, tick: i64) {
    if all.len == 0 || all[0].tick >= tick { return; }
    var stay: Asked[>..] = [];
    for a in all { if a.tick >= tick { stay.push(a); } }
    all.clear();
    for a in stay { all.push(a); }
}
// After the last step, or in a tick in which everything rests. Returns the ticket of the answers.
fn senses_run(m: Matter&, push: Push, rests: bool) -> u32 {
    if m.sense_count == 0 { return 0; }
    if m.lit.len > 0 { lights_pick(m, m.now, rests); }
    let others = m.sense_count > m.lit.len;
    if !others && m.lights.len == 0 { return 0; }                  // light sensors only, and none has its turn
    let g .= m.gpu;
    let half = (4 + m.sense_count * 8) as i64;
    gfx::write_buffer(g.links, L_SENSES as u64 * 16, bytes_of(m.senses[..half]));
    gfx::write_buffer(g.links, L_FELT as u64 * 16, bytes_of(m.senses[half..]));
    if m.lights.len > 0 { lights_send(m, m.now); }
    var p = push;
    p.step = 0;
    if others { gfx::run_indirect(g.feel[4], gfx::flat(p), g.work, W_ARGS * 4); }
    p.step = 1;
    if others && m.rests && m.sleeps { gfx::run(g.feel[4], gfx::flat(p), MOST as! u32 / 64); }
    if m.lights.len > 0 { lights_run(m, push); }
    return gfx::read_later(g.links, L_FELT as u64 * 16, m.sense_count as u64 * 32);
}
fn events_begin(m: Matter&, push: Push) {      // before the steps
    if !m.listens { return; }
    gfx::write_buffer(m.gpu.links, L_EVENTS as u64 * 16, bytes_of([0 as u32, 0, 0, 0]));
    gfx::run_indirect(m.gpu.feel[0], gfx::flat(push), m.gpu.work, W_ARGS * 4);
}
fn events_run(m: Matter&, push: Push) -> u32 { // after the last step, while every particle still knows its brick
    if !m.listens { return 0; }
    let g .= m.gpu;
    gfx::run_indirect(g.feel[1], gfx::flat(push), g.work, W_ARGS * 4);
    gfx::barrier();
    gfx::run(g.feel[2], gfx::flat(push), BRICKS as! u32 / 8);
    gfx::barrier();
    gfx::run(g.feel[3], gfx::flat(push), BRICKS as! u32 / 8);
    gfx::barrier();
    return gfx::read_later(g.links, L_EVENTS as u64 * 16, (1 + EVENTS) as u64 * 16);
}
fn mean_of(bytes: const u8[:], at: i64) -> f64 {                   // four parts of 16 bits, over the weight
    let upper = word(bytes, at + 1) as f64 + word(bytes, at + 2) as f64 * 65536.0;
    let lower = word(bytes, at + 3) as f64 + word(bytes, at + 4) as f64 * 65536.0;
    return (upper * 65536.0 + lower) / word(bytes, at);
}
fn senses_read(m: Matter&, tick: i64, bytes: const u8[:]) {        // empty: there is no matter, or nothing was calculated
    var i: i64 = 0;
    var shone: Shone[>..] = [];                // what the light sensors say now
    for a in m.asked {
        if a.tick != tick { continue; }
        var value: f64 = 0.0;
        let much = if bytes.len > 0 { word(bytes, i * 8) } else { 0 };
        if a.what == 1 {
            if a.fresh { if bytes.len > 0 { value = least(much as f64 + word(bytes, i * 8 + 1) as f64 * 256.0, 2147483647.0); } }
            else {
                var at = shone.len;
                if at >= m.shone.len || m.shone[at].id != a.id { at = 0;  while at < m.shone.len && m.shone[at].id != a.id { at += 1; } }
                if at == m.shone.len { i += 1;  continue; }        // it has not had its first turn
                value = m.shone[at].value;
            }
            shone.push(Shone { id: a.id, value: half_up(value) });
        }
        if a.what == 0 { value = if much > 0 { mean_of(bytes, i * 8) } else { m.rules.air_temperature * 256.0 }; }
        if a.what == 2 || a.what == 4 { value = least(much, 65536.0); }
        if a.what == 3 && much > 0 { value = mean_of(bytes, i * 8) - 1073741824.0; }
        if a.what == 5 && bytes.len > 0 {
            var all = true;
            for k in 0..a.parts { all = all && ((word(bytes, i * 8 + k / 32) >> (k % 32) as! u32) & 1) != 0; }
            value = if all { 65536.0 } else { 0.0 };
        }
        m.felt.push(Felt { tick: tick, id: a.id, value: half_up(value) });
        i += 1;
    }
    m.shone.clear();
    for s in shone { m.shone.push(s); }
}
fn events_read(m: Matter&, tick: i64, bytes: const u8[:]) {
    if bytes.len == 0 || word(bytes, 1) > EVENTS as! u32 { return; }
    var some: Happened[>..] = [];
    for i in 1..word(bytes, 1) as i64 + 1 {
        let key = word(bytes, i * 4);  let many = word(bytes, i * 4 + 1);
        let region = (key >> 15) as i64;
        if region >= m.areas.len { continue; }
        let a = m.areas[region].key;
        let h = cell_of_level(a.level);
        let size = h * 16.0;
        let kind = (many & 7) as! i32;
        let count = (many >> 3) as f64;
        var value = count;
        if kind == 0 { value = word(bytes, i * 4 + 2) as f64 / 16.0 * 1000.0 * h * h * h / 8.0 * 60.0; }                 // kg m/s2
        if kind == 1 { var n: f64 = 1.0;  while n * n * n < count { n += 1.0; }  value = n * h * 0.5; }
        some.push(Happened { tick: tick, kind: kind, recipe: word(bytes, i * 4 + 3) & 0xffff, value: value as f32, at: core::CellPos {
            x: whole_below((a.x * 256.0 + (key >> 10 & 31) * 8.0 + 4.0) * size) as! i64, y: whole_below((a.y * 256.0 + (key >> 5 & 31) * 8.0 + 4.0) * size) as! i64,
            z: whole_below((a.z * 256.0 + (key & 31) * 8.0 + 4.0) * size) as! i64 } });
    }
    sort(some) { a, b => comes_first(a, b) };
    for e in some[..least(some.len, EVENTS_OUT) as! i64] { m.happened.push(e); }
}
fn comes_first(a: const Happened&, b: const Happened&) -> bool {
    if a.value != b.value { return a.value > b.value; }
    if a.kind != b.kind { return a.kind < b.kind; }
    if a.at.x != b.at.x { return a.at.x < b.at.x; }
    if a.at.y != b.at.y { return a.at.y < b.at.y; }
    if a.at.z != b.at.z { return a.at.z < b.at.z; }
    return a.recipe < b.recipe;
}
fn late_give(m: Matter&, tick: i64, out: Late&) {                  // what is known of this tick, once
    var felt: Felt[>..] = [];
    for f in m.felt { if f.tick == tick { out.readings.push(Reading { id: f.id, value: f.value }); } else if f.tick > tick { felt.push(f); } }
    m.felt.clear();
    for f in felt { m.felt.push(f); }
    var later: Happened[>..] = [];
    for e in m.happened {
        if e.tick > tick { later.push(e); }
        if e.tick != tick { continue; }
        out.events.push(if e.kind == 0 { Event.Hit { at: e.at, recipe: e.recipe, force: e.value } } else if e.kind == 1 { Event.Broke { at: e.at, recipe: e.recipe, size: e.value } }
            else if e.kind == 2 { Event.Fire { at: e.at, recipe: e.recipe } }
            else { Event.Phase { at: e.at, recipe: e.recipe, was: if e.kind == 3 { 0 } else if e.kind == 6 { 2 } else { 1 }, now: if e.kind == 4 { 0 } else if e.kind == 5 { 2 } else { 1 } } });
    }
    m.happened.clear();
    for e in later { m.happened.push(e); }
}
