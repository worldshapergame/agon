// src/session/act.goose (WS8): who may do what, what a command may look like, and what every command does to the world.
// Plan: docs/plans/ws8-session-core-and-replay.md §4. Only this file and undo.goose, stroke.goose, pick.goose and far.goose
// call the [session] functions of world, matter and logic while a tick runs.
//
// Everything here depends on the state and on the command alone, so every device comes to the same answer. An order that
// cannot be done does nothing, the same nothing everywhere.
import std;
import core;
import data;
import world;
import solid;
import matter;
import logic;
import binary;
import dictionary;
namespace session;

let MOST_ENTRIES = 512;                 // of one player's history
let FIRST_WORLD: u32 = 0x80000000;      // ids that world code takes for itself
let FIRST_ID: u32 = 64;                 // 0: none, the ground; 1 to 16: bodies

enum Answer { Done, Right, Area, Mod, Gone, Limit }

struct Seat {                                                               // what the world knows of the player in one slot
    last: u32 = 0,                                                          // the newest of their numbers that was ordered
    next_entry: u32 = 1, entries: i32 = 0, posed: i64 = 0,
    holds: bool = false, piece: core::PieceId = core::PieceId { .. }, grip: core::FinePos = core::FinePos { .. }, to: core::FinePos = core::FinePos { .. },
    strokes: Open[4] = [Open { .. }; 4],
}

// ── Which rule allows what ──────────────────────────────────────────────────────────────

let BUILD = rule_index("build");       let PAINT = rule_index("paint");        let MATTER = rule_index("matter");
let PARTS = rule_index("parts");       let KNOBS = rule_index("knobs");        let USE = rule_index("use");
let CARRY = rule_index("carry");       let FLY = rule_index("fly");            let MATERIALS = rule_index("materials");
let RULE_RIGHT = rule_index("rules");  let OTHERS = rule_index("others");      let PAUSE = rule_index("pause");
let SAY = rule_index("say");           let PEOPLE = rule_index("people");      let AWAKE = rule_index("awake_matter");
let PLAYERS = rule_index("players");   let HOTTEST = rule_index("hottest");    let AREA = rule_index("area");
let STRENGTH = rule_index("strength"); let RUN_SPEED = rule_index("run_speed");

fn right_number(r: Right) -> f64 { return match r { Owner => 0.0, Builder => 1.0, Player => 2.0, Watcher => 3.0 }; }
fn person(s: const Session&, who: core::PlayerId) -> const Person? {
    for &p in s.crowd { if p.who.slot == who.slot { return p; } }
    return null;
}
fn has(s: const Session&, who: core::PlayerId, ability: i32) -> bool {
    if who.slot == 255 { return true; }                                     // the world itself
    let p = person(s, who);
    if !p { return false; }
    return right_number(p.right) <= s.rules[ability];
}
fn act_right(a: Act) -> i32 {
    return match a { Paint => PAINT, Pour, Take, Heat, Charge, Push => MATTER, _ => BUILD };
}
fn on_matter(a: Act) -> bool { return match a { Pour, Take, Heat, Charge, Push => true, _ => false }; }

