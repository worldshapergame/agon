// src/mods/turns.goose (WS2): whose turn it is: the queue of handler calls. What happened in the engine becomes calls with values, and the answers go
// back into it. Also the change from one unit to the next, faults, and what each mod costs. The 52 functions are in bridge.goose.
// Plan: docs/plans/ws2-manager-packs-and-bridge.md §2.5 to §2.7. The other side: native/mod/mod.c.
import std;
import vec;
import audio;
import build;
import core;
import data;
import host;
import logic;
import matter;
import net;
import render;
import session;
import ui;
import world;
import .shapes;
import .library;
import .order;
import .packs;
import .search;
import .code;
import .live;
import .memory;
import .bridge;
import .together;
import .mods;
namespace mods;

// ── the unit that runs ──────────────────────────────────────────────────────────────────

let ON_START: i32 = 0;    let ON_TICK: i32 = 1;     let ON_ACTION: i32 = 2;   let ON_EVENT: i32 = 3;    let ON_PART: i32 = 4;    // as in loader.goose
let ON_MESSAGE: i32 = 5;  let ON_STOP: i32 = 6;     let ON_OPEN: i32 = 7;     let ON_FRAME: i32 = 8;    let ON_UI: i32 = 9;
let ON_INPUT: i32 = 10;   let ON_TOOL: i32 = 11;    let ON_CAMERA: i32 = 12;  let ON_NOTE: i32 = 13;    let TICK: i32 = 14;      let FRAME: i32 = 15;
let KEEP: i32 = 16;       let RESTORE: i32 = 17;    let ROWS: i32 = 18;       let NEWS: i32 = 19;       // memory, see mod.c
let EVERYONE: i32 = -1;
let MOST: i64 = 256;                                              // events, and parts, per tick
let NEAR: f64 = 64.0;                                             // metres; parts farther from every player are left alone
enum Phase { Input, World, Screen, Start, Stop }

struct Call { event: i32 = 0, mod: i32 = 0, what: i32 = 0, value: u8[240] = [0; 240] }              // mod.c has the same struct; what: which order or gesture
let NAMES = ["on_start", "on_tick", "on_action", "on_event", "on_part", "on_message", "on_stop", "on_open", "on_frame", "on_ui", "on_input", "on_tool", "on_camera", "on_note"];
struct Coded {                                                    // a mod in the unit; its place in the list is its number there
    called: bool = false,                                         // one of its functions was called and came back: the log says so once
    id: u8[..48] = "", place: i32 = -1, source: i32 = -1,         // in the running set, and among the sources of the data; -1: it is off now
    calls: u32 = 0, keeps: bool[3] = [false; 3], state_len: i64 = 0, credit: i64 = 0,
    begun: bool = false, opened: bool = false, tick_ms: f64 = 0.0, frame_ms: f64 = 0.0,
}
struct Open { mod: i32 = 0, folder: u8[..64] = "" }               // a list of rows that a mod asks for
var coded: Coded[>..] = [];       var open_lists: Open[>..] = [];                                  // of the unit that runs
var next_coded: Coded[>..] = [];  var next_lists: Open[>..] = [];                                  // of the one that was built last
var unit_runs = false;            var arriving = false;             var units_begun = 0;              var placed_for: u32 = 0;        var must_place = true;
var queue: Call[>..] = [];        var queue_at = 0;               var filled = false;
var phase = Phase.Stop;
var turn: i32 = -1;               var turn_since: f64 = 0.0;      // whose code runs; -1: nobody's
var tick_number: i64 = 0;
var events_seen = 0;              var signals_seen = 0;           // of this frame, by world code
var signals: logic::Signal[>..] = [];                             // until the next tick
var parting: session::Command[>..] = [];                          // of on_stop, for the next tick
var dropped = false;

