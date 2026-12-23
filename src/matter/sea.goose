// src/matter/sea.goose (WS4): the endless sea and its windows. docs/plans/ws4-sea-and-rest.md, shaders/matter/sea.glsl and sea.comp.
// The sea is a formula: it costs nothing and cannot drain. A window is a box of cells in which it is real matter.
import core;
import gfx;
namespace matter;

let WINDOWS: i64 = 8;
let EDGE: f64 = 6.0;                           // so many cells inside an open side the water follows the sea,
let LEADS: f64 = 0.12;                         // at the side itself by this share per step
enum Doing { Opens, Open, Closes }
struct Window {
    level: i32 = 0, lo: i64[3] = [0; 3], size: i32[3] = [0; 3],                       // cells of its level
    sides: u32 = 0,                            // that touch the sea: 1 -x, 2 +x, 4 -z, 8 +z, 16 below
    doing: Doing = Doing.Opens, recipe: u32 = 0,
}

// [session] From the next tick on the sea is matter in this box. Its size: at most 65,536 cells, and 32,768 eighths of a cell full of
// water. Each open side leads over into the sea within 6 cells, so it needs that much room. -1: too small, too large, or too many windows.
fn sea_window(m: Matter&, level: i32, lo: i64[3], size: i32[3], sides: u32) -> i32 {
    let water, ok = find(m, "water");
    var cells: i64 = size[0] as i64 * size[1] * size[2];
    for w in m.windows { cells += w.size[0] as i64 * w.size[1] * w.size[2]; }
    if !ok || m.windows.len >= WINDOWS || cells > WINDOW_CELLS as i64 || narrow(size[0], sides & 3) || narrow(size[2], sides >> 2 & 3) || size[0] > 256 || size[1] > 256 || size[2] > 256 { return -1; }
    m.windows.push(Window { level: level, lo: lo, size: size, sides: sides, recipe: water });
    m.begun = true;
    return m.windows.len as i32 - 1;
}
fn narrow(size: i32, open: u32) -> bool { return size < (if open == 3 { 12 } else if open != 0 { 6 } else { 1 }); }
// [session] The sea takes back all of its water that is in the window. Afterwards the numbers of later windows are one smaller.
fn sea_close(m: Matter&, window: i32) { m.windows[window].doing = Doing.Closes; }

