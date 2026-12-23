// src/session/pack.goose (WS8): orders as bytes: one form for the network, for replays and for saved worlds.
//
// Everything is packed by walking through the fields of the structs, so a new command needs no code here. Whole numbers take
// 7 bits per byte (signed ones zigzag), decimals 4 or 8 bytes, short texts their length and their bytes. `get` checks every
// read and every range of a type, and never stops the program: false means damaged. Whether a value makes sense is
// checked by `fits` in act.goose.
//
// Changing a struct that is packed changes the form: raise PACKED then.
import core;
import world;
import matter;
import logic;
import binary;
namespace session;

let PACKED: u8 = 2;                     // version of the packed form, in front of every history and every save section

// ── Single values ───────────────────────────────────────────────────────────────────────

fn put_whole(out: u8[>..]&, v: u64) {
    var x = v;
    while x > 127 { out.push((x & 127) as! u8 | 128); x = x >> 7; }
    out.push(x as! u8);
}
fn get_whole(r: binary::Reader&) -> u64, bool {
    var v: u64 = 0;
    var shift: u64 = 0;
    loop {
        let b, ok = binary::read_u8(r);
        if !ok || shift > 63 { return 0, false; }
        v = v | ((b & 127) as u64 << shift);
        if b < 128 { return v, true; }
        shift += 7;
    }
}
fn put_signed(out: u8[>..]&, v: i64) { put_whole(out, (v as! u64 << 1) ^ (v >> 63) as! u64); }
fn get_signed(r: binary::Reader&) -> i64, bool {
    let v, ok = get_whole(r);
    return (v >> 1) as! i64 ^ -((v & 1) as! i64), ok;
}

fn put(out: u8[>..]&, v: bool) { out.push(if v { 1 } else { 0 }); }
fn put(out: u8[>..]&, v: u8) { out.push(v); }
fn put(out: u8[>..]&, v: i8) { out.push(v as! u8); }
fn put(out: u8[>..]&, v: u16) { put_whole(out, v); }
fn put(out: u8[>..]&, v: u32) { put_whole(out, v); }
fn put(out: u8[>..]&, v: u64) { binary::write_u64le(out, v); }          // hashes: every bit counts
fn put(out: u8[>..]&, v: i16) { put_signed(out, v); }
fn put(out: u8[>..]&, v: i32) { put_signed(out, v); }
fn put(out: u8[>..]&, v: i64) { put_signed(out, v); }
fn put(out: u8[>..]&, v: f32) { binary::write_f32le(out, v); }
fn put(out: u8[>..]&, v: f64) { binary::write_f64le(out, v); }
fn put(out: u8[>..]&, v: const i16[2]&) { for x in v { put(out, x); } }
fn put(out: u8[>..]&, v: const i16[3]&) { for x in v { put(out, x); } }
fn put(out: u8[>..]&, v: const i16[4]&) { for x in v { put(out, x); } }
fn put(out: u8[>..]&, v: const i32[3]&) { for x in v { put(out, x); } }
fn put(out: u8[>..]&, v: const i32[8]&) { for x in v { put(out, x); } }
fn put(out: u8[>..]&, v: const i64[3]&) { for x in v { put(out, x); } }
fn put(out: u8[>..]&, v: const u64[8]&) { for x in v { put(out, x); } }
fn put(out: u8[>..]&, v: const u8[..24]&) { put_text(out, v); }
fn put(out: u8[>..]&, v: const u8[..32]&) { put_text(out, v); }
fn put(out: u8[>..]&, v: const u8[..120]&) { put_text(out, v); }
fn put_text(out: u8[>..]&, v: const u8[:]) { put_whole(out, v.len as! u64); out.append(v); }
fn put(out: u8[>..]&, v: Role) { put_plain<Role>(out, v); }
fn put(out: u8[>..]&, v: Right) { put_plain<Right>(out, v); }
fn put(out: u8[>..]&, v: Act) { put_plain<Act>(out, v); }
fn put(out: u8[>..]&, v: Talk) { put_plain<Talk>(out, v); }
fn put(out: u8[>..]&, v: Running) { put_plain<Running>(out, v); }
fn put(out: u8[>..]&, v: world::EditOp) { put_plain<world::EditOp>(out, v); }
fn put(out: u8[>..]&, v: matter::BrushKind) { put_plain<matter::BrushKind>(out, v); }
fn put(out: u8[>..]&, v: const world::EditShape&) { put_enum<world::EditShape>(out, v); }
fn put(out: u8[>..]&, v: const Picking&) { put_enum<Picking>(out, v); }
fn put<T>(out: u8[>..]&, v: const T&) { const for <N, A> in fields<T> { put(out, v.A); } }