fn asks(m: const Coded&, event: i32) -> bool { return (m.calls >> event) & 1 != 0; }
fn anybody(event: i32) -> bool { for &m in coded { if asks(m, event) { return true; } } return false; }
fn ask(event: i32, mod: i64, what: i64) { queue.push(Call { event: event, mod: mod as! i32, what: what as! i32 }); }
fn ask<T>(event: i32, mod: i64, what: i64, v: T) {
    var c = Call { event: event, mod: mod as! i32, what: what as! i32 };
    var bytes: u8[>..] = [];
    data::raw(v, bytes);
    for i in bytes.len { c.value[i] = bytes[i]; }
    queue.push(c);
}
fn value_in<T>(c: const Call&, v: T&) -> bool {                   // what the handler made of it
    var bytes: u8[>..] = [];
    var out: T[>..] = [];
    data::raw(v, bytes);
    if !data::unraw(c.value[..bytes.len], out) || out.len != 1 { return false; }
    v = out[0];
    return true;
}
var places: Known[>..] = [];      var places_made = 0;            var placed_with = -1;                   // the running set as of the end of the last frame
struct Known { id: u8[..48] = "" }
fn place_of(id: const u8[:]) -> i32 { for i in places.len { if places[i].id == id { return i as! i32; } } return -1; }
fn note_places(d: const data::Store&) {                           // orders of this frame still count places in the set before
    places.clear();
    for i in 1..max(d.count, 1) { places.push(Known { id: data::source(d, i).id }); }
    places_made += 1;
}
fn find_places(d: const data::Store&) {                           // the running set may be another one while this unit still runs
    if !must_place && placed_for == taken && placed_with == places_made { return; }
    must_place = false;
    placed_for = taken;
    placed_with = places_made;
    for &m in coded {
        m.source = -1;
        for i in d.count { if data::source(d, i).id == m.id { m.source = i; } }
        m.place = place_of(m.id);
    }
}

// ── the queue ───────────────────────────────────────────────────────────────────────────

export "mods_next" fn next_call(number: i32, c: Call&) -> bool {
    let all .= engine();
    if !filled {
        filled = true;
        queue.clear();
        queue_at = 0;
        phase = match number { 0 => Phase.Input, 1 => Phase.World, 2 => Phase.Screen, 3 => Phase.Start, _ => Phase.Stop };
        find_places(all.d);
        match phase {
            Input => { fill_input(all); }, World => { fill_world(all); }, Screen => { fill_screen(all); }, Start => { fill_start(); }, Stop => { fill_stop(); },
        }
    }
    if queue_at < queue.len { c = queue[queue_at]; queue_at += 1; return true; }
    filled = false;
    match phase {
        World => { if unit_runs && !on_the_way(all) { mark_world(all.s, tick_number); count_costs(true); } },
        Screen => { count_costs(false); },
        Stop => { unit_runs = false; },
        _ => {},
    }
    return false;
}

fn fill_input(all: Reach&) {
    events_seen = 0;
    signals_seen = 0;
    if !anybody(ON_INPUT) { return; }
    let list = build::gestures(all.b);
    for i in list.len {
        let g .= list[i];
        if g.used { continue; }
        let kind = match g.kind {
            Tap => agon::Gesture.Tap, Hold => agon::Gesture.Hold, Drag => agon::Gesture.Drag, Pinch => agon::Gesture.Pinch, Twist => agon::Gesture.Twist,
            KeyDown => agon::Gesture.KeyDown, KeyUp => agon::Gesture.KeyUp, Wheel => agon::Gesture.Wheel,
        };
        ask(ON_INPUT, EVERYONE, i, agon::Input { gesture: kind, fingers: g.fingers, x: g.x, y: g.y, amount: g.amount, key: g.key });
    }
}

fn fill_world(all: Reach&) {
    tick_number = session::tick(all.s);
    placed.clear();
    random_count = 0;
    dropped = false;
    for &c in parting { session::submit_world(all.s, c, 0xfffe); }                // of a mod that is gone; 0xffff is the game itself
    parting.clear();
    switch_together(all);
    if on_the_way(all) { return; }
    if !unit_runs { return; }                                     // mod.c asks in every tick, so that these last commands are not lost
    let now = agon::Tick { number: tick_number, seconds: tick_number / 60.0, step: 1.0 / 60.0 };
    ask(TICK, EVERYONE, 0, now);
    if is_another_world(all.s) {
        for i in coded.len {
            coded[i].begun = false;
            for w in 2 { if coded[i].keeps[w] { ask(RESTORE, i, w); } }
        }
    }
    for i in coded.len { if !coded[i].begun { coded[i].begun = true; if asks(coded[i], ON_START) { ask(ON_START, i, 0); } } }
    fill_orders(all);
    fill_events(all);
    fill_parts(all);
    if anybody(ON_TICK) { ask(ON_TICK, EVERYONE, 0, now); }
    for i in coded.len {
        let m .= coded[i];
        if m.keeps[STATE] && (m.state_len <= LARGE || (tick_number + i * 13) % 64 == 0) { ask(NEWS, i, STATE); }      // large ones take turns, not all in one tick
    }
    ask_shared(all);
}

