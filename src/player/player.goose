// src/player/player.goose (WS8): the own body in every frame, its eyes, and what the others are told. Contract: docs/ARCHITECTURE.md §10.12.
// Plan: docs/plans/ws8-player.md. Moving: walk.goose; keys and fingers: controls.goose.
import std;
import vec;
import core;
import data;
import host;
import session;
import ui;
import world;
import .walk;
import .controls;
namespace player;

let STANDS: u8 = 0;   let WALKS: u8 = 1;   let RUNS: u8 = 2;   let SNEAKS: u8 = 3;   let IN_THE_AIR: u8 = 4;   let CLIMBS: u8 = 5;   let FLIES: u8 = 6;   let BUILDS: u8 = 7;       // Pose.stance

root struct Player {
    flying: bool = false,
    playing: bool = false,                                                   // Play mode: the body walks and the camera is its eyes. Else the camera of Build mode is the head
    jumps: bool = false,                                                     // the jump button of the UI is held
    yaw: f64 = 0.0, pitch: f64 = 0.0,                                        // radians; yaw 0 looks along -z, positive is to the left; pitch up
    body: Walker = Walker { .. }, eye: f64 = 1.65,                           // eye: metres above the feet, smooth when one sneaks
    hands: Hands = Hands { .. }, theirs: bool[16] = [false; 16],
    placed: i64 = -1, who: u8 = 255,                                         // the last time the world put this player somewhere
    since: f64 = 1.0, said: bool = false, said_at: core::FinePos = core::FinePos { .. }, said_look: i16[2] = [0; 2], said_stance: u8 = 0,       // the newest Pose
}