fn put_plain<E>(out: u8[>..]&, v: E) {                                  // an enum without values: its place in the list
    var i: u8 = 0;
    const for <N, V> in variants<E> { if v == V { out.push(i); } i += 1; }
}
fn put_enum<E>(out: u8[>..]&, v: const E&) {                            // its place, then the fields
    var i: u8 = 0;
    const for <N, V> in variants<E> {
        match v { V c => { out.push(i); const for <F, A> in fields<V> { put(out, c.A); } }, _ => {} }
        i += 1;
    }
}

fn get(r: binary::Reader&, v: bool&) -> bool { let b, ok = binary::read_u8(r); v = b == 1; return ok && b < 2; }
fn get(r: binary::Reader&, v: u8&) -> bool { let b, ok = binary::read_u8(r); v = b; return ok; }
fn get(r: binary::Reader&, v: i8&) -> bool { let b, ok = binary::read_i8(r); v = b; return ok; }
fn get(r: binary::Reader&, v: u16&) -> bool { let x, ok = get_whole(r); v = x as! u16; return ok && x <= 65535; }
fn get(r: binary::Reader&, v: u32&) -> bool { let x, ok = get_whole(r); v = x as! u32; return ok && x <= 4294967295; }
fn get(r: binary::Reader&, v: u64&) -> bool { let x, ok = binary::read_u64le(r); v = x; return ok; }
fn get(r: binary::Reader&, v: i16&) -> bool { let x, ok = get_signed(r); v = x as! i16; return ok && x >= -32768 && x <= 32767; }
fn get(r: binary::Reader&, v: i32&) -> bool { let x, ok = get_signed(r); v = x as! i32; return ok && x >= -2147483648 && x <= 2147483647; }
fn get(r: binary::Reader&, v: i64&) -> bool { let x, ok = get_signed(r); v = x; return ok; }
fn get(r: binary::Reader&, v: f32&) -> bool { let x, ok = binary::read_f32le(r); v = x; return ok && x - x == 0.0; }      // not endless, not invalid
fn get(r: binary::Reader&, v: f64&) -> bool { let x, ok = binary::read_f64le(r); v = x; return ok && x - x == 0.0; }
fn get(r: binary::Reader&, v: i16[2]&) -> bool { for &x in v { if !get(r, x) { return false; } } return true; }
fn get(r: binary::Reader&, v: i16[3]&) -> bool { for &x in v { if !get(r, x) { return false; } } return true; }
fn get(r: binary::Reader&, v: i16[4]&) -> bool { for &x in v { if !get(r, x) { return false; } } return true; }
fn get(r: binary::Reader&, v: i32[3]&) -> bool { for &x in v { if !get(r, x) { return false; } } return true; }
fn get(r: binary::Reader&, v: i32[8]&) -> bool { for &x in v { if !get(r, x) { return false; } } return true; }
fn get(r: binary::Reader&, v: i64[3]&) -> bool { for &x in v { if !get(r, x) { return false; } } return true; }
fn get(r: binary::Reader&, v: u64[8]&) -> bool { for &x in v { if !get(r, x) { return false; } } return true; }
fn get(r: binary::Reader&, v: u8[..24]&) -> bool { let t, ok = get_text(r, 24); if ok { v = t; } return ok; }
fn get(r: binary::Reader&, v: u8[..32]&) -> bool { let t, ok = get_text(r, 32); if ok { v = t; } return ok; }
fn get(r: binary::Reader&, v: u8[..120]&) -> bool { let t, ok = get_text(r, 120); if ok { v = t; } return ok; }
fn get_text(r: binary::Reader&, most: i64) -> const u8[:], bool {
    let n, ok = get_whole(r);
    if !ok || n > most as! u64 { return "", false; }
    return binary::read_bytes(r, n as! i64);
}
fn get(r: binary::Reader&, v: Role&) -> bool { return get_plain<Role>(r, v); }
fn get(r: binary::Reader&, v: Right&) -> bool { return get_plain<Right>(r, v); }
fn get(r: binary::Reader&, v: Act&) -> bool { return get_plain<Act>(r, v); }
fn get(r: binary::Reader&, v: Talk&) -> bool { return get_plain<Talk>(r, v); }
fn get(r: binary::Reader&, v: Running&) -> bool { return get_plain<Running>(r, v); }
fn get(r: binary::Reader&, v: world::EditOp&) -> bool { return get_plain<world::EditOp>(r, v); }
fn get(r: binary::Reader&, v: matter::BrushKind&) -> bool { return get_plain<matter::BrushKind>(r, v); }
fn get(r: binary::Reader&, v: world::EditShape&) -> bool { return get_enum<world::EditShape>(r, v); }
fn get(r: binary::Reader&, v: Picking&) -> bool { return get_enum<Picking>(r, v); }
fn get<T>(r: binary::Reader&, v: T&) -> bool {
    const for <N, A> in fields<T> { if !get(r, v.A) { return false; } }
    return true;
}
fn get_plain<E>(r: binary::Reader&, v: E&) -> bool {
    let k, ok = binary::read_u8(r);
    var i: u8 = 0;
    const for <N, V> in variants<E> { if ok && i == k { v = V; return true; } i += 1; }
    return false;
}
fn get_enum<E>(r: binary::Reader&, v: E&) -> bool {
    let k, ok = binary::read_u8(r);
    if !ok { return false; }
    var i: u8 = 0;
    const for <N, V> in variants<E> {
        if i == k {
            var c = default<V>();
            const for <F, A> in fields<V> { if !get(r, c.A) { return false; } }
            v = c;
            return true;
        }
        i += 1;
    }
    return false;
}

