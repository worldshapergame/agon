// tests/session/door (WS8): several friends come to one world at once, and one of them has a slow line. Nobody waits for the slow one, everybody gets
// one whole state of one tick, and a state that nobody reads any more leaves the memory.
import std;
import vec;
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
var r = rng { 5 };
var states: u64[>..] = [];                      // of the host after each tick
var strokes: u32 = 0;
struct Got { slot: u8 = 0, from: i64 = 0, size: i64 = 0 }
var got: Got[>..] = [];                         // the parcels that have arrived, for all slots, and their bytes
var bytes: u8[>..] = [];
let none: u64[1] = [1];

fn go(ticks: i64) {                             // the host plays on; as in the game, saving gets a turn after each tick
    for i in 0..ticks {
        for k in 0..rand_int(r, 3) { session::submit(s, play::wild(s, w, c, r, 0, strokes, none)); }
        play::tick(s, w, m, c);
        states.resize(s.tick + 1, 0);
        states[s.tick] = play::state(s, w, m, c);
        session::autosave(s, w, m, c, s.tick * 1000.0 / 60.0);
    }
}
fn come() -> core::PlayerId { let who, room = session::expect(s, "x", session::Right.Player);  assert(room);  return who; }
fn read(who: core::PlayerId) -> bool {          // one part of the state arrives. False: it has all, or there is none yet
    if s.guests[who.slot].how != session::Coming.Gets { return false; }
    var one: u8[>..] = [];
    let what, there = session::parcel(s, who, 0, one);
    assert(there && one[0] == 1);
    got.push(Got { slot: who.slot, from: bytes.len, size: one.len });
    bytes.append(one);
    session::posted(s, what.id);
    return true;
}
// What arrived is opened in a second world. It must be the state of the host at that tick, to the last bit.
fn open(who: core::PlayerId) -> i64 {
    let k = who.slot;
    session::forget(s2);
    session::set_role(s2, session::Role.Guest);
    for &x in got { if x.slot == k { assert(session::take_parcel(s2, core::PlayerId { slot: 0 }, bytes[x.from..x.from + x.size])); } }
    assert(s2.arrived);
    session::follow(s2, w2, m2, c2);
    assert(s2.me.slot == k && s2.tick + 1 == session::first_list(s, who));
    if play::state(s2, w2, m2, c2) != states[s2.tick] { print("FAILED: slot ", k, " got another world than the host had at tick ", s2.tick);  exit(1); }
    return s2.tick;
}

fn ::main() {
    play::start(s, w, m, c, d, 5);
    session::set_role(s, session::Role.Host);
    // Bytes that no packer makes smaller, so that a state has several parts.
    var content: u8[>..] = [];  var file: u8[>..] = [];  let nothing: u32[..1] = [];
    for i in 0..300000 { content.push(rand_int(r, 256) as! u8); }
    session::piece_wrap(content, nothing, s, c, file);
    let big = session::learn(s, file);
    session::submit(s, session::Command.PlacePiece { id: core::PieceId { .. }, file: big, to: world::Piece { at: core::FinePos { cell: core::CellPos { y: 40, .. }, .. }, loose: true, .. } });
    go(100);

    let slow = come();                          // has read one part and is slow from then on
    go(1);
    assert(read(slow));
    let parts = (s.guests[slow.slot].size + 65535) / 65536;
    assert(parts > 3);
    go(10);
    let second = come();                        // ten ticks later: the same state is fresh enough
    go(1);
    assert(s.images.len == 1 && s.guests[second.slot].how == session::Coming.Gets);
    go(200);
    let third = come();                         // later: a state of its own, while the slow one still has only one part
    go(1);
    assert(s.images.len == 2 && s.guests[third.slot].how == session::Coming.Gets && s.guests[slow.slot].posted == 1);
    // All three read, in turns, and somebody else comes in the middle.
    assert(read(third) && read(second) && read(slow));
    go(150);
    let fourth = come();
    go(1);
    assert(s.images.len == 3);
    while read(second) { go(1); }
    while read(third) { go(1); }                // what lies behind it in the memory moves up
    go(1);
    let last = come();                          // the slow one still reads, and nobody else needs the first two
    go(1);
    print("while the slow one has ", s.guests[slow.slot].posted, " of ", parts, " parts: ", s.images.len, " states in the memory, ", s.image.len / 1000, " KB");
    assert(s.images.len == 2);                  // the slow one's and the one of `fourth`, which is fresh enough for the last
    while read(fourth) { read(last);  read(slow);  go(1); }
    while read(last) || read(slow) { go(1); }
    var at: i64[>..] = [];
    for who in [slow, second, third, fourth, last] { at.push(open(who)); }
    assert(at[0] == at[1] && at[2] > at[1] + 120 && at[3] > at[2] && at[4] == at[3]);
    // Everybody has it: with the next one who comes, all of them leave the memory.
    go(200);
    let after = come();
    go(1);
    assert(s.images.len == 1 && s.image.len == s.guests[after.slot].size);
    print("5 came to a world of ", s.guests[slow.slot].size / 1000, " KB, the slow one first; their states are of ticks ", at[0], ", ", at[1], ", ", at[2], ", ", at[3], ", ", at[4], ", all equal to the host's");
}
