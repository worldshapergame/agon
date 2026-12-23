// tests/session/toy/play (WS8): a world to play with in tests: start it, let ticks pass, ask for its complete state, act at random.
import std;
import core;
import data;
import world;
import solid;
import matter;
import logic;
import session;
namespace play;

let FRAME = 16.666666666666668;                                     // milliseconds

var out: logic::Signal[>..] = [];
fn start(s: session::Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&, d: const data::Store&, seed: u64) {
    session::begin_world(s, w, m, c, d, seed, 0);
    tick(s, w, m, c);
}
// One tick, however often the chip says "not yet".
fn tick(s: session::Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&) {
    let t = s.tick;
    s.due = 1;
    for i in 0..100 { if session::open_tick(s, w, m) { break; } }
    session::run_tick(s, w, m, c, out);
    out.clear();
    assert(s.tick == t + 1);
}
fn ticks(s: session::Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&, n: i64) { for i in 0..n { tick(s, w, m, c); } }

// Everything that must be equal: what the four check values cover, and the session's own numbers one by one.
fn state(s: session::Session&, w: const world::World&, m: const matter::Matter&, c: const logic::Circuit&) -> u64 {
    var h = hash_combine(hash_combine(world::hash(w), logic::hash(c)), hash_combine(matter::whole_hash(m), s.mix));
    h = hash_combine(h, own(s));
    return h;
}
// What the player sees and what undo must bring back: no counters, no history.
fn look(w: const world::World&, c: const logic::Circuit&) -> u64 { return hash_combine(world::hash(w), logic::hash(c)); }
fn own(s: session::Session&) -> u64 {
    var h = hash_combine(::hash(s.tick), ::hash(s.next_id) ^ ::hash(s.next_world as u64 << 32));
    for r in s.rules { h = hash_combine(h, ::hash(r)); }
    for &p in s.crowd { h = hash_combine(h, ::hash(p.who.slot) ^ world::place_hash(p.at) ^ ::hash(p.look[0] as i64 * 65536 + p.look[1]) ^ ::hash(p.name[..]) ^ ::hash(p.placed)); }
    for &x, slot in s.seats {
        h = hash_combine(h, ::hash(x.last) ^ ::hash(x.next_entry as u64 << 32) ^ ::hash(x.posed) ^ ::hash(if x.holds { x.piece.id } else { 0 }));
        for i in 0..x.entries {
            let e .= s.entries[slot * 512 + i];
            let n .= s.notes[slot * 512 + i];
            h = hash_combine(h, ::hash(e.id) ^ ::hash(e.tick << 20) ^ ::hash(e.was) ^ (if e.undone { 77 } else { 0 }));
            h = hash_combine(h, ::hash(s.deeds[n.deeds..n.deeds + n.size]));
            for k in 0..n.count { let b = s.dabs[n.dabs + k];  h = hash_combine(h, ::hash(b.step[0] + (b.step[1] as i64 << 16) + (b.pressure as i64 << 33))); }
        }
        for &k in x.strokes { if k.live { h = hash_combine(h, ::hash(k.stroke) ^ ::hash(k.count) ^ ::hash(k.sum[0] + k.sum[1] * 3 + k.sum[2] * 7) ^ world::place_hash(k.tip)); } }
    }
    for &p in s.picks { h = hash_combine(h, ::hash(p.who) ^ ::hash(p.group) ^ ::hash(p.kind as u64 << 40) ^ ::hash(p.id) ^ ::hash(p.brick.at.x + p.brick.at.y * 9 + p.brick.at.z * 81) ^ p.brick.cells[0] ^ p.brick.cells[7]); }
    for &x in s.wires { h += hash_combine(::hash(x.a.part.id), ::hash(x.b.part.id)); }
    var lying: u64 = 0;
    each(s.lies) { id, at => lying += hash_combine(::hash(id), world::place_hash(at)); };
    h = hash_combine(h, lying ^ ::hash(s.lies_kept));
    h = hash_combine(h, ::hash(s.ran));
    h = hash_combine(h, ::hash(s.brushes.len) ^ ::hash(s.jobs.len << 20) ^ ::hash(s.rest) ^ ::hash(s.step as i64 << 40) ^ ::hash(s.fresh[..]));
    return h;
}