fn fill_screen(all: Reach&) {
    note_signals(all);
    hear_shared(all);
    open_card = 0;
    let insets = host::safe_insets();
    cards_x = insets.x + 12.0;
    cards_top = insets.y + 64.0;      cards_y = cards_top;        // under the status pill (docs/UI_SPEC.md §11)
    let place, pointing = build::pointer(all.b);
    let area = host::screen();
    let now = agon::Frame {
        seconds: host::now_ms() / 1000.0, step: host::frame_time(), me: session::me(all.s).slot,
        mode: match all.b.mode { Build => agon::Mode.Build, Paint => agon::Mode.Paint, Logic => agon::Mode.Logic, Play => agon::Mode.Play },
        pointing: pointing, pointer: pos_of(place), width: area.w, height: area.h,
    };
    ask(FRAME, EVERYONE, 0, now);
    for i in coded.len { if !coded[i].opened { coded[i].opened = true; if asks(coded[i], ON_OPEN) { ask(ON_OPEN, i, 0); } } }
    if anybody(ON_CAMERA) { ask(ON_CAMERA, EVERYONE, 0, camera_of(all.view)); }
    for &stroke in build::strokes(all.b) {
        let name = build::tool_name(all.b, stroke.tool);
        let id, short, own = split_once(name, ':');
        if !own { continue; }
        for i in coded.len {
            if coded[i].id != id || !asks(coded[i], ON_TOOL) { continue; }
            var s = agon::Stroke { step: if stroke.step == 0 { agon::StrokeStep.Start } else if stroke.step == 1 { agon::StrokeStep.Move } else { agon::StrokeStep.End },
                                   at: pos_of(stroke.at), normal: dir_of(stroke.normal), radius: stroke.radius, pressure: stroke.pressure };
            data::say(s.tool, short);
            ask(ON_TOOL, i, 0, s);
        }
    }
    if anybody(ON_FRAME) { ask(ON_FRAME, EVERYONE, 0, now); }
    if anybody(ON_UI) { ask(ON_UI, EVERYONE, 0, agon::Ui { row: 0 }); }
    if anybody(ON_NOTE) { for &o in session::talk(all.s) { ask_message(all, o, true); } }
}
fn ask_message(all: Reach&, o: const session::Order&, note: bool) {                // a Say order for the mod it names
    match o.command {
        Say t => {
            if t.what != (if note { session::Talk.Note } else { session::Talk.Message }) || t.mod == ENGINE || t.name.starts_with("#") { return; }
            for i in coded.len {
                if coded[i].place != t.mod || !asks(coded[i], if note { ON_NOTE } else { ON_MESSAGE }) { continue; }
                ask(if note { ON_NOTE } else { ON_MESSAGE }, i, 0, agon::Message { from: o.from.slot, name: t.name, value: t.value, at: pos_of(t.at), text: t.text });
            }
        },
        _ => {},
    }
}

fn fill_start() {                                                 // what the unit before remembered, and the folders that were opened
    for i in coded.len { for w in 3 { if coded[i].keeps[w] { ask(RESTORE, i, w); } } }
    for i in open_lists.len { ask(ROWS, open_lists[i].mod, i); }
}
fn fill_stop() {
    forget_memories();
    for i in coded.len { if asks(coded[i], ON_STOP) && !(arriving && coded_next(coded[i].id)) { ask(ON_STOP, i, 0); } }      // at the end of the game nobody stays
    for i in coded.len { for w in 3 { if coded[i].keeps[w] { ask(KEEP, i, w); } } }
}
fn coded_next(id: const u8[:]) -> bool { for &m in next_coded { if m.id == id { return true; } } return false; }

// ── what happened in the world ──────────────────────────────────────────────────────────

