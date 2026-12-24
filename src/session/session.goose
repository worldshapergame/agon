// src/session/session.goose (WS8): the only owner of change. Everything that changes a world is an order in the list of a tick.
// Contract: docs/ARCHITECTURE.md §10.10. How it works: §12 there, docs/plans/ws8-session-core-and-replay.md.
//
// Files of this package: act.goose (rights and what each command does), undo.goose, stroke.goose, pick.goose, pack.goose (orders as bytes), frame.goose (exact places),
// rules.goose, piece.goose (.agonpiece), past.goose (the orders of the last minutes), store.goose, save.goose and far.goose (world files), recording.goose, join.goose, repair.goose and fetch.goose (for net).
import std;
import core;
import data;
import world;
import solid;
import matter;
import logic;
import binary;
import os;
import dictionary;
import .rules;
import .frame;
import .pack;
import .act;
import .undo;
import .shown;
import .stroke;
import .pick;
import .piece;
import .past;
import .store;
import .save;
import .far;
import .recording;
import .join;
import .fetch;
import .memory;
import .repair;
namespace session;

enum Role { Alone, Host, Guest }
enum Right { Owner, Builder, Player, Watcher }
struct Person {
    who: core::PlayerId = core::PlayerId { .. }, name: u8[..24] = "", right: Right = Right.Builder, hosting: bool = false,
    at: core::FinePos = core::FinePos { .. }, look: i16[2] = [0; 2], stance: u8 = 0,
    body: u64 = 0,                                               // the look: first 8 bytes of the hash of an .agonpiece
    placed: i64 = 0,                                             // tick when world code last moved them; their device jumps there
}
struct Stroke {
    tool: u32 = 0, act: Act = Act.Add, recipe: u32 = 0, level: i8 = 0, radius: i32 = 0, blend: i32 = 0, amount: i32 = 0,
    along: i16[3] = [0; 3],                                      // direction in 1/16384: plane of Flatten, stream of Pour and Push
}
enum Act { Add, Remove, Smooth, Sharpen, Flatten, Grab, Paint, Pour, Take, Heat, Charge, Push }
enum Picking {
    Cells { on: core::PieceId, box: core::CellBox, level: i8 }, Connected { on: core::PieceId, at: core::FinePos, same_recipe: bool, reach: i32 },
    Shape { id: core::EditId }, Piece { id: core::PieceId }, Part { id: core::PartId },
}
enum Talk { Message, Note, Tell, Sound, Ping }                   // to world code; to a mod's screen; a text; a sound (its name); look here
enum Running { On, Off, OneStep }

enum Command {                                                   // whole numbers and exact values only
    StrokeStart { stroke: u32, brush: Stroke, on: core::PieceId, at: core::FinePos },   // on: the ground or a piece; places are in its frame
    StrokePoint { stroke: u32, step: i16[3], pressure: u8 },
    StrokeEnd { stroke: u32 },
    ChangeEntry { entry: u32, brush: Stroke },                   // other values for an own earlier stroke
    AddShape { id: core::EditId, edit: world::Edit },            // id 0: the next one; world code brings its own from reserve()
    SetShape { id: core::EditId, edit: world::Edit },
    RemoveShape { id: core::EditId },
    Matter { brush: matter::Brush },
    Pick { group: u32, what: Picking, on: bool },                // selections are built on every device
    MovePicked { group: u32, id: core::PieceId, to: world::Piece, keep: bool },   // the selection becomes a piece there; keep: a copy
    RemovePicked { group: u32 },
    PlacePiece { id: core::PieceId, file: u64, to: world::Piece },   // file: first 8 bytes of the hash of an .agonpiece
    SetPiece { id: core::PieceId, to: world::Piece },            // move, turn, scale, pin down or let loose
    RemovePiece { id: core::PieceId },
    Hold { piece: core::PieceId, grip: core::FinePos, to: core::FinePos, on: bool },   // carry a loose piece by this point
    PlacePart { id: core::PartId, part: logic::Part },           // id as with AddShape
    RemovePart { id: core::PartId },
    Wire { a: logic::Pin, b: logic::Pin, on: bool },
    Knob { part: core::PartId, knob: u8, value: i32 },
    Use { part: core::PartId, down: bool },                      // button, lever, door: allowed for more people than Knob
    NewMaterial { like: u32, name: u8[..32] },
    MaterialValue { recipe: u32, field: u16, value: f64 },
    Rule { rule: u16, value: f64 },
    Undo { whose: core::PlayerId, entry: u32 },
    Redo { whose: core::PlayerId, entry: u32 },
    Run { how: Running },                                        // matter and circuits stand still or go on; building works in both
    Pose { at: core::FinePos, look: i16[2], stance: u8 },        // also moves the player's body, piece 1 to 16
    Say { what: Talk, to: core::PlayerId, mod: u16 /* place in the set */, name: u8[..24], value: f64, at: core::FinePos,
          text: u8[..120] },
    // only from the host
    Drive { pin: logic::Pin, millivolts: i32, on: bool },        // world code holds a pin at a voltage
    MovePlayer { who: core::PlayerId, to: core::FinePos },
    Join { person: Person },
    Leave { who: core::PlayerId },
    NewHost { who: core::PlayerId },                             // from the next tick on this player's device orders
    SetRight { who: core::PlayerId, right: Right },
    UseMods { world_hash: u64 },
}
struct Order { tick: i64 = 0, from: core::PlayerId = core::PlayerId { .. }, seq: u32 = 0, refused: bool = false, command: Command }
struct Entry {                                                   // one step of a player's history: one command, or one whole stroke
    id: u32 = 0, tick: i64 = 0, undone: bool = false, at: core::FinePos = core::FinePos { .. },
    was: f64 = 0.0, first: Command,                              // first: says what it was; was: the value before, for materials, rules, knobs
}
enum Why { Right, Area, Mod, Gone, Limit }                       // not allowed; protected; a mod said no; already gone; too big or too much
struct Refusal { own: u32 = 0, why: Why = Why.Right }

