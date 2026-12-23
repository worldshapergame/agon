// tests/session/commands (WS8): what every command does, why it is refused, and that undo and redo bring back exactly the same world.
import std;
import vec;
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
let nobody = core::PlayerId { .. };

fn begin() { play::start(s, w, m, c, d, 7);  var a: u32[>..] = [];  var b: session::Refusal[>..] = [];  session::finished(s, a, b); }
fn run(n: i64) { play::ticks(s, w, m, c, n); }
fn look() -> u64 { return play::look(w, c); }
// Does it and says what became of it.
fn act(command: session::Command) -> session::Answer {
    let own = session::submit(s, command);
    run(1);
    var done: u32[>..] = [];
    var refused: session::Refusal[>..] = [];
    session::finished(s, done, refused);
    for &x in refused { if x.own == own { return answer_of(x.why); } }
    assert(contains(done, own));
    return session::Answer.Done;
}
fn done(a: session::Answer) -> bool { return a == session::Answer.Done; }
fn answer_of(b: session::Why) -> session::Answer {
    return match b { Right => session::Answer.Right, Area => session::Answer.Area, Mod => session::Answer.Mod, Gone => session::Answer.Gone, Limit => session::Answer.Limit };
}
fn is(a: session::Answer, b: session::Why) -> bool { return a == answer_of(b); }
fn cell(x: i64, y: i64, z: i64) -> core::FinePos { return core::FinePos { cell: core::CellPos { x: x, y: y, z: z }, .. }; }
fn last() -> session::Entry { let h = session::history(s, s.me);  return h[h.len - 1]; }
fn undo(entry: u32) -> session::Answer { return act(session::Command.Undo { whose: s.me, entry: entry }); }
fn redo(entry: u32) -> session::Answer { return act(session::Command.Redo { whose: s.me, entry: entry }); }
fn newest_piece() -> core::PieceId { var id: u32 = 0;  for &t in w.things { id = max(id, t.id); }  return core::PieceId { id: id }; }
fn newest_part() -> core::PartId { var id: u32 = 0;  for &t in c.items { id = max(id, t.id); }  return core::PartId { id: id }; }
fn newest_edit() -> core::EditId { var id: u32 = 0;  for &t in w.items { id = max(id, t.id); }  return core::EditId { id: id }; }
fn ball(at: core::FinePos) -> world::Edit { return world::Edit { shape: world::EditShape.Ball { r: 300000 }, at: at, recipe: 2, .. }; }

// Does something that changes the world, turns it around, does it again: the same bits each time. Matter is paused, so nothing else moves.
fn there_and_back(what: const u8[:], command: session::Command) {
    let before = look();
    let why = act(command);
    if !done(why) { print(what, " was refused: ", why);  assert(false); }
    run(3);
    let after = look();
    if before == after { print(what, " changed nothing");  assert(false); }
    let e = last();
    assert(!e.undone);
    for i in 0..3 {
        assert(done(undo(e.id)));
        run(3);
        if look() != before { print(what, " was not taken back, round ", i);  assert(false); }
        assert(is(undo(e.id), session::Why.Gone));
        assert(done(redo(e.id)));
        run(3);
        if look() != after { print(what, " did not come back, round ", i);  assert(false); }
        assert(is(redo(e.id), session::Why.Gone));
    }
}

fn beginning() {
    begin();
    assert(s.tick == 1 && session::people(s).len == 1);
    let p = session::people(s)[0];
    assert(p.right == session::Right.Owner && p.hosting && p.who.slot == 0 && p.placed == 1);
    let body, there = world::piece(w, core::PieceId { id: 1 });
    assert(there && body.by.slot == 0);
    assert(s.rules[session::rule_index("gravity")] == 9.81 && session::rule(s, "world.gravity") == 9.81 && session::rule(s, "nothing") == 0.0);
}

