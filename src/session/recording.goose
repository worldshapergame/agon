// src/session/recording.goose (WS8): recordings: a state of the world and all orders since then, in one file; and playing one again.
// Plan: docs/plans/ws8-saves.md §8. Every device has one ready at any time, so that a fault can be sent in and seen again.
//
// "AGONPLAY", version, zeros up to 16; then, each with its size (8) in front and as a record of store.goose: what happened (the
// simulation, the ticks, a packed list per tick, the check values, the files of pieces); and a world file with one state.
import std;
import core;
import data;
import world;
import matter;
import logic;
import binary;
import dictionary;
namespace session;

let PLAY = "AGONPLAY";

root struct Playback {                  // a recording that is played again
    from: i64 = 0, to: i64 = 0,         // the tick of the state it begins with, and its last tick
    same: bool = false,                 // made by a program that calculates like this one; if not, a difference proves nothing
    lists: u8[>..] = [], starts: i64[>..] = [], checks: Check[>..] = [], compared: i64 = 0,
}
struct Verdict { tick: i64 = 0, part: i32 = 0 }        // the first check value that differs, and in which part (see `differs`); tick 0: none

// The newest minutes: from the oldest saved state whose orders since then are all still known. Nothing is written when there is none.
fn recording(s: const Session&, out: u8[>..]&) {
    let known = if s.older_lists.len > 0 { s.older_first } else { s.past_first };
    var at = s.newest;
    var begin: i64 = -1;
    var from: i64 = 0;
    for k in 0..100000 {                                                        // back through the saves of this past
        var i = Index { .. };
        if at < 0 || !read_head(s, at, i) || i.tick + 1 < known || i.tick > s.tick { break; }
        begin = at;
        from = i.tick;
        at = i.before;
    }
    if begin < 0 { return; }
    let trail, fine = trail_before(s, from + 1);
    var image: u8[>..] = [];
    var pieces: u64[>..] = [];
    if !fine || !one_state(s, begin, image, pieces) { return; }

    var plain: u8[>..] = [];
    let id = core::simulation_id();
    for b in id.bytes { plain.push(b); }
    put(plain, from);
    put_whole(plain, (s.tick - from) as! u64);
    put(plain, trail);
    for t in from + 1..s.tick + 1 {
        let one, there = packed(s, t);
        if !there { return; }
        put_whole(plain, one.len as! u64);
        plain.append(one);
    }
    var many: u64 = 0;
    for turn in 0..2 {                                                          // counted, then written
        if turn == 1 { put_whole(plain, many); }
        for t in from / 30 + 1..s.tick / 30 + 1 {
            let k, there = check(s, t * 30);
            if !there { continue; }
            if turn == 0 { many += 1;  continue; }
            put(plain, k.tick);
            plain.push(k.have);
            for x in k.part { binary::write_u64le(plain, x); }
        }
    }
    many = 0;
    for &p in s.pieces { if !contains(pieces, p.hash) { many += 1; } }          // what somebody brought after that state
    put_whole(plain, many);
    for &p in s.pieces {
        if contains(pieces, p.hash) { continue; }
        put_whole(plain, p.size as! u64);
        plain.append(s.contents[p.at..p.at + p.size]);
    }
    var record: u8[>..] = [];
    put_record(record, plain);
    out.append(PLAY);
    out.push(FORMAT);
    out.resize(round16(out.len), 0);
    binary::write_i64le(out, record.len);
    out.append(record);
    binary::write_i64le(out, image.len);
    out.append(image);
}
fn read_head(s: const Session&, at: i64, i: Index&) -> bool {
    var bytes: u8[>..] = [];
    let end, whole = index_bytes(s.file, s.held, at, bytes);
    var r = binary::reader(bytes);
    let form, ok = binary::read_u8(r);
    return whole && ok && form == FORMAT && get(r, i);
}
// A world file with the state of this index and nothing else. `pieces`: the files of pieces that it has.
fn one_state(s: const Session&, at: i64, out: u8[>..]&, pieces: u64[>..]&) -> bool { return one_state_for(s, at, 255, out, pieces); }
// Without the bytes that the guest `slot` has named; 255: everything.
fn one_state_for(s: const Session&, at: i64, slot: u8, out: u8[>..]&, pieces: u64[>..]&) -> bool {
    var i = Index { .. };
    var points: Point[>..<] = [];
    var sections: Section[>..<] = [];
    var table = dictionary<Spot, i64> {};
    if !load_index(s.file, s.held, at, i, points, sections, table) { return false; }
    var has = dictionary<Spot, u64> {};
    for &x in s.has {
        if x.slot != slot { continue; }
        var name: u8[..56] = "world";
        if x.piece { name.clear();  format(name, "piece:", x.hash); }
        has.insert(spot(name, x.key), x.hash);
    }
    put_start(out);
    for &x in sections {
        x.fresh = true;
        if x.at < 16 { continue; }                                              // a guest that never got it
        if slot < 16 && (x.name == "world" && x.key.level != REST || x.name.len > 6 && x.name[..6] == "piece:") {
            let h = ::get(has, spot(x.name, x.key));
            if h && (x.name != "world" || h == x.hash) { x.at = 0;  continue; }          // repair.goose
        }
        let place = out.len;
        if !get_bytes(s.file, s.held, x.at, x.size, out) { return false; }
        x.at = place;
        for &p in s.pieces { var name: u8[..56] = [];  format(name, "piece:", p.hash);  if name == x.name { pieces.push(p.hash); } }
    }
    end_state(out, i, sections);
    return true;
}
fn end_state(out: u8[>..]&, from: const Index&, sections: const Section[:]) {      // the index of a file with one state alone
    var i = copy(from);
    i.before = -1;
    i.base = -1;
    i.chain = 0;
    let place = out.len;
    var plain: u8[>..] = [];
    pack_index(plain, i, [], sections, []);
    put_record(out, plain);
    out.append(LAST);
    binary::write_i64le(out, place);
}