let CHECKS = 1280;                                               // check values that are kept: more than ten minutes
struct Check { tick: i64 = 0, have: u8 = 0, part: u64[4] = [0; 4] }           // edits and bricks (with the session); matter; solids; circuits

root struct Session {
    role: Role = Role.Alone,
    ready: bool = false,                                         // a world is open
    me: core::PlayerId = core::PlayerId { .. }, own: u32 = 0,    // who I am, my newest number
    visits: u8 = 255,                                            // the slot of whom this player wants to go to; `player` does it in the next frame

    // the exact state: equal on every device, part of every snapshot
    tick: i64 = 0,                                               // the newest tick that ran
    data: u64 = 0, no_data: bool = false,                                       // of this device, not of the world: the hash of the data that `reload` read last; no_data: the world changed to other data (UseMods), and they are not here yet
    seed: u64 = 0, style: u32 = 0, mods: u64 = 0, host: core::PlayerId = core::PlayerId { .. }, run: Running = Running.On,
    next_id: u32 = 64, next_world: u32 = 0x80000000, start: core::FinePos = core::FinePos { .. },
    mix: u64 = 0,                                                // folds in every order and what became of it
    age: u32 = 0,                                                // how often this world went back to a save point: ticks before that are another past
    ran: u32 = 0,                                                // in which of the last ticks matter ran; bit 0: the newest. A paused world has no results
    rules: f64[64] = [0.0; 64],
    crowd: Person[..16] = [], seats: Seat[16] = [Seat { .. }; 16],
    entries: Entry[>..] = [], notes: Note[>..] = [], deeds: u8[>..] = [], dabs: Dab[>..] = [], tracks: Dab[>..] = [],
    picks: Picked[>..<] = [], wires: Wired[>..<] = [], brushes: matter::Brush[>..] = [],
    lies: dictionary<u32, core::FinePos> = dictionary<u32, core::FinePos> {}, lies_kept: i64 = 0,       // where the shapes and pieces are that the lists above name
    jobs: Job[..64] = [], busy: bool = false, doing: u32 = 0, rest: i64 = 0, step: i32 = 0, fresh: u8[>..] = [],

    // the tick under way
    open: bool = false, begun: i64 = 0, taken: i64 = 0, left: i32 = 0,       // begun: the world has begun this tick; taken: its late results are in
    now: Order[>..] = [], players: i64 = 0,                      // the orders of this tick; how many are not from world code
    readings: matter::Reading[>..] = [], fresh_world: u8[>..] = [],

    // commands on their way
    inbox: Order[>..<] = [], heard: u32[16] = [0; 16],           // alone and host: for the next tick; the newest number that came from each player
    waiting: Order[>..<] = [], ahead: Order[>..<] = [], ahead_to: i64 = 0,   // guest: own ones without an answer; lists of later ticks
    world_seq: u32 = 0,

    // for this device, since the last frame
    done: u32[>..] = [], turned_down: Refusal[>..] = [], talks: Order[>..] = [], seen: matter::Event[>..] = [],

    profile: core::Profile = core::Profile { .. },              // what the player calls itself, and whether it wants to be asked: for `net`

    // files of pieces
    pieces: Known[>..<] = [], contents: u8[>..] = [],
    fetches: Fetch[16] = [Fetch { .. }; 16], fetched: u8[>..] = [], errands: Errand[>..<] = [], hinted: u64[>..<] = [],      // files on their way: fetch.goose

    // the clock
    hurries: bool = false, had: i32 = 0, from: f64 = 0.0, until: f64 = 0.0, spent: f64 = 0.0,          // guest that is behind: ticks in this picture, when they began, how long they may take, how long they took; seconds of this device, never part of the world
    due: i32 = 0, last_ms: f64 = -1.0, over: f64 = 0.0, delay: f32 = 0.0, uneven: f32 = 0.0, reserve: f64 = 2.0, since: i32 = 0, even: bool = true,

    // what happened: past.goose
    past: u8[>..] = [], older: u8[>..] = [], lists: i64[>..] = [], older_lists: i64[>..] = [], past_first: i64 = 1, older_first: i64 = 1,
    trail: Trail = Trail { .. }, ahead_trail: Trail = Trail { .. }, marks: Trail[>..] = [], older_marks: Trail[>..] = [],
    mixes: u64[>..] = [], older_mixes: u64[>..] = [],             // `mix` after each of these ticks
    checks: Check[CHECKS] = [Check { .. }; CHECKS], checked: i64 = 0,

    // the file: store.goose, save.goose
    file: u8[>..] = [], held: u8[>..] = [], end: i64 = 16, tail: u8[16] = [0; 16],   // its path, or without one its bytes; where the next record starts, -1: find out; the last bytes
    sections: Section[>..<] = [], homes: dictionary<Spot, i64> = dictionary<Spot, i64> {}, gone: Where[>..] = [], points: Point[>..<] = [],
    far: i64 = 0, levels: u64 = 0, stash: u8[>..] = [], stashed: i64 = 0,      // regions that are not in the world: how many, of which levels; bytes that wait for a save
    newest: i64 = -1, chain: i32 = 0, was_old: bool = false, opened: i64 = 0, lost: i32 = 0,
    saving: bool = false, matter_here: bool = false, raw: u8[>..] = [], pending: Pending[>..] = [], at_pending: i64 = 0, at_byte: i64 = 0, record_at: i64 = 0,
    save_tick: i64 = 0, save_name: u8[..48] = "", saved_ms: f64 = -1.0, touched: bool = false,
    keeps: Kept[>..<] = [], kept_bytes: u8[>..] = [], stamp: i64 = 0, missing: core::RegionKey[>..] = [],      // stamp: counts the changes of kept sections
    memory: u8[>..] = [], memory_tick: i64 = 0, memory_stamp: i64 = 0, memory_size: i64 = 0, memory_here: bool = false, image_stamp: i64 = 0,       // a round of them: memory.goose
    copy_to: u8[>..] = [], copying: bool = false, copied: i32 = 0,             // a guest keeps a copy: the file it goes to; 1 it is there, -1 it could not be written
    wish_point: u8[..48] = "", back_to: i64 = -1, has_wish: bool = false, wish_seed: u64 = 0, wish_style: u32 = 0,
    trouble: u8[..160] = "",

    // guests of a host, and a guest itself: join.goose
    guests: Guest[16] = [Guest { .. }; 16], wish_image: bool = false, no_image: i32 = 0, image_comes: bool = false, image: u8[>..] = [], images: Image[>..<] = [], image_trail: Trail = Trail { .. }, image_me: core::PlayerId = core::PlayerId { .. },
    arriving: u8[>..] = [], arriving_size: i64 = 0, arriving_tick: i64 = 0, arrived: bool = false, says: u8 = 0,
    host_checks: Check[>..<] = [], compared: i64 = 0, differed: Verdict[>..] = [], again: bool = false, worlds: i64 = 0,     // again: has asked for the state once more; worlds: how many it has got

    mine: Mine[>..] = [], mine_bytes: u8[>..] = [], all_please: bool = false, filled: i64 = 0, repaired: i64 = -1000000, has: Mine[>..] = [],       // repair.goose. Guest: what it has; Host: what guests have
    profile_seen: u32 = 0,                                                       // the version of the settings that was read last
    from_data: f64[64] = [0.0; 64],
}