// Commands and deeds: a number, then the fields. The lists are written out, because a loop over so many variants costs the compiler
// a sixth of the room it has for such loops in the whole program. tests/session/pack fills every field of every one of them.
fn put_as<T>(out: u8[>..]&, number: u8, v: const T&) { out.push(number);  const for <N, A> in fields<T> { put(out, v.A); } }
fn get_all<T>(r: binary::Reader&, v: T&) -> bool { const for <N, A> in fields<T> { if !get(r, v.A) { return false; } }  return true; }
fn put(out: u8[>..]&, v: const Command&) {
    match v {
        StrokeStart x => { put_as(out, 0, x); }, StrokePoint x => { put_as(out, 1, x); }, StrokeEnd x => { put_as(out, 2, x); },
        ChangeEntry x => { put_as(out, 3, x); }, AddShape x => { put_as(out, 4, x); }, SetShape x => { put_as(out, 5, x); },
        RemoveShape x => { put_as(out, 6, x); }, Matter x => { put_as(out, 7, x); }, Pick x => { put_as(out, 8, x); },
        MovePicked x => { put_as(out, 9, x); }, RemovePicked x => { put_as(out, 10, x); }, PlacePiece x => { put_as(out, 11, x); },
        SetPiece x => { put_as(out, 12, x); }, RemovePiece x => { put_as(out, 13, x); }, Hold x => { put_as(out, 14, x); },
        PlacePart x => { put_as(out, 15, x); }, RemovePart x => { put_as(out, 16, x); }, Wire x => { put_as(out, 17, x); },
        Knob x => { put_as(out, 18, x); }, Use x => { put_as(out, 19, x); }, NewMaterial x => { put_as(out, 20, x); },
        MaterialValue x => { put_as(out, 21, x); }, Rule x => { put_as(out, 22, x); }, Undo x => { put_as(out, 23, x); },
        Redo x => { put_as(out, 24, x); }, Run x => { put_as(out, 25, x); }, Pose x => { put_as(out, 26, x); }, Say x => { put_as(out, 27, x); },
        Drive x => { put_as(out, 28, x); }, MovePlayer x => { put_as(out, 29, x); }, Join x => { put_as(out, 30, x); },
        Leave x => { put_as(out, 31, x); }, NewHost x => { put_as(out, 32, x); }, SetRight x => { put_as(out, 33, x); },
        UseMods x => { put_as(out, 34, x); },
    }
}
fn get(r: binary::Reader&, v: Command&) -> bool {
    let k, ok = binary::read_u8(r);
    if !ok { return false; }
    match k {
        0 => { var x = default<Command.StrokeStart>();  if !get_all(r, x) { return false; }  v = x; },
        1 => { var x = default<Command.StrokePoint>();  if !get_all(r, x) { return false; }  v = x; },
        2 => { var x = default<Command.StrokeEnd>();  if !get_all(r, x) { return false; }  v = x; },
        3 => { var x = default<Command.ChangeEntry>();  if !get_all(r, x) { return false; }  v = x; },
        4 => { var x = default<Command.AddShape>();  if !get_all(r, x) { return false; }  v = x; },
        5 => { var x = default<Command.SetShape>();  if !get_all(r, x) { return false; }  v = x; },
        6 => { var x = default<Command.RemoveShape>();  if !get_all(r, x) { return false; }  v = x; },
        7 => { var x = default<Command.Matter>();  if !get_all(r, x) { return false; }  v = x; }, 8 => { var x = default<Command.Pick>();  if !get_all(r, x) { return false; }  v = x; },
        9 => { var x = default<Command.MovePicked>();  if !get_all(r, x) { return false; }  v = x; },
        10 => { var x = default<Command.RemovePicked>();  if !get_all(r, x) { return false; }  v = x; },
        11 => { var x = default<Command.PlacePiece>();  if !get_all(r, x) { return false; }  v = x; },
        12 => { var x = default<Command.SetPiece>();  if !get_all(r, x) { return false; }  v = x; },
        13 => { var x = default<Command.RemovePiece>();  if !get_all(r, x) { return false; }  v = x; },
        14 => { var x = default<Command.Hold>();  if !get_all(r, x) { return false; }  v = x; }, 15 => { var x = default<Command.PlacePart>();  if !get_all(r, x) { return false; }  v = x; },
        16 => { var x = default<Command.RemovePart>();  if !get_all(r, x) { return false; }  v = x; },
        17 => { var x = default<Command.Wire>();  if !get_all(r, x) { return false; }  v = x; }, 18 => { var x = default<Command.Knob>();  if !get_all(r, x) { return false; }  v = x; },
        19 => { var x = default<Command.Use>();  if !get_all(r, x) { return false; }  v = x; },
        20 => { var x = default<Command.NewMaterial>();  if !get_all(r, x) { return false; }  v = x; },
        21 => { var x = default<Command.MaterialValue>();  if !get_all(r, x) { return false; }  v = x; },
        22 => { var x = default<Command.Rule>();  if !get_all(r, x) { return false; }  v = x; }, 23 => { var x = default<Command.Undo>();  if !get_all(r, x) { return false; }  v = x; },
        24 => { var x = default<Command.Redo>();  if !get_all(r, x) { return false; }  v = x; }, 25 => { var x = default<Command.Run>();  if !get_all(r, x) { return false; }  v = x; },
        26 => { var x = default<Command.Pose>();  if !get_all(r, x) { return false; }  v = x; }, 27 => { var x = default<Command.Say>();  if !get_all(r, x) { return false; }  v = x; },
        28 => { var x = default<Command.Drive>();  if !get_all(r, x) { return false; }  v = x; },
        29 => { var x = default<Command.MovePlayer>();  if !get_all(r, x) { return false; }  v = x; },
        30 => { var x = default<Command.Join>();  if !get_all(r, x) { return false; }  v = x; }, 31 => { var x = default<Command.Leave>();  if !get_all(r, x) { return false; }  v = x; },
        32 => { var x = default<Command.NewHost>();  if !get_all(r, x) { return false; }  v = x; },
        33 => { var x = default<Command.SetRight>();  if !get_all(r, x) { return false; }  v = x; },
        34 => { var x = default<Command.UseMods>();  if !get_all(r, x) { return false; }  v = x; },
        _ => { return false; },
    }
    return true;
}
fn put(out: u8[>..]&, v: const Deed&) {
    match v {
        AddShape x => { put_as(out, 0, x); }, RemoveShape x => { put_as(out, 1, x); }, SetShape x => { put_as(out, 2, x); },
        Track x => { put_as(out, 3, x); }, Rebrush x => { put_as(out, 4, x); }, OnMatter x => { put_as(out, 5, x); },
        SetPiece x => { put_as(out, 6, x); }, AddPiece x => { put_as(out, 7, x); }, RemovePiece x => { put_as(out, 8, x); },
        Detach x => { put_as(out, 9, x); }, AddPart x => { put_as(out, 10, x); }, RemovePart x => { put_as(out, 11, x); },
        SetPart x => { put_as(out, 12, x); }, Wire x => { put_as(out, 13, x); }, Knob x => { put_as(out, 14, x); },
        Material x => { put_as(out, 15, x); }, Rule x => { put_as(out, 16, x); },
    }
}
fn get(r: binary::Reader&, v: Deed&) -> bool {
    let k, ok = binary::read_u8(r);
    if !ok { return false; }
    match k {
        0 => { var x = default<Deed.AddShape>();  if !get_all(r, x) { return false; }  v = x; }, 1 => { var x = default<Deed.RemoveShape>();  if !get_all(r, x) { return false; }  v = x; },
        2 => { var x = default<Deed.SetShape>();  if !get_all(r, x) { return false; }  v = x; }, 3 => { var x = default<Deed.Track>();  if !get_all(r, x) { return false; }  v = x; },
        4 => { var x = default<Deed.Rebrush>();  if !get_all(r, x) { return false; }  v = x; }, 5 => { var x = default<Deed.OnMatter>();  if !get_all(r, x) { return false; }  v = x; },
        6 => { var x = default<Deed.SetPiece>();  if !get_all(r, x) { return false; }  v = x; }, 7 => { var x = default<Deed.AddPiece>();  if !get_all(r, x) { return false; }  v = x; },
        8 => { var x = default<Deed.RemovePiece>();  if !get_all(r, x) { return false; }  v = x; }, 9 => { var x = default<Deed.Detach>();  if !get_all(r, x) { return false; }  v = x; },
        10 => { var x = default<Deed.AddPart>();  if !get_all(r, x) { return false; }  v = x; }, 11 => { var x = default<Deed.RemovePart>();  if !get_all(r, x) { return false; }  v = x; },
        12 => { var x = default<Deed.SetPart>();  if !get_all(r, x) { return false; }  v = x; }, 13 => { var x = default<Deed.Wire>();  if !get_all(r, x) { return false; }  v = x; },
        14 => { var x = default<Deed.Knob>();  if !get_all(r, x) { return false; }  v = x; }, 15 => { var x = default<Deed.Material>();  if !get_all(r, x) { return false; }  v = x; },
        16 => { var x = default<Deed.Rule>();  if !get_all(r, x) { return false; }  v = x; },
        _ => { return false; },
    }
    return true;
}