// Opens a recording: the world is then as it was when it began. False: this is none, or it is damaged.
fn play_back(p: Playback&, s: Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&, d: const data::Store&, bytes: const u8[:]) -> bool {
    p.lists.clear();  p.starts.clear();  p.checks.clear();  p.compared = 0;
    if bytes.len < 24 || bytes[..8] != PLAY || bytes[8] != FORMAT { return false; }
    let size, a = binary::read_i64le(bytes, 16);
    if !a || size < 0 || size > bytes.len - 32 { return false; }
    let rest, b = binary::read_i64le(bytes, 24 + size);
    if !b || rest != bytes.len - 32 - size { return false; }
    var plain: u8[>..] = [];
    if !open_record(bytes[24..24 + size], plain) { return false; }
    var r = binary::reader(plain);
    let id = core::simulation_id();
    p.same = true;
    for x in id.bytes { let v, ok = binary::read_u8(r);  if !ok { return false; }  if v != x { p.same = false; } }
    var trail = Trail { .. };
    if !get(r, p.from) { return false; }
    let ticks, c1 = get_whole(r);
    if !c1 || ticks > plain.len as! u64 || p.from < 0 || !get(r, trail) { return false; }
    for k in 0..ticks as! i64 {
        let n, ok = get_whole(r);
        if !ok || n > (plain.len - r.pos) as! u64 { return false; }
        p.starts.push(p.lists.len);
        p.lists.append(plain[r.pos..r.pos + n as! i64]);
        r.pos += n as! i64;
    }
    p.to = p.from + p.starts.len;
    let checks, c2 = get_whole(r);
    if !c2 || checks > plain.len as! u64 { return false; }
    for k in 0..checks as! i64 {
        var x = Check { .. };
        if !get(r, x.tick) { return false; }
        let have, there = binary::read_u8(r);
        if !there { return false; }
        x.have = have;
        for &v in x.part { let one, ok = binary::read_u64le(r);  if !ok { return false; }  v = one; }
        p.checks.push(x);
    }
    let pieces, c3 = get_whole(r);
    if !c3 || pieces > plain.len as! u64 { return false; }
    let at = r.pos;

    forget(s);
    rules_from(d, s.from_data);
    s.held.append(bytes[32 + size..]);
    let place = if is_world_file("", s.held) { index_before("", s.held, s.held.len) } else { -1 };
    if place < 0 || !load_state(s, w, m, c, place) || s.tick != p.from { forget(s);  return false; }
    r.pos = at;
    for k in 0..pieces as! i64 {
        let n, ok = get_whole(r);
        if !ok || n > (plain.len - r.pos) as! u64 { forget(s);  return false; }
        learn(s, plain[r.pos..r.pos + n as! i64]);
        r.pos += n as! i64;
    }
    s.end = s.held.len;
    set_role(s, Role.Guest);                                                    // its orders come from outside
    s.ahead_trail = trail;
    s.trail = trail;
    return true;
}
// Before each frame: the lists of the next ticks. False: one of them is damaged.
fn feed(p: const Playback&, s: Session&) -> bool {
    while s.ahead_to < p.to && s.ahead_to < s.tick + 60 {
        let i = s.ahead_to - p.from;
        if !take_packed(s, s.ahead_to + 1, part(p.lists, p.starts, i)) { return false; }
    }
    return true;
}
// After each frame: are the check values the recorded ones? It ends at the first that is not.
fn compare(p: Playback&, s: Session&, m: matter::Matter&) -> Verdict {
    ask_checks(s, m);
    while p.compared < p.checks.len {
        let x = p.checks[p.compared];
        let k, there = check(s, x.tick);
        if !there { break; }
        let part = differs(k, x);
        if part >= 0 { return Verdict { tick: x.tick, part: part }; }
        p.compared += 1;
    }
    return Verdict { .. };
}
