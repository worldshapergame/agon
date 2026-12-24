// src/matter/light.goose (WS4): how bright it is somewhere, for sensors. shaders/matter/light.comp.
// Never taken from the picture: pictures differ between devices, and what a sensor says must be the same everywhere (docs/ARCHITECTURE.md §4.5).
//
// A reading is in 1/256 lux: what falls on a surface that faces the light, added up over
//   the sun       if neither ground nor matter is before it. It follows the rules day_length and day_start
//   the sky       the part of it that can be seen from there
//   what glows    from 750 K on: lava, embers, flames, hot iron; as bright as its warmth says, if nothing is before it
//   lamps         that somebody has set with lamp_set, the six that bring the most to this sensor, if nothing is before them
//   surfaces      what they send back of all this: ground and matter, once, as much as their color is bright. Like the sky it counts as on a surface
//                 that lies flat and faces up: walls and ceilings light a sensor, the floor below it does not
// Glass, water, ice, whatever is see-through (materials.goose, lets_light) and gas let light through. What is nearer to the sensor than its `reach` belongs to the sensor and is not seen.
//
// This is a lot of work for each sensor, so they take turns: in one tick one sensor is calculated, with more than 32 of them two, with more than 64 three,
// never more than four. Each has its turn every 16 ticks (0.27 s), or as soon as all the others have had theirs: 32 sensors every 32 ticks, 1,024 every 256.
// Sooner, 4 ticks after its last turn: a sensor that was moved, all of them when a lamp changes or the sun has gone on by a degree.
// Between its turns a sensor says what it said last. Before its first turn it says nothing: then `late` has no reading for it.
// Who waits longest is next, then the smaller id. So every device calculates the same sensors in the same tick.
// If everything rests and neither lamp, sun nor sensor changed, the answer cannot have changed either, and nothing is calculated.
import binary;
import core;
import gfx;
namespace matter;

let AT_ONCE: i32 = 4;                          // light sensors that are calculated in one tick, at most
let L_SKY: i32 = L_EVENTS + 1025 + 2048 * 8 + MOST;                // in link[]: layout.glsl
let L_GLOW: i32 = L_SKY + 2;
let L_LOOKS: i32 = L_GLOW + AT_ONCE;
let L_MAP: i32 = L_LOOKS + 1024;
let L_TOLD: i32 = L_MAP + AT_ONCE * 96;        // probe.goose
let LAMPS: i32 = 7;                            // per sensor: six lamps, and the brightest thing that glows (light.comp finds it)
let TURN: i64 = 16;                            // ticks from one turn of a sensor to the next
let TURN_SOON: i64 = 4;                        // and if it was moved, a lamp has changed or the sun has gone on
let NEVER: i64 = -1000000;
let L_LAMPS: i32 = L_TOLD + 1 + 2 * MOST;
let L_WORDS: i32 = L_LAMPS + AT_ONCE * (LAMPS * 4 + 96 * 6 + (LAMPS + 2) * 128);
let LAMPS_MOST: i64 = 4096;
let NOON: f64 = 60.0;                          // degrees above the horizon at noon

