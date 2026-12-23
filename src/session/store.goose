// src/session/store.goose (WS8): the file of a world: records of sections, indexes, and finding the newest good one again.
// Plan and form: docs/plans/ws8-saves.md. This is the only code of the session that touches files.
//
// Nothing that is written is ever changed: a save appends what is new and then an index. So a save that was cut off never
// happened, and the one before it is still whole. Without a path the "file" lies in memory (tests, guests without a place to write).
import std;
import core;
import binary;
import os;
import dictionary;
namespace session;

let FORMAT: u8 = 1;                     // of indexes and records
let BLOCK_BYTES = 65536;                       // plain bytes of a block at most
let HEAD = 24;                          // bytes in front of a block
let MOST_CHAIN = 64;                    // indexes that only say what is different, one after the other
let START = "AGONWRLD";                 // then the version (2 bytes) and zeros, 16 bytes in all
let LAST = "AGONLAST";

struct Section {                        // one record in the file
    name: u8[..56] = "", key: core::RegionKey = core::RegionKey { .. },
    hash: u64 = 0,                      // of the content, from its owner: equal content has equal numbers on every device
    sum: u64 = 0,                       // of the plain bytes
    at: i64 = 0, size: i64 = 0, plain: i64 = 0,      // at 0: there is such a section, but its record is not here (yet)
    fresh: bool = false,                // not in an index yet
    // for regions: far.goose
    away: bool = false,                 // not in the world at the moment
    mem: i64 = -1, mem_size: i64 = 0, mem_sum: u64 = 0,     // its newest bytes, in Session.stash, until the next save; -1: the record is the newest
}
struct Point { name: u8[..48] = "", time: i64 = 0, tick: i64 = 0, at: i64 = 0 }                 // a state to go back to; at: its index
struct Index {
    tick: i64 = 0, time: i64 = 0, name: u8[..48] = "", me: u8 = 0, mods: u64 = 0, things: i64 = 0,
    before: i64 = -1,                   // the index before this one
    base: i64 = -1, chain: i32 = 0,     // the one this builds on, -1: complete; how many are between it and a complete one
}
struct Where { name: u8[..56] = "", key: core::RegionKey = core::RegionKey { .. } }

fn same_key(a: core::RegionKey, b: core::RegionKey) -> bool { return a.x == b.x && a.y == b.y && a.z == b.z && a.level == b.level; }

// Lists of sections come with a table, so that one of 50,000 regions is found at once. The order of a list means nothing.
fn spot(name: const u8[:], k: core::RegionKey) -> Spot {
    return if name == "world" { Spot { k.x, k.y, k.z, k.level } } else { Spot { ::hash(name) as! i64, 0, 0, -128 } };
}
fn find(list: const Section[:], table: dictionary<Spot, i64>&, name: const u8[:], key: core::RegionKey) -> i64 {         // -1: none
    let i = ::get(table, spot(name, key));
    if !i { return -1; }
    return if list[i].name == name { i } else { -1 };
}
fn put_in(list: Section[>..<]&, table: dictionary<Spot, i64>&, x: const Section&) -> i64 {                              // new, or in place of the old one
    let i = find(list, table, x.name, x.key);
    if i >= 0 { list[i] = copy(x);  return i; }
    list.push(copy(x));
    table.insert(spot(x.name, x.key), list.len - 1);
    return list.len - 1;
}
fn take_out(list: Section[>..<]&, table: dictionary<Spot, i64>&, i: i64) {                                              // the last one moves to its place
    table.remove(spot(list[i].name, list[i].key));
    let last = list.len - 1;
    if i < last { list[i] = copy(list[last]);  table.insert(spot(list[i].name, list[i].key), i); }
    list.pop();
}
var pretend: i64 = 0;                   // tests say here what time it is; 0: the real time
fn seconds() -> i64 { return if pretend > 0 { pretend } else { time() as! i64 }; }        // since 1970
fn round16(n: i64) -> i64 { return (n + 15) & -16; }

// ── Bytes of a file, or of the memory that stands for one ───────────────────────────────