// ── The orders of one tick ──────────────────────────────────────────────────────────────
// A list is a row of groups up to its last byte; the list of an empty tick has no byte. A group is a byte (the player, or 16 for world code; how many,
// 1 to 3, or 0: a number follows; 128: its first number follows, because it is not the next one of this player), then its orders.
// An order is a byte that says what follows, then that. Below 35 it is the kind of a whole command. What comes 30 times a second has short forms:
// a place of the player, a point of a stroke, and the hand that carries something say only what is different from the last one. `Trail` keeps the last ones;
// it is part of every snapshot, so whoever starts there reads the lists in the same way.

let REFUSED: u8 = 250;                  // in front of an order: a mod said no; the reason follows, then the order
let LEFT_OUT: u8 = 251;                 // in front of an order: so many numbers before it do not exist
let STANCE: u8 = 252;                   // in front of a short pose: another stance
let POINT: u8 = 40;                     // + 12 if it goes on like the last one, + 6 if the pressure is new, + how the way is written
let HOLDS: u8 = 64;                     // + 6 if it goes on, + the way
let POSE: u8 = 80;                      // + 30 if it goes on, + 5 x the way, + how the look is written
let WAY_BITS: i64[6] = [0, 5, 8, 10, 13, 16];                           // three differences of so many bits each ...
let WAY_BYTES: i64[6] = [0, 2, 3, 4, 5, 6];                             // ... in so many bytes
let LOOK_BITS: i64[5] = [0, 4, 8, 12, 16];                              // two differences: up to 12 bits in steps of 16, so finer looks take all 4 bytes

