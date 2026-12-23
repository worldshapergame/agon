// src/player/controls.goose (WS8): keys, mouse and fingers in Play mode become a wish: docs/UI_SPEC.md §9.
import std;
import vec;
import core;
import host;
import ui;
namespace player;

let RIM: f32 = 56.0;                    // points from the middle of the stick to its rim
let MOUSE_TURN = 0.0022;                // radians per point of the mouse
struct Finger { id: i32 = -1, from_x: f32 = 0.0, from_y: f32 = 0.0, x: f32 = 0.0, y: f32 = 0.0, since: f64 = 0.0, far: bool = false }
struct Hands {                          // what is held down now
    w: bool = false, a: bool = false, s: bool = false, d: bool = false, space: bool = false, ctrl: bool = false, shift: bool = false,
    stick: Finger = Finger { .. }, look: Finger = Finger { .. }, runs: bool = false, tapped: f64 = -10.0,        // the last short tap on the right side
    mouse_x: f32 = 0.0, mouse_y: f32 = 0.0, has_mouse: bool = false, caught: bool = false, let_go: bool = false,
    time: f64 = 0.0,
}

fn fingers(p: Player&, u: const ui::Ui&) { for i: i32 in 0..16 { p.theirs[i] = ui::taken(u, i); } }       // before `frame`: the UI has these fingers
fn let_go(p: Player&) { p.hands = Hands { runs: p.hands.runs, time: p.hands.time, caught: p.hands.caught, let_go: p.hands.let_go, .. }; }       // nothing is held any more

fn turn_by(p: Player&, x: f64, y: f64) {                                      // to the right, down
    p.yaw -= x;
    if p.yaw > 3.141592653589793 { p.yaw -= 6.283185307179586; } else if p.yaw < -3.141592653589793 { p.yaw += 6.283185307179586; }
    p.pitch = clamp(p.pitch - y, -1.55, 1.55);
}
// The events of one frame. Turns the head at once and says where the player wants to go.
fn wish_of(p: Player&, events: const host::Event[:], fov: f64, dt: f64) -> Wish {
    let h .= p.hands;
    h.time += dt;
    let screen = host::screen();
    let wide = if screen.w > 0.0 { screen.w } else { 1280.0 as f32 };
    let per_point = fov / (if screen.h > 0.0 { screen.h } else { 720.0 as f32 });       // what is under the finger stays under it
    var jump = false;
    for &e in events {
        match e {
            Key k => {
                if k.name == "w" || k.name == "up" { h.w = k.down; }
                if k.name == "s" || k.name == "down" { h.s = k.down; }
                if k.name == "a" || k.name == "left" { h.a = k.down; }
                if k.name == "d" || k.name == "right" { h.d = k.down; }
                if k.name == "space" { h.space = k.down;  jump = jump || k.down; }
                if k.name == "ctrl" { h.ctrl = k.down; }
                if k.name == "shift" { h.shift = k.down; }
                if k.name == "v" && k.down && !k.repeat { p.flying = !p.flying; }
                if k.name == "esc" && k.down { h.let_go = true; }
            },
            Mouse m => {
                if h.caught && h.has_mouse { turn_by(p, (m.x - h.mouse_x) * MOUSE_TURN, (m.y - h.mouse_y) * MOUSE_TURN); }
                h.mouse_x = m.x;  h.mouse_y = m.y;  h.has_mouse = true;
            },
            PointerDown t => {
                if t.p.tool == host::MOUSE { h.let_go = false;  continue; }
                if t.p.id >= 0 && t.p.id < 16 && p.theirs[t.p.id] { continue; }
                let f = Finger { id: t.p.id, from_x: t.p.x, from_y: t.p.y, x: t.p.x, y: t.p.y, since: h.time, .. };
                if t.p.x < wide * 0.45 { if h.stick.id < 0 { h.stick = f; }  continue; }
                if h.look.id >= 0 { continue; }
                h.look = f;
                if h.time - h.tapped < 0.3 { jump = true;  h.tapped = -10.0; }
            },
            PointerMove t => {
                if t.p.id == h.stick.id { h.stick.x = t.p.x;  h.stick.y = t.p.y; }
                if t.p.id != h.look.id { continue; }
                turn_by(p, (t.p.x - h.look.x) * per_point, (t.p.y - h.look.y) * per_point);
                h.look.x = t.p.x;  h.look.y = t.p.y;
                if abs(t.p.x - h.look.from_x) + abs(t.p.y - h.look.from_y) > 12.0 { h.look.far = true; }
            },
            PointerUp t => {
                if t.p.id == h.stick.id {
                    let x = h.stick.x - h.stick.from_x;  let y = h.stick.y - h.stick.from_y;
                    if !t.cancelled && y < 0.0 && sqrt(x * x + y * y) >= RIM { h.runs = !h.runs; }
                    h.stick = Finger { .. };
                }
                if t.p.id == h.look.id {
                    if !t.cancelled && !h.look.far && h.time - h.look.since < 0.25 { h.tapped = h.time; }
                    h.look = Finger { .. };
                }
            },
            Focus f => { if !f.focused { let_go(p); } },
            _ => {},
        }
    }
    var w = Wish { side: (if h.d { 1.0 } else { 0.0 }) - (if h.a { 1.0 } else { 0.0 }), ahead: (if h.w { 1.0 } else { 0.0 }) - (if h.s { 1.0 } else { 0.0 }), run: h.shift, sneak: h.ctrl, .. };
    w.up = (if h.space || p.jumps { 1.0 } else { 0.0 }) - (if h.ctrl { 1.0 } else { 0.0 });
    w.jump = jump || h.space || p.jumps;
    if h.stick.id >= 0 {
        let x = h.stick.x - h.stick.from_x;  let y = h.stick.y - h.stick.from_y;
        let far = sqrt(x * x + y * y);
        if far > 8.0 {
            let k = min((far - 8.0) / (RIM - 8.0), 1.0) / far;
            let ahead = -y * k;
            w.side += x * k;
            w.ahead += if p.flying { ahead * cos(p.pitch) } else { ahead * 1.0 };        // fingers fly where they look, for they have no key to sink
            if p.flying { w.up += ahead * sin(p.pitch); }
        }
        w.run = w.run || h.runs;
        w.sneak = w.sneak || y > RIM + 32.0;
    }
    return w;
}
// PC: the mouse belongs to the game while one plays; Esc frees it, a click catches it again.
fn mind_the_mouse(p: Player&) {
    let wants = p.playing && host::is_pc() && !p.hands.let_go;
    if wants == p.hands.caught { return; }
    p.hands.caught = wants;
    p.hands.has_mouse = false;
    host::catch_mouse(wants);
}