// ── Asking ──────────────────────────────────────────────────────────────────────────────

fn role(s: const Session&) -> Role { return s.role; }
fn tick(s: const Session&) -> i64 { return if s.open { s.tick + 1 } else { s.tick }; }        // the open one, or the newest that ran
fn me(s: const Session&) -> core::PlayerId { return s.me; }
fn people(s: const Session&) -> const Person[:] { return s.crowd[..]; }
fn rule(s: const Session&, name: const u8[:]) -> f64 { let i = rule_index(name);  return if i < 0 { 0.0 } else { s.rules[i] }; }
fn rule_number(s: const Session&, name: const u8[:]) -> u16, bool { let i = rule_index(name);  return if i < 0 { 0 } else { i as! u16 }, i >= 0; }
fn running(s: const Session&) -> bool { return s.run != Running.Off; }
fn stroke(s: const Session&, who: core::PlayerId, stroke: u32) -> Stroke, core::FinePos, bool {   // under way: brush and place in the world
    let i = open_stroke(s, who.slot, stroke);
    if i < 0 { return Stroke { .. }, core::FinePos { .. }, false; }
    let k = s.seats[who.slot].strokes[i];
    return k.brush, k.tip, true;
}
fn talk(s: const Session&) -> const Order[:] { return s.talks[..]; }                          // Say orders for this device since the last frame
fn events(s: const Session&) -> const matter::Event[:] { return s.seen[..]; }                 // what happened in matter, taken in since the last frame
fn history(s: const Session&, who: core::PlayerId) -> const Entry[:] {                        // personal undo list, newest last
    let base = who.slot as i64 * MOST_ENTRIES;
    if who.slot > 15 || base >= s.entries.len { return s.entries[0..0]; }
    return s.entries[base..base + s.seats[who.slot].entries];
}

// ── Commands come in ────────────────────────────────────────────────────────────────────

fn submit(s: Session&, command: Command) -> u32 {                // own number, used to end the preview
    s.own += 1;
    if !s.ready || !fits(command) { s.turned_down.push(Refusal { own: s.own, why: Why.Limit });  return s.own; }
    if !may(s, command) { s.turned_down.push(Refusal { own: s.own, why: Why.Right });  return s.own; }
    let o = Order { from: s.me, seq: s.own, command: command, .. };
    if s.role == Role.Guest { add_order(s.waiting, o); } else { s.heard[s.me.slot] = s.own;  add_order(s.inbox, o); }
    return s.own;
}
// "Go to Ana": from a page. Only for whoever may fly, because the others are checked for how fast they are. False: not possible.
fn may_visit(s: const Session&, who: core::PlayerId) -> bool { return s.ready && who.slot < 16 && who.slot != s.me.slot && person(s, who) != null && has(s, s.me, FLY); }
fn visit(s: Session&, who: core::PlayerId) -> bool {
    if !may_visit(s, who) { return false; }
    s.visits = who.slot;
    return true;
}
// A newer place of a player, or of the hand that carries something, makes an older one pointless that nobody has seen yet.
fn add_order(list: Order[>..<]&, o: const Order&) {
    fn is_pose(c: const Command&) -> bool { return match c { Pose => true, Hold h => h.on, _ => false }; }
    fn same(a: const Command&, b: const Command&) -> bool {
        return match a { Pose => match b { Pose => true, _ => false }, Hold h => match b { Hold g => h.on && g.on && h.piece.id == g.piece.id, _ => false }, _ => false };
    }
    if is_pose(o.command) {
        for i in 0..list.len {
            let k = list.len - 1 - i;
            if list[k].from.slot == o.from.slot && same(list[k].command, o.command) { list.remove_at(k);  break; }
            if i > 200 { break; }
        }
    }
    list.push(copy(o));
}
fn may(s: const Session&, command: const Command&) -> bool {     // would my role allow this? for greying out
    return s.ready && !for_host_only(command) && allowed(s, s.me, command);
}
fn finished(s: Session&, out: u32[>..]&, refused: Refusal[>..]&) {            // own commands that took effect or were turned down
    out.append(s.done);
    refused.append(s.turned_down);
    s.done.clear();
    s.turned_down.clear();
}