struct Mover { at: core::FinePos = core::FinePos { .. }, step: i32[3] = [0; 3] }        // where it was, and how it went on last time, in 1/256 cell
struct Lane {                           // the last orders of one player
    last: u32 = 0, body: Mover = Mover { .. }, look: i16[2] = [0; 2], turn: i16[2] = [0; 2], stance: u8 = 0,
    stroke: u32 = 0, step: i16[3] = [0; 3], pressure: u8 = 0,
    piece: core::PieceId = core::PieceId { .. }, grip: core::FinePos = core::FinePos { .. }, hand: Mover = Mover { .. },
}
struct Trail { of: Lane[17] = [Lane { .. }; 17] }
fn put(out: u8[>..]&, v: const Trail&) { for &x in v.of { put(out, x); } }
fn get(r: binary::Reader&, v: Trail&) -> bool {
    for &x in v.of { if !get(r, x) || !sane(x.body.at) || !sane(x.grip) || !sane(x.hand.at) || !small(x.body.step) || !small(x.hand.step) { return false; } }
    return true;
}
fn small(d: i32[3]) -> bool { for x in d { if x > 1 << 24 || x < -(1 << 24) { return false; } }  return true; }
fn lane_of(slot: u8) -> i64 { return if slot > 15 { 16 } else { slot }; }