fn note_signals(all: Reach&) {                                    // the engine empties its list after every frame, world code looks once per tick
    let list .= all.lists.signals;
    if signals_seen < list.len && anybody(ON_EVENT) { for i in signals_seen..list.len { if signals.len < MOST { signals.push(list[i]); } } }
    signals_seen = list.len;
}
fn tell_event(e: agon::Event) { ask(ON_EVENT, EVERYONE, 0, e); }    // of its own, because a case alone has another type than its enum
fn fill_events(all: Reach&) {
    let list = session::events(all.s);
    if !anybody(ON_EVENT) { events_seen = list.len; return; }
    note_signals(all);
    let from = min(events_seen, list.len);
    var number = 0;
    for i in from..list.len {
        if number >= MOST { drop_some("events"); break; }
        number += 1;
        match list[i] {
            Phase e => { tell_event(agon::Event.PhaseChanged { at: middle(e.at), material: agon::Material { id: e.recipe }, was: state_of(e.was), now: state_of(e.now) }); },
            Fire e => { tell_event(agon::Event.CaughtFire { at: middle(e.at), material: agon::Material { id: e.recipe } }); },
            Hit e => { tell_event(agon::Event.Hit { at: middle(e.at), material: agon::Material { id: e.recipe }, force: e.force }); },
            Broke e => { tell_event(agon::Event.Broke { at: middle(e.at), material: agon::Material { id: e.recipe }, size: e.size }); },
        }
    }
    events_seen = list.len;
    for &s in signals { if number < MOST { number += 1; tell_event(agon::Event.PinChanged { part: PART << 32 | s.pin.part.id, volts: s.volts }); } }
    signals.clear();
}
fn state_of(n: u8) -> agon::Phase { return match n { 0 => agon::Phase.Solid, 1 => agon::Phase.Liquid, 2 => agon::Phase.Gas, _ => agon::Phase.Plasma }; }
fn drop_some(what: const u8[:]) {
    if !dropped { host::log(1, str("more than ", MOST, " ", what, " for mods in one tick: the others are left out")); }
    dropped = true;
}
fn fill_parts(all: Reach&) {                                      // each part a mod added, when it is near a player
    var number = 0;
    for i in coded.len {
        let m .= coded[i];
        if !asks(m, ON_PART) || m.source <= 0 { continue; }
        data::each_name(all.d, "parts", m.source) { name =>
            let kind, ok = logic::kind(all.c, name);
            if ok { for &id in logic::parts(all.c, kind) {
                let p, there = part_of(all, id.id);
                if !there || !near_somebody(all, p.at) { continue; }
                if number >= MOST { drop_some("parts"); break; }
                number += 1;
                ask(ON_PART, i, 0, p);
            } }
        };
    }
}
fn near_somebody(all: Reach&, at: agon::Pos) -> bool {
    for &p in session::people(all.s) {
        let o = pos_of(p.at);
        let x = o.x - at.x;   let y = o.y - at.y;   let z = o.z - at.z;
        if x * x + y * y + z * z <= NEAR * NEAR { return true; }
    }
    return false;
}

// ── what players are about to do ────────────────────────────────────────────────────────