fn strokes() {
    begin();
    act(session::Command.Run { how: session::Running.Off });
    // Five points make one shape and one entry of the history.
    let brush = session::Stroke { recipe: 3, radius: 262144, .. };
    let before = look();
    assert(done(act(session::Command.StrokeStart { stroke: 11, brush: brush, on: core::PieceId { .. }, at: cell(5, 6, 7) })));
    for i in 0..5 { assert(done(act(session::Command.StrokePoint { stroke: 11, step: [1024, 0, -512], pressure: 255 }))); }
    let now, tip, under_way = session::stroke(s, s.me, 11);
    assert(under_way && now.recipe == 3 && tip.cell.x == 10 && tip.cell.y == 6 && tip.cell.z == 4 && tip.sub[2] == 16384);
    assert(done(act(session::Command.StrokeEnd { stroke: 11 })));
    let gone, tip2, still = session::stroke(s, s.me, 11);
    assert(!still);
    assert(w.items.len == 1 && w.dots.len == 5 && w.dots[0].p.r == 256 && session::history(s, s.me).len == 1);
    let after = look();
    let id = last().id;
    assert(done(undo(id)) && look() == before && done(redo(id)) && look() == after && w.dots.len == 5);
    // A tap: no point came, so there is one.
    act(session::Command.StrokeStart { stroke: 12, brush: brush, on: core::PieceId { .. }, at: cell(5, 6, 7) });
    act(session::Command.StrokeEnd { stroke: 12 });
    assert(w.dots.len == 6);
    // Half pressure, half the radius.
    act(session::Command.StrokeStart { stroke: 13, brush: brush, on: core::PieceId { .. }, at: cell(5, 6, 7) });
    act(session::Command.StrokePoint { stroke: 13, step: [0; 3], pressure: 128 });
    act(session::Command.StrokeEnd { stroke: 13 });
    assert(w.dots[6].p.r == 128);
    // Strokes that are not there, that are taken, that are on a body or on nothing.
    assert(is(act(session::Command.StrokePoint { stroke: 99, step: [0; 3], pressure: 1 }), session::Why.Gone));
    assert(is(act(session::Command.StrokeEnd { stroke: 99 }), session::Why.Gone));
    act(session::Command.StrokeStart { stroke: 14, brush: brush, on: core::PieceId { .. }, at: cell(5, 6, 7) });
    assert(is(act(session::Command.StrokeStart { stroke: 14, brush: brush, on: core::PieceId { .. }, at: cell(5, 6, 7) }), session::Why.Gone));
    assert(is(act(session::Command.StrokeStart { stroke: 15, brush: brush, on: core::PieceId { id: 1 }, at: cell(5, 6, 7) }), session::Why.Gone));
    assert(is(act(session::Command.StrokeStart { stroke: 15, brush: brush, on: core::PieceId { id: 4000 }, at: cell(5, 6, 7) }), session::Why.Gone));
    assert(is(act(session::Command.StrokeStart { stroke: 15, brush: session::Stroke { .. }, on: core::PieceId { .. }, at: cell(5, 6, 7) }), session::Why.Limit));
    // A fifth stroke at once ends the oldest one.
    for i in 0..4 { act(session::Command.StrokeStart { stroke: 20 + i as! u32, brush: brush, on: core::PieceId { .. }, at: cell(0, 0, 0) }); }
    assert(is(act(session::Command.StrokePoint { stroke: 14, step: [0; 3], pressure: 1 }), session::Why.Gone));
    assert(done(act(session::Command.StrokePoint { stroke: 20, step: [0; 3], pressure: 1 })));
    // Other values for the first stroke, there and back.
    there_and_back("ChangeEntry", session::Command.ChangeEntry { entry: id, brush: session::Stroke { act: session::Act.Remove, recipe: 1, radius: 100000, .. } });
    assert(is(act(session::Command.ChangeEntry { entry: 4000, brush: brush }), session::Why.Gone));
    assert(is(act(session::Command.ChangeEntry { entry: id, brush: session::Stroke { act: session::Act.Pour, radius: 100000, .. } }), session::Why.Limit));
}