// Where the sun stands in a tick: a unit vector towards it. It rises in +x, is highest in the direction of +z and sets in -x.
// The picture and everything else should ask here, so that shadow and sensor agree.
fn sun_way(m: const Matter&, tick: i64) -> f64[3] {
    var day: f64 = m.rules.day_start;
    if m.rules.day_length > 0.0 { day += tick / 60.0 / m.rules.day_length; }
    day = day - whole_below(day);
    let turn = 6.283185307179586 * (day - 0.25);
    let high = 0.017453292519943295 * NOON;
    let up = core::exact_sin(turn);
    return [core::exact_cos(turn), up * core::exact_sin(high), up * core::exact_cos(high)];
}
// What comes from the sun on a surface that faces it, and from the whole clear sky on one that lies flat, in lux. The sun: 127,500 above the air,
// of which every thickness of air lets 81 % through; the sky: 800 + 15,500 x root of the height (both from the handbook of the lighting engineers, IES).
fn daylight(height: f64) -> f64, f64 {         // height: sine of the angle above the horizon
    if height <= 0.0 { return 0.0, 800.0 * core::exact_exp(53.0 * height); }           // dusk: 3 lux when the sun is 6 degrees down
    return 127500.0 * core::exact_exp(-0.21 / (height + 0.0045)), 800.0 + 15500.0 * sqrt(height);
}
// A lamp shines from the tick on in which it was set, until it is removed. It is part of the world: set it on every device in the same tick, before `step`.
struct Lamp {
    id: u32 = 0, at: core::FinePos = core::FinePos { .. }, lumens: f32 = 0.0,          // all the light that it gives off
    way: f32[3] = [0.0, -1.0, 0.0], wide: f32 = 360.0,           // where it shines to, and how wide its cone opens, in degrees. 360: to all sides
    reach: i32 = 0,                                              // what is nearer than this is the lamp itself and casts no shadow (cells, 16+16 bits)
}
fn lamp_set(m: Matter&, l: Lamp) {      // [session] a new one, or another value for the one with this id
    var i: i64 = 0;
    while i < m.lamps.len && m.lamps[i].id < l.id { i += 1; }
    if i < m.lamps.len && m.lamps[i].id == l.id { if !same_lamp(m.lamps[i], l) { m.lamps[i] = l;  lights_soon(m); }  return; }
    if m.lamps.len >= LAMPS_MOST { return; }
    lights_soon(m);
    m.lamps.push(l);
    var k = m.lamps.len - 1;
    while k > i { m.lamps[k] = m.lamps[k - 1];  k -= 1; }
    m.lamps[i] = l;
}
fn lamp_remove(m: Matter&, id: u32) {          // [session]
    var stay: Lamp[>..] = [];
    for &l in m.lamps { if l.id != id { stay.push(l); } }
    if stay.len == m.lamps.len { return; }
    m.lamps.clear();
    for &l in stay { m.lamps.push(l); }
    lights_soon(m);
}
fn same_place(a: const core::FinePos&, b: const core::FinePos&) -> bool {
    return a.cell.x == b.cell.x && a.cell.y == b.cell.y && a.cell.z == b.cell.z && a.sub[0] == b.sub[0] && a.sub[1] == b.sub[1] && a.sub[2] == b.sub[2];
}
fn same_lamp(a: const Lamp&, b: const Lamp&) -> bool {
    return same_place(a.at, b.at) && a.lumens == b.lumens && a.way[0] == b.way[0] && a.way[1] == b.way[1] && a.way[2] == b.way[2] && a.wide == b.wide && a.reach == b.reach;
}

