// tests/session/replay (WS8): four players do 3,000 ticks of anything they like. A second world, that gets only the packed orders, is equal
// after every tick, although its chip answers later and it is somebody else's device. Control: one changed number must be noticed.
import std;
import vec;
import binary;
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
var w2 = world::World { .. };     var m2 = matter::Matter { .. };   var c2 = logic::Circuit { .. };    var s2 = session::Session { .. };
var r = rng { 2026 };
let TICKS = 3000;

var states: u64[>..] = [];
var checks: session::Check[>..] = [];
var lists: u8[>..] = [];
var orders: i64[>..] = [];
var starts: i64[>..] = [];
var worked: i32[64] = [0; 64];                                       // how often each command took effect, and how often not
var failed: i32[64] = [0; 64];

fn ask(s: const session::Session&) { let k, there = session::check(s, s.tick / 30 * 30 - 30);  if there && s.tick % 30 == 5 { checks.push(k); } }
fn record() {
    play::start(s, w, m, c, d, 99);
    session::set_role(s, session::Role.Host);
    let files: u64[2] = [session::learn(s, piece("chair")), session::learn(s, piece("bad one"))];
    for i in 0..3 { let who, room = session::enter(s, ["Ana", "Ben", "Zoë"][i], if i == 2 { session::Right.Player } else { session::Right.Builder }); assert(room); }
    var strokes: u32[4] = [0; 4];
    var seqs: u32[4] = [0; 4];
    keep();
    while s.tick < TICKS {
        for k in 0..rand_int(r, 6) { session::submit(s, play::wild(s, w, c, r, 0, strokes[0], files)); }
        if session::people(s).len > 3 {
            for slot: u8 in 1..4 {
                for k in 0..rand_int(r, 6) {
                    seqs[slot] += 1;
                    let o = session::Order { from: core::PlayerId { slot: slot }, seq: seqs[slot], command: play::wild(s, w, c, r, slot, strokes[slot], files), .. };
                    session::receive(s, o);
                }
            }
        }
        if s.tick % 7 == 0 { session::submit_world(s, session::Command.AddShape { id: core::EditId { id: session::reserve(s) }, edit: play::shape(r, core::PieceId { .. }) }, 1); }
        play::tick(s, w, m, c);
        for &o in s.now { var one: u8[>..] = [];  session::put(one, o.command);  if o.refused { failed[one[0]] += 1; } else { worked[one[0]] += 1; } }
        keep();
        ask(s);
        let bytes, there = session::packed(s, s.tick);
        assert(there);
        if starts.len == 0 { let first, ok = session::packed(s, 1);  assert(ok);  starts.push(0);  lists.append(first); }
        starts.push(lists.len);
        lists.append(bytes);
        if orders.len == 0 { orders.push(1); }
        orders.push(s.now.len);
    }
}
fn keep() { states.push(play::state(s, w, m, c)); }
var file: u8[>..] = [];
fn piece(content: const u8[:]) -> const u8[:] { file.clear();  let none: u32[..1] = [];  session::piece_wrap(content, none, s, c, file);  return file[..]; }

// Runs the recorded lists in the second world. Returns the first tick that is different, or 0. `wrong`: in this tick one byte of the list is another.
fn again(wrong: i64, wrong_at: i64) -> i64 {
    session::begin_world(s2, w2, m2, c2, d, 99, 0);
    session::learn(s2, piece("chair"));
    session::learn(s2, piece("bad one"));
    session::set_role(s2, session::Role.Guest);
    s2.me = core::PlayerId { slot: 2 };
    session::forget_past(s2);
    var first: i64 = 0;
    var differs: i64 = 0;
    for i in 0..starts.len {
        let t = i + 1;
        var one: u8[>..] = [];
        one.append(lists[starts[i]..if i + 1 < starts.len { starts[i + 1] } else { lists.len }]);
        if t == wrong { one[wrong_at] = one[wrong_at] ^ 1; }
        if !session::take_packed(s2, t, one) { return -t; }
        play::tick(s2, w2, m2, c2);
        if first == 0 && play::state(s2, w2, m2, c2) != states[i] { first = t;  if wrong == 0 { print("differs from tick ", t); } }
        if t % 30 == 5 && t > 35 {
            let k, there = session::check(s2, t / 30 * 30 - 30);
            assert(there);
            for &x in checks { if x.tick == k.tick && (x.part[0] != k.part[0] || x.part[1] != k.part[1] || x.part[2] != k.part[2] || x.part[3] != k.part[3]) && differs == 0 { differs = k.tick; } }
        }
        if wrong > 0 && differs > 0 { print("    the check value of tick ", differs, " says so");  return first; }
    }
    assert((first == 0) == (differs == 0));
    return first;
}
// What happened in these ticks, so that the test cannot get empty without being noticed.
fn what_happened() {
    for i in 0..starts.len { let list, there = session::list(s2, i + 1);  assert(there && list.len == orders[i]); }
    var i = 0;
    var line: u8[>..] = [];
    const for <N, V> in variants<session::Command> {
        format(line, N, " ", worked[i], " (", failed[i], ")  ");
        i += 1;
    }
    print("done (refused): ", line[..]);
    i = 0;
    const for <N, V> in variants<session::Command> {
        // Every command a player may give took effect often enough.
        if i < 28 && N != "RemovePicked" && N != "NewMaterial" && N != "Run" { assert(worked[i] >= 10); }
        i += 1;
    }
    print(w.items.len, " shapes, ", w.dots.len, " points of strokes, ", w.things.len, " pieces, ", w.rests.len, " bricks at rest, ", m.grains.len, " grains moving, ", c.items.len, " parts, ", c.lines.len, " wires");
}

fn ::main() {
    record();
    print(lists.len, " bytes of orders in ", TICKS, " ticks");
    matter::slow = 0;
    let once = again(0, 0);
    assert(once == 0);
    print("second world: every tick is equal");
    what_happened();
    matter::slow = 3;
    world::slow = 5;
    let late = again(0, 0);
    print("chips that answer late: first difference in tick ", late, " (0: none)");
    assert(late == 0);
    matter::slow = 0;
    world::slow = 0;
    // The control: one bit in one order somewhere in the middle.
    var noticed = 0;
    var damaged = 0;
    for k in 0..6 {
        let t = 300 + k * 41;
        let size = starts[t] - starts[t - 1];
        if size < 12 { continue; }
        let first = again(t, size - 2);
        if first > 0 { noticed += 1;  assert(first >= t); } else { damaged += 1;  assert(first == -t); }
        print("  one bit in tick ", t, ": ", if first > 0 { "another world from tick " } else { "refused as damaged in tick " }, abs(first));
    }
    assert(noticed >= 3);
    print("one wrong bit was noticed every time");
}