fn get_bytes(file: const u8[:], held: const u8[:], at: i64, size: i64, out: u8[>..]&) -> bool {        // exactly this many
    if at < 0 || size < 0 { return false; }
    if file.len == 0 {
        if at > held.len || size > held.len - at { return false; }
        out.append(held[at..at + size]);
        return true;
    }
    let mark = out.len;
    let n = read_file(file, at, size, out);
    if n != size { out.resize(mark);  return false; }
    return true;
}
fn bytes_in(file: const u8[:], held: const u8[:]) -> i64 {                  // the size of a file: there is no question for it, so it is searched
    if file.len == 0 { return held.len; }
    fn beyond(file: const u8[:], at: i64) -> bool { var one: u8[>..] = [];  return read_file(file, at, 1, one) != 1; }
    if beyond(file, 0) { return 0; }
    var lo = 0;
    var hi = 65536;
    while !beyond(file, hi) { lo = hi;  hi *= 4;  if hi > 1 << 50 { return -1; } }
    while hi - lo > 1 { let mid = (lo + hi) / 2;  if beyond(file, mid) { hi = mid; } else { lo = mid; } }
    return hi;
}
fn append_bytes(s: Session&, bytes: const u8[:]) -> bool {
    if s.file.len == 0 { s.held.append(bytes);  s.end = s.held.len;  return true; }
    if append_file(s.file, bytes) {
        s.end += bytes.len;
        for i in 0..16 { s.tail[i] = if bytes.len + i >= 16 { bytes[bytes.len + i - 16] } else { s.tail[i + bytes.len] }; }
        return true;
    }
    // Part of it may be there. The next save starts behind it, at a multiple of 16.
    s.end = -1;
    return false;
}
// Is the end of the file still as this session left it? If not, somebody else has it open too, and both would spoil it.
fn is_own_file(s: const Session&) -> bool {
    if s.file.len == 0 || s.end < 16 { return true; }
    var last: u8[>..] = [];
    return read_file(s.file, s.end - 16, 17, last) == 16 && last[..] == s.tail[..];
}
fn know_tail(s: Session&) { var last: u8[>..] = [];  if s.file.len > 0 && s.end >= 16 && get_bytes(s.file, s.held, s.end - 16, 16, last) { for i in 0..16 { s.tail[i] = last[i]; } } }
fn find_end(s: Session&) -> bool {                                          // after something went wrong: where the file ends now
    s.end = bytes_in(s.file, s.held);
    if s.end < 0 { return false; }
    know_tail(s);
    let rest = round16(s.end) - s.end;
    if rest == 0 { return true; }
    let zeros: u8[16] = [0; 16];
    return append_bytes(s, zeros[..rest]);
}

// ── Blocks and records ──────────────────────────────────────────────────────────────────

fn put_block(out: u8[>..]&, plain: const u8[:]) {
    let at = out.len;
    out.append("AGBK");
    out.resize(at + HEAD, 0);
    core::squeeze(plain, out);
    var how: u32 = 1;
    if out.len - at - HEAD >= plain.len { out.resize(at + HEAD);  out.append(plain);  how = 0; }
    set_u32(out, at + 4, (out.len - at - HEAD) as! u32);
    set_u32(out, at + 8, plain.len as! u32);
    set_u32(out, at + 12, how);
    let hash = hash_start(plain);
    set_u32(out, at + 16, hash as! u32);
    set_u32(out, at + 20, (hash >> 32) as! u32);
    out.resize(at + round16(out.len - at), 0);
}
fn set_u32(out: u8[>..]&, at: i64, v: u32) { for i in 0..4 { out[at + i] = (v >> (i * 8) as! u32) as! u8; } }
fn block_size(head: const u8[:]) -> i64 {                                   // of the block that starts here, with its padding; 0: there is none
    if head.len < HEAD || head[..4] != "AGBK" { return 0; }
    let stored, a = binary::read_u32le(head, 4);
    let plain, b = binary::read_u32le(head, 8);
    if plain > BLOCK_BYTES || stored > BLOCK_BYTES + 1024 { return 0; }
    return round16(HEAD + stored);
}
fn open_block(from: const u8[:], out: u8[>..]&) -> bool {                  // false: damaged; then nothing is added
    let size = block_size(from);
    if size == 0 || size > from.len { return false; }
    let stored, a = binary::read_u32le(from, 4);
    let plain, b = binary::read_u32le(from, 8);
    let how, c = binary::read_u32le(from, 12);
    let hash, d = binary::read_u64le(from, 16);
    let mark = out.len;
    let body = from[HEAD..HEAD + stored];
    var fine = true;
    if how == 1 { fine = core::unsqueeze(body, out, BLOCK_BYTES); } else { out.append(body); }
    if fine && out.len - mark == plain && hash_start(out[mark..]) == hash { return true; }
    out.resize(mark);
    return false;
}
fn put_record(out: u8[>..]&, plain: const u8[:]) {
    var at = 0;
    while at < plain.len || at == 0 { put_block(out, plain[at..min(at + BLOCK_BYTES, plain.len)]);  at += BLOCK_BYTES; }
}
fn open_record(stored: const u8[:], out: u8[>..]&) -> bool {
    var at = 0;
    let mark = out.len;
    while at < stored.len {
        if !open_block(stored[at..], out) { out.resize(mark);  return false; }
        at += block_size(stored[at..]);
    }
    return true;
}
fn read_section(file: const u8[:], held: const u8[:], x: const Section&, out: u8[>..]&) -> bool {
    var stored: u8[>..] = [];
    let mark = out.len;
    if !get_bytes(file, held, x.at, x.size, stored) || !open_record(stored, out) || out.len - mark != x.plain { out.resize(mark);  return false; }
    return true;
}