// ── Whose turn it is ────────────────────────────────────────────────────────────────────
struct Lit {                                   // a light sensor of this tick
    id: u32 = 0, at: core::FinePos = core::FinePos { .. }, reach: i32 = 0,
    last: i64 = NEVER, soon: bool = true, sun: f64[3] = [0.0; 3],                      // its last turn, is it due before its time, where the sun stood then
    done: i64 = NEVER,                         // the tick in which this chip really calculated it for the last time, as it is now. Nothing that counts may depend on it
}
struct Shone { id: u32 = 0, value: i32 = 0 }   // what a sensor said last
fn lights_soon(m: Matter&) { for &l in m.lit { l.soon = true;  l.done = NEVER; } }
fn lights_turn(m: Matter&, tick: i64, all: const Sense[:]) {
    var now: Lit[>..] = [];
    for &s in all {
        if s.what != Sensing.Light { continue; }
        var l = Lit { id: s.id, at: s.at, reach: s.reach };
        let at = lit_of(m, s.id, now.len);
        if at >= 0 {
            let was .= m.lit[at];
            let same = was.reach == s.reach && same_place(was.at, s.at);
            l.last = was.last;  l.sun = was.sun;  l.soon = was.soon || !same;  l.done = if same { was.done } else { NEVER };
        }
        now.push(l);
    }
    m.lit.clear();
    for &l in now { m.lit.push(l); }
    if now.len == 0 { return; }
    let sun = sun_way(m, tick);
    for n in 0..least(AT_ONCE, (now.len + 31) / 32) as! i64 {
        var next: i64 = -1;
        for &l, i in m.lit {
            let wait = tick - l.last;
            if wait < TURN_SOON || (wait < TURN && !l.soon && l.sun[0] * sun[0] + l.sun[1] * sun[1] + l.sun[2] * sun[2] > 0.99985) { continue; }      // a degree
            if next < 0 || l.last < m.lit[next].last || (l.last == m.lit[next].last && l.id < m.lit[next].id) { next = i; }
        }
        if next < 0 { return; }
        let l .= m.lit[next];
        l.last = tick;  l.soon = false;  l.sun = sun;
    }
}
fn lit_of(m: const Matter&, id: u32, guess: i64) -> i64 {          // the list is nearly always the same as in the tick before
    if guess < m.lit.len && m.lit[guess].id == id { return guess; }
    for &l, i in m.lit { if l.id == id { return i; } }
    return -1;
}
// Those whose turn it is, without those of which this chip already knows that the answer is the same as before.
fn lights_pick(m: Matter&, tick: i64, rests: bool) {
    let way = sun_way(m, tick);
    let sun, sky = daylight(way[1]);
    let by: f64[>..] = [way[0], way[1], way[2], sun, sky, m.origin.x, m.origin.y, m.origin.z];
    if !rests || by != m.lit_by { m.lit_since = if rests { tick } else { tick + 1 };  m.lit_by = copy(by); }
    m.lights.clear();
    var row: i32 = 0;  var j: i64 = 0;
    for &a in m.asked {
        if a.tick != tick { continue; }
        if a.what == 1 {
            let l .= m.lit[j];
            j += 1;
            if a.fresh && l.done >= m.lit_since { a.fresh = false; }
            if a.fresh { l.done = tick;  m.lights.push(row);  m.light_runs += 1; }
        }
        row += 1;
    }
}
// How bright a surface of this color is: the share of light that it sends back. The numbers of a color are not light itself; the curve is that of screens (sRGB).
fn sends_back(color: const u8[4]&) -> f64 {
    let much: f64[3] = [0.2126, 0.7152, 0.0722];
    var all: f64 = 0.0;
    for a in 0..3 { let x = color[a] / 255.0;  all += much[a] * x * (x * (x * 0.305306011 + 0.682171111) + 0.012522878); }
    return all;
}
struct Shines { lamp: i64 = -1, much: f64 = 0.0 }
fn lamps_send(m: Matter&) {                    // for each light sensor the lamps that bring the most to its place, and what they bring if nothing is before them
    var w: u32[>..] = [];
    for i in m.lights {
        var best: Shines[6] = [Shines { .. }; 6];
        let at = 4 + i as i64 * 8;
        let p: f64[3] = [binary::f32_of_bits(m.senses[at]), binary::f32_of_bits(m.senses[at + 1]), binary::f32_of_bits(m.senses[at + 2])];
        for k in 0..m.lamps.len {
            let l .= m.lamps[k];
            if l.lumens <= 0.0 { continue; }
            let d = lamp_from(m, l, p);
            var one = Shines { lamp: k, much: lamp_candela(l) * 256.0 / most(d[0] * d[0] + d[1] * d[1] + d[2] * d[2], 0.01) };
            if one.much < 0.00390625 { continue; }
            for &b in best { if one.much > b.much { let was = b;  b = one;  one = was; } }     // equally strong: the smaller id stays before
        }
        for b in best {
            if b.lamp < 0 { for k in 0..16 { w.push(0); }  continue; }
            let l .= m.lamps[b.lamp];
            let d = lamp_from(m, l, p);
            let far = sqrt(most(d[0] * d[0] + d[1] * d[1] + d[2] * d[2], 0.0001));
            let long = sqrt(l.way[0] as f64 * l.way[0] + l.way[1] as f64 * l.way[1] + l.way[2] as f64 * l.way[2]);
            let edge = cone_of(l);
            var along: f64 = 0.0;
            for a in 0..3 { push_real(w, (p[a] + d[a]) as f32);  if long > 0.0 { along -= d[a] / far * l.way[a] / long; } }
            push_real(w, (lamp_candela(l) * 256.0) as f32);                            // lux from one cell away
            for a in 0..3 { push_real(w, (if long > 0.0 { l.way[a] / long } else { 0.0 }) as f32); }
            push_real(w, edge as f32);
            for a in 0..3 { push_real(w, (d[a] / far) as f32); }
            push_real(w, (far - l.reach / 65536.0) as f32);
            push_real(w, (if edge > -1.0 && along < edge { 0.0 } else { b.much }) as f32);
            push_real(w, (l.reach / 65536.0) as f32);  w.push(1);  w.push(0);
        }
        for k in 0..16 { w.push(0); }
    }
    if w.len > 0 { gfx::write_buffer(m.gpu.links, L_LAMPS as u64 * 16, bytes_of(w)); }
}
fn lamp_from(m: const Matter&, l: const Lamp&, p: const f64[3]&) -> f64[3] {           // from the sensor to the lamp, in cells
    return [l.at.cell.x + l.at.sub[0] / 32768.0 - m.origin.x - p[0], l.at.cell.y + l.at.sub[1] / 32768.0 - m.origin.y - p[1], l.at.cell.z + l.at.sub[2] / 32768.0 - m.origin.z - p[2]];
}
fn cone_of(l: const Lamp&) -> f64 { return if l.wide >= 360.0 { -1.0 } else { core::exact_cos(most(l.wide, 1.0) * 0.008726646259971648) }; }
fn lamp_candela(l: const Lamp&) -> f64 { return l.lumens / (6.283185307179586 * (1.0 - cone_of(l))); }