// Would the right of this player allow it? Nothing here asks whether it is possible.
fn allowed(s: const Session&, who: core::PlayerId, c: const Command&) -> bool {
    return match c {
        StrokeStart x => has(s, who, act_right(x.brush.act)),
        StrokePoint, StrokeEnd => has(s, who, BUILD) || has(s, who, PAINT) || has(s, who, MATTER),
        ChangeEntry x => has(s, who, act_right(x.brush.act)),
        AddShape, SetShape, RemoveShape, Pick, MovePicked, RemovePicked, PlacePiece, SetPiece, RemovePiece => has(s, who, BUILD),
        Matter => has(s, who, MATTER),
        Hold => has(s, who, CARRY),
        PlacePart, RemovePart, Wire => has(s, who, PARTS),
        Knob => has(s, who, KNOBS),
        Use => has(s, who, USE),
        NewMaterial, MaterialValue => has(s, who, MATERIALS),
        Rule => has(s, who, RULE_RIGHT),
        Undo x => if x.whose.slot == who.slot { has(s, who, BUILD) || has(s, who, PAINT) || has(s, who, PARTS) || has(s, who, MATTER) } else { has(s, who, PEOPLE) },
        Redo x => if x.whose.slot == who.slot { has(s, who, BUILD) || has(s, who, PAINT) || has(s, who, PARTS) || has(s, who, MATTER) } else { has(s, who, PEOPLE) },
        Run => has(s, who, PAUSE),
        Pose => person(s, who) != null,
        Say x => has(s, who, SAY) || (x.mod == 65535 && x.what == Talk.Message),        // 65535: the game itself; `mods` of a guest tells the host how far it is
        SetRight => has(s, who, PEOPLE),
        Drive, MovePlayer, Join, Leave, NewHost, UseMods => who.slot == 255,
    };
}
fn for_host_only(c: const Command&) -> bool { return match c { Drive, MovePlayer, Join, Leave, NewHost, UseMods => true, _ => false }; }

// ── Shape of a command: numbers in range. Asked before a command is taken at all ────────

fn sane(v: core::CellPos) -> bool { return v.x >= -EDGE && v.x <= EDGE && v.y >= -EDGE && v.y <= EDGE && v.z >= -EDGE && v.z <= EDGE; }
fn sane(v: core::FinePos) -> bool { return sane(v.cell) && v.sub[0] >= 0 && v.sub[1] >= 0 && v.sub[2] >= 0; }        // one way to write a place
fn sane(v: core::Turn) -> bool {
    var n: i64 = 0;
    for x in v.q { if x < -16384 || x > 16384 { return false; } n += x as i64 * x; }
    return n > 200000000 && n < 340000000;                                  // about 16384²
}
fn sane(v: const world::Piece&) -> bool { return sane(v.at) && sane(v.turn) && v.scale > 0; }
fn sane_level(level: i8) -> bool { return level >= -15 && level <= 31; }
fn sane(v: const Stroke&) -> bool {
    return sane_level(v.level) && v.radius > 0 && v.radius <= 65536000 && v.blend >= 0 && v.blend <= 65536000 && v.amount > -2147483647;
}
fn sane(v: const world::Edit&) -> bool {
    let shape = match v.shape {
        Ball x => x.r > 0,
        Block x => x.half[0] > 0 && x.half[1] > 0 && x.half[2] > 0 && x.r >= 0,
        Tube x => x.r > 0 && x.half_len >= 0,
        Ring x => x.r > 0 && x.t > 0,
        Stroke => true,
    };
    return shape && sane_level(v.level) && sane(v.at) && sane(v.turn) && v.blend >= 0;
}
fn sane(v: const matter::Brush&) -> bool { return sane_level(v.level) && sane(v.at) && v.radius > 0 && v.amount > -2147483647 && v.heat > -2147483647 && v.charge > -2147483647; }
fn fits(c: const Command&) -> bool {
    return match c {
        StrokeStart x => sane(x.brush) && sane(x.at),
        ChangeEntry x => sane(x.brush),
        AddShape x => sane(x.edit),
        SetShape x => sane(x.edit),
        Matter x => sane(x.brush),
        Pick x => match x.what {
            Cells y => sane_level(y.level) && sane(y.box.lo) && sane(y.box.hi) && y.box.lo.x <= y.box.hi.x && y.box.lo.y <= y.box.hi.y && y.box.lo.z <= y.box.hi.z,
            Connected y => sane(y.at) && y.reach > 0,
            _ => true,
        },
        MovePicked x => sane(x.to),
        PlacePiece x => sane(x.to),
        SetPiece x => sane(x.to),
        Hold x => sane(x.grip) && sane(x.to),
        PlacePart x => sane(x.part.at) && sane(x.part.turn),
        Knob x => x.knob < 8,
        NewMaterial x => x.name.len > 0,
        MaterialValue x => x.value - x.value == 0.0,
        Rule x => x.value - x.value == 0.0 && x.rule < rule_count() as! u16,
        Pose x => sane(x.at),
        Say x => sane(x.at) && x.value - x.value == 0.0,
        Drive x => x.millivolts > -2147483647,
        MovePlayer x => sane(x.to) && x.who.slot < 16,
        Join x => x.person.who.slot < 16 && sane(x.person.at),
        Leave x => x.who.slot < 16,
        NewHost x => x.who.slot < 16,
        SetRight x => x.who.slot < 16,
        _ => true,
    };
}

