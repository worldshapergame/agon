// tests/net/land/play (WS8): what the players of tests/net/pair do in the real world of WS3: build with strokes and shapes on its hills, change and remove
// what is there, take back, do again, walk about. The same names as in tests/session/toy/play, so that `pair` does not notice which world it is.
import std;
import core;
import world;
import matter;
import logic;
import session;
namespace play;

var out: logic::Signal[>..] = [];
// The orders and their answers are in `mix`, what was built in the number of the world.
fn state(s: session::Session&, w: const world::World&, m: const matter::Matter&, c: const logic::Circuit&) -> u64 {
    var h = hash_combine(world::hash(w), s.mix);
    h = hash_combine(h, ::hash(s.tick) ^ ::hash(s.next_id as u64 << 32) ^ ::hash(s.next_world));
    for r in s.rules { h = hash_combine(h, ::hash(r)); }
    for &p in s.crowd { h = hash_combine(h, ::hash(p.who.slot) ^ ::hash(p.at.cell.x * 31 + p.at.cell.y * 1009 + p.at.cell.z) ^ ::hash(p.name[..])); }
    return h;
}
fn place(s: const session::Session&, r: rng&) -> core::FinePos {              // within about 20 metres of where the players start, from below the ground to above their heads
    let a = s.start.cell;
    return core::FinePos { cell: core::CellPos { x: a.x + rand_range(r, -300, 600), y: a.y + rand_range(r, -40, 120), z: a.z + rand_range(r, -300, 600) }, sub: [rand_int(r, 32768) as i16, rand_int(r, 32768) as i16, 0] };
}
fn turn(r: rng&) -> core::Turn {
    if rand_int(r, 3) == 0 { return core::Turn { .. }; }
    return session::rounded([rand_flt(r) - 0.5, rand_flt(r) - 0.5, rand_flt(r) - 0.5, rand_flt(r)]);
}
fn shape(s: const session::Session&, r: rng&) -> world::Edit {
    var e = world::Edit { at: place(s, r), turn: turn(r), recipe: (1 + rand_int(r, 6)) as u32, .. };
    let k = rand_int(r, 4);
    if k == 0 { e.shape = world::EditShape.Ball { r: rand_range(r, 65536, 1500000) as i32 }; }
    if k == 1 { e.shape = world::EditShape.Block { half: [rand_range(r, 65536, 1500000) as i32, 265536, 131072], r: 1000 }; }
    if k == 2 { e.shape = world::EditShape.Tube { r: 131072, half_len: rand_range(r, 65536, 1500000) as i32 }; }
    if k == 3 { e.shape = world::EditShape.Ring { r: 331072, t: 60000 };  e.op = world::EditOp.Remove; }
    if rand_int(r, 4) == 0 { e.op = world::EditOp.Remove; }
    return e;
}
fn some_edit(s: const session::Session&, r: rng&) -> core::EditId { return core::EditId { id: (64 + rand_int(r, max(s.next_id as i64 - 64, 1))) as! u32 }; }
fn recent(s: const session::Session&, slot: u8, r: rng&) -> u32 { return (s.seats[slot].next_entry - rand_int(r, 20)) as! u32; }
fn wild(s: const session::Session&, w: const world::World&, c: const logic::Circuit&, r: rng&, slot: u8, strokes: u32&, files: const u64[:]) -> session::Command {
    let k = rand_int(r, 100);
    let whose = if rand_int(r, 8) == 0 { rand_int(r, 2) as u8 } else { slot };
    if k < 6 {
        strokes += 1;
        let acts = [session::Act.Add, session::Act.Add, session::Act.Remove, session::Act.Paint, session::Act.Flatten, session::Act.Smooth, session::Act.Grab];
        let b = session::Stroke { act: acts[rand_int(r, acts.len)], recipe: (1 + rand_int(r, 6)) as u32, radius: rand_range(r, 65536, 900000) as i32, amount: rand_range(r, 20000, 65536) as i32, along: [0, 16384, 0], .. };
        return session::Command.StrokeStart { stroke: strokes, brush: b, on: core::PieceId { .. }, at: place(s, r) };
    }
    if k < 50 { return session::Command.StrokePoint { stroke: strokes, step: [rand_range(r, -4000, 9000) as i16, rand_range(r, -2000, 4000) as i16, rand_range(r, -4000, 9000) as i16], pressure: rand_int(r, 256) as u8 }; }
    if k < 55 { return session::Command.StrokeEnd { stroke: strokes }; }
    if k < 62 { return session::Command.AddShape { id: core::EditId { .. }, edit: shape(s, r) }; }
    if k < 65 { return session::Command.SetShape { id: some_edit(s, r), edit: shape(s, r) }; }
    if k < 68 { return session::Command.RemoveShape { id: some_edit(s, r) }; }
    if k < 75 { return session::Command.Undo { whose: core::PlayerId { slot: whose }, entry: recent(s, whose, r) }; }
    if k < 80 { return session::Command.Redo { whose: core::PlayerId { slot: whose }, entry: recent(s, whose, r) }; }
    return session::Command.Pose { at: place(s, r), look: [rand_range(r, -32768, 65536) as i16, 0], stance: rand_int(r, 3) as u8 };
}
