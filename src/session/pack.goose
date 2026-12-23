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

let PACKED: u8 = 1;                     // version of the packed form, in front of every history and every save section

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
fn put(out: u8[>..]&, v: Why) { put_plain<Why>(out, v); }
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
fn get(r: binary::Reader&, v: Why&) -> bool { return get_plain<Why>(r, v); }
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
// Number of groups; per group: the player, the first own number, how many; per order: a head, then the command.
// Head: 1 refused (a reason follows), 2 numbers were left out before this one (how many follows), 4 a pose as a difference to the last
// pose of the same player in the lists before. `Trail` is where those poses were; it starts with the places in the snapshot.

struct Trail { at: core::FinePos[16] = [core::FinePos { .. }; 16] }

fn put_list(out: u8[>..]&, orders: const Order[:], trail: Trail&) {
    var groups: u64 = 0;
    for i in 0..orders.len { if i == 0 || orders[i].from.slot != orders[i - 1].from.slot || orders[i].seq <= orders[i - 1].seq { groups += 1; } }
    put_whole(out, groups);
    var i = 0;
    while i < orders.len {
        var n = i + 1;
        while n < orders.len && orders[n].from.slot == orders[i].from.slot && orders[n].seq > orders[n - 1].seq { n += 1; }
        out.push(orders[i].from.slot);
        put(out, orders[i].seq);
        put_whole(out, (n - i) as! u64);
        for k in i..n { put_order(out, orders[k], if k == i { orders[k].seq } else { orders[k - 1].seq + 1 }, trail); }
        i = n;
    }
}
fn put_order(out: u8[>..]&, o: const Order&, next: u32, trail: Trail&) {
    var head: u8 = 0;
    if o.refused { head = 1; }
    if o.seq != next { head = head | 2; }
    let at = out.len;
    out.push(head);
    if o.refused { put(out, o.why); }
    if o.seq != next { put(out, o.seq - next); }
    match o.command {
        Pose p => {
            if o.from.slot < 16 {
                let d, near = apart(p.at, trail.at[o.from.slot]);
                trail.at[o.from.slot] = p.at;
                if near {
                    out[at] = head | 4;
                    for x in d { put_signed(out, x); }
                    binary::write_i16le(out, p.look[0]);  binary::write_i16le(out, p.look[1]);
                    out.push(p.stance);
                    return;
                }
            }
            put(out, o.command);
        },
        _ => { put(out, o.command); },
    }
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

// Reads one list and adds it to `out`. False: damaged; `out` then has what came before the damage, and the trail is spoiled.
fn get_list(r: binary::Reader&, tick: i64, out: Order[>..]&, trail: Trail&, most: i64 = 4096) -> bool {
    let groups, ok = get_whole(r);
    if !ok || groups > most as! u64 { return false; }
    var left = most;
    for g in 0..groups as! i64 {
        let slot, a = binary::read_u8(r);
        var seq: u32 = 0;
        if !a || (slot > 15 && slot != 255) || !get(r, seq) { return false; }
        let count, b = get_whole(r);
        if !b || count < 1 || count > left as! u64 { return false; }
        left -= count as! i64;
        for k in 0..count as! i64 {
            let next = if k == 0 { seq } else { seq + 1 };
            var o = Order { tick: tick, from: core::PlayerId { slot: slot }, command: Command.StrokeEnd { stroke: 0 }, .. };
            if !get_order(r, o, next, trail) { return false; }
            seq = o.seq;
            out.push(o);
        }
    }
    return true;
}
fn get_order(r: binary::Reader&, o: Order&, next: u32, trail: Trail&) -> bool {
    let head, ok = binary::read_u8(r);
    if !ok || head > 7 { return false; }
    o.refused = head & 1 != 0;
    if o.refused && !get(r, o.why) { return false; }
    o.seq = next;
    if head & 2 != 0 {
        var gap: u32 = 0;
        if !get(r, gap) || gap == 0 || gap > 4294967295 - next { return false; }
        o.seq = next + gap;
    }
    if head & 4 == 0 {
        if !get(r, o.command) { return false; }
        match o.command { Pose p => { if o.from.slot < 16 { trail.at[o.from.slot] = p.at; } }, _ => {} }
        return true;
    }
    if o.from.slot > 15 { return false; }
    var d: i64[3] = [0; 3];
    for &x in d {
        let v, fine = get_signed(r);
        if !fine || v > (1 << 34) || v < -(1 << 34) { return false; }
        x = v;
    }
    let x, a = binary::read_i16le(r);
    let y, b = binary::read_i16le(r);
    let stance, c = binary::read_u8(r);
    if !a || !b || !c { return false; }
    let last = trail.at[o.from.slot];
    let at = tidy(last.cell, [d[0] * 128 + last.sub[0], d[1] * 128 + last.sub[1], d[2] * 128 + last.sub[2]]);
    trail.at[o.from.slot] = at;
    o.command = Command.Pose { at: at, look: [x, y], stance: stance };
    return true;
}