// Brushes on matter act at once while the world runs, and wait while it stands still.
fn pouring() {
    begin();
    let pour = session::Stroke { act: session::Act.Pour, recipe: 1, radius: 262144, amount: 262144, .. };
    act(session::Command.StrokeStart { stroke: 1, brush: pour, on: core::PieceId { .. }, at: cell(0, 300, 0) });
    for i in 0..4 { act(session::Command.StrokePoint { stroke: 1, step: [512, 0, 0], pressure: 255 }); }
    act(session::Command.StrokeEnd { stroke: 1 });
    assert(m.grains.len == 20);
    act(session::Command.Run { how: session::Running.Off });
    let steps = m.steps;
    act(session::Command.StrokeStart { stroke: 2, brush: pour, on: core::PieceId { .. }, at: cell(0, 300, 0) });
    act(session::Command.StrokeEnd { stroke: 2 });
    run(10);
    assert(m.grains.len == 20 && m.steps == steps && s.brushes.len == 1);
    act(session::Command.Run { how: session::Running.OneStep });
    run(5);
    assert(m.grains.len == 25 && m.steps == steps + 1 && !session::running(s));
    act(session::Command.Run { how: session::Running.On });
    assert(session::running(s));
    undo(1);
    run(2);
    assert(m.grains.len < 25);                                       // the opposite brush: not exact, but it takes away
    // On a piece that is turned and moved, a brush acts where the piece is now.
    begin();
    act(session::Command.Run { how: session::Running.Off });
    let file = session::learn(s, simple_piece());
    act(session::Command.PlacePiece { id: core::PieceId { .. }, file: file, to: world::Piece { at: cell(100, 50, 0), turn: core::Turn { q: [0, 11585, 0, 11585] }, .. } });
    let on = newest_piece();
    assert(done(act(session::Command.StrokeStart { stroke: 5, brush: pour, on: on, at: cell(10, 2, 0) })));
    act(session::Command.StrokePoint { stroke: 5, step: [0; 3], pressure: 255 });
    let b = s.brushes[0].at;
    assert(b.cell.y == 52 && abs(b.cell.x - 100) <= 1 && b.cell.z == -10);           // a quarter turn around y: +x becomes -z
    assert(is(act(session::Command.StrokeStart { stroke: 6, brush: session::Stroke { act: session::Act.Heat, radius: 65536, amount: 2000000000, .. }, on: on, at: cell(0, 0, 0) }), session::Why.Limit) == (2000000000.0 / 256.0 > session::rule(s, "hottest")));
}
var made: u8[>..] = [];
fn simple_piece() -> const u8[:] {
    made.clear();
    let parts: u32[..1] = [];
    session::piece_wrap("a chair", parts, s, c, made);
    return made[..];
}

fn shapes() {
    begin();
    act(session::Command.Run { how: session::Running.Off });
    there_and_back("AddShape", session::Command.AddShape { id: core::EditId { .. }, edit: ball(cell(1, 2, 3)) });
    let id = newest_edit();
    var e = ball(cell(40, 2, 3));
    e.op = world::EditOp.Remove;
    there_and_back("SetShape", session::Command.SetShape { id: id, edit: e });
    there_and_back("RemoveShape", session::Command.RemoveShape { id: id });
    assert(is(act(session::Command.RemoveShape { id: id }), session::Why.Gone) && is(act(session::Command.SetShape { id: id, edit: e }), session::Why.Gone));
    // A stroke comes back with all its points.
    let brush = session::Stroke { recipe: 3, radius: 262144, .. };
    act(session::Command.StrokeStart { stroke: 1, brush: brush, on: core::PieceId { .. }, at: cell(5, 6, 7) });
    for i in 0..600 { session::submit(s, session::Command.StrokePoint { stroke: 1, step: [100, 10, 0], pressure: 200 }); }
    run(12);
    act(session::Command.StrokeEnd { stroke: 1 });
    assert(w.dots.len == 600);
    there_and_back("RemoveShape of a stroke", session::Command.RemoveShape { id: newest_edit() });
    // Impossible ones.
    var bad = ball(cell(0, 0, 0));
    bad.shape = world::EditShape.Stroke { first: 0, count: 3 };
    assert(is(act(session::Command.AddShape { id: core::EditId { .. }, edit: bad }), session::Why.Limit));
    bad = ball(cell(0, 0, 0));
    bad.on = core::PieceId { id: 12345 };
    assert(is(act(session::Command.AddShape { id: core::EditId { .. }, edit: bad }), session::Why.Gone));
    bad = ball(cell(0, 0, 0));
    bad.at.sub[0] = -1;
    assert(is(act(session::Command.AddShape { id: core::EditId { .. }, edit: bad }), session::Why.Limit));
    assert(is(act(session::Command.AddShape { id: core::EditId { id: 0x80000005 }, edit: ball(cell(0, 0, 0)) }), session::Why.Gone));   // only world code brings ids
}