fn fill_orders(all: Reach&) {
    let list = session::orders(all.s);
    let actions = anybody(ON_ACTION);
    for i in list.len {
        let o .= list[i];
        if o.refused { continue; }
        match o.command {
            Say _ => { ask_message(all, o, false); },
            Join j => { if anybody(ON_EVENT) { tell_event(agon::Event.PlayerJoined { player: j.person.who.slot }); } },
            Leave l => { if anybody(ON_EVENT) { tell_event(agon::Event.PlayerLeft { player: l.who.slot }); } },
            _ => { if actions && o.from.slot < 16 { let a, wanted = action_of(all, o); if wanted { ask(ON_ACTION, EVERYONE, i, a); } } },
        }
    }
}
fn action(doing: agon::Doing, at: agon::Pos) -> agon::Action { return agon::Action { doing: doing, at: at }; }
fn doing_of(act: session::Act) -> agon::Doing {
    return match act {
        Add => agon::Doing.Add, Remove => agon::Doing.Remove, Smooth => agon::Doing.Smooth, Sharpen => agon::Doing.Sharpen, Flatten => agon::Doing.Flatten, Grab => agon::Doing.Grab,
        Paint => agon::Doing.Paint, Pour => agon::Doing.Pour, Take => agon::Doing.Take, Heat => agon::Doing.Heat, Charge => agon::Doing.Charge, Push => agon::Doing.Push,
    };
}
fn doing_of(op: world::EditOp) -> agon::Doing {
    return match op {
        Add => agon::Doing.Add, Remove => agon::Doing.Remove, Paint => agon::Doing.Paint, Smooth => agon::Doing.Smooth, Sharpen => agon::Doing.Sharpen,
        Flatten => agon::Doing.Flatten, Grab => agon::Doing.Grab,
    };
}
fn doing_of(kind: matter::BrushKind) -> agon::Doing {
    return match kind {
        Pour => agon::Doing.Pour, Take => agon::Doing.Take, Turn => agon::Doing.Paint, Heat => agon::Doing.Heat, Charge => agon::Doing.Charge, Push => agon::Doing.Push,
        Pull => agon::Doing.Grab,
    };
}
fn with_brush(a: agon::Action, b: const session::Stroke&, tool: const u8[:]) -> agon::Action {
    var out = a;
    out.radius = metres_of(b.radius, b.level) as f32;
    out.amount = b.amount / 65536.0;
    out.material.id = b.recipe;
    data::say(out.tool, tool);
    return out;
}
fn with_material(a: agon::Action, recipe: u32, radius: f64, amount: f64) -> agon::Action {
    var out = a;
    out.material.id = recipe;
    out.radius = radius as f32;
    out.amount = amount as f32;
    return out;
}
fn largest(s: world::EditShape) -> i64 {                          // in cells of its level, 16+16 bits
    return match s {
        Ball b => b.r, Block b => max(b.half[0], max(b.half[1], b.half[2])), Tube b => max(b.r, b.half_len), Ring b => b.r as i64 + b.t, Stroke _ => 0,
    };
}
fn action_of(all: Reach&, o: const session::Order&) -> agon::Action, bool {        // false: nothing that mods are asked about
    var a = action(agon::Doing.Use, agon::Pos { .. });
    var wanted = true;
    match o.command {
        StrokeStart c => { a = with_brush(action(doing_of(c.brush.act), in_world(all, c.on, c.at)), c.brush, build::tool_name(all.b, c.brush.tool)); },
        StrokePoint c => {
            let brush, at, under_way = session::stroke(all.s, o.from, c.stroke);
            wanted = under_way;
            let cell = metres_of(65536, brush.level) / 1024.0;    // a step counts 1/1024 cells
            var p = pos_of(at);
            p.x += c.step[0] * cell;   p.y += c.step[1] * cell;   p.z += c.step[2] * cell;
            a = with_brush(action(doing_of(brush.act), p), brush, build::tool_name(all.b, brush.tool));
        },
        ChangeEntry c => { a = with_brush(action(agon::Doing.Change, entry_place(all, o.from, c.entry)), c.brush, build::tool_name(all.b, c.brush.tool)); },
        AddShape c => { a = with_material(action(doing_of(c.edit.op), in_world(all, c.edit.on, c.edit.at)), c.edit.recipe, metres_of(largest(c.edit.shape), c.edit.level), 1.0); },
        SetShape c => { a = with_material(action(agon::Doing.Change, in_world(all, c.edit.on, c.edit.at)), c.edit.recipe, metres_of(largest(c.edit.shape), c.edit.level), 1.0); },
        RemoveShape c => {
            let e, there = world::edit(all.w, c.id);
            a = with_material(action(agon::Doing.Remove, in_world(all, e.on, e.at)), e.recipe, metres_of(largest(e.shape), e.level), 1.0);
            wanted = there;
        },
        Matter c => { a = with_material(action(doing_of(c.brush.kind), pos_of(c.brush.at)), c.brush.recipe, metres_of(c.brush.radius, c.brush.level), c.brush.amount / 65536.0); },
        MovePicked c => { a = action(if c.keep { agon::Doing.Copy } else { agon::Doing.Move }, pos_of(c.to.at)); },
        RemovePicked _ => { a = action(agon::Doing.Remove, person_at(all, o.from)); },
        PlacePiece c => { a = action(agon::Doing.PlacePiece, pos_of(c.to.at)); },
        SetPiece c => { a = action(agon::Doing.Move, pos_of(c.to.at)); },
        RemovePiece c => { let p, _ = world::piece(all.w, c.id); a = action(agon::Doing.Remove, pos_of(p.at)); },
        Hold c => { a = action(agon::Doing.Move, pos_of(c.to)); wanted = c.on; },
        PlacePart c => { a = action(agon::Doing.PlacePart, in_world(all, c.part.on, c.part.at)); data::say(a.tool, logic::kind_name(all.c, c.part.kind)); },
        RemovePart c => { a = at_part(all, agon::Doing.RemovePart, c.id.id); },
        Wire c => { a = at_part(all, agon::Doing.Wire, c.a.part.id); },
        Knob c => { a = at_part(all, agon::Doing.TurnKnob, c.part.id); },
        Use c => { a = at_part(all, agon::Doing.Use, c.part.id); wanted = c.down; },
        NewMaterial c => { a = with_material(action(agon::Doing.NewMaterial, person_at(all, o.from)), c.like, 0.0, 0.0); },
        MaterialValue c => { a = with_material(action(agon::Doing.EditMaterial, person_at(all, o.from)), c.recipe, 0.0, c.value); },
        Rule c => { a = with_material(action(agon::Doing.EditRule, person_at(all, o.from)), 0, 0.0, c.value); },
        Undo c => { a = action(agon::Doing.Undo, entry_place(all, c.whose, c.entry)); },
        Redo c => { a = action(agon::Doing.Redo, entry_place(all, c.whose, c.entry)); },
        Run _ => { a = action(agon::Doing.Pause, person_at(all, o.from)); },
        _ => { wanted = false; },                                 // Pose, Pick, the end of a stroke: they change nothing that anybody could protect
    }
    a.player = o.from.slot;
    return a, wanted;
}
fn at_part(all: Reach&, doing: agon::Doing, id: u32) -> agon::Action {
    let p, _ = part_of(all, id);
    var a = action(doing, p.at);
    data::say(a.tool, p.kind);
    return a;
}
fn person_at(all: Reach&, who: core::PlayerId) -> agon::Pos { for &p in session::people(all.s) { if p.who.slot == who.slot { return pos_of(p.at); } } return agon::Pos { .. }; }
fn entry_place(all: Reach&, who: core::PlayerId, entry: u32) -> agon::Pos { for &e in session::history(all.s, who) { if e.id == entry { return pos_of(e.at); } } return agon::Pos { .. }; }