// ── Indexes ─────────────────────────────────────────────────────────────────────────────

fn pack_index(out: u8[>..]&, i: const Index&, points: const Point[:], sections: const Section[:], gone: const Where[:]) {
    fn counts(i: const Index&, x: const Section&) -> bool { return (i.base < 0 || x.fresh) && (x.at >= 16 || x.mem < 0); }        // what so far lies only in the stash belongs to the next save
    out.push(FORMAT);
    put(out, i);
    put_whole(out, points.len as! u64);
    for &p in points { put(out, p); }
    var n: u64 = 0;
    for &x in sections { if counts(i, x) { n += 1; } }
    put_whole(out, n);
    for &x in sections {
        if !counts(i, x) { continue; }
        put(out, x.name);  put(out, x.key);  put(out, x.hash);  put(out, x.sum);  put(out, x.at);  put(out, x.size);  put(out, x.plain);
    }
    put_whole(out, if i.base < 0 { 0 } else { gone.len as! u64 });
    if i.base >= 0 { for &x in gone { put(out, x); } }
}
fn unpack_index(from: const u8[:], i: Index&, points: Point[>..<]&, sections: Section[>..<]&, table: dictionary<Spot, i64>&) -> bool {      // onto what the sections were before
    var r = binary::reader(from);
    let form, ok = binary::read_u8(r);
    if !ok || form != FORMAT || !get(r, i) { return false; }
    points.clear();
    let many, a = get_whole(r);
    if !a || many > 4096 { return false; }
    for k in 0..many as! i64 { var p = Point { .. };  if !get(r, p) { return false; }  points.push(p); }
    let count, b = get_whole(r);
    if !b || count > from.len as! u64 { return false; }
    for k in 0..count as! i64 {
        var x = Section { .. };
        if !(get(r, x.name) && get(r, x.key) && get(r, x.hash) && get(r, x.sum) && get(r, x.at) && get(r, x.size) && get(r, x.plain)) { return false; }
        if (x.at < 16 && x.at != 0) || x.size < 0 || x.plain < 0 { return false; }
        put_in(sections, table, x);
    }
    let gone, c = get_whole(r);
    if !c || gone > from.len as! u64 { return false; }
    for k in 0..gone as! i64 {
        var x = Where { .. };
        if !get(r, x) { return false; }
        let at = find(sections, table, x.name, x.key);
        if at >= 0 { take_out(sections, table, at); }
    }
    return r.pos == from.len;
}
fn put(out: u8[>..]&, v: const u8[..56]&) { put_text(out, v); }
fn put(out: u8[>..]&, v: const u8[..48]&) { put_text(out, v); }
fn get(r: binary::Reader&, v: u8[..56]&) -> bool { let t, ok = get_text(r, 56);  if ok { v = t; }  return ok; }
fn get(r: binary::Reader&, v: u8[..48]&) -> bool { let t, ok = get_text(r, 48);  if ok { v = t; }  return ok; }