// ── Things to do at random ──────────────────────────────────────────────────────────────

var wide = 1;                                                       // how far everything is spread: 1 is about 2 x 2 regions
fn place(r: rng&) -> core::FinePos {
    return core::FinePos { cell: core::CellPos { x: rand_range(r, -300, 600) * wide, y: rand_range(r, -20, 200), z: rand_range(r, -300, 600) * wide }, sub: [rand_int(r, 32768) as i16, rand_int(r, 32768) as i16, 0] };
}
fn turn(r: rng&) -> core::Turn {
    if rand_int(r, 3) == 0 { return core::Turn { .. }; }
    return session::rounded([rand_flt(r) - 0.5, rand_flt(r) - 0.5, rand_flt(r) - 0.5, rand_flt(r)]);
}
fn brush(r: rng&) -> session::Stroke {
    var b = session::Stroke { recipe: rand_int(r, 4) as u32, radius: rand_range(r, 65536, 500000) as i32, amount: rand_range(r, -100000, 600000) as i32, along: [0, 16384, 0], .. };
    let k = rand_int(r, 12);
    var i = 0;
    const for <N, V> in variants<session::Act> { if i == k { b.act = V; } i += 1; }
    return b;
}
fn shape(r: rng&, on: core::PieceId) -> world::Edit {
    var e = world::Edit { on: on, at: place(r), turn: turn(r), recipe: rand_int(r, 4) as u32, .. };
    let k = rand_int(r, 4);
    if k == 0 { e.shape = world::EditShape.Ball { r: rand_range(r, 65536, 900000) as i32 }; }
    if k == 1 { e.shape = world::EditShape.Block { half: [rand_range(r, 65536, 900000) as i32, 65536, 131072], r: 1000 }; }
    if k == 2 { e.shape = world::EditShape.Tube { r: 131072, half_len: rand_range(r, 65536, 900000) as i32 }; }
    if k == 3 { e.shape = world::EditShape.Ring { r: 331072, t: 60000 };  e.op = world::EditOp.Remove; }
    return e;
}
fn some_edit(w: const world::World&, r: rng&) -> core::EditId { return if w.items.len == 0 { core::EditId { id: 99 } } else { core::EditId { id: w.items[rand_int(r, w.items.len)].id } }; }
fn some_piece(w: const world::World&, r: rng&) -> core::PieceId { return if w.things.len == 0 { core::PieceId { id: 99 } } else { core::PieceId { id: w.things[rand_int(r, w.things.len)].id } }; }
fn some_part(c: const logic::Circuit&, r: rng&) -> core::PartId { return if c.items.len == 0 { core::PartId { id: 99 } } else { core::PartId { id: c.items[rand_int(r, c.items.len)].id } }; }

fn recent(s: const session::Session&, slot: u8, r: rng&) -> u32 { return (s.seats[slot].next_entry - rand_int(r, 20)) as! u32; }