fn put_list(out: u8[>..]&, orders: const Order[:], trail: Trail&) {
    var i = 0;
    while i < orders.len {
        let slot = orders[i].from.slot;
        var n = i + 1;
        while n < orders.len && orders[n].from.slot == slot && orders[n].seq > orders[n - 1].seq { n += 1; }
        let lane .= trail.of[lane_of(slot)];
        let next = lane.last < 4294967295 && orders[i].seq == lane.last + 1;
        out.push((lane_of(slot) | (if n - i < 4 { n - i } else { 0 }) << 5 | (if next { 0 } else { 128 })) as! u8);
        if n - i >= 4 { put_whole(out, (n - i) as! u64); }
        if !next { put(out, orders[i].seq); }
        for k in i..n {
            if k > i && orders[k].seq > orders[k - 1].seq + 1 { out.push(LEFT_OUT);  put(out, orders[k].seq - orders[k - 1].seq - 1); }
            put_order(out, orders[k], lane);
        }
        lane.last = orders[n - 1].seq;
        i = n;
    }
}
fn put_order(out: u8[>..]&, o: const Order&, lane: Lane&) {
    if o.refused { out.push(REFUSED); }
    match o.command {
        Pose x => { if put_pose(out, x, lane) { return; } },
        StrokePoint x => { if put_point(out, x, lane) { return; } },
        Hold x => { if put_carry(out, x, lane) { return; } },
        _ => {},
    }
    put(out, o.command);
    remember(o.command, lane);
}
// A whole command: the next short one is compared with it.
fn remember(c: const Command&, lane: Lane&) {
    match c {
        Pose x => { if sane(x.at) { lane.body = Mover { at: x.at, .. };  lane.look = x.look;  lane.turn = [0; 2];  lane.stance = x.stance; } },
        StrokeStart x => { lane.stroke = x.stroke;  lane.step = [0; 3];  lane.pressure = 0; },
        StrokePoint x => { lane.stroke = x.stroke;  lane.step = x.step;  lane.pressure = x.pressure; },
        Hold x => { if sane(x.grip) && sane(x.to) { lane.piece = x.piece;  lane.grip = x.grip;  lane.hand = Mover { at: x.to, .. }; } },
        _ => {},
    }
}
fn put_pose(out: u8[>..]&, x: const Command.Pose&, lane: Lane&) -> bool {
    let d, near = apart(x.at, lane.body.at);
    if !near || !sane(x.at) { return false; }
    var best = 99;  var goes_on = false;  var way = 0;  var look = 0;       // both guesses are tried: it stands still, it goes on like last time
    for guess in 0..2 {
        let a = way_size(rest_of(d, lane.body.step, guess == 1));
        let b = look_size(look_rest(x.look, lane, guess == 1));
        if a < 6 && WAY_BYTES[a] + b < best { best = WAY_BYTES[a] + b;  goes_on = guess == 1;  way = a;  look = b; }
    }
    if best == 99 { return false; }
    if x.stance != lane.stance { out.push(STANCE);  out.push(x.stance); }
    out.push(POSE + ((if goes_on { 30 } else { 0 }) + way * 5 + look) as! u8);
    put_bits(out, rest_of(d, lane.body.step, goes_on), WAY_BITS[way], WAY_BYTES[way]);
    let l = look_rest(x.look, lane, goes_on);
    put_bits(out, if look < 4 { [l[0] >> 4, l[1] >> 4, 0] } else { l }, LOOK_BITS[look], look);
    went(lane.body, x.at, d);
    looked(lane, x.look);
    lane.stance = x.stance;
    return true;
}
fn put_point(out: u8[>..]&, x: const Command.StrokePoint&, lane: Lane&) -> bool {
    if x.stroke != lane.stroke { return false; }
    let d = [x.step[0] as i64, x.step[1], x.step[2]];
    let a = way_size(d);
    let b = way_size(rest_of(d, lane.step, true));
    let goes_on = b < a;
    let way = if goes_on { b } else { a };
    if way > 5 { return false; }
    out.push(POINT + ((if goes_on { 12 } else { 0 }) + (if x.pressure != lane.pressure { 6 } else { 0 }) + way) as! u8);
    if x.pressure != lane.pressure { out.push(x.pressure); }
    put_bits(out, rest_of(d, lane.step, goes_on), WAY_BITS[way], WAY_BYTES[way]);
    lane.step = x.step;
    lane.pressure = x.pressure;
    return true;
}
fn put_carry(out: u8[>..]&, x: const Command.Hold&, lane: Lane&) -> bool {
    if !x.on || x.piece.id != lane.piece.id || x.grip != lane.grip { return false; }
    let d, near = apart(x.to, lane.hand.at);
    if !near || !sane(x.to) { return false; }
    let a = way_size(d);
    let b = way_size(rest_of(d, lane.hand.step, true));
    let goes_on = b < a;
    let way = if goes_on { b } else { a };
    if way > 5 { return false; }
    out.push(HOLDS + ((if goes_on { 6 } else { 0 }) + way) as! u8);
    put_bits(out, rest_of(d, lane.hand.step, goes_on), WAY_BITS[way], WAY_BYTES[way]);
    went(lane.hand, x.to, d);
    return true;
}

