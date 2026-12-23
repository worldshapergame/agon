// src/session/piece.goose (WS8): .agonpiece files: a piece of a world with its parts and wires, to keep, to share, to place again.
//
// "AGONPIEC", version, then squeezed: the content as `world` writes it, the parts with the ids they had, the wires. The file is known
// by the first 8 bytes of its BLAKE2b hash. `world` sees only its own bytes.
import std;
import core;
import world;
import matter;
import logic;
import binary;
namespace session;

let MOST_PIECE = 16777216;              // bytes of one file, unpacked
struct Known {                          // a file in Session.contents
    hash: u64 = 0, at: i64 = 0, size: i64 = 0,
    has: u32 = 0, told: u32 = 0, gets: u32 = 0, since: i64 = 0,             // host: which guests have it, were asked, are getting it; since when an order waits for them
}

fn piece_wrap(content: const u8[:], parts: const u32[:], s: const Session&, c: const logic::Circuit&, out: u8[>..]&) {
    var raw: u8[>..] = [];
    put_whole(raw, content.len as! u64);
    raw.append(content);
    put_whole(raw, parts.len as! u64);
    for id in parts { let p, there = logic::part(c, core::PartId { id: id });  put(raw, id);  put(raw, p); }
    var wires = 0;
    for &x in s.wires { if contains(parts, x.a.part.id) && contains(parts, x.b.part.id) { wires += 1; } }
    put_whole(raw, wires as! u64);
    for &x in s.wires { if contains(parts, x.a.part.id) && contains(parts, x.b.part.id) { put(raw, x); } }
    out.append("AGONPIEC");
    out.push(PACKED);
    core::squeeze(raw, out);
}
// Unpacks a file. False: this is no piece, or it is damaged.
fn piece_open(file: const u8[:], raw: u8[>..]&) -> bool {
    return file.len > 9 && file[..8] == "AGONPIEC" && file[8] == PACKED && core::unsqueeze(file[9..], raw, MOST_PIECE);
}
fn hash_start(bytes: const u8[:]) -> u64 { let h = core::hash_of(bytes);  let v, ok = binary::read_u64le(h.bytes, 0);  return v; }

// Makes a piece known, from a file, a mod or another player. 0: this is no piece.
fn learn(s: Session&, piece: const u8[:]) -> u64 {
    let hash = hash_start(piece);
    let have = s.pieces.find_index() { it.hash == hash };
    if have >= 0 { return hash; }
    var raw: u8[>..] = [];
    if !piece_open(piece, raw) { return 0; }
    s.pieces.push(Known { hash: hash, at: s.contents.len, size: piece.len });
    s.contents.append(piece);
    return hash;
}
fn known_piece(s: const Session&, hash: u64) -> const u8[:], bool {
    let i = s.pieces.find_index() { it.hash == hash };
    if i < 0 { return s.contents[0..0], false; }
    return s.contents[s.pieces[i].at..s.pieces[i].at + s.pieces[i].size], true;
}

// A selection as .agonpiece: it must hold one piece. Cells become a piece first (MovePicked with keep, at their old place).
fn piece(s: const Session&, w: const world::World&, c: const logic::Circuit&, group: u32, out: u8[>..]&) -> bool {
    var id = core::PieceId { .. };
    for &p in s.picks {
        if p.who != s.me.slot || p.group != group { continue; }
        if p.kind != PIECE || id.id != 0 { return false; }
        id.id = p.id;
    }
    let pose, there = world::piece(w, id);
    if id.id == 0 || !there { return false; }
    var content: u8[>..] = [];
    world::piece_file(w, id, content);
    var parts: u32[>..] = [];
    parts_on(s, c, id, false, 0, 0, parts);
    piece_wrap(content, parts, s, c, out);
    return true;
}

fn place_piece(s: Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&, o: const Order&, x: Command.PlacePiece) -> Answer {
    if too_far(s, w, o.from, core::PieceId { .. }, x.to.at) { return Answer.Area; }
    let file, known = known_piece(s, x.file);
    var raw: u8[>..] = [];
    if !known || !piece_open(file, raw) { return Answer.Gone; }
    let id = core::PieceId { id: own_id(s, w, c, x.id.id, o.from.slot) };
    if id.id == 0 { return Answer.Gone; }
    var to = x.to;
    to.by = o.from;
    var r = binary::reader(raw);
    let size, a = get_whole(r);
    if !a || size > raw.len as! u64 { return Answer.Gone; }
    let content, b = binary::read_bytes(r, size as! i64);
    let count, e = get_whole(r);
    if !b || !e || count > 65536 { return Answer.Gone; }
    var list: u8[>..] = [];
    write_deed(list, Deed.AddPiece { id: id, to: to }, content);
    var ids: core::PartId[>..] = [];                                        // old and new, in turn
    for k in 0..count as! i64 {
        var old: u32 = 0;
        var p = logic::Part { .. };
        if !get(r, old) || !get(r, p) || !sane(p.at) || !sane(p.turn) { return Answer.Gone; }
        p.on = id;
        p.by = o.from;
        let new = core::PartId { id: next_id(s) };
        ids.push(core::PartId { id: old });
        ids.push(new);
        write_deed(list, Deed.AddPart { id: new, part: p });
    }
    let wires, f = get_whole(r);
    if !f || wires > 262144 { return Answer.Gone; }
    for k in 0..wires as! i64 {
        var wire = Wired { .. };
        if !get(r, wire) { return Answer.Gone; }
        var ends = 0;
        for i in 0..ids.len / 2 {
            if ids[2 * i].id == wire.a.part.id && ends & 1 == 0 { wire.a.part = ids[2 * i + 1];  ends = ends | 1; }
            else if ids[2 * i].id == wire.b.part.id && ends & 2 == 0 { wire.b.part = ids[2 * i + 1];  ends = ends | 2; }
        }
        if ends == 3 { write_deed(list, Deed.Wire { a: wire.a, b: wire.b, on: true }); }
    }
    return many(s, w, m, c, o, to.at, Command.PlacePiece { id: id, file: x.file, to: to }, list);
}
