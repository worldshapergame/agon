// src/net/flow.goose (WS8): rows of bytes that must arrive whole and in order. Plan: docs/plans/ws8-packets-and-joining.md §2.
//
// A list that grows cannot be a field of a peer, so all bytes of all peers lie in one heap; a Row says where somebody's are.
import std;
import binary;
import session;
namespace net;

let MOST_PARTS = 160;

struct Row { at: i64 = 0, len: i64 = 0, room: i64 = 0 }
struct Part { from: i64 = 0, to: i64 = 0 }                                  // places in a flow

fn widen(heap: u8[>..]&, r: Row&, need: i64) {
    if need <= r.room { return; }
    let room = max(need + need / 2, 2048);
    let at = heap.len;
    heap.resize(at + room, 0);
    heap[at..at + r.room].move_from(heap[r.at..r.at + r.room]);              // all of it: pieces may lie beyond a gap
    r.at = at;
    r.room = room;
}
fn forget_front(r: Row&, n: i64) { r.at += n;  r.len -= n;  r.room -= n; }

// Sorted parts that do not touch. False: no room for one more; then nothing was changed.
fn add_part(parts: Part[160]&, count: i32&, new: Part) -> bool {
    var i = 0;
    while i < count && parts[i].to < new.from { i += 1; }                    // these lie before it
    var p = new;
    var n = i;
    while n < count && parts[n].from <= p.to { p.from = min(p.from, parts[n].from);  p.to = max(p.to, parts[n].to);  n += 1; }
    if n == i {                                                             // touches none
        if count >= MOST_PARTS { return false; }
        for k in 0..count - i { parts[count - k] = parts[count - k - 1]; }
        parts[i] = p;
        count += 1;
        return true;
    }
    parts[i] = p;
    let less = n - i - 1;
    if less > 0 { for k in i + 1..count - less { parts[k] = parts[k + less]; }  count -= less as! i32; }
    return true;
}
// Takes a place out of sorted parts. If that would make one part more than there is room for, that part stays whole.
fn cut_out(parts: Part[160]&, count: i32&, gone: Part) {
    var i = 0;
    while i < count {
        let p = parts[i];
        if p.to <= gone.from { i += 1;  continue; }
        if p.from >= gone.to { break; }
        let front = p.from < gone.from;  let back = p.to > gone.to;
        if front && back {
            if count >= MOST_PARTS { break; }
            for k in 0..count - i - 1 { parts[count - k] = parts[count - k - 1]; }
            parts[i].to = gone.from;
            parts[i + 1] = Part { from: gone.to, to: p.to };
            count += 1;
            break;
        }
        if front { parts[i].to = gone.from;  i += 1; } else if back { parts[i].from = gone.to;  i += 1; }
        else { for k in i + 1..count { parts[k - 1] = parts[k]; }  count -= 1; }
    }
}
fn drop_first(parts: Part[160]&, count: i32&) { for k in 1..count { parts[k - 1] = parts[k]; }  count -= 1; }

// ── Coming in ───────────────────────────────────────────────────────────────────────────