fn parts() {
    begin();
    act(session::Command.Run { how: session::Running.Off });
    there_and_back("PlacePart", session::Command.PlacePart { id: core::PartId { .. }, part: logic::Part { kind: 0, at: cell(3, 0, 0), .. } });
    let button = newest_part();
    act(session::Command.PlacePart { id: core::PartId { .. }, part: logic::Part { kind: 1, at: cell(8, 0, 0), .. } });
    let lamp = newest_part();
    let a = logic::Pin { part: button, .. };
    let b = logic::Pin { part: lamp, pin: 1 };
    there_and_back("Wire", session::Command.Wire { a: a, b: b, on: true });
    assert(c.lines.len == 1 && s.wires.len == 1);
    act(session::Command.Wire { a: b, b: a, on: true });              // the same one from its other end
    assert(c.lines.len == 1 && s.wires.len == 1);
    there_and_back("Knob", session::Command.Knob { part: lamp, knob: 3, value: 42 });
    assert(last().was == 0.0);
    act(session::Command.Knob { part: lamp, knob: 3, value: 50 });
    assert(last().was == 42.0);
    there_and_back("RemovePart", session::Command.RemovePart { id: button });
    undo(last().id);
    assert(c.lines.len == 1 && s.wires.len == 1);                    // its wire came back with it
    there_and_back("Wire off", session::Command.Wire { a: a, b: b, on: false });
    assert(done(act(session::Command.Use { part: button, down: true })));
    assert(is(act(session::Command.Use { part: core::PartId { id: 777 }, down: true }), session::Why.Gone));
    assert(is(act(session::Command.PlacePart { id: core::PartId { .. }, part: logic::Part { kind: 9, .. } }), session::Why.Gone));
    assert(is(act(session::Command.Knob { part: lamp, knob: 8, value: 1 }), session::Why.Limit));
    // The lamp glows a moment after the button is pressed.
    act(session::Command.Wire { a: a, b: b, on: true });
    act(session::Command.Run { how: session::Running.On });
    run(20);
    let v = logic::volts(c, b);
    assert(v > 1.0);
}

fn values() {
    begin();
    act(session::Command.Run { how: session::Running.Off });
    let honey, there = matter::find(m, "honey");
    assert(done(act(session::Command.MaterialValue { recipe: honey, field: 2, value: 12.0 })));
    assert(matter::recipe(m, honey).viscosity == 12.0 && abs(last().was - 0.001) < 0.000001);
    let id = last().id;
    undo(id);
    assert(abs(matter::recipe(m, honey).viscosity - 0.001) < 0.000001);
    redo(id);
    assert(matter::recipe(m, honey).viscosity == 12.0);
    assert(done(act(session::Command.NewMaterial { like: honey, name: "Dark honey" })));
    let dark, found = matter::find(m, "Dark honey");
    assert(found && matter::recipe(m, dark).viscosity == 12.0);
    let gravity, known = session::rule_number(s, "gravity");
    assert(known && done(act(session::Command.Rule { rule: gravity, value: 1.62 })));
    assert(session::rule(s, "gravity") == 1.62 && last().was == 9.81);
    undo(last().id);
    assert(session::rule(s, "gravity") == 9.81);
    act(session::Command.Rule { rule: gravity, value: 1.0e9 });
    assert(session::rule(s, "gravity") == 1000.0);                   // brought into range
    assert(is(act(session::Command.Rule { rule: 9999, value: 1.0 }), session::Why.Limit));
    assert(is(act(session::Command.Rule { rule: gravity, value: endless() }), session::Why.Limit));
}
fn endless() -> f64 { var x = 1.0e308;  for i in 0..3 { x = x * 1.0e308; }  return x; }