fn reload(p: Player&, d: const data::Store&) {}                               // the rules are read every frame, from the session: a running world may change them
fn moves_of(s: const session::Session&) -> Moves {
    fn r(s: const session::Session&, name: const u8[:]) -> f64 { return session::rule(s, name); }
    return Moves {
        walk: r(s, "walk_speed"), run: r(s, "run_speed"), sneak: r(s, "sneak_speed"), climb: r(s, "climb_speed"), fly: r(s, "fly_speed"), boost: max(r(s, "fly_boost"), 1.0),
        jump: r(s, "jump_height"), step: r(s, "step_height"), slope: clamp(r(s, "slope"), 0.0, 89.0), climbs: r(s, "climbs") > 0.0, gravity: r(s, "gravity"),
        height: max(r(s, "height"), 0.1), width: r(s, "width"), eyes: r(s, "eyes"), low: max(r(s, "sneak_height"), 0.1),
    };
}
fn frame(p: Player&, s: session::Session&, w: const world::World&, view: core::View&, events: const host::Event[:],
         dt: f32) {                                                          // moves at once, submits Pose
    let wish = if p.playing { wish_of(p, events, view.fov_y_rad, dt) } else { Wish { .. } };
    mind_the_mouse(p);
    if !s.ready { p.placed = -1;  return; }
    let me = session::person(s, s.me);
    if !me { return; }
    let m = moves_of(s);
    if me.placed != p.placed || s.me.slot != p.who {                         // a new world, or world code has put this player somewhere
        p.placed = me.placed;  p.who = s.me.slot;
        put(p.body, me.at);
        p.yaw = me.look[0] * 0.00009587379924285257;  p.pitch = me.look[1] * 0.00009587379924285257;
        p.said = false;
        p.eye = m.eyes;
        look_out(p, view);                                                  // in Build mode, too: else the body would go back to where the camera still is, perhaps inside of a hill
    }
    let may_fly = session::has(s, s.me, session::FLY);
    if s.visits < 16 {
        let to = core::PlayerId { slot: s.visits };
        s.visits = 255;
        if session::may_visit(s, to) { go_to(p, s, w, m, view, to); }
    }
    if !p.playing {
        let_go(p);
        if may_fly { stand_at_the_camera(p, m, view); }
        tell(p, s, BUILDS, dt);
        return;
    }
    if !may_fly { p.flying = false; }
    move(p.body, w, m, wish, p.yaw, p.flying, min(dt, 0.1));
    let eyes = if p.body.low { max(m.eyes - m.height + tall(p.body, m), 0.1) } else { m.eyes };
    p.eye += (eyes - p.eye) * ease(dt, 0.06);
    look_out(p, view);
    tell(p, s, stance_of(p, m), dt);
}
// Two metres beside somebody, where there is room and no wall between: behind them if possible, so that one sees what they see. Else exactly where they are.
fn go_to(p: Player&, s: const session::Session&, w: const world::World&, m: const Moves&, view: core::View&, who: core::PlayerId) {
    let x = session::person(s, who);
    if !x { return; }
    let theirs = x.look[0] * 0.00009587379924285257;
    var yaw = theirs;
    var found = false;
    for turn in [0.0, 0.785, -0.785, 1.571, -1.571, 2.356, -2.356, 3.1416] {
        yaw = theirs + turn;                                                // I look at them, and stand on the other side
        let away = Way { x: sin(yaw), z: cos(yaw), .. };
        put(p.body, x.at);
        let from = p.body.at;
        var clear = true;
        for k in 2..5 { if free(p.body, w, plus(plus(from, times(away, k * 0.5)), Way { y: m.eyes * 0.7, .. })) < 0.2 { clear = false;  break; } }        // nearer than a metre is their own body
        if !clear { continue; }
        p.body.at = plus(from, times(away, 2.0));
        if fits(p.body, w, m, m.height) { found = true;  break; }
    }
    if !found { put(p.body, x.at);  yaw = theirs; }
    p.yaw = yaw;  p.pitch = 0.0;  p.eye = m.eyes;  p.said = false;
    p.flying = x.stance == FLIES || x.stance == BUILDS;                     // they may be high in the air
    look_out(p, view);
}
fn stand_at_the_camera(p: Player&, m: const Moves&, view: const core::View&) {
    put(p.body, core::cell_of(view.position, view.anchor));
    p.body.at.y -= m.eyes;
    p.eye = m.eyes;
    p.yaw = atan2(-view.forward.x as f64, -view.forward.z as f64);
    p.pitch = asin(clamp(view.forward.y as f64, -1.0, 1.0));
}
fn look_out(p: Player&, view: core::View&) {
    let b .= p.body;
    let eye = place(b, Way { x: b.at.x, y: b.at.y + p.eye - b.lift, z: b.at.z });
    view.position = core::metres(eye, view.anchor);
    if max(max(abs(view.position.x), abs(view.position.y)), abs(view.position.z)) > 1000.0 { view.anchor = eye.cell;  view.position = core::metres(eye, view.anchor); }
    view.forward = float3 { (-sin(p.yaw) * cos(p.pitch)) as f32, sin(p.pitch) as f32, (-cos(p.yaw) * cos(p.pitch)) as f32 };
    view.up = float3 { 0.0, 1.0, 0.0 };
}
fn stance_of(p: const Player&, m: const Moves&) -> u8 {
    let b .= p.body;
    if p.flying { return FLIES; }
    if b.climbs { return CLIMBS; }
    if !b.ground && b.air > PAST_EDGE { return IN_THE_AIR; }
    if b.low { return SNEAKS; }
    let v = long(flat(b.speed));
    return if v < 0.1 { STANDS } else if v < (m.walk + m.run) * 0.5 { WALKS } else { RUNS };
}
// 30 times per second, if it is another one. Rounded so that the short forms of the order lists fit: 1/256 cell and 1/4096 turn.
fn rounded_place(b: const Walker&) -> core::FinePos {
    fn one(v: f64) -> i64, i16 { let all = floor(v / CELL * 256.0 + 0.5) as! i64;  return all >> 8, ((all & 255) * 128) as! i16; }
    let x, sx = one(b.at.x);  let y, sy = one(b.at.y);  let z, sz = one(b.at.z);
    return core::FinePos { cell: core::CellPos { x: b.base.x + x, y: b.base.y + y, z: b.base.z + z }, sub: [sx, sy, sz] };
}
fn rounded_look(angle: f64) -> i16 { return ((floor(angle / 6.283185307179586 * 4096.0 + 0.5) as! i64) << 4) as! i16; }
fn tell(p: Player&, s: session::Session&, stance: u8, dt: f32) {
    p.since += dt;
    if p.since < 0.0293 { return; }                                         // a thirtieth of a second, less what a frame may be early
    p.since = clamp(p.since - 0.03333333333333333, -0.004, 0.016);
    let at = rounded_place(p.body);
    let look: i16[2] = [rounded_look(p.yaw), rounded_look(p.pitch)];
    if p.said && at == p.said_at && look == p.said_look && stance == p.said_stance { return; }
    p.said = true;  p.said_at = at;  p.said_look = look;  p.said_stance = stance;
    session::submit(s, session::Command.Pose { at: at, look: look, stance: stance });
}

fn hidden(p: const Player&, s: const session::Session&) -> core::PieceId {    // the own body: in both modes the camera is inside its head
    return if session::person(s, s.me) != null { core::PieceId { id: s.me.slot as u32 + 1 } } else { core::PieceId { .. } };
}
fn draw(p: const Player&, s: const session::Session&, view: const core::View&, u: ui::Ui&) {   // names of the others
    let high = session::rule(s, "height") as f32 + 0.25;
    for &x in session::people(s) {
        if x.who.slot == s.me.slot || x.who.slot > 15 { continue; }
        let at = core::metres(x.at, view.anchor);
        let d = at - view.position;
        if d.x * d.x + d.y * d.y + d.z * d.z > 3600.0 { continue; }          // farther than 60 metres nobody can read it
        ui::text_at(u, float3 { at.x, at.y + high, at.z }, x.name[..]);
    }
}