// Host: a guest's command. False: out of range, or only the host may give it, or far too many of them.
fn receive(s: Session&, o: const Order&) -> bool {
    if s.role != Role.Host || o.from.slot > 15 || person(s, o.from) == null { return false; }
    if o.seq <= s.heard[o.from.slot] { return true; }                         // repeated by the network
    if !fits(o.command) || for_host_only(o.command) { return false; }
    var many = 0;
    for &x in s.inbox { if x.from.slot == o.from.slot { many += 1; } }
    if many >= 4096 { return false; }
    s.heard[o.from.slot] = o.seq;
    var n = copy(o);
    n.refused = false;
    add_order(s.inbox, n);
    return true;
}
fn waiting(s: const Session&) -> const Order[:] { return s.waiting[..]; }     // guest: own commands without an answer yet

// World code: into the open tick, after the players' commands. If it says the same thing twice in a tick, the newest counts.
fn submit_world(s: Session&, command: Command, mod: u16) {
    if !fits(command) { return; }
    var o = Order { from: core::PlayerId { slot: 255 }, command: command, .. };
    match command { Say x => { o.command = Command.Say { what: x.what, to: x.to, mod: mod, name: x.name, value: x.value, at: x.at, text: x.text }; }, _ => {} }
    if s.open {
        for i in s.players..s.now.len { if replaces(o.command, s.now[i].command) { s.now[i].command = o.command;  return; } }
        if s.now.len - s.players < 1024 { s.world_seq += 1;  o.seq = s.world_seq;  o.tick = s.tick + 1;  s.now.push(o);  return; }
    }
    for &x in s.inbox { if x.from.slot == 255 && replaces(o.command, x.command) { x.command = o.command;  return; } }
    if s.inbox.len < 65536 { s.inbox.push(o); }
}
fn replaces(new: const Command&, old: const Command&) -> bool {
    return match new {
        Knob x => match old { Knob y => x.part.id == y.part.id && x.knob == y.knob, _ => false },
        Drive x => match old { Drive y => x.pin.part.id == y.pin.part.id && x.pin.pin == y.pin.pin, _ => false },
        Rule x => match old { Rule y => x.rule == y.rule, _ => false },
        MaterialValue x => match old { MaterialValue y => x.recipe == y.recipe && x.field == y.field, _ => false },
        SetPiece x => match old { SetPiece y => x.id.id == y.id.id, _ => false },
        MovePlayer x => match old { MovePlayer y => x.who.slot == y.who.slot, _ => false },
        _ => false,
    };
}
fn reserve(s: Session&) -> u32 { s.next_world += 1;  return s.next_world - 1; }                // host, world code: an id that is valid at once and forever
fn random(s: Session&, purpose: u32) -> u32 { return core::rand(s.seed, tick(s), core::CellPos { .. }, purpose); }   // from seed, tick and purpose

// Host: a slot for a guest; gives Join. False: the world is full.
fn enter(s: Session&, name: const u8[:], right: Right) -> core::PlayerId, bool {
    let most = s.rules[PLAYERS];
    for slot: u8 in 0..16 {
        if slot >= most { break; }
        let who = core::PlayerId { slot: slot };
        if person(s, who) != null || is_coming(s, who) || s.guests[slot].how != Coming.No { continue; }
        s.heard[slot] = 0;
        s.inbox.push(Order { from: core::PlayerId { slot: 255 }, command: Command.Join { person: Person { who: who, name: fitted_name(name), right: right, at: beside(s, slot), .. } }, .. });
        return who, true;
    }
    return core::PlayerId { slot: 255 }, false;
}
// Whoever leads says how it is called. A new world has only somebody without a name. Nothing happens when everybody knows it already.
fn introduce(s: Session&, name: const u8[:]) {
    let me = person(s, s.me);
    if !me || s.role == Role.Guest || !s.ready { return; }
    let new = fitted_name(name);
    if new.len == 0 || me.name == new || is_coming(s, s.me) { return; }
    var same = copy(me);
    same.name = new;
    s.inbox.push(Order { from: core::PlayerId { slot: 255 }, command: Command.Join { person: same }, .. });
}
fn is_coming(s: const Session&, who: core::PlayerId) -> bool {
    for &x in s.inbox { if match x.command { Join y => y.person.who.slot == who.slot, _ => false } { return true; } }
    return false;
}
fn fitted_name(name: const u8[:]) -> u8[..24] {                                // whole letters only, so that a cut name stays readable
    var n = min(name.len, 24);
    while n > 0 && n < name.len && name[n] & 0xc0 == 0x80 { n -= 1; }
    return name[..n];
}
fn beside(s: const Session&, slot: u8) -> core::FinePos {                      // two metres from the host, everybody at another side
    var at = s.start;
    for &p in s.crowd { if p.who.slot == s.me.slot { at = p.at; } }
    let side = [32, 0, -32, 0, 23, -23, -23, 23];
    let k = slot as i64 % 8;
    at.cell = plus(at.cell, core::CellPos { x: side[k], z: if k < 4 { side[(k + 1) % 4] } else { side[(k + 1) % 4 + 4] }, .. });
    return at;
}
fn gone(s: Session&, who: core::PlayerId) {                                    // host: gives Leave
    if who.slot < 16 { s.guests[who.slot] = Guest { .. };  fetch_forget(s, who.slot); }
    s.inbox.retain() { match it.command { Join y => y.person.who.slot != who.slot, _ => true } };
    if person(s, who) == null { return; }
    s.inbox.retain() { it.from.slot != who.slot };
    s.inbox.push(Order { from: core::PlayerId { slot: 255 }, command: Command.Leave { who: who }, .. });
}