// The way between two places in 1/256 cell, if it is short and has no finer part. Poses are rounded to that by the player.
fn apart(a: core::FinePos, b: core::FinePos) -> i64[3], bool {
    let d = less(a.cell, b.cell);
    let far = 1 << 24;
    if d.x > far || d.x < -far || d.y > far || d.y < -far || d.z > far || d.z < -far { return [0; 3], false; }
    let v = [d.x * 32768 + a.sub[0] - b.sub[0], d.y * 32768 + a.sub[1] - b.sub[1], d.z * 32768 + a.sub[2] - b.sub[2]];
    if (v[0] | v[1] | v[2]) & 127 != 0 { return [0; 3], false; }
    return [v[0] >> 7, v[1] >> 7, v[2] >> 7], true;
}
fn went(m: Mover&, at: core::FinePos, d: i64[3]) {
    m.at = at;
    for i in 0..3 { m.step[i] = clamp(d[i], -1048576, 1048576) as! i32; }
}
fn looked(lane: Lane&, look: i16[2]) {
    for i in 0..2 { lane.turn[i] = around(look[i] as i64 - lane.look[i]) as! i16;  lane.look[i] = look[i]; }
}
fn around(v: i64) -> i64 { return ((v + 32768) & 65535) - 32768; }                      // angles go around: 65536 is a whole turn
fn rest_of<N>(d: i64[3], step: N[3], goes_on: bool) -> i64[3] {
    return if goes_on { [d[0] - step[0], d[1] - step[1], d[2] - step[2]] } else { [d[0], d[1], d[2]] };
}
fn look_rest(look: i16[2], lane: const Lane&, goes_on: bool) -> i64[3] {
    var l: i64[3] = [0; 3];
    for i in 0..2 { l[i] = around(look[i] as i64 - lane.look[i] - (if goes_on { lane.turn[i] as i64 } else { 0 })); }
    return l;
}
fn way_size(d: i64[3]) -> i64 {                                                  // the smallest way to write it; 6: none
    for k in 0..6 { let half = (1 << WAY_BITS[k]) >> 1;  if fit_in(d, half) { return k; } }
    return 6;
}
fn look_size(l: i64[3]) -> i64 {
    if (l[0] | l[1]) & 15 != 0 { return 4; }
    for k in 0..3 { let half = (1 << LOOK_BITS[k]) >> 1;  if fit_in([l[0] >> 4, l[1] >> 4, 0], half) { return k; } }
    return 3;
}
fn fit_in(d: i64[3], half: i64) -> bool {                                        // half 0: all are 0
    for x in d { if x != 0 && (x < -half || x >= half) { return false; } }
    return true;
}
fn put_bits(out: u8[>..]&, d: i64[3], bits: i64, bytes: i64) {
    var v: u64 = 0;
    for i in 0..3 { if (i + 1) * bits <= bytes * 8 { v = v | ((d[i] & ((1 << bits) - 1)) as! u64) << (i * bits) as! u64; } }
    for i in 0..bytes { out.push(((v >> (i * 8) as! u64) & 255) as! u8); }
}
fn get_bits(r: binary::Reader&, bits: i64, bytes: i64) -> i64[3], bool {
    var v: u64 = 0;
    for i in 0..bytes { let b, ok = binary::read_u8(r);  if !ok { return [0; 3], false; }  v = v | (b as u64) << (i * 8) as! u64; }
    var d: i64[3] = [0; 3];
    for i in 0..3 { if bits > 0 && (i + 1) * bits <= bytes * 8 { let x = ((v >> (i * bits) as! u64) as! i64) & ((1 << bits) - 1);  d[i] = if x >> (bits - 1) != 0 { x - (1 << bits) } else { x }; } }
    return d, true;
}

