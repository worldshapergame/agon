// src/matter/light.goose (WS4): how bright it is somewhere, for sensors. shaders/matter/light.comp.
// Never taken from the picture: pictures differ between devices, and what a sensor says must be the same everywhere (docs/ARCHITECTURE.md §4.5).
//
// A reading is in 1/256 lux: what falls on a surface that faces the light, added up over
//   the sun       if neither ground nor matter is before it. It follows the rules day_length and day_start
//   the sky       the part of it that can be seen from there
//   what glows    from 750 K on: lava, embers, flames, hot iron; as bright as its warmth says, if nothing is before it
// Not in it: light that comes back from surfaces, and lamps (parts of WS5 are not matter). Glass, water, ice (tag "clear") and gas let light through.
// What is nearer to the sensor than its `reach` belongs to the sensor and is not seen.
import core;
import gfx;
namespace matter;

let L_SKY: i32 = L_EVENTS + 1025 + 2048 * 8 + MOST;                // in link[]: layout.glsl
let L_GLOW: i32 = L_SKY + 2;
let L_LOOKS: i32 = L_GLOW + 1024;
let L_MAP: i32 = L_LOOKS + 1024;
let L_TOLD: i32 = L_MAP + 1024 * 96;           // probe.goose
let L_WORDS: i32 = L_TOLD + 1 + 2 * MOST;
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
    for r in m.recipes { w.push(half_up(least(1.0, r.emissivity) * 65535.0) as! u32 | (if has_tag(r, "clear") { 65536 } else { 0 })); }
    while w.len % 4 != 0 { w.push(0); }
    if w.len > 0 { gfx::write_buffer(m.gpu.links, L_LOOKS as u64 * 16, bytes_of(w[..least(w.len, 4096) as! i64])); }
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
}