// ── The clock ───────────────────────────────────────────────────────────────────────────

// How many ticks are due in this frame. Called once per frame, before the ticks; it also ends the lists "since the last frame".
//
// On a screen with about 60 Hz one frame is one tick, so nothing stutters; only when the time says that a whole tick is missing or
// too much, a frame gets one more or none. At other rates ticks come by time, and pictures are drawn between two of them.
fn clock(s: Session&, now_ms: f64, screen_hz: f32) {
    s.talks.clear();
    s.seen.clear();
    let passed = if s.last_ms < 0.0 { 1000.0 / 60.0 } else { now_ms - s.last_ms };
    s.last_ms = now_ms;
    s.even = screen_hz > 57.0 && screen_hz < 63.0;
    let ticks = if passed < 0.0 { 1.0 } else if passed > 250.0 { 15.0 } else { passed * 0.06 };
    let guest = s.role == Role.Guest;
    let have = s.ahead_to - s.tick;
    let want = reserve_ticks(s);
    let rest = clamp(passed - s.spent * 1000.0, 0.0, 1000.0);                   // milliseconds that everything but the ticks took since the last picture
    s.hurries = false;  s.had = 0;  s.spent = 0.0;  s.from = time();
    if guest {
        // Behind by more than usual: after a break, just joined, or because this device draws only a few pictures a second. The host does not wait.
        // At 30 pictures a second and more, 8 ticks in a picture catch up quickly, and the picture stays smooth. With fewer pictures all missing ticks are due, and time decides how many of them run
        // now (`enough`): up to three times as long as everything else takes. A fixed number is too small for somebody: with 8 whoever drew 5 pictures a second fell behind for ever.
        if have > want + 12.0 || ticks > 3.0 && have > want + 1.0 {
            let few = rest > 34.0;
            s.due = (have - want) as! i32;  if !few { s.due = min(s.due, 8); }
            s.over = 0.0;  s.reserve = want;
            s.hurries = true;  s.until = s.from + (if few { min(rest * 3.0, 600.0) } else { 34.0 }) / 1000.0;
            return;
        }
        s.reserve += (have - s.reserve) * 0.05;                                 // averaged over about a third of a second
    }
    let off = if guest { s.reserve - want } else { 0.0 };                       // how much too far behind
    if s.even {
        s.due = 1;
        s.over += ticks - 1.0;
        if s.over > 1.5 { let more = min(s.over as! i32, 3);  s.due += more;  s.over -= more; }
        else if s.over < -1.5 { s.due = 0;  s.over += 1.0; }
        s.over = clamp(s.over, -2.0, 4.0);
        s.since += 1;
        if s.since >= 20 && abs(off) > 1.0 {                                    // one tick in 20: 5 %
            s.since = 0;
            if off > 0.0 { s.due += 1;  s.reserve -= 1.0; } else if s.due > 0 { s.due -= 1;  s.reserve += 1.0; }
        }
    } else {
        s.over += ticks * (1.0 + clamp(off * 0.02, -0.05, 0.05));
        s.due = min(s.over as! i32, if guest { 8 } else { 4 });
        s.over = min(s.over - s.due, 1.0);                                      // too slow: time is lost, the world runs slower
    }
    if guest && s.due > have { s.due = have as! i32; }                          // the list has not arrived: wait
}
fn enough(s: const Session&) -> bool { return s.hurries && s.had >= 4 && time() >= s.until; }              // the rest of the missing ticks waits for the next picture
// Guest: seconds of the world that have arrived and have not run yet, beyond the usual reserve. What the player sees is so old.
fn behind(s: const Session&) -> f64 { return if s.role == Role.Guest && s.ready { max(s.ahead_to - s.tick - reserve_ticks(s) - 1.0, 0.0) / 60.0 } else { 0.0 }; }
// How many ticks a guest stays behind the newest list, on average: the two ticks of a packet, and what packets come late.
fn reserve_ticks(s: const Session&) -> f64 { return clamp(1.5 + s.uneven * 0.24, 2.0, 8.0); }
fn travel(s: Session&, delay_ms: f32, uneven_ms: f32) { s.delay = delay_ms;  s.uneven = uneven_ms; }      // guest: what net measured; uneven: the average difference from the average delay
fn between_ticks(s: const Session&) -> f32 { return if s.even { 1.0 } else { clamp(s.over, 0.0, 1.0) as f32 }; }          // 0 to 1: from the tick before the newest to the newest, for smooth pictures at 90 and 120 Hz

// ── One tick ────────────────────────────────────────────────────────────────────────────

var late = matter::Late { .. };                                                 // only filled and emptied inside open_tick
var acts = matter::Acts { .. };                                                 // only inside run_tick