struct Inflow {
    row: Row = Row { .. },              // the bytes from `start` on; row.len: how many are whole
    start: i64 = 0, parts: Part[160] = [Part { .. }; 160], count: i32 = 0,    // what lies beyond a gap
    most: i64 = 33554432,               // bytes that may wait here
}
// False: it cannot be kept, so its packet must not be confirmed.
fn arrive(heap: u8[>..]&, f: Inflow&, place: i64, bytes: const u8[:]) -> bool {
    let whole = f.start + f.row.len;
    let end = place + bytes.len;
    if end <= whole || bytes.len == 0 { return true; }                      // known already
    if end - f.start > f.most { return false; }
    if place > whole && !add_part(f.parts, f.count, Part { from: place, to: end }) { return false; }
    widen(heap, f.row, end - f.start);
    let skip = max(whole - place, 0);
    let to = f.row.at + place + skip - f.start;
    heap[to..to + bytes.len - skip].move_from(bytes[skip..]);
    if place > whole { return true; }
    f.row.len = end - f.start;
    while f.count > 0 && f.parts[0].from <= f.start + f.row.len {            // the gap is closed
        f.row.len = max(f.row.len, f.parts[0].to - f.start);
        drop_first(f.parts, f.count);
    }
    return true;
}
// The next entry (its size, then its bytes), if it is whole. False at the end: nobody of us writes such a thing.
fn take_entry(heap: const u8[:], f: Inflow&, out: u8[>..]&) -> bool, bool {
    let have = heap[f.row.at..f.row.at + f.row.len];
    var r = binary::reader(have);
    let size, ok = session::get_whole(r);
    if !ok { return false, have.len < 10; }
    if size > (f.most - 16) as! u64 { return false, false; }
    let end = r.pos + size as! i64;
    if have.len < end { return false, true; }
    out.append(have[r.pos..end]);
    f.start += end;
    forget_front(f.row, end);
    return true, true;
}

// ── Going out: parcels ──────────────────────────────────────────────────────────────────

struct Posted { end: i64 = 0, id: u32 = 0 }                                 // a parcel ends at this place; id 0: nobody asks for it
struct Outflow {
    row: Row = Row { .. },              // what is not confirmed, from `start` on
    start: i64 = 0, next: i64 = 0,      // everything before has arrived; everything before was sent at least once
    done: Part[160] = [Part { .. }; 160], done_count: i32 = 0,                // arrived beyond a gap
    again: Part[160] = [Part { .. }; 160], again_count: i32 = 0,              // lost
    parcels: Posted[24] = [Posted { .. }; 24], parcel_count: i32 = 0,
    repeated: i64 = 0,                  // bytes that were sent once more
}
fn out_end(o: const Outflow&) -> i64 { return o.start + o.row.len; }
fn put_entry(heap: u8[>..]&, o: Outflow&, bytes: const u8[:], id: u32) {
    if o.parcel_count >= 24 { return; }                                     // whoever adds some looks at the number first
    var size: u8[>..] = [];
    session::put_whole(size, bytes.len as! u64);
    let at = o.row.len;
    let end = at + size.len + bytes.len;
    widen(heap, o.row, end);
    heap[o.row.at + at..o.row.at + at + size.len].move_from(size[..]);
    heap[o.row.at + at + size.len..o.row.at + end].move_from(bytes);
    o.row.len = end;
    o.parcels[o.parcel_count] = Posted { end: o.start + end, id: id };
    o.parcel_count += 1;
}
fn has_more(o: const Outflow&) -> bool { return o.again_count > 0 || o.next < out_end(o); }
fn next_part(o: Outflow&, room: i64) -> Part {                               // what goes into the next packet; lost pieces first
    if o.again_count > 0 {
        let p = Part { from: o.again[0].from, to: min(o.again[0].to, o.again[0].from + room) };
        if p.to == o.again[0].to { drop_first(o.again, o.again_count); } else { o.again[0].from = p.to; }
        o.repeated += p.to - p.from;
        return p;
    }
    let p = Part { from: o.next, to: min(out_end(o), o.next + room) };
    o.next = p.to;
    return p;
}
fn confirmed(o: Outflow&, p: Part) {
    if p.to <= o.start { return; }
    if !add_part(o.done, o.done_count, p) { lost(o, p);  return; }             // too many gaps to remember this one: it goes once more
    cut_out(o.again, o.again_count, p);                                     // it was only late: what has arrived need not go again
    if o.done[0].from > o.start { return; }
    let n = o.done[0].to - o.start;
    drop_first(o.done, o.done_count);
    o.start += n;
    forget_front(o.row, n);
    trim_again(o);
}
fn trim_again(o: Outflow&) {
    while o.again_count > 0 && o.again[0].to <= o.start { drop_first(o.again, o.again_count); }
    if o.again_count > 0 { o.again[0].from = max(o.again[0].from, o.start); }
}
fn lost(o: Outflow&, what: Part) {
    var from = max(what.from, o.start);
    for i in 0..o.done_count {                                              // some of it may have arrived with another packet
        if o.done[i].to <= from { continue; }
        if o.done[i].from >= what.to { break; }
        if o.done[i].from > from { go_again(o, Part { from: from, to: o.done[i].from }); }
        from = o.done[i].to;
    }
    go_again(o, Part { from: from, to: what.to });
}
fn go_again(o: Outflow&, p: Part) {
    if p.to <= p.from || add_part(o.again, o.again_count, p) { return; }
    var i = 0;                                                              // too many gaps: the nearest one gets wider and carries something twice
    while i + 1 < o.again_count && o.again[i + 1].from <= p.from { i += 1; }
    let all = Part { from: min(o.again[i].from, p.from), to: max(o.again[i].to, p.to) };
    let fits = add_part(o.again, o.again_count, all);
    trim_again(o);
}