fn pick_three(shape: core::EditId, part: core::PartId, piece: core::PieceId) {
    assert(done(act(session::Command.Pick { group: 2, what: session::Picking.Shape { id: shape }, on: true })));
    assert(done(act(session::Command.Pick { group: 2, what: session::Picking.Part { id: part }, on: true })));
    assert(done(act(session::Command.Pick { group: 2, what: session::Picking.Piece { id: piece }, on: true })));
}
fn selections() {
    begin();
    act(session::Command.Run { how: session::Running.Off });
    // A shape, a part and cut-out cells with a part on them.
    act(session::Command.AddShape { id: core::EditId { .. }, edit: ball(cell(1, 2, 3)) });
    let shape = newest_edit();
    act(session::Command.PlacePart { id: core::PartId { .. }, part: logic::Part { kind: 1, at: cell(20, 4, 4), .. } });
    let inside = newest_part();
    act(session::Command.PlacePart { id: core::PartId { .. }, part: logic::Part { kind: 0, at: cell(99, 4, 4), .. } });
    let outside = newest_part();
    let box = core::CellBox { lo: core::CellPos { x: 15, y: 0, z: 0 }, hi: core::CellPos { x: 25, y: 9, z: 9 } };
    assert(done(act(session::Command.Pick { group: 1, what: session::Picking.Cells { on: core::PieceId { .. }, box: box, level: 0 }, on: true })));
    var cells = 0;
    for &p in s.picks { for x in p.brick.cells { var v = x;  while v != 0 { cells += 1;  v = v & (v - 1); } } }
    assert(cells == 11 * 10 * 10);
    // Move by 10 cells along x: a new piece, and the part inside goes along.
    let before = look();
    act(session::Command.MovePicked { group: 1, id: core::PieceId { .. }, to: world::Piece { at: cell(10, 0, 0), .. }, keep: false });
    let made = newest_piece();
    assert(made.id > 16 && s.picks.len == 0);
    let part, there = logic::part(c, inside);
    let other, also = logic::part(c, outside);
    assert(there && part.on.id == made.id && other.on.id == 0);
    let e = last();
    undo(e.id);
    run(2);
    let home, still = world::piece(w, made);
    let back, b1 = logic::part(c, inside);
    assert(still && home.at.cell.x == 0 && back.on.id == 0);         // the cells stay a piece, at their old place; the part is where it was
    redo(e.id);
    run(2);
    let again, b2 = world::piece(w, made);
    assert(again.at.cell.x == 10);
    // Copy: shape, part and piece in one selection.
    pick_three(shape, outside, made);
    let shapes = w.items.len;  let pieces = w.things.len;  let some = c.items.len;
    there_and_back("MovePicked with keep", session::Command.MovePicked { group: 2, id: core::PieceId { .. }, to: world::Piece { at: cell(0, 100, 0), turn: core::Turn { q: [0, 0, 11585, 11585] }, .. }, keep: true });
    assert(w.things.len == pieces + 1 && c.items.len == some + 1);
    pick_three(shape, outside, made);
    there_and_back("MovePicked", session::Command.MovePicked { group: 2, id: core::PieceId { .. }, to: world::Piece { at: cell(0, 0, 50), turn: core::Turn { q: [0, 11585, 0, 11585] }, .. }, keep: false });
    pick_three(shape, outside, made);
    there_and_back("RemovePicked", session::Command.RemovePicked { group: 2 });
    // Taking cells out of a selection again.
    act(session::Command.Pick { group: 3, what: session::Picking.Cells { on: core::PieceId { .. }, box: box, level: 0 }, on: true });
    act(session::Command.Pick { group: 3, what: session::Picking.Cells { on: core::PieceId { .. }, box: box, level: 0 }, on: false });
    assert(s.picks.len == 0);
    assert(is(act(session::Command.MovePicked { group: 3, id: core::PieceId { .. }, to: world::Piece { .. }, keep: false }), session::Why.Gone));
    let huge = core::CellBox { lo: core::CellPos { .. }, hi: core::CellPos { x: 100000, y: 100000, z: 100000 } };
    assert(is(act(session::Command.Pick { group: 3, what: session::Picking.Cells { on: core::PieceId { .. }, box: huge, level: 0 }, on: true }), session::Why.Limit));
    let endless = core::CellBox { lo: core::CellPos { x: -9223372036854775807, y: 0, z: 0 }, hi: core::CellPos { x: 9223372036854775807, y: 0, z: 0 } };
    assert(is(act(session::Command.Pick { group: 3, what: session::Picking.Cells { on: core::PieceId { .. }, box: endless, level: 0 }, on: true }), session::Why.Limit));
    assert(is(act(session::Command.Pick { group: 3, what: session::Picking.Piece { id: core::PieceId { id: 1 } }, on: true }), session::Why.Gone));       // no bodies
}