// Guest: the host's mods have changed, and this device has not read the new data yet. No tick runs with other data than at the host. The host itself
// never waits, else everybody would stand still: it orders UseMods only when it has the data.
fn waits_for_data(s: const Session&) -> bool { return s.no_data && s.role == Role.Guest; }
// Takes in what the chips found out LATE ticks ago and closes the list. False: nothing is due, or something is still on its way.
fn open_tick(s: Session&, w: world::World&, m: matter::Matter&) -> bool {
    if s.arrived && !s.open { return true; }                                    // a world from a host: run_tick opens it
    s.spent = time() - s.from;
    if !s.ready || s.open || s.due <= 0 || waits_for_data(s) { return false; }
    if enough(s) { s.due = 0;  return false; }
    let t = s.tick + 1;
    if s.role == Role.Guest && (s.ahead_to < t || lacks_piece(s, t)) { return false; }
    if s.begun < t {
        bring_near(s, w);                                                       // regions that lie in the file
        if !world::begin_tick(w, t) { return false; }
        s.begun = t;
    }
    if s.taken < t {
        late.readings.clear();  late.bricks.clear();  late.events.clear();  late.moved.clear();  late.bent.clear();  late.broken.clear();
        let there_is_one = (s.ran >> 3) & 1 != 0;                               // LATE - 1
        // The work of a tick goes to the chip at the end of a picture, so without waiting for it only four ticks could run in one: a guest that is behind would never catch up in a world with loose matter
        if there_is_one && !matter::late(m, t, late, s.hurries) { return false; }
        take_in(s, w);
        s.taken = t;
    }
    if s.role == Role.Guest && !has_places(s, w, t) { return false; }           // it touches a region that has not arrived yet
    s.due -= 1;
    s.had += 1;
    s.open = true;
    s.now.clear();
    if s.role == Role.Guest { take_ahead(s, t); } else { take_inbox(s, t); }
    return true;
}
fn take_in(s: Session&, w: world::World&) {
    for &b in late.bricks { world::settle(w, b); }
    for &x in late.moved {
        let p, there = world::piece(w, x.id);
        let n = world::Piece { at: x.at, turn: x.turn, scale: p.scale, loose: p.loose, by: p.by };
        if there && x.id.id > 16 { world::set_piece(w, x.id, n);  lies_at(s, x.id.id, x.at, false); }
    }
    for &x in late.bent { world::bend(w, x.id, x.level, x.how); }
    for &x in late.broken {                                                     // a new piece with the next free id, in the order of the list
        let id = core::PieceId { id: next_id(s) };
        let p, there = world::piece(w, x.from);
        let cells = [x.cells];
        world::detach(w, id, cells, x.from, false, x.rough, x.seed);
        let n = world::Piece { at: x.at, turn: x.turn, scale: if there { p.scale } else { 65536 }, loose: true, by: p.by };
        world::set_piece(w, id, n);
    }
    s.readings.clear();
    s.readings.append(late.readings);
    s.seen.append(late.events);
}
fn is_about_people(c: const Command&) -> bool { return match c { Join, Leave, SetRight, NewHost => true, _ => false }; }
// The order of a tick: joins, leaves and rights as they came; then the players by slot and number; world code follows later.
fn take_inbox(s: Session&, t: i64) {
    var kept: Order[>..] = [];
    for &o in s.inbox { if is_about_people(o.command) { s.now.push(copy(o)); } }
    for slot: u8 in 0..16 {
        var n = 0;
        for &o in s.inbox {
            if o.from.slot != slot || is_about_people(o.command) { continue; }
            if n < 64 && !waits_for_piece(s, o, t) { s.now.push(copy(o)); } else { kept.push(copy(o)); }
            n += 1;
        }
    }
    s.players = s.now.len;
    for &o in s.inbox {
        if o.from.slot <= 15 || is_about_people(o.command) { continue; }
        if s.now.len - s.players < 1024 && !waits_for_piece(s, o, t) { s.now.push(copy(o)); } else { kept.push(copy(o)); }
    }
    s.inbox.clear();
    for &o in kept { s.inbox.push(copy(o)); }
    for &o in s.now { o.tick = t;  if o.from.slot == 255 && o.seq == 0 { s.world_seq += 1;  o.seq = s.world_seq; } }
}
fn take_ahead(s: Session&, t: i64) {
    for &o in s.ahead { if o.tick == t { s.now.push(copy(o)); } }
    s.ahead.retain() { it.tick > t };
    s.players = s.now.len;
}
fn answered(s: const Session&, own: u32) -> bool { for &o in s.now { if o.from.slot == s.me.slot && o.seq == own { return true; } }  return false; }
fn orders(s: Session&) -> Order[:] { return if s.open { s.now[..] } else { s.now[0..0] }; }   // of the open tick; the host's mods may change them or set refused