// Anything a player may do, with things that are there, that were there, or that never were. `strokes`: the numbers of strokes this player began.
fn wild(s: const session::Session&, w: const world::World&, c: const logic::Circuit&, r: rng&, slot: u8, strokes: u32&, files: const u64[:]) -> session::Command {
    let k = rand_int(r, 100);
    let whose = if rand_int(r, 8) == 0 { rand_int(r, 4) as u8 } else { slot };
    let ground = if rand_int(r, 3) == 0 { some_piece(w, r) } else { core::PieceId { .. } };
    if k < 6 { strokes += 1;  return session::Command.StrokeStart { stroke: strokes, brush: brush(r), on: ground, at: place(r) }; }
    if k < 34 { return session::Command.StrokePoint { stroke: strokes, step: [rand_range(r, -2000, 4000) as i16, rand_range(r, -2000, 4000) as i16, rand_range(r, -2000, 4000) as i16], pressure: rand_int(r, 256) as u8 }; }
    if k < 39 { return session::Command.StrokeEnd { stroke: strokes }; }
    if k < 41 { return session::Command.ChangeEntry { entry: recent(s, slot, r), brush: brush(r) }; }
    if k < 46 { return session::Command.AddShape { id: core::EditId { .. }, edit: shape(r, ground) }; }
    if k < 49 { return session::Command.SetShape { id: some_edit(w, r), edit: shape(r, ground) }; }
    if k < 51 { return session::Command.RemoveShape { id: some_edit(w, r) }; }
    if k < 53 { return session::Command.Matter { brush: matter::Brush { kind: matter::BrushKind.Push, at: place(r), radius: 262144, amount: rand_int(r, 2000000) as i32, move: [0, 40000, 0], .. } }; }
    if k < 60 {
        let q = rand_int(r, 5);
        var what: session::Picking = session::Picking.Shape { id: some_edit(w, r) };
        if q == 1 { what = session::Picking.Piece { id: some_piece(w, r) }; }
        if q == 2 { what = session::Picking.Part { id: some_part(c, r) }; }
        if q == 3 { let p = place(r).cell;  what = session::Picking.Cells { on: ground, box: core::CellBox { lo: p, hi: core::CellPos { x: p.x + rand_int(r, 40), y: p.y + rand_int(r, 40), z: p.z + rand_int(r, 40) } }, level: 0 }; }
        if q == 4 { what = session::Picking.Connected { on: ground, at: place(r), same_recipe: true, reach: 65536000 }; }
        return session::Command.Pick { group: rand_int(r, 3) as u32, what: what, on: rand_int(r, 5) > 0 };
    }
    if k < 63 { return session::Command.MovePicked { group: rand_int(r, 3) as u32, id: core::PieceId { .. }, to: world::Piece { at: place(r), turn: turn(r), scale: 65536, loose: true, .. }, keep: rand_int(r, 2) == 0 }; }
    if k < 64 { return session::Command.RemovePicked { group: rand_int(r, 3) as u32 }; }
    if k < 66 { return session::Command.PlacePiece { id: core::PieceId { .. }, file: files[rand_int(r, files.len)], to: world::Piece { at: place(r), turn: turn(r), loose: true, .. } }; }
    if k < 68 { return session::Command.SetPiece { id: some_piece(w, r), to: world::Piece { at: place(r), turn: turn(r), scale: 80000, loose: rand_int(r, 2) == 0, .. } }; }
    if k < 69 { return session::Command.RemovePiece { id: some_piece(w, r) }; }
    if k < 72 { return session::Command.Hold { piece: some_piece(w, r), grip: core::FinePos { .. }, to: place(r), on: rand_int(r, 4) > 0 }; }
    if k < 76 { return session::Command.PlacePart { id: core::PartId { .. }, part: logic::Part { kind: rand_int(r, 5) as u32, on: ground, at: place(r), .. } }; }
    if k < 77 { return session::Command.RemovePart { id: some_part(c, r) }; }
    if k < 80 { return session::Command.Wire { a: logic::Pin { part: some_part(c, r), .. }, b: logic::Pin { part: some_part(c, r), pin: 1 }, on: rand_int(r, 4) > 0 }; }
    if k < 82 { return session::Command.Knob { part: some_part(c, r), knob: rand_int(r, 8) as u8, value: rand_int(r, 1000) as i32 }; }
    if k < 84 { return session::Command.Use { part: some_part(c, r), down: rand_int(r, 2) == 0 }; }
    if k < 85 { return if rand_int(r, 4) == 0 { session::Command.NewMaterial { like: 1, name: "wet sand" } } else { session::Command.MaterialValue { recipe: rand_int(r, 4) as u32, field: 2, value: rand_flt(r) } }; }
    if k < 86 { return session::Command.Rule { rule: rand_int(r, 30) as u16, value: rand_flt(r) * 3.0 }; }
    if k < 91 { return session::Command.Undo { whose: core::PlayerId { slot: whose }, entry: recent(s, whose, r) }; }
    if k < 94 { return session::Command.Redo { whose: core::PlayerId { slot: whose }, entry: recent(s, whose, r) }; }
    if k < 95 { return if rand_int(r, 3) == 0 { session::Command.Run { how: session::Running.Off } } else { session::Command.Run { how: session::Running.On } }; }
    if k < 99 { return session::Command.Pose { at: place(r), look: [rand_range(r, -32768, 65536) as i16, rand_range(r, -16384, 32768) as i16], stance: rand_int(r, 3) as u8 }; }
    return session::Command.Say { what: session::Talk.Ping, to: core::PlayerId { slot: 254 }, mod: 0, name: "here", value: 1.0, at: place(r), text: "" };
}