fn lights_send(m: Matter&, tick: i64) {        // before the passes of a tick with light sensors
    let way = sun_way(m, tick);
    let sun, sky = daylight(way[1]);
    var w: u32[>..] = [];
    for a in 0..3 { push_real(w, way[a] as f32); }
    push_real(w, sun as f32);  push_real(w, sky as f32);
    w.push(m.lights.len as! u32);  w.push(0);  w.push(0);
    for i in m.lights { w.push(i as! u32);  w.push(0);  w.push(0);  w.push(0); }
    gfx::write_buffer(m.gpu.links, L_SKY as u64 * 16, bytes_of(w));
    w.clear();
    for r in m.recipes { w.push(half_up(least(1.0, r.emissivity) * 65535.0) as! u32 | (if lets_light(r) { 65536 } else { 0 }) | half_up(sends_back(r.color) * 4095.0) as! u32 << 17); }
    while w.len % 4 != 0 { w.push(0); }
    if w.len > 0 { gfx::write_buffer(m.gpu.links, L_LOOKS as u64 * 16, bytes_of(w[..least(w.len, 4096) as! i64])); }
    lamps_send(m);
}
fn lights_run(m: Matter&, push: Push) {        // the answers of the other sensors are being added up; these get theirs in the same rows
    let g .= m.gpu;
    let ways = groups_of(m.lights.len as! i32 * 96);
    var p = push;
    p.step = 0;
    gfx::run(g.light[0], gfx::flat(p), ways);
    gfx::barrier();
    for k in 1..3 {
        p.step = 0;
        gfx::run_indirect(g.light[k], gfx::flat(p), g.work, W_ARGS * 4);
        p.step = 1;
        if m.rests && m.sleeps { gfx::run(g.light[k], gfx::flat(p), MOST as! u32 / 64); }
        gfx::barrier();
    }
    p.step = 0;
    gfx::run(g.light[3], gfx::flat(p), ways);
    gfx::barrier();
    gfx::run_indirect(g.light[4], gfx::flat(p), g.work, W_ARGS * 4);
    p.step = 1;
    if m.rests && m.sleeps { gfx::run(g.light[4], gfx::flat(p), MOST as! u32 / 64); }
    gfx::barrier();
    p.step = 0;
    gfx::run(g.light[5], gfx::flat(p), ways);
    gfx::barrier();
}