fn pieces() {
    begin();
    act(session::Command.Run { how: session::Running.Off });
    // A piece with two parts and a wire, saved and placed twice.
    act(session::Command.PlacePiece { id: core::PieceId { .. }, file: session::learn(s, simple_piece()), to: world::Piece { at: cell(0, 5, 0), loose: true, .. } });
    let first = newest_piece();
    act(session::Command.PlacePart { id: core::PartId { .. }, part: logic::Part { kind: 0, on: first, at: cell(1, 1, 1), .. } });
    let a = newest_part();
    act(session::Command.PlacePart { id: core::PartId { .. }, part: logic::Part { kind: 1, on: first, at: cell(2, 1, 1), .. } });
    let b = newest_part();
    act(session::Command.Wire { a: logic::Pin { part: a, .. }, b: logic::Pin { part: b, .. }, on: true });
    act(session::Command.Pick { group: 1, what: session::Picking.Piece { id: first }, on: true });
    var file: u8[>..] = [];
    assert(session::piece(s, w, c, 1, file));
    let hash = session::learn(s, file);
    assert(hash != 0 && hash == session::learn(s, file));
    let known, have = session::known_piece(s, hash);
    assert(have && known == file[..]);
    there_and_back("PlacePiece", session::Command.PlacePiece { id: core::PieceId { .. }, file: hash, to: world::Piece { at: cell(50, 5, 0), loose: true, .. } });
    let second = newest_piece();
    assert(second.id != first.id && c.items.len == 4 && c.lines.len == 2);
    var again: u8[>..] = [];
    act(session::Command.Pick { group: 2, what: session::Picking.Piece { id: second }, on: true });
    assert(session::piece(s, w, c, 2, again));
    there_and_back("RemovePiece", session::Command.RemovePiece { id: second });
    undo(last().id);
    run(2);
    assert(c.items.len == 4 && c.lines.len == 2);
    there_and_back("SetPiece", session::Command.SetPiece { id: second, to: world::Piece { at: cell(9, 9, 9), scale: 131072, loose: true, .. } });
    // Carried by hand through moving matter.
    act(session::Command.Run { how: session::Running.On });
    assert(done(act(session::Command.Hold { piece: second, grip: cell(0, 0, 0), to: cell(60, 40, 0), on: true })));
    run(60);
    let held, there = world::piece(w, second);
    assert(held.at.cell.x > 40 && held.at.cell.y > 20);
    assert(done(act(session::Command.Hold { piece: second, grip: cell(0, 0, 0), to: cell(60, 40, 0), on: false })));
    run(200);                                                        // the toy falls one cell every four ticks
    let fallen, there2 = world::piece(w, second);
    assert(fallen.at.cell.y == 0);
    // Damaged and unknown files.
    file[20] = file[20] ^ 255;
    assert(session::learn(s, file) == 0 && session::learn(s, "AGONPIEC") == 0);
    assert(is(act(session::Command.PlacePiece { id: core::PieceId { .. }, file: 12345, to: world::Piece { .. } }), session::Why.Gone));
    assert(is(act(session::Command.RemovePiece { id: core::PieceId { id: 1 } }), session::Why.Gone) && is(act(session::Command.SetPiece { id: core::PieceId { id: 1 }, to: world::Piece { .. } }), session::Why.Gone));
}