fn run_tick(s: Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&, signals: logic::Signal[>..]&) {
    if s.arrived && !s.open { follow(s, w, m, c);  return; }
    if !s.open { return; }
    use_memory(s);
    let t = s.tick + 1;
    let led = s.host.slot;
    s.left = WORK;
    work(s, w, m, c);
    keep_list(s, t);                                                            // as it was ordered, before anything is refused here
    let bytes, kept = packed(s, t);
    s.mix = hash_combine(s.mix, ::hash(bytes));                                 // another list is noticed, also where it changed nothing
    for i in 0..s.now.len {
        let o .= s.now[i];
        if o.from.slot < 16 && o.seq > s.seats[o.from.slot].last && !is_about_people(o.command) { s.seats[o.from.slot].last = o.seq; }
        var why = why_refused(s, o);
        if !o.refused {
            let answer = obey(s, w, m, c, o);
            o.refused = answer != Answer.Done;
            match answer { Done => {}, Right => { why = Why.Right; }, Area => { why = Why.Area; }, Mod => { why = Why.Mod; }, Gone => { why = Why.Gone; }, Limit => { why = Why.Limit; } }
        }
        s.mix = hash_combine(s.mix, ::hash((o.seq as u64 << 9) | (o.from.slot as u64 << 1) | (if o.refused { 1 } else { 0 })));
        if o.from.slot == s.me.slot { if o.refused { s.turned_down.push(Refusal { own: o.seq, why: why }); } else { s.done.push(o.seq); } }
        match o.command {
            Say x => { if !o.refused && (x.to.slot == s.me.slot || x.to.slot >= 254) { s.talks.push(copy(o)); } },
            _ => {},
        }
    }
    let mine = s.seats[s.me.slot].last;
    let other = s.host.slot != led;                                             // a waiting piece is overtaken by later commands. A new host does not know of it: then the answer is no
    for &o in s.waiting { if other && o.seq <= mine && piece_of(o.command) != 0 && !answered(s, o.seq) { s.turned_down.push(Refusal { own: o.seq, why: Why.Gone }); } }
    s.waiting.retain() { it.seq > mine || (!other && piece_of(it.command) != 0 && !answered(s, it.seq)) };
    acts.brushes.clear();
    acts.joints.clear();
    let runs = s.run != Running.Off;
    s.ran = s.ran << 1 | (if runs { 1 } else { 0 });
    if runs {
        acts.brushes.append(s.brushes);
        s.brushes.clear();
        logic::step(c, t, s.readings, acts, signals);
        for &p in s.crowd {
            let seat .= s.seats[p.who.slot];
            if !seat.holds { continue; }
            let held, there = world::piece(w, seat.piece);
            if !there || !held.loose { seat.holds = false;  continue; }
            acts.joints.push(solid::Joint { b: seat.piece, kind: solid::JointKind.Hand, at: seat.to, to: seat.grip, force: s.rules[STRENGTH] as! i32, .. });
        }
        matter::step(m, w, t, acts, logic::senses(c), s.rules[AWAKE] as! i32);
        if s.run == Running.OneStep { s.run = Running.Off; }
    }
    s.mix = hash_combine(s.mix, ::hash(s.next_id) ^ ::hash(s.next_world as u64 << 32) ^ ::hash(s.jobs.len << 8));
    s.tick = t;
    s.mixes.push(s.mix);
    s.open = false;
    s.readings.clear();
    if t % 30 == 0 { s.checks[t / 30 % CHECKS] = Check { tick: t, have: if runs { 9 } else { 15 }, part: [hash_combine(world::hash(w), s.mix), 0, 0, logic::hash(c)] }; }
    ask_checks(s, m);
    if s.role == Role.Guest { compare_host(s);  if s.says == 4 && s.again && !s.all_please && s.mine.len == 0 { gather(s, w); } }
    if s.now.len > 0 { s.touched = true; }                                      // worth an autosave
    if t % 256 == 0 && !s.busy { forget_places(s);  tidy_up(s); }
    put_away(s, w);
    if s.role == Role.Host && s.host.slot != led && s.host.slot != s.me.slot { set_role(s, Role.Guest);  s.worlds = max(s.worlds, 1);  s.back_to = -1; }      // NewHost: from now on somebody else orders
    if s.back_to >= 0 { back(s, w, m, c); }
}

// An order that came refused: a mod of the host said no, or nobody has the file of a piece.
fn why_refused(s: const Session&, o: const Order&) -> Why {
    match o.command { PlacePiece x => { let file, there = known_piece(s, x.file);  if !there { return Why.Gone; } }, _ => {} }
    return Why.Mod;
}

// ── Check values: every 30th tick; matter and solids answer some ticks later ────────────

fn ask_checks(s: Session&, m: matter::Matter&) {
    for i in 1..5 {
        let t = (s.tick / 30 - 4 + i) * 30;
        if t <= 0 { continue; }
        let k .= s.checks[t / 30 % CHECKS];
        if k.tick != t || k.have == 15 { continue; }
        if k.have & 2 == 0 { let h, ok = matter::hash(m, t);  if ok { k.part[1] = h;  k.have = k.have | 2; } }
        if k.have & 4 == 0 { let h, ok = solid::hash(t);  if ok { k.part[2] = h;  k.have = k.have | 4; } }
    }
}
// The check value of a tick. False: none, or something is still on its way. What has not come after half a second never will (a world
// without matter gives no answer): `have` says which parts are there.
fn check(s: const Session&, tick: i64) -> Check, bool {
    let k = s.checks[tick / 30 % CHECKS];
    return k, k.tick == tick && tick % 30 == 0 && (k.have == 15 || s.tick >= tick + 30);
}
fn differs(a: const Check&, b: const Check&) -> i32 {                           // the first part that both have and that is not the same: 0 edits and bricks, 1 matter, 2 solids, 3 circuits; -1: none
    let both = (a.have & b.have) as i64;
    for i in 0..4 { if ((both >> i) & 1) != 0 && a.part[i] != b.part[i] { return i as! i32; } }
    return -1;
}

// ── Opening, closing, files: plan ws8-saves.md ──────────────────────────────────────────