fn window_key(w: const Window&) -> core::RegionKey { return core::RegionKey { x: w.lo[0] >> 8, y: w.lo[1] >> 8, z: w.lo[2] >> 8, level: w.level as i8 }; }
fn sea_need(m: Matter&, tick: i64) {           // the regions around every window exist as long as it does
    for i in 0..m.windows.len {
        let key = window_key(m.windows[i]);
        area_need(m, key, tick + 8);
        area_around(m, key, 0x7ffffff, 0xff, tick + 8);
    }
}
fn swell_follow(m: Matter&) { if m.windows.len > 0 { m.swell = m.swell + (m.rules.sea_waves - m.swell) * 0.01; } }          // grows and calms down within a few seconds
fn sea_write(m: Matter&, tick: i64) {          // what sea.glsl knows of each window
    var out: u32[>..] = [];
    var first: i32 = 0;
    let along = core::exact_cos(m.rules.sea_wave_direction * 0.017453292519943295);
    let across = core::exact_sin(m.rules.sea_wave_direction * 0.017453292519943295);
    for &w in m.windows {
        let h = cell_of_level(w.level);
        let key = window_key(w);
        let steps = steps_of(w.level) as f64;
        out.push(area_find(m, key) as! u32);  out.push((w.level - LOWEST) as u32);
        out.push(w.sides | (if w.doing == Doing.Opens { 256 } else if w.doing == Doing.Closes { 512 } else { 0 }));  out.push(first as u32);
        for a in 0..3 { out.push((w.lo[a] & 255) as u32); }
        out.push(w.recipe);
        for a in 0..3 { out.push(w.size[a] as u32); }
        push_real(out, m.rules.sea_temperature as f32);
        let fine = h * 16.0;                   // its cell in cells of level 0
        push_real(out, (w.lo[0] * fine - m.origin.x) as f32);  push_real(out, (w.lo[1] * fine - m.origin.y) as f32);  push_real(out, (w.lo[2] * fine - m.origin.z) as f32);
        push_real(out, (1.0 / fine) as f32);
        // Airy: a wave of this length on water of this depth runs with w^2 = g k tanh(k depth)
        let line = m.rules.sea_level / h - w.lo[1];                // cells above the corner
        let deep = most(line, 1.0);
        let k = 6.283185307179586 / (m.rules.sea_wave_length / h);                    // radians per cell
        let e = core::exact_exp(-2.0 * k * deep);
        let tanh = (1.0 - e) / (1.0 + e);
        let turns = sqrt(m.rules.gravity * k / h * tanh) / 6.283185307179586;         // per second
        let high = m.swell * 0.5 / h;
        let speed = high * turns * 6.283185307179586 / (60.0 * steps);                // cells per step
        push_real(out, line as f32);  push_real(out, (if m.swell > 0.0005 { high } else { 0.0 }) as f32);  push_real(out, k as f32);  push_real(out, deep as f32);
        let across_x = along * k / 6.283185307179586;
        let across_z = across * k / 6.283185307179586;
        let phase = w.lo[0] * across_x + w.lo[2] * across_z - turns * tick / 60.0;
        push_real(out, across_x as f32);  push_real(out, across_z as f32);  push_real(out, (phase - whole_below(phase)) as f32);  push_real(out, (-turns / (60.0 * steps)) as f32);
        push_real(out, (speed / tanh * along) as f32);  push_real(out, (speed / tanh * across) as f32);  push_real(out, speed as f32);  push_real(out, (1.0 / (1.0 + e)) as f32);
        push_real(out, (1.0 / most(1.0 - e, 0.000001)) as f32);  push_real(out, EDGE as f32);  push_real(out, LEADS as f32);  push_real(out, (4.0 * weight_of(w.level, m.rules.gravity)) as f32);
        first += w.size[0] * w.size[1] * w.size[2];
    }
    gfx::write_buffer(m.gpu.rules, R_SEA as u64 * 16, bytes_of(out));
}
fn whole_below(x: f64) -> f64 { let i = x as! i64;  return if (i as f64) > x { i as f64 - 1.0 } else { i as f64 }; }
// How many cells lie in `layers` layers along the open sides, outside or inside: sea.comp, edge_cell.
fn sea_edge(w: const Window&, layers: i32, outside: bool) -> i32 {
    let more: i32 = if outside { 4 } else { 0 };
    var n: i32 = 0;
    for s in 0..2 { if ((w.sides >> (s as u32)) & 1) != 0 { n += layers * (w.size[2] + more) * w.size[1]; } }
    for s in 2..4 { if ((w.sides >> (s as u32)) & 1) != 0 { n += layers * w.size[0] * w.size[1]; } }
    if (w.sides & 16) != 0 { n += layers * (w.size[2] + more) * (w.size[0] + more); }
    return n;
}
fn sea_beside(m: Matter&, push: Push, step: i32) {                 // the sea outside the open sides, for one step
    var p = push;
    p.step = step;
    for i in 0..m.windows.len {
        let w .= m.windows[i];
        if step % (6 / steps_of(w.level)) != 0 { continue; }
        p.flag = (push.flag & 255) | (i as i32) << 8;
        gfx::run(m.gpu.sea[0], gfx::flat(p), groups_of(sea_edge(w, 2, true)));
    }
}
fn sea_measure(m: Matter&, push: Push) {       // what the edges hold too much or too little: so fast the water runs out or in there
    var p = push;
    for i in 0..m.windows.len {
        let w .= m.windows[i];
        if w.doing != Doing.Open || (w.sides & 15) == 0 { continue; }
        p.flag = (push.flag & 255) | (i as i32) << 8;
        gfx::run(m.gpu.sea[2], gfx::flat(p), groups_of(sea_edge(w, EDGE as! i32, false)));
    }
}
fn sea_fill(m: Matter&, push: Push) {          // what is missing at the edges; and windows that opened or closed in this tick
    if m.windows.len == 0 { return; }
    var p = push;
    for i in 0..m.windows.len {
        let w .= m.windows[i];
        p.flag = (push.flag & 255) | (i as i32) << 8;
        if w.doing == Doing.Closes { continue; }
        gfx::run(m.gpu.sea[1], gfx::flat(p), groups_of(if w.doing == Doing.Opens { w.size[0] * w.size[1] * w.size[2] } else { sea_edge(w, 1, false) }));
    }
    gfx::barrier();
    for i in 0..m.windows.len { if m.windows[i].doing == Doing.Opens { m.windows[i].doing = Doing.Open; } }
    var stay: Window[>..] = [];
    for w in m.windows { if w.doing != Doing.Closes { stay.push(w); } }
    m.windows.clear();
    for w in stay { m.windows.push(w); }
}
// What the sea gave to windows of this level and what it took back, in units of mass (65,536 for an eighth of a cell full of water). Waits.
fn sea_account(m: Matter&, level: i32) -> i64, i64 {
    var bytes: u8[>..] = [];
    assert(gfx::read(gfx::read_later(m.gpu.work, (W_SEA + (level - LOWEST) * 4) as u64 * 4, 16), bytes, true));
    return word(bytes, 0) as i64 | (word(bytes, 1) as i64) << 32, word(bytes, 2) as i64 | (word(bytes, 3) as i64) << 32;
}
