// tests/session/rights (WS8): what each role may do, limits, and floods of commands: spread over ticks, never lost, and nobody else waits.
import std;
import vec;
import binary;
import core from "../../src/core";
import data from "./toy/data";
import world from "./toy/world";
import solid from "./toy/solid";
import matter from "./toy/matter";
import logic from "./toy/logic";
import session from "../../src/session";
import play from "./toy/play";

var d = data::Store { .. };       var w = world::World { .. };      var m = matter::Matter { .. };
var c = logic::Circuit { .. };    var s = session::Session { .. };
let ANA = core::PlayerId { slot: 1 };
var seq: u32 = 0;

fn begin(right: session::Right) {
    play::start(s, w, m, c, d, 5);
    session::set_role(s, session::Role.Host);
    let who, room = session::enter(s, "Ana", right);
    assert(room && who.slot == 1);
    play::tick(s, w, m, c);
    session::submit(s, session::Command.PlacePart { id: core::PartId { .. }, part: logic::Part { kind: 0, .. } });
    session::submit(s, session::Command.PlacePiece { id: core::PieceId { .. }, file: chair(), to: world::Piece { loose: true, .. } });
    session::submit(s, session::Command.AddShape { id: core::EditId { .. }, edit: world::Edit { .. } });
    play::tick(s, w, m, c);
    seq = 0;
}
fn chair() -> u64 { var file: u8[>..] = [];  let none: u32[..1] = [];  session::piece_wrap("chair", none, s, c, file);  return session::learn(s, file); }
// Ana does it: did it work, and if not, why?
fn does(command: session::Command) -> bool, session::Why {
    seq += 1;
    let o = session::Order { from: ANA, seq: seq, command: command, .. };
    if !session::receive(s, o) { return false, session::Why.Limit; }
    let me = s.me;
    s.me = ANA;                                                      // Ana's own device is told why
    var done: u32[>..] = [];
    var refused: session::Refusal[>..] = [];
    session::finished(s, done, refused);
    done.clear();  refused.clear();
    play::tick(s, w, m, c);
    session::finished(s, done, refused);
    s.me = me;
    assert(done.len + refused.len == 1);
    return done.len == 1, if refused.len > 0 { refused[0].why } else { session::Why.Gone };
}
fn works(command: session::Command) -> bool { let ok, why = does(command);  return ok; }
fn not_allowed(command: session::Command) -> bool { let ok, why = does(command);  return !ok && why == session::Why.Right; }

fn part() -> core::PartId { return core::PartId { id: c.items[0].id }; }
fn thing() -> core::PieceId { for &t in w.things { if t.id > 16 { return core::PieceId { id: t.id }; } }  return core::PieceId { .. }; }
fn brush(act: session::Act) -> session::Stroke { return session::Stroke { act: act, radius: 65536, .. }; }
fn stroke(act: session::Act) -> session::Command { return session::Command.StrokeStart { stroke: seq + 1, brush: brush(act), on: core::PieceId { .. }, at: core::FinePos { .. } }; }
let HERE = core::FinePos { .. };