// ── Ids ─────────────────────────────────────────────────────────────────────────────────

fn next_id(s: Session&) -> u32 { s.next_id += 1;  return s.next_id - 1; }
fn free_id(s: Session&, w: const world::World&, c: const logic::Circuit&, id: u32, who: u8) -> bool {      // world code brings its own, each once
    if who != 255 || id < FIRST_WORLD { return false; }
    let e, a = world::edit(w, core::EditId { id: id });
    let p, b = world::piece(w, core::PieceId { id: id });
    let q, d = logic::part(c, core::PartId { id: id });
    if id >= s.next_world && id < 4294967295 { s.next_world = id + 1; }     // on every device, so the next host never gives it again
    return !a && !b && !d;
}
fn own_id(s: Session&, w: const world::World&, c: const logic::Circuit&, id: u32, who: u8) -> u32 {        // 0: this id cannot be used
    if id == 0 { return next_id(s); }
    return if free_id(s, w, c, id, who) { id } else { 0 };
}
fn belongs(s: const Session&, who: core::PlayerId, by: core::PlayerId) -> bool { return who.slot == by.slot || has(s, who, OTHERS); }

// ── The commands ────────────────────────────────────────────────────────────────────────

fn too_far(s: const Session&, w: const world::World&, who: core::PlayerId, on: core::PieceId, at: core::FinePos) -> bool {   // the rule limits.area
    if s.rules[AREA] <= 0.0 || has(s, who, PEOPLE) { return false; }
    return long(between(in_world(w, on, at), s.start)) / 16.0 > s.rules[AREA];
}
fn obey(s: Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&, o: const Order&) -> Answer {
    let who = o.from;
    if !allowed(s, who, o.command) { return Answer.Right; }
    match o.command {
        StrokeStart x => { if too_far(s, w, who, x.on, x.at) { return Answer.Area; }  return stroke_start(s, w, o, x); },
        StrokePoint x => { return stroke_point(s, w, o, x); },
        StrokeEnd x => {
            let i = open_stroke(s, who.slot, x.stroke);
            if i < 0 { return Answer.Gone; }
            if s.seats[who.slot].strokes[i].count == 0 { stroke_point(s, w, o, Command.StrokePoint { stroke: x.stroke, step: [0; 3], pressure: 255 }); }
            stroke_end(s, who.slot, i);
        },
        ChangeEntry x => {
            let i = entry_index(s, who.slot, x.entry);
            if i < 0 || is_busy(s, who.slot, x.entry) { return Answer.Gone; }
            var old = Stroke { .. };
            match s.entries[i].first { StrokeStart y => { old = y.brush; }, _ => { return Answer.Gone; } }
            if on_matter(old.act) != on_matter(x.brush.act) { return Answer.Limit; }
            end_strokes(s, who.slot);
            var list: u8[>..] = [];
            write_deed(list, Deed.Rebrush { entry: x.entry, brush: x.brush });
            return many(s, w, m, c, o, s.entries[i].at, o.command, list);
        },
        AddShape x => {
            match x.edit.shape { Stroke => { return Answer.Limit; }, _ => {} }
            if !stands(w, x.edit.on) { return Answer.Gone; }
            if too_far(s, w, who, x.edit.on, x.edit.at) { return Answer.Area; }
            let id = core::EditId { id: own_id(s, w, c, x.id.id, who.slot) };
            if id.id == 0 { return Answer.Gone; }
            var e = x.edit;
            e.by = who;
            return once(s, w, m, c, o, in_world(w, e.on, e.at), 0.0, Command.AddShape { id: id, edit: e }, Deed.AddShape { id: id, edit: e });
        },
        SetShape x => {
            reach(s, w, x.id.id);
            let old, there = world::edit(w, x.id);
            if !there || !stands(w, x.edit.on) { return Answer.Gone; }
            if !belongs(s, who, old.by) { return Answer.Right; }
            if too_far(s, w, who, x.edit.on, x.edit.at) { return Answer.Area; }
            var e = x.edit;
            e.by = old.by;
            match old.shape { Stroke y => { e.shape = old.shape; }, _ => { match e.shape { Stroke => { return Answer.Limit; }, _ => {} } } }
            return once(s, w, m, c, o, in_world(w, e.on, e.at), 0.0, Command.SetShape { id: x.id, edit: e }, Deed.SetShape { id: x.id, edit: e });
        },
        RemoveShape x => {
            reach(s, w, x.id.id);
            let old, there = world::edit(w, x.id);
            if !there { return Answer.Gone; }
            if !belongs(s, who, old.by) { return Answer.Right; }
            return once(s, w, m, c, o, in_world(w, old.on, old.at), 0.0, o.command, Deed.RemoveShape { id: x.id });
        },
        Matter x => {
            if too_far(s, w, who, core::PieceId { .. }, x.brush.at) { return Answer.Area; }
            if x.brush.kind == matter::BrushKind.Heat && who.slot != 255 && abs(x.brush.heat as f64) / 256.0 > s.rules[HOTTEST] { return Answer.Limit; }
            return once(s, w, m, c, o, x.brush.at, 0.0, o.command, Deed.OnMatter { brush: x.brush });
        },
        Pick x => { return pick(s, w, c, o, x); },
        MovePicked x => { return picked(s, w, m, c, o, x.group, x.id, x.to, x.keep, false); },
        RemovePicked x => { return picked(s, w, m, c, o, x.group, core::PieceId { .. }, world::Piece { .. }, false, true); },
        PlacePiece x => { return place_piece(s, w, m, c, o, x); },
        SetPiece x => {
            reach(s, w, x.id.id);
            let old, there = world::piece(w, x.id);
            if !there || x.id.id <= 16 { return Answer.Gone; }
            if !belongs(s, who, old.by) { return Answer.Right; }
            var to = x.to;
            to.by = old.by;
            return once(s, w, m, c, o, old.at, 0.0, Command.SetPiece { id: x.id, to: to }, Deed.SetPiece { id: x.id, to: to });
        },
        RemovePiece x => {
            reach(s, w, x.id.id);
            let old, there = world::piece(w, x.id);
            if !there || x.id.id <= 16 { return Answer.Gone; }
            if !belongs(s, who, old.by) { return Answer.Right; }
            var list: u8[>..] = [];
            remove_piece_list(s, c, x.id, list);
            return many(s, w, m, c, o, old.at, o.command, list);
        },
        Hold x => {
            if who.slot > 15 { return Answer.Right; }
            let seat .= s.seats[who.slot];
            if !x.on { seat.holds = false;  return Answer.Done; }
            let p, there = world::piece(w, x.piece);
            if !there || x.piece.id <= 16 || !p.loose { return Answer.Gone; }
            seat.holds = true;
            seat.piece = x.piece;
            seat.grip = x.grip;
            seat.to = x.to;
        },
        PlacePart x => {
            if !stands(w, x.part.on) { return Answer.Gone; }
            if too_far(s, w, who, x.part.on, x.part.at) { return Answer.Area; }
            let id = core::PartId { id: own_id(s, w, c, x.id.id, who.slot) };
            if id.id == 0 || logic::kind_name(c, x.part.kind).len == 0 { return Answer.Gone; }
            var p = x.part;
            p.by = who;
            return once(s, w, m, c, o, in_world(w, p.on, p.at), 0.0, Command.PlacePart { id: id, part: p }, Deed.AddPart { id: id, part: p });
        },
        RemovePart x => {
            let old, there = logic::part(c, x.id);
            if !there { return Answer.Gone; }
            if !belongs(s, who, old.by) { return Answer.Right; }
            return once(s, w, m, c, o, in_world(w, old.on, old.at), 0.0, o.command, Deed.RemovePart { id: x.id });
        },
        Wire x => {
            let a, first = logic::part(c, x.a.part);
            let b, second = logic::part(c, x.b.part);
            if !first || !second { return Answer.Gone; }
            return once(s, w, m, c, o, in_world(w, a.on, a.at), 0.0, o.command, Deed.Wire { a: x.a, b: x.b, on: x.on });
        },
        Knob x => {
            let old, there = logic::part(c, x.part);
            if !there { return Answer.Gone; }
            return once(s, w, m, c, o, in_world(w, old.on, old.at), old.knobs[x.knob], o.command, Deed.Knob { part: x.part, knob: x.knob, value: x.value });
        },
        Use x => {
            let old, there = logic::part(c, x.part);
            if !there { return Answer.Gone; }
            logic::press(c, x.part, who, x.down);
        },
        NewMaterial x => { matter::new_recipe(m, x.like, x.name); },
        MaterialValue x => {
            let old = data::get(matter::recipe(m, x.recipe), x.field);
            return once(s, w, m, c, o, core::FinePos { .. }, old, o.command, Deed.Material { recipe: x.recipe, field: x.field, value: x.value });
        },
        Rule x => { return once(s, w, m, c, o, core::FinePos { .. }, s.rules[x.rule], o.command, Deed.Rule { rule: x.rule, value: x.value }); },
        Undo x => {
            if x.whose.slot > 15 { return Answer.Gone; }
            end_strokes(s, x.whose.slot);
            if x.entry == 0 {
                if s.seats[x.whose.slot].entries == 0 || !add_job(s, x.whose.slot, s.seats[x.whose.slot].next_entry - 1, true) { return Answer.Gone; }
            } else {
                let i = entry_index(s, x.whose.slot, x.entry);
                if i < 0 || s.entries[i].undone { return Answer.Gone; }
                if !add_job(s, x.whose.slot, x.entry) { return Answer.Limit; }
                s.entries[i].undone = true;
            }
            work(s, w, m, c);
        },
        Redo x => {
            if x.whose.slot > 15 { return Answer.Gone; }
            let i = entry_index(s, x.whose.slot, x.entry);
            if i < 0 || !s.entries[i].undone { return Answer.Gone; }
            if !add_job(s, x.whose.slot, x.entry) { return Answer.Limit; }
            s.entries[i].undone = false;
            work(s, w, m, c);
        },
        Run x => { s.run = x.how; },
        Pose x => { return pose(s, w, o, x); },
        Say => {},                                                          // run_tick hands it to who it is for
        Drive x => { logic::drive(c, x.pin, x.millivolts, x.on); },
        MovePlayer x => {
            for &p in s.crowd {
                if p.who.slot != x.who.slot { continue; }
                p.at = x.to;
                p.placed = o.tick;
                put_body(w, p);
            }
        },
        Join x => { join(s, w, o, x.person); },
        Leave x => { leave_world(s, w, x.who); },
        NewHost x => {
            if person(s, x.who) == null { return Answer.Gone; }
            s.host = x.who;
            for &p in s.crowd { p.hosting = p.who.slot == x.who.slot; }
        },
        SetRight x => {
            for &p in s.crowd { if p.who.slot == x.who.slot { p.right = x.right; } }
        },
        UseMods x => { s.mods = x.world_hash;  s.no_data = s.data != 0 && s.data != s.mods; },
    }
    return Answer.Done;
}

