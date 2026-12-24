// src/session/past.goose (WS8): the orders of the last ticks as bytes: for guests that missed some, for the next host, for replays.
//
// Two blocks of 18,000 ticks take turns, so at least the last five minutes are always there, once they have passed: a broken connection is
// kept for one, and an autosave comes every minute, so that a recording can begin there. Every 60 ticks a mark keeps the trail, which is what
// the short forms of orders are compared with, so that reading can begin there.
import std;
import core;
import binary;
namespace session;

let BLOCK: i64 = 18000;
let MARK: i64 = 60;

fn forget_past(s: Session&) {
    s.past.clear();  s.older.clear();  s.lists.clear();  s.older_lists.clear();
    s.past_first = s.tick + 1;  s.older_first = s.tick + 1;
    s.marks.clear();  s.older_marks.clear();
    s.mixes.clear();  s.older_mixes.clear();
}
fn keep_list(s: Session&, t: i64) {
    if s.lists.len >= BLOCK {
        s.older.clear();  s.older.append(s.past);
        s.older_lists.clear();  s.older_lists.append(s.lists);
        s.older_marks.clear();  s.older_marks.append(s.marks);
        s.older_mixes.clear();  s.older_mixes.append(s.mixes);
        s.older_first = s.past_first;
        s.past.clear();  s.lists.clear();  s.marks.clear();  s.mixes.clear();
        s.past_first = t;
    }
    if s.lists.len % MARK == 0 { s.marks.push(s.trail); }
    s.lists.push(s.past.len);
    put_list(s.past, s.now, s.trail);
}
// The bytes of a tick's list, for net and for replays. False: too old, or not closed yet.
fn packed(s: const Session&, tick: i64) -> const u8[:], bool {
    if tick >= s.past_first && tick < s.past_first + s.lists.len { return part(s.past, s.lists, tick - s.past_first), true; }
    if tick >= s.older_first && tick < s.older_first + s.older_lists.len { return part(s.older, s.older_lists, tick - s.older_first), true; }
    return s.past[0..0], false;
}
// `Session.mix` after that tick: the same on two devices only if they have run the same orders up to there. False: too old, or it has not run.
fn mix_at(s: const Session&, tick: i64) -> u64, bool {
    if tick == s.tick { return s.mix, true; }
    if tick >= s.past_first && tick < s.past_first + s.mixes.len { return s.mixes[tick - s.past_first], true; }
    if tick >= s.older_first && tick < s.older_first + s.older_mixes.len { return s.older_mixes[tick - s.older_first], true; }
    return 0, false;
}
fn oldest_list(s: const Session&) -> i64 { return if s.older_lists.len > 0 { s.older_first } else { s.past_first }; }
fn part(bytes: const u8[:], starts: const i64[:], i: i64) -> const u8[:] { return bytes[starts[i]..if i + 1 < starts.len { starts[i + 1] } else { bytes.len }]; }

// Guest: the list of the next tick as bytes. False: damaged.
fn take_packed(s: Session&, tick: i64, bytes: const u8[:]) -> bool {
    if s.role != Role.Guest || tick != s.ahead_to + 1 { return true; }           // known already
    var list: Order[>..] = [];
    var r = binary::reader(bytes);
    if !get_list(r, tick, list, s.ahead_trail) || r.pos != bytes.len { return false; }
    for &o in list { if !fits(o.command) { return false; } }
    take_list(s, tick, list);
    return true;
}

var listed: Order[>..] = [];                                                    // the answer of list(), until it is asked again
fn list(s: const Session&, tick: i64) -> const Order[:], bool {                 // host: the closed list of a tick; false: too old, or not closed yet
    listed.clear();
    let bytes, there = packed(s, tick);
    if !there { return listed[..], false; }
    var trail, ok = trail_before(s, tick);
    var r = binary::reader(bytes);
    if !ok || !get_list(r, tick, listed, trail) { listed.clear();  return listed[..], false; }
    return listed[..], true;
}
var passed: Order[>..] = [];
// The trail before the list of this tick: what is needed to read it. False: too old.
fn trail_before(s: const Session&, tick: i64) -> Trail, bool {
    if tick == s.past_first + s.lists.len { return s.trail, true; }
    let new = tick >= s.past_first;
    let first = if new { s.past_first } else { s.older_first };
    if tick < first || tick - first >= (if new { s.lists.len } else { s.older_lists.len }) { return Trail { .. }, false; }
    let mark = (tick - first) / MARK;
    var trail = if new { s.marks[mark] } else { s.older_marks[mark] };
    for t in first + mark * MARK..tick {
        passed.clear();
        let one, ok = packed(s, t);
        var r = binary::reader(one);
        if !ok || !get_list(r, t, passed, trail) { return trail, false; }
    }
    return trail, true;
}