// The table of docs/MULTIPLAYER.md §13, one line per ability: the lowest right that may.
fn table() {
    let rights = [session::Right.Owner, session::Right.Builder, session::Right.Player, session::Right.Watcher];
    for right, number in rights {
        begin(right);
        let builds = number <= 1;
        let plays = number <= 2;
        assert(works(stroke(session::Act.Add)) == builds && works(stroke(session::Act.Paint)) == builds && works(stroke(session::Act.Heat)) == builds);
        assert(works(session::Command.AddShape { id: core::EditId { .. }, edit: world::Edit { .. } }) == builds);
        assert(works(session::Command.PlacePart { id: core::PartId { .. }, part: logic::Part { .. } }) == builds);
        assert(works(session::Command.Knob { part: part(), knob: 0, value: 1 }) == builds);
        assert(works(session::Command.NewMaterial { like: 0, name: "x" }) == builds && works(session::Command.MaterialValue { recipe: 0, field: 1, value: 1.0 }) == builds);
        assert(works(session::Command.Run { how: session::Running.On }) == builds);
        assert(works(session::Command.Use { part: part(), down: true }) == plays);
        assert(works(session::Command.Hold { piece: thing(), grip: HERE, to: HERE, on: true }) == plays);
        let at = session::people(s)[1].at;
        assert(works(session::Command.Pose { at: at, look: [0, 0], stance: 0 }));
        assert(works(session::Command.Say { what: session::Talk.Ping, to: core::PlayerId { slot: 254 }, mod: 0, name: "", value: 0.0, at: HERE, text: "" }));
        assert(works(session::Command.Rule { rule: 0, value: 5.0 }) == (number == 0) && works(session::Command.SetRight { who: core::PlayerId { slot: 0 }, right: session::Right.Owner }) == (number == 0));
        assert(works(session::Command.Undo { whose: core::PlayerId { slot: 0 }, entry: 1 }) == (number == 0));       // somebody else's history: only the owner
        let far = core::FinePos { cell: core::CellPos { x: at.cell.x + 5000, y: at.cell.y, z: at.cell.z }, .. };
        assert(works(session::Command.Pose { at: far, look: [0, 0], stance: 0 }) == builds);                          // flying is for builders
    }
}
fn rules_change_it() {
    begin(session::Right.Builder);
    let build, there = session::rule_number(s, "roles.build");
    assert(there && works(stroke(session::Act.Add)));
    session::submit(s, session::Command.Rule { rule: build, value: 0.0 });
    play::tick(s, w, m, c);
    assert(not_allowed(stroke(session::Act.Add)) && works(stroke(session::Act.Paint)));
    // Only what is their own.
    let others, there2 = session::rule_number(s, "others");
    session::submit(s, session::Command.Rule { rule: build, value: 1.0 });
    session::submit(s, session::Command.Rule { rule: others, value: 0.0 });
    play::tick(s, w, m, c);
    let first = core::EditId { id: w.items[0].id };
    assert(not_allowed(session::Command.RemoveShape { id: first }) && not_allowed(session::Command.SetShape { id: first, edit: world::Edit { .. } }) && not_allowed(session::Command.RemovePiece { id: thing() }));
    assert(works(session::Command.AddShape { id: core::EditId { .. }, edit: world::Edit { .. } }));
    assert(works(session::Command.RemoveShape { id: core::EditId { id: w.items[w.items.len - 1].id } }));
    // Nobody but the owner may talk: the game itself still tells the host how far its mods are, and every byte arrives as it was sent.
    let talk, there4 = session::rule_number(s, "say");
    session::submit(s, session::Command.Rule { rule: talk, value: 0.0 });
    play::tick(s, w, m, c);
    var bytes: u8[..120] = [];
    for i in 0..120 { bytes.push((i * 37 % 256) as! u8); }
    let all = core::PlayerId { slot: 254 };
    assert(there4 && not_allowed(session::Command.Say { what: session::Talk.Message, to: all, mod: 3, name: "#ready", value: 0.0, at: HERE, text: bytes }));
    assert(not_allowed(session::Command.Say { what: session::Talk.Ping, to: all, mod: 65535, name: "", value: 0.0, at: HERE, text: "" }));
    assert(works(session::Command.Say { what: session::Talk.Message, to: all, mod: 65535, name: "#ready", value: 0.0, at: HERE, text: bytes }));
    var heard = false;
    for &o in session::talk(s) { match o.command { Say x => { if x.name == "#ready" && x.text[..] == bytes[..] { heard = true; } }, _ => {} } }
    assert(heard);
    // Only near the start.
    let area, there3 = session::rule_number(s, "area");
    session::submit(s, session::Command.Rule { rule: area, value: 20.0 });
    play::tick(s, w, m, c);
    let near, why = does(session::Command.AddShape { id: core::EditId { .. }, edit: world::Edit { at: core::FinePos { cell: core::CellPos { x: 300, y: 0, z: 0 }, .. }, .. } });
    assert(near);                                            // 300 cells are 18.75 m
    let far, reason = does(session::Command.AddShape { id: core::EditId { .. }, edit: world::Edit { at: core::FinePos { cell: core::CellPos { x: 330, y: 0, z: 0 }, .. }, .. } });
    assert(!far && reason == session::Why.Area);
    session::submit(s, session::Command.AddShape { id: core::EditId { .. }, edit: world::Edit { at: core::FinePos { cell: core::CellPos { x: 3300, y: 0, z: 0 }, .. }, .. } });
    let before = w.items.len;
    play::tick(s, w, m, c);
    assert(w.items.len == before + 1);                               // not for the owner
}
fn floods() {
    begin(session::Right.Builder);
    // 10,000 at once: 4,096 are taken, the rest is refused before it costs anything; 64 run per tick; the host's own go on at once.
    var taken = 0;
    for i in 0..10000 { let o = session::Order { from: ANA, seq: i as! u32 + 1, command: session::Command.AddShape { id: core::EditId { .. }, edit: world::Edit { recipe: i as! u32, .. } }, .. };  if session::receive(s, o) { taken += 1; } }
    assert(taken == 4096);
    let before = w.items.len;
    for t in 1..65 {
        session::submit(s, session::Command.AddShape { id: core::EditId { .. }, edit: world::Edit { recipe: 77777, .. } });
        play::tick(s, w, m, c);
        assert(w.items.len == before + t * 65);
    }
    assert(s.inbox.len == 0);
    // In the order in which they were given.
    var next: u32 = 0;
    for i in before..w.items.len { if w.items[i].e.recipe != 77777 { assert(w.items[i].e.recipe == next);  next += 1; } }
    // World code: 1,024 per tick, 65,536 may wait.
    for i in 0..100000 { session::submit_world(s, session::Command.Say { what: session::Talk.Note, to: core::PlayerId { slot: 0 }, mod: 0, name: "", value: 0.0, at: HERE, text: "" }, 3); }
    assert(s.inbox.len == 65536);
    session::clock(s, 0.0, 144.0);
    play::tick(s, w, m, c);
    assert(session::talk(s).len == 1024 && s.inbox.len == 65536 - 1024);
    // One place of a player is enough, however often they send it.
    for i in 0..100 { session::submit(s, session::Command.Pose { at: core::FinePos { cell: core::CellPos { x: i, .. }, .. }, look: [0, 0], stance: 0 }); }
    var poses = 0;
    for &o in s.inbox { match o.command { Pose => { poses += 1; }, _ => {} } }
    assert(poses == 1);
}

fn ::main() {
    table();
    rules_change_it();
    floods();
    print("rights, limits and floods: as in the table");
}