// ── Going out: orders ───────────────────────────────────────────────────────────────────

struct Chunk { from: i64 = 0, to: i64 = 0, times: i32 = 0, ms: f64 = 0.0, last: i64 = 0, before: i64 = 0, done: bool = false }     // last, before: the two newest packets with it
let CHUNKS = 128;
struct Orders {                         // pieces of Net.lists for one peer. Places count from the first list that this peer needs
    chunks: Chunk[128] = [Chunk { .. }; 128], first: i64 = 0, count: i64 = 0,
    base: i64 = 0,                      // where in Net.lists place 0 is
    given: i64 = 0,                     // up to here there are chunks
    arrived: i64 = 0,                   // everything before has arrived
}
fn cut_chunks(o: Orders&, end: i64) {                                       // `end`: how much there is, as a place of this peer
    while o.given < end && o.count < CHUNKS {
        let to = min(end, o.given + 600);
        o.chunks[(o.first + o.count) % CHUNKS] = Chunk { from: o.given, to: to, .. };
        o.count += 1;
        o.given = to;
    }
}
// The next chunk for this packet, if there is one that fits: new ones go into so many packets in a row, late ones again.
fn next_chunk(o: Orders&, packet: i64, now: f64, late: f64, room: i64, in_a_row: i64) -> Part, bool {
    for i in 0..o.count {
        let c .= o.chunks[(o.first + i) % CHUNKS];
        if c.done || c.last == packet || (c.times >= in_a_row && now - c.ms < late) { continue; }
        if c.to - c.from > room { return Part { .. }, false; }
        c.times += 1;
        c.ms = now;
        c.before = c.last;
        c.last = packet;
        return Part { from: c.from, to: c.to }, true;
    }
    return Part { .. }, false;
}
fn has_new_chunk(o: const Orders&) -> bool {                                 // one that has never been sent? They are in order, so the last one says it
    if o.count == 0 { return false; }
    let c = o.chunks[(o.first + o.count - 1) % CHUNKS];
    return !c.done && c.times == 0;
}
fn chunks_arrived(o: Orders&, packet: i64) {
    for i in 0..o.count { let c .= o.chunks[(o.first + i) % CHUNKS];  if c.last == packet || c.before == packet { c.done = true; } }
    drop_done(o);
}
fn chunks_whole(o: Orders&, place: i64) {                                   // the other side has everything before this place
    for i in 0..o.count { let c .= o.chunks[(o.first + i) % CHUNKS];  if c.to > place { break; }  c.done = true; }
    drop_done(o);
}
fn drop_done(o: Orders&) {
    while o.count > 0 && o.chunks[o.first % CHUNKS].done { o.arrived = o.chunks[o.first % CHUNKS].to;  o.first += 1;  o.count -= 1; }
}
fn chunks_lost(o: Orders&, packet: i64) { for i in 0..o.count { let c .= o.chunks[(o.first + i) % CHUNKS];  if c.last == packet && !c.done { c.ms = -1000000.0; } } }