// The answer to on_action. Only what a mod changed goes back into the command, so that everything else stays exact.
fn change_order(all: Reach&, o: session::Order&, was: const agon::Action&, now: const agon::Action&) {
    let moved = was.at.x != now.at.x || was.at.y != now.at.y || was.at.z != now.at.z;
    let other = was.radius != now.radius || was.amount != now.amount || was.material.id != now.material.id;
    if !moved && !other { return; }
    match o.command {
        StrokeStart c => { o.command = session::Command.StrokeStart { stroke: c.stroke, brush: other_brush(c.brush, was, now), on: c.on, at: if moved { from_world(all, c.on, now.at) } else { c.at } }; },
        ChangeEntry c => { o.command = session::Command.ChangeEntry { entry: c.entry, brush: other_brush(c.brush, was, now) }; },
        AddShape c => {
            var e = c.edit;
            if moved { e.at = from_world(all, e.on, now.at); }
            e.recipe = now.material.id;
            o.command = session::Command.AddShape { id: c.id, edit: e };
        },
        Matter c => {
            var b = c.brush;
            if moved { b.at = fine_of(now.at); }
            if was.radius != now.radius { b.level = level_of(now.radius); b.radius = cells_of(now.radius, b.level); }
            if was.amount != now.amount { b.amount = parts_of(now.amount, 65536.0); }
            b.recipe = now.material.id;
            o.command = session::Command.Matter { brush: b };
        },
        PlacePiece c => { var to = c.to; to.at = fine_of(now.at); o.command = session::Command.PlacePiece { id: c.id, file: c.file, to: to }; },
        SetPiece c => { var to = c.to; to.at = fine_of(now.at); o.command = session::Command.SetPiece { id: c.id, to: to }; },
        MovePicked c => { var to = c.to; to.at = fine_of(now.at); o.command = session::Command.MovePicked { group: c.group, id: c.id, to: to, keep: c.keep }; },
        PlacePart c => { var p = c.part; p.at = from_world(all, p.on, now.at); o.command = session::Command.PlacePart { id: c.id, part: p }; },
        MaterialValue c => { o.command = session::Command.MaterialValue { recipe: now.material.id, field: c.field, value: if was.amount != now.amount { now.amount } else { c.value } }; },
        Rule c => { if was.amount != now.amount { o.command = session::Command.Rule { rule: c.rule, value: now.amount }; } },
        _ => {},
    }
}
fn other_brush(b: session::Stroke, was: const agon::Action&, now: const agon::Action&) -> session::Stroke {
    var out = b;
    if was.radius != now.radius { out.level = level_of(now.radius); out.radius = cells_of(now.radius, out.level); }
    if was.amount != now.amount { out.amount = parts_of(now.amount, 65536.0); }
    out.recipe = now.material.id;
    return out;
}