// Thousands of things in one command: spread over ticks, and undo is exact all the same.
fn many() {
    begin();
    act(session::Command.Run { how: session::Running.Off });
    for i in 0..3000 { session::submit(s, session::Command.AddShape { id: core::EditId { .. }, edit: ball(cell(i, i % 7, 0)) }); }
    run(3000 / 64 + 1);
    assert(w.items.len == 3000 && session::history(s, s.me).len == 512);      // the history keeps the newest 512
    for &i in w.items { session::submit(s, session::Command.Pick { group: 1, what: session::Picking.Shape { id: core::EditId { id: i.id } }, on: true }); }
    run(3000 / 64 + 1);
    assert(s.picks.len == 3000);
    let before = look();
    act(session::Command.MovePicked { group: 1, id: core::PieceId { .. }, to: world::Piece { at: cell(0, 1000, 0), .. }, keep: false });
    let e = last();
    assert(s.jobs.len == 1);                                         // not done in one tick
    var n = 1;
    while s.jobs.len > 0 { run(1);  n += 1;  assert(n < 20); }
    assert(n == 6);                                                  // 512 per tick
    for &i in w.items { assert(i.e.at.cell.y >= 1000); }
    let after = look();
    undo(e.id);
    while s.jobs.len > 0 { run(1); }
    assert(look() == before);
    redo(e.id);
    while s.jobs.len > 0 { run(1); }
    assert(look() == after);
    // Undo in the middle of it.
    undo(e.id);
    assert(s.jobs.len == 1);
    redo(e.id);
    while s.jobs.len > 0 { run(1); }
    assert(look() == after);
    // Everything this player did (what is still in the history), and all of it at once.
    let entries = session::history(s, s.me).len;
    act(session::Command.Undo { whose: s.me, entry: 0 });
    for i in 0..60 { run(1); }
    assert(s.jobs.len == 0);
    for e in session::history(s, s.me) { assert(e.undone); }
    var left = 0;
    for &i in w.items { if i.live { left += 1; } }
    assert(left == 3000 - 511);
}

fn people() {
    begin();
    let pause: session::Command = session::Command.Run { how: session::Running.Off };
    let out: session::Command = session::Command.Leave { who: nobody };
    assert(session::may(s, pause) && !session::may(s, out));
    assert(is(act(session::Command.Leave { who: nobody }), session::Why.Right) && session::people(s).len == 1);
    // Another player, as host.
    session::set_role(s, session::Role.Host);
    let ana, room = session::enter(s, "Ana", session::Right.Player);
    assert(room && ana.slot == 1);
    run(1);
    assert(session::people(s).len == 2 && session::people(s)[1].name[..] == "Ana" && session::people(s)[1].placed == s.tick);
    // They walk, and a jump over the whole map is not believed.
    let start = session::people(s)[1].at;
    var next = start;
    next.cell.x += 3;
    fn theirs(seq: u32, command: session::Command) -> bool { let o = session::Order { from: core::PlayerId { slot: 1 }, seq: seq, command: command, .. };  return session::receive(s, o); }
    assert(theirs(1, session::Command.Pose { at: next, look: [16384, 0], stance: 1 }));
    run(1);
    assert(session::people(s)[1].at.cell.x == start.cell.x + 3);
    var far = start;
    far.cell.x += 100000;
    assert(theirs(2, session::Command.Pose { at: far, look: [0, 0], stance: 1 }));
    run(1);
    assert(session::people(s)[1].at.cell.x == start.cell.x + 3);
    // A Player may not build; nobody but the host brings people.
    let shapes = w.items.len;
    assert(theirs(3, session::Command.AddShape { id: core::EditId { .. }, edit: ball(cell(0, 0, 0)) }));
    assert(!theirs(4, session::Command.Join { person: session::Person { .. } }));
    assert(!theirs(4, session::Command.Knob { part: core::PartId { .. }, knob: 200, value: 0 }));
    run(1);
    assert(w.items.len == shapes);
    assert(theirs(3, session::Command.StrokeEnd { stroke: 0 }));             // repeated by the network: taken, not run twice
    assert(s.inbox.len == 0);
    // World code moves them; their old places do not count until they follow.
    session::submit_world(s, session::Command.MovePlayer { who: ana, to: far }, 1);
    run(1);
    assert(session::people(s)[1].at.cell.x == far.cell.x && session::people(s)[1].placed == s.tick);
    theirs(4, session::Command.Pose { at: next, look: [0, 0], stance: 0 });
    run(1);
    assert(session::people(s)[1].at.cell.x == far.cell.x);
    var there = far;
    there.cell.z += 2;
    theirs(5, session::Command.Pose { at: there, look: [0, 0], stance: 0 });
    run(1);
    assert(session::people(s)[1].at.cell.z == far.cell.z + 2);
    // Rights change, then they build; the owner takes it all back.
    act(session::Command.SetRight { who: ana, right: session::Right.Builder });
    let before = look();
    for i in 6..10 { theirs(i as! u32, session::Command.AddShape { id: core::EditId { .. }, edit: ball(cell(i, 0, 0)) }); }
    run(1);
    assert(w.items.len == shapes + 4 && look() != before);
    assert(done(act(session::Command.Undo { whose: ana, entry: 0 })));
    run(2);
    assert(look() == before);
    assert(session::history(s, ana).len == 4);
    // Messages reach whom they are for.
    act(session::Command.Say { what: session::Talk.Tell, to: core::PlayerId { slot: 1 }, mod: 0, name: "", value: 0.0, at: cell(0, 0, 0), text: "for Ana" });
    assert(session::talk(s).len == 0);
    act(session::Command.Say { what: session::Talk.Ping, to: core::PlayerId { slot: 254 }, mod: 0, name: "", value: 0.0, at: cell(0, 0, 0), text: "for all" });
    assert(session::talk(s).len == 1);
    session::clock(s, 0.0, 60.0);
    assert(session::talk(s).len == 0);
    // The next host, and leaving.
    session::submit_world(s, session::Command.NewHost { who: ana }, 0);
    run(1);
    assert(s.host.slot == 1 && session::people(s)[1].hosting && !session::people(s)[0].hosting);
    assert(session::role(s) == session::Role.Guest && !session::open_tick(s, w, m));        // from now on it waits for Ana's lists
    session::lead(s);                                                // Ana's device has vanished: this one goes on, and Ana is taken out
    run(1);
    let body, still = world::piece(w, core::PieceId { id: 2 });
    assert(session::people(s).len == 1 && !still && s.host.slot == 0 && session::people(s)[0].hosting);
    // The world is full at some point.
    var n = 1;
    loop { let who, free = session::enter(s, "x", session::Right.Watcher);  if !free { break; }  n += 1;  assert(n < 20); }
    run(1);
    assert(n == 8 && session::people(s).len == 8);
}