// ── People ──────────────────────────────────────────────────────────────────────────────

// `look`: a full turn is 65,536, so the number runs round by itself; up and down from -16,384 to 16,384.
fn heading(yaw: i16) -> core::Turn {
    let half = yaw as f64 * 0.00004793689962142629;                         // pi / 65536
    return rounded([0.0, core::exact_sin(half), 0.0, core::exact_cos(half)]);
}
fn body(who: core::PlayerId) -> core::PieceId { return core::PieceId { id: who.slot as u32 + 1 }; }
fn put_body(w: world::World&, p: const Person&) {
    let b = world::Piece { at: p.at, turn: heading(p.look[0]), loose: false, by: p.who, .. };
    world::set_piece(w, body(p.who), b);
}
// Is there room for somebody who stands here? A quarter of a metre around knees, belly and head. Every device asks the same and gets the same answer.
fn has_room(w: const world::World&, at: core::FinePos) -> bool {
    for up in [5, 14, 23] { if world::distance(w, core::FinePos { cell: plus(at.cell, core::CellPos { y: up, .. }), sub: at.sub }) < 262144 { return false; } }
    return true;
}
// Nobody begins inside of a hill or a wall: beside the host the ground may be higher. Up to three metres higher, else where the host stands, or a little above that.
fn room_near(s: const Session&, w: const world::World&, at: core::FinePos) -> core::FinePos {
    var host = s.start;
    for &x in s.crowd { if x.hosting { host = x.at; } }
    for from in [at, host] {
        for k in 0..13 {
            let there = core::FinePos { cell: plus(from.cell, core::CellPos { y: k * 4, .. }), sub: from.sub };
            if has_room(w, there) { return there; }
        }
    }
    return host;
}
fn join(s: Session&, w: world::World&, o: const Order&, p: const Person&) {
    // Whoever leads was here all the time and only gets another name: place, body and the list of own actions stay.
    if p.hosting { for &x in s.crowd { if x.who.slot == p.who.slot && x.hosting { x.name = p.name;  return; } } }
    if person(s, p.who) != null { leave_world(s, w, p.who); }
    var n = copy(p);
    n.placed = o.tick;                                                      // their device starts here
    n.at = room_near(s, w, p.at);
    var at = 0;
    while at < s.crowd.len && s.crowd[at].who.slot < p.who.slot { at += 1; }
    s.crowd.insert_at(at, n);
    let seat .= s.seats[p.who.slot];
    // A new list of actions: the slot may have been somebody else's. Whoever comes back within a minute never left (net keeps the place).
    seat.last = 0;
    seat.posed = o.tick;
    seat.entries = 0;
    seat.next_entry = 1;
    let known = s.pieces.find_index() { it.hash == p.body };
    let content = if known >= 0 { s.contents[s.pieces[known].at..s.pieces[known].at + s.pieces[known].size] } else { s.contents[0..0] };
    let b = world::Piece { at: n.at, turn: heading(p.look[0]), loose: false, by: p.who, .. };
    world::add_piece(w, body(p.who), b, content);
}
fn leave_world(s: Session&, w: world::World&, who: core::PlayerId) {
    end_strokes(s, who.slot);
    s.seats[who.slot].holds = false;
    s.picks.retain() { it.who != who.slot };
    s.crowd.retain() { it.who.slot != who.slot };
    world::remove_piece(w, body(who));
}
// Whoever may not fly is checked: no faster than running with some room for falling and lag. After world code has moved
// somebody, old places of their device do not count until it has followed, for 2 seconds at most.
fn pose(s: Session&, w: world::World&, o: const Order&, x: Command.Pose) -> Answer {
    for &p in s.crowd {
        if p.who.slot != o.from.slot { continue; }
        let seat .= s.seats[p.who.slot];
        let way = long(between(x.at, p.at)) / 16.0;                         // metres
        if p.placed > seat.posed && way > 8.0 && o.tick - p.placed < 120 { return Answer.Gone; }
        if !has(s, o.from, FLY) && way > (s.rules[RUN_SPEED] * 2.0 + 30.0) * ((o.tick - seat.posed + 30) / 60.0) { return Answer.Right; }
        p.at = x.at;
        p.look = x.look;
        p.stance = x.stance;
        seat.posed = o.tick;
        put_body(w, p);
        return Answer.Done;
    }
    return Answer.Gone;
}