export "mods_answer" fn answered(c: Call&, yes: bool) {
    let all .= engine();
    if c.event == ON_ACTION {
        let list = session::orders(all.s);
        if c.what >= list.len { return; }
        if !yes { list[c.what].refused = true; return; }
        let was, _ = action_of(all, list[c.what]);
        var now = was;
        if value_in(c, now) { change_order(all, list[c.what], was, now); }
    }
    if c.event == ON_INPUT && yes { let list = build::gestures(all.b); if c.what < list.len { list[c.what].used = true; } }
    if c.event == ON_CAMERA { let was = camera_of(all.view); var now = was; if value_in(c, now) { move_camera(all.view, was, now); } }
}
fn camera_of(v: const core::View&) -> agon::Camera {
    return agon::Camera { at: from_anchor(v, v.position), looking: dir_of(v.forward), up: dir_of(v.up), view_angle: v.fov_y_rad * 57.29577951308232 };
}
fn move_camera(v: core::View&, was: const agon::Camera&, now: const agon::Camera&) {
    if was.at.x != now.at.x || was.at.y != now.at.y || was.at.z != now.at.z {
        let far = max(abs(now.at.x - was.at.x), max(abs(now.at.y - was.at.y), abs(now.at.z - was.at.z))) > 1000.0;
        if far { let p = fine_of(now.at); v.anchor = core::CellPos { x: p.cell.x & ~255, y: p.cell.y & ~255, z: p.cell.z & ~255 }; }     // decimals stay fine near the anchor
        v.position = to_anchor(v, now.at);
    }
    if was.looking.x != now.looking.x || was.looking.y != now.looking.y || was.looking.z != now.looking.z { v.forward = unit_vector(now.looking, v.forward); }
    if was.up.x != now.up.x || was.up.y != now.up.y || was.up.z != now.up.z { v.up = unit_vector(now.up, v.up); }
    if was.view_angle != now.view_angle && now.view_angle > 0.0 && now.view_angle < 180.0 { v.fov_y_rad = now.view_angle * 0.017453292519943295; }
}

// ── one unit after the other ────────────────────────────────────────────────────────────