// Reads one list, up to the end of `r`, and adds it to `out`. False: damaged; `out` then has what came before the damage, and the trail is spoiled.
fn get_list(r: binary::Reader&, tick: i64, out: Order[>..]&, trail: Trail&, most: i64 = 4096) -> bool {
    var left = most;
    while r.pos < r.data.len {
        let head, a = binary::read_u8(r);
        let who = head & 31;
        if !a || who > 16 { return false; }
        let lane .= trail.of[who];
        var count = ((head >> 5) & 3) as i64;
        if count == 0 { let n, b = get_whole(r);  if !b || n < 1 || n > left as! u64 { return false; }  count = n as! i64; }
        if count > left { return false; }
        left -= count;
        var seq = lane.last;
        if head & 128 != 0 { if !get(r, seq) { return false; } } else if seq == 4294967295 { return false; } else { seq += 1; }
        for k in 0..count {
            if k > 0 { if seq == 4294967295 { return false; }  seq += 1; }
            var o = Order { tick: tick, from: core::PlayerId { slot: if who > 15 { 255 } else { who } }, seq: seq, command: Command.StrokeEnd { stroke: 0 }, .. };
            if !get_order(r, o, lane, k > 0) { return false; }
            seq = o.seq;
            out.push(o);
        }
        lane.last = seq;
    }
    return true;
}
fn get_order(r: binary::Reader&, o: Order&, lane: Lane&, may_leave_out: bool) -> bool {
    var kind, ok = binary::read_u8(r);
    if ok && kind == LEFT_OUT && may_leave_out {
        var gap: u32 = 0;
        if !get(r, gap) || gap == 0 || gap > 4294967295 - o.seq { return false; }
        o.seq += gap;
        let k, more = binary::read_u8(r);
        kind = k;  ok = more;
    }
    if ok && kind == REFUSED { o.refused = true;  let k, more = binary::read_u8(r);  kind = k;  ok = more; }
    if !ok { return false; }
    if kind < 35 {
        r.pos -= 1;
        if !get(r, o.command) { return false; }
        remember(o.command, lane);
        return true;
    }
    if kind >= POINT && kind < POINT + 24 {
        let k = (kind - POINT) as i64;
        var pressure = lane.pressure;
        if k % 12 >= 6 { let p, there = binary::read_u8(r);  if !there { return false; }  pressure = p; }
        let d, fine = get_bits(r, WAY_BITS[k % 6], WAY_BYTES[k % 6]);
        if !fine { return false; }
        for i in 0..3 {
            let x = d[i] + (if k >= 12 { lane.step[i] as i64 } else { 0 });
            if x < -32768 || x > 32767 { return false; }
            lane.step[i] = x as! i16;
        }
        lane.pressure = pressure;
        o.command = Command.StrokePoint { stroke: lane.stroke, step: lane.step, pressure: pressure };
        return true;
    }
    if kind >= HOLDS && kind < HOLDS + 12 {
        let k = (kind - HOLDS) as i64;
        let d, fine = get_bits(r, WAY_BITS[k % 6], WAY_BYTES[k % 6]);
        if !fine { return false; }
        walk(lane.hand, d, k >= 6);
        o.command = Command.Hold { piece: lane.piece, grip: lane.grip, to: lane.hand.at, on: true };
        return true;
    }
    if kind == STANCE {
        let stance, a = binary::read_u8(r);
        let k, b = binary::read_u8(r);
        if !a || !b { return false; }
        lane.stance = stance;
        kind = k;
    }
    if kind < POSE || kind >= POSE + 60 { return false; }
    let k = (kind - POSE) as i64;
    let look = k % 5;
    let way = k % 30 / 5;
    let d, fine = get_bits(r, WAY_BITS[way], WAY_BYTES[way]);
    let l, good = get_bits(r, LOOK_BITS[look], look);
    if !fine || !good { return false; }
    walk(lane.body, d, k >= 30);
    var now: i16[2] = [0; 2];
    for i in 0..2 { now[i] = around(lane.look[i] + (if look < 4 { l[i] * 16 } else { l[i] }) + (if k >= 30 { lane.turn[i] as i64 } else { 0 })) as! i16; }
    looked(lane, now);
    o.command = Command.Pose { at: lane.body.at, look: now, stance: lane.stance };
    return true;
}
fn walk(m: Mover&, d: i64[3], goes_on: bool) {
    var all: i64[3] = [0; 3];
    for i in 0..3 { all[i] = d[i] + (if goes_on { m.step[i] as i64 } else { 0 }); }
    went(m, tidy(m.at.cell, [all[0] * 128 + m.at.sub[0], all[1] * 128 + m.at.sub[1], all[2] * 128 + m.at.sub[2]]), all);
}