// World code: its own ids, never one twice, and only the newest of what it repeats within a tick.
fn world_code() {
    begin();
    let a = session::reserve(s);
    assert(a == 0x80000000);
    session::submit_world(s, session::Command.AddShape { id: core::EditId { id: a }, edit: ball(cell(1, 1, 1)) }, 1);
    run(1);
    let e, there = world::edit(w, core::EditId { id: a });
    assert(there && e.by.slot == 255 && session::history(s, s.me).len == 0);
    let shapes = w.items.len;
    session::submit_world(s, session::Command.AddShape { id: core::EditId { id: a }, edit: ball(cell(2, 1, 1)) }, 1);
    session::submit_world(s, session::Command.AddShape { id: core::EditId { id: 77 }, edit: ball(cell(2, 1, 1)) }, 1);        // not one of its own
    session::submit_world(s, session::Command.PlacePart { id: core::PartId { id: session::reserve(s) }, part: logic::Part { kind: 1, .. } }, 1);
    run(1);
    assert(w.items.len == shapes && c.items.len == 1);
    let lamp = newest_part();
    for i in 0..50 { session::submit_world(s, session::Command.Knob { part: lamp, knob: 0, value: i as! i32 }, 1); }
    assert(s.inbox.len == 1);
    session::submit_world(s, session::Command.Drive { pin: logic::Pin { part: lamp, .. }, millivolts: 7000, on: true }, 1);
    run(1);
    assert(c.items[0].p.knobs[0] == 49 && logic::volts(c, logic::Pin { part: lamp, .. }) == 7.0);
    // A mod says no, while the list is open.
    let own = session::submit(s, session::Command.AddShape { id: core::EditId { .. }, edit: ball(cell(3, 1, 1)) });
    s.due = 1;
    assert(session::open_tick(s, w, m));
    let list = session::orders(s);
    assert(list.len == 1 && list[0].seq == own);
    list[0].refused = true;
    session::submit_world(s, session::Command.Knob { part: lamp, knob: 1, value: 5 }, 1);
    session::run_tick(s, w, m, c, play::out);
    var done: u32[>..] = [];
    var refused: session::Refusal[>..] = [];
    session::finished(s, done, refused);
    assert(w.items.len == shapes && refused.len == 1 && refused[0].own == own && refused[0].why == session::Why.Mod);
    assert(c.items[0].p.knobs[1] == 5);
}

fn ::main() {
    beginning();
    strokes();
    pouring();
    shapes();
    parts();
    values();
    selections();
    pieces();
    many();
    people();
    world_code();
    print("every command: done, refused, undone and done again");
}