export "mods_built" fn built(about: const u8[:], problem: const u8[:]) {           // about: what the unit says of itself, see put_tail() in loader.goose
    next_coded.clear();
    next_lists.clear();
    if problem.len > 0 { unit_refused(problem); return; }
    arriving = true;
    for line in split(about, '\n') {
        let word, rest, _ = split_once(line, ' ');
        let a, b, _ = split_once(rest, ' ');
        let n, ok = parse_int(a);
        if !ok || n < 0 || n > 1023 { continue; }
        if word == "list" {
            let mod, folder, _ = split_once(b, ' ');
            let of, fine = parse_int(mod);
            var l = Open { mod: if fine { of as! i32 } else { 0 } };
            data::say(l.folder, folder);
            next_lists.push(l);
            continue;
        }
        while next_coded.len <= n { next_coded.push(Coded { .. }); }
        let m .= next_coded[n];
        if word == "mod" {
            data::say(m.id, b);
            for &old in coded { if old.id == b { m.begun = old.begun; m.opened = old.opened; m.tick_ms = old.tick_ms; m.frame_ms = old.frame_ms; } }
        }
        let w, whole = parse_int(b);
        if word == "keeps" && whole && w >= 0 && w < 3 { m.keeps[w] = true; }
        if word == "calls" && whole && w >= 0 && w < 32 { m.calls |= 1 as u32 << w; }
    }
}
export "mods_attached" fn attached(on: bool) {
    filled = false;
    must_place = true;
    unit_runs = on;
    on_its_way = false;
    arriving = false;
    units_begun += 1;
    if !on && next_coded.len > 0 { return; }                      // it did not start: who had begun is still known, for the next one
    coded.clear();
    open_lists.clear();
    costs.clear();
    said_names.clear();
    coded.append(next_coded);
    open_lists.append(next_lists);
    if !on { return; }
    for &m in coded {
        var has: u8[>..] = [];
        for i in NAMES.len { if m.calls & (1 as u32 << i) != 0 { format(has, if has.len > 0 { ", " } else { "" }, NAMES[i]); } }
        host::log(1, str(m.id, ": its code is loaded, with ", if has.len > 0 { has[..] } else { "no function that the game calls" }));
    }
}
export "mods_fault" fn fault(mod: i32, event: i32, text: const u8[:]) {            // a mod was stopped; mod.c calls nothing of it any more
    let list .= if unit_runs { coded[..] } else { next_coded[..] };
    if mod < 0 || mod >= list.len { host::log(3, str("code of a mod was stopped: ", trim(text))); return; }
    let id = list[mod].id;
    if unit_runs { list[mod].called = true; }                     // it was stopped: that line comes instead
    stop_mod(id, text);
}
export "mods_kept" fn kept_bytes(what: i32, mod: i32, bytes: const u8[:]) {
    let all .= engine();
    if mod < 0 || mod >= coded.len { return; }
    let last = phase == Phase.Stop;
    if what == SHARED && !last { send_shared(all, mod, bytes); return; }
    let size = take_memory(all.s, coded[mod].id, what, bytes, last);
    if what == STATE { coded[mod].state_len = size; }
}
export "mods_restored" fn restored_bytes(what: i32, mod: i32, empty: const u8[:]) -> const u8[:] {
    let all .= engine();
    if mod < 0 || mod >= coded.len { return restored[..0]; }
    if what == SHARED && phase == Phase.Screen { return give_shared(mod, empty); }
    return give_memory(all.s, coded[mod].id, what, empty, phase == Phase.World);
}
export "mods_rows" fn rows_of(list: i32, form: const u8[:]) -> const u8[:] {
    let all .= engine();
    restored.clear();
    if list >= 0 && list < open_lists.len && !data::rows(all.d, open_lists[list].folder, form, restored) { restored.clear(); }
    return restored[..];
}

// ── whose turn it is, and what it costs ─────────────────────────────────────────────────

export "mods_turn" fn whose_turn(mod: i32) {
    let all .= engine();
    let now = host::now_ms();
    if turn >= 0 && turn < coded.len {
        let spent = now - turn_since;
        if phase == Phase.World { coded[turn].tick_ms += spent; } else if phase == Phase.Screen { coded[turn].frame_ms += spent; }
        end_card(all);                                            // rows outside a card, or a card that a mistake left open
        let event = if queue_at > 0 { queue[queue_at - 1].event } else { KEEP };
        if !coded[turn].called && event < NAMES.len && coded[turn].calls & (1 as u32 << event) != 0 {
            coded[turn].called = true;
            host::log(1, str(coded[turn].id, ": its code runs, ", NAMES[event], " was called"));
        }
    }
    turn = if mod >= 0 && mod < coded.len { mod } else { -1 };
    turn_since = now;
}
fn count_costs(world: bool) {                                     // smoothed over about a second, for the manager and the filter cost:
    for &m in coded {
        var at: i64 = -1;
        for i in costs.len { if costs[i].id == m.id { at = i; } }
        if at < 0 { at = costs.len; costs.push(Cost { id: m.id }); }
        if world { costs[at].tick += ((m.tick_ms - costs[at].tick) * 0.03) as f32; m.tick_ms = 0.0; }
        else { costs[at].frame += ((m.frame_ms - costs[at].frame) * 0.03) as f32; m.frame_ms = 0.0; }
    }
}