// The plain bytes of the index at this place, and where its end mark is. False: there is none, or it is damaged.
fn index_bytes(file: const u8[:], held: const u8[:], at: i64, out: u8[>..]&) -> i64, bool {
    var p = at;
    for k in 0..4096 {
        var head: u8[>..] = [];
        if !get_bytes(file, held, p, 16, head) { return 0, false; }
        if head[..8] == LAST { let place, ok = binary::read_i64le(head, 8);  return p, ok && place == at && k > 0; }
        head.clear();
        if !get_bytes(file, held, p, HEAD, head) { return 0, false; }
        let size = block_size(head);
        var bytes: u8[>..] = [];
        if size == 0 || !get_bytes(file, held, p, size, bytes) || !open_block(bytes, out) { return 0, false; }
        p += size;
    }
    return 0, false;
}
// The state of an index, with everything it builds on.
fn load_index(file: const u8[:], held: const u8[:], at: i64, i: Index&, points: Point[>..<]&, sections: Section[>..<]&, table: dictionary<Spot, i64>&) -> bool {
    var places: i64[>..] = [];
    var p = at;
    loop {
        var bytes: u8[>..] = [];
        let end, ok = index_bytes(file, held, p, bytes);
        if !ok || places.len > MOST_CHAIN + 1 { return false; }
        var r = binary::reader(bytes);
        let form, a = binary::read_u8(r);
        var x = Index { .. };
        if !a || form != FORMAT || !get(r, x) || x.base >= p { return false; }
        places.push(p);
        if x.base < 0 { break; }
        p = x.base;
    }
    sections.clear();
    table.clear();
    for k in 0..places.len {
        var bytes: u8[>..] = [];
        let end, ok = index_bytes(file, held, places[places.len - 1 - k], bytes);
        if !ok || !unpack_index(bytes, i, points, sections, table) { return false; }
    }
    return true;
}
// The newest end mark before `limit` whose index is good. -1: none.
fn index_before(file: const u8[:], held: const u8[:], limit: i64) -> i64 {
    var hi = limit & -16;
    while hi > 16 {
        let lo = max(hi - 65536, 16);
        var bytes: u8[>..] = [];
        if get_bytes(file, held, lo, hi - lo, bytes) {
            var p = bytes.len - 16;
            while p >= 0 {
                if bytes[p] == 'A' && bytes[p..p + 8] == LAST {
                    let at, ok = binary::read_i64le(bytes, p + 8);
                    var plain: u8[>..] = [];
                    if ok && at >= 16 && at < lo + p { let end, good = index_bytes(file, held, at, plain);  if good && end == lo + p { return at; } }
                }
                p -= 16;
            }
        }
        hi = lo;
    }
    return -1;
}
fn is_world_file(file: const u8[:], held: const u8[:]) -> bool { var head: u8[>..] = [];  return get_bytes(file, held, 0, 16, head) && head[..8] == START && head[8] == FORMAT; }
fn put_start(out: u8[>..]&) { out.append(START);  out.push(FORMAT);  out.resize(16, 0); }

// Appends an index of what is known now. After that a save is complete.
fn write_index(s: Session&, name: const u8[:], tick: i64) -> bool {
    var i = Index { tick: tick, time: seconds(), name: name[..min(name.len, 48)], me: s.me.slot, mods: s.mods, things: s.next_id as i64 - FIRST_ID + s.next_world - FIRST_WORLD, before: s.newest, .. };
    if s.newest >= 0 && s.chain < MOST_CHAIN { i.base = s.newest;  i.chain = s.chain + 1; }
    if s.end < 0 && !find_end(s) { return false; }
    let at = s.end;
    if name.len > 0 { s.points.push(Point { name: i.name, time: i.time, tick: tick, at: at }); }
    var plain: u8[>..] = [];
    pack_index(plain, i, s.points, s.sections, s.gone);
    var out: u8[>..] = [];
    put_record(out, plain);
    out.append(LAST);
    binary::write_i64le(out, at);
    if !append_bytes(s, out) { if name.len > 0 { s.points.pop(); }  return false; }
    s.newest = at;
    s.chain = i.chain;
    s.gone.clear();
    for &x in s.sections { x.fresh = false; }
    return true;
}
fn section_index(s: Session&, name: const u8[:], key: core::RegionKey) -> i64 { return find(s.sections, s.homes, name, key); }
// A record is in the file now. What only memory knows of a region stays.
fn note_section(s: Session&, x: Section) -> i64 {
    var n = x;
    let i = section_index(s, x.name, x.key);
    if i >= 0 { let old .= s.sections[i];  n.away = old.away;  n.mem = old.mem;  n.mem_size = old.mem_size;  n.mem_sum = old.mem_sum; }
    return put_in(s.sections, s.homes, n);
}