// A new world with one player, its owner.
fn begin_world(s: Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&, d: const data::Store&, seed: u64, style: u32) {
    forget(s);
    put_start(s.held);                                                          // saves of a world without a file stay in memory
    s.seed = seed;
    s.style = style;
    rules_from(d, s.rules);
    for i in 0..64 { s.from_data[i] = s.rules[i]; }
    world::create(w, style, seed);
    matter::create(m, s.rules[AWAKE] as! i32);
    logic::create(c);
    s.start = ground(w);
    s.ready = true;
    s.inbox.push(Order { from: core::PlayerId { slot: 255 }, command: Command.Join { person: Person { name: "", right: Right.Owner, hosting: true, at: s.start, .. } }, .. });
}
// Where the first player starts: the surface in the middle of the world. Only the host looks for it, once. If a body has no room there
// (a cliff, a cleft), the nearest place that has some: eight directions, 16 m further each time.
fn ground(w: const world::World&) -> core::FinePos {
    for far in 0..5 {
        for way in 0..8 {
            let at = surface(w, core::CellPos { x: far * 256 * ROUND[way], z: far * 256 * ROUND[(way + 2) % 8], .. });
            for up in 0..5 {                                                    // a slope: up to a metre higher
                let there = core::FinePos { cell: plus(at.cell, core::CellPos { y: up * 4, .. }), sub: at.sub };
                if has_room(w, there) { return there; }
            }
            if far == 0 { break; }
        }
    }
    return surface(w, core::CellPos { .. });
}
let ROUND = [0, 1, 1, 1, 0, -1, -1, -1];
fn surface(w: const world::World&, from: core::CellPos) -> core::FinePos {
    var at = core::FinePos { cell: from, .. };
    for i in 0..200 {
        let d = world::distance(w, at);
        if d > -4096 && d < 4096 { break; }                                     // a sixteenth of a cell
        at = tidy(at.cell, [at.sub[0] as i64, at.sub[1] - d as i64 / 2, at.sub[2]]);
    }
    return at;
}
fn forget(s: Session&) {                                                        // everything of the world that was open
    forget_state(s);
    s.role = Role.Alone;  s.me = core::PlayerId { .. };  s.own = 0;  s.world_seq = 0;
    s.file.clear();  s.held.clear();  s.end = 16;  s.sections.clear();  s.homes.clear();  s.gone.clear();  s.points.clear();
    s.far = 0;  s.levels = 0;  s.stash.clear();  s.stashed = 0;
    s.newest = -1;  s.chain = 0;  s.was_old = false;  s.opened = seconds();  s.lost = 0;
    s.saving = false;  s.raw.clear();  s.pending.clear();  s.saved_ms = -1.0;  s.touched = false;
    s.wish_point.clear();  s.back_to = -1;  s.pieces.clear();  s.contents.clear();
    s.fetched.clear();  s.errands.clear();  s.hinted.clear();  for &f in s.fetches { f = Fetch { .. }; }
    for &g in s.guests { g = Guest { .. }; }  s.wish_image = false;  s.image_comes = false;  s.image.clear();  s.images.clear();
    s.mine.clear();  s.mine_bytes.clear();  s.all_please = false;  s.has.clear();
    s.copy_to.clear();  s.copying = false;  s.copied = 0;
    s.arrived = false;  s.says = 0;  s.again = false;  s.host_checks.clear();  s.compared = 0;  s.differed.clear();  s.worlds = 0;
}
fn forget_state(s: Session&) {                                                  // the exact state, and what waits for the next tick
    s.ready = false;  s.tick = 0;  s.mods = 0;  s.no_data = false;  s.host = core::PlayerId { .. };  s.run = Running.On;
    s.next_id = FIRST_ID;  s.next_world = FIRST_WORLD;  s.start = core::FinePos { .. };  s.mix = 0;  s.age = 0;  s.ran = 0;
    s.crowd.clear();  for &x in s.seats { x = Seat { .. }; }
    s.entries.clear();  s.notes.clear();  s.deeds.clear();  s.dabs.clear();  s.tracks.clear();  s.picks.clear();  s.wires.clear();  s.brushes.clear();
    s.lies.clear();  s.lies_kept = 0;
    s.jobs.clear();  s.busy = false;  s.doing = 0;  s.rest = 0;  s.step = 0;  s.fresh.clear();
    s.open = false;  s.begun = 0;  s.taken = 0;  s.now.clear();  s.players = 0;  s.readings.clear();
    s.inbox.clear();  for &x in s.heard { x = 0; }  s.waiting.clear();  s.ahead.clear();  s.ahead_to = 0;
    s.done.clear();  s.turned_down.clear();  s.talks.clear();  s.seen.clear();
    s.keeps.clear();  s.kept_bytes.clear();  s.missing.clear();
    s.due = 0;  s.over = 0.0;  s.reserve = 2.0;  s.since = 0;
    for &x in s.checks { x = Check { .. }; }
    s.trail = Trail { .. };  s.ahead_trail = Trail { .. };
    forget_past(s);
}
fn reload(s: Session&, d: const data::Store&) {                                 // rules/, worlds/, profile/
    s.data = data::world_hash(d);
    if s.data == s.mods { s.no_data = false; }
    read_profile(s, d);
    var new: f64[64] = [0.0; 64];
    rules_from(d, new);
    for i in 0..rule_count() {
        if new[i] == s.from_data[i] { continue; }
        s.from_data[i] = new[i];
        if s.ready && s.role != Role.Guest { submit_world(s, Command.Rule { rule: i as! u16, value: new[i] }, 0); }     // files change a running world by command, too
        if !s.ready { s.rules[i] = new[i]; }
    }
}
fn read_profile(s: Session&, d: const data::Store&) {
    var own: data::Row<core::Profile>[>..] = [];
    s.profile = core::Profile { .. };
    s.profile_seen = data::version(d, "profile");
    if data::table<core::Profile>(d, "profile", own) { for r in own { if r.name == "player" { s.profile = r.value; } } }
}
// Once per frame: a name the player has just typed on the settings page counts at once. `reload` comes only when files or mods have changed.
fn settings(s: Session&, d: const data::Store&) { if data::version(d, "profile") != s.profile_seen { read_profile(s, d); } }
// ── For net ─────────────────────────────────────────────────────────────────────────────

fn set_role(s: Session&, role: Role) {                                          // opens the world to others, follows a host, or takes over from one
    if s.role == role { return; }
    if s.role == Role.Guest {                                                   // takes over: what was on its way to the host is ordered here
        for &o in s.waiting { s.inbox.push(copy(o)); }
        s.waiting.clear();
        s.ahead.clear();
        for slot in 0..16 { s.heard[slot] = s.seats[slot].last; }
        s.heard[s.me.slot] = s.own;
    }
    if role == Role.Guest {
        for &o in s.inbox { if o.from.slot == s.me.slot { s.waiting.push(copy(o)); } }
        s.inbox.clear();
        s.ahead_to = s.tick;
        s.ahead_trail = s.trail;
    }
    s.role = role;
}
fn take_list(s: Session&, tick: i64, orders: const Order[:]) {                  // guest: the complete list of a tick, also an empty one
    if s.role != Role.Guest || tick != s.ahead_to + 1 { return; }
    for &o in orders { var n = copy(o);  n.tick = tick;  s.ahead.push(n); }
    s.ahead_to = tick;
}
