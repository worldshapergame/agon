// tests/session/recording (WS8): four players do anything they like, the world saves itself. The host and a guest each make a recording; played again,
// every check value and the state at the end are equal. After going back, too. Controls: one changed bit in an order must be noticed
// and its tick named; a damaged file is refused, and never crashes.
import std;
import vec;
import binary;
import os;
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
var w3 = world::World { .. };     var m3 = matter::Matter { .. };   var c3 = logic::Circuit { .. };    var s3 = session::Session { .. };
var p = session::Playback { .. };
var r = rng { 77 };
var files: u64[2] = [0; 2];
var strokes: u32[4] = [0; 4];
var seqs: u32[4] = [0; 4];

var file: u8[>..] = [];
fn piece(content: const u8[:]) -> const u8[:] { file.clear();  let none: u32[..1] = [];  session::piece_wrap(content, none, s, c, file);  return file[..]; }
fn act() {
    for k in 0..rand_int(r, 5) { session::submit(s, play::wild(s, w, c, r, 0, strokes[0], files)); }
    if session::people(s).len > 3 {
        for slot: u8 in 1..4 {
            for k in 0..rand_int(r, 5) {
                seqs[slot] += 1;
                let o = session::Order { from: core::PlayerId { slot: slot }, seq: seqs[slot], command: play::wild(s, w, c, r, slot, strokes[slot], files), .. };
                session::receive(s, o);
            }
        }
    }
}
fn both(n: i64) {                                                    // the host plays, the guest follows; a "minute" is 600 ticks here
    for i in 0..n {
        act();
        play::tick(s, w, m, c);
        session::autosave(s, w, m, c, s.tick * 100.0);
        let bytes, there = session::packed(s, s.tick);
        assert(there && session::take_packed(s2, s.tick, bytes));
        play::tick(s2, w2, m2, c2);
        session::autosave(s2, w2, m2, c2, s2.tick * 100.0);
        assert(s.trouble.len == 0 && s2.trouble.len == 0);
    }
    assert(play::state(s, w, m, c) == play::state(s2, w2, m2, c2));
}
// Plays what lies in p.lists. Returns the tick of the last one, and what the check values say.
fn again() -> i64, session::Verdict {
    for frame in 0..100000 {
        if !session::feed(p, s3) { return -s3.tick - 1, session::Verdict { .. }; }
        if s3.tick >= p.to { break; }
        play::tick(s3, w3, m3, c3);
        let v = session::compare(p, s3, m3);
        if v.tick > 0 { return s3.tick, v; }
    }
    for i in 0..20 { session::compare(p, s3, m3); }                  // the last answers of the chip
    return s3.tick, session::compare(p, s3, m3);
}
fn whole(what: const u8[:], from: const session::Session&, bytes: const u8[:], state: u64) {
    assert(bytes.len > 0);
    assert(session::play_back(p, s3, w3, m3, c3, d, bytes) && p.same);
    let last, v = again();
    print(what, ": ", bytes.len, " bytes, ticks ", p.from, " to ", p.to, ", ", p.lists.len, " bytes of orders, ", p.compared, " of ", p.checks.len, " check values equal");
    assert(v.tick == 0 && last == from.tick && p.compared == p.checks.len && p.checks.len >= (p.to - p.from) / 30 - 2);
    assert(play::state(s3, w3, m3, c3) == state);
}

fn ::main() {
    session::pretend = 1000000;
    for name in ["host.agon", "guest.agon"] { if file_exists(name) { delete_file(name); } }
    assert(session::open(s, w, m, c, d, "host.agon", true));
    session::set_role(s, session::Role.Host);
    session::learn(s, piece("chair"));
    var none: u8[>..] = [];
    session::recording(s, none);
    assert(none.len == 0);                                           // nothing happened yet
    play::tick(s, w, m, c);
    for i in 0..3 { let who, room = session::enter(s, ["Ana", "Ben", "Zoe"][i], session::Right.Builder);  assert(room); }
    for i in 0..40 { play::tick(s, w, m, c);  session::autosave(s, w, m, c, s.tick * 100.0); }
    session::save(s, w, m, c);
    // The guest begins with the host's file, as if it had just been sent.
    var bytes: u8[>..] = [];
    assert(read_file("host.agon", bytes) && write_file("guest.agon", bytes));
    assert(session::open_state(s2, w2, m2, c2, d, "guest.agon") && s2.tick == s.tick);
    s2.me = core::PlayerId { slot: 2 };
    session::set_role(s2, session::Role.Guest);
    s2.ahead_trail = s.trail;
    s2.trail = s.trail;
    files = [session::learn(s, piece("chair")), session::learn(s, piece("a late one"))];      // the second one is in no save when the recording begins
    session::learn(s2, piece("a late one"));

    both(3000);
    var host: u8[>..] = [];
    session::recording(s, host);
    let end = play::state(s, w, m, c);
    whole("the host's recording", s, host, end);
    var guest: u8[>..] = [];
    session::recording(s2, guest);
    whole("the guest's recording", s2, guest, end);

    // The controls: one bit in one order.
    var noticed = 0;  var refused = 0;  var same = 0;
    for k in 0..12 {
        assert(session::play_back(p, s3, w3, m3, c3, d, host));
        let i = 200 + rand_int(r, p.starts.len - 400);
        let size = p.starts[i + 1] - p.starts[i];
        if size < 12 { continue; }
        let at = p.starts[i] + 6 + rand_int(r, size - 6);
        p.lists[at] = p.lists[at] ^ (1 << rand_int(r, 8) as! u32) as! u8;
        let last, v = again();
        let tick = p.from + 1 + i;
        if last < 0 { refused += 1;  assert(-last <= tick); }
        else if v.tick > 0 { noticed += 1;  assert(v.tick >= tick && v.tick < tick + 60); }
        else { same += 1; }
    }
    print("one bit changed in an order: noticed within a second ", noticed, " times, refused as damaged ", refused, ", not noticed ", same);
    assert(noticed >= 4 && same == 0);

    // Going back: the recording holds only the past that led here.
    session::save_point(s, "here");
    play::tick(s, w, m, c);
    session::autosave(s, w, m, c, s.tick * 100.0);
    for i in 0..700 { act();  play::tick(s, w, m, c);  session::autosave(s, w, m, c, s.tick * 100.0); }
    assert(session::go_back(s, "here"));
    let late = s.tick;
    s.due = 1;
    while !session::open_tick(s, w, m) { }
    session::run_tick(s, w, m, c, play::out);                         // after this tick the world is as it was "here"
    assert(s.tick < late - 600);
    for i in 0..900 { act();  play::tick(s, w, m, c);  session::autosave(s, w, m, c, s.tick * 100.0); }
    host.clear();
    session::recording(s, host);
    whole("after going back", s, host, play::state(s, w, m, c));

    // Damaged files.
    var opened = 0;  var no = 0;
    for k in 0..300 {
        var bad: u8[>..] = [];
        bad.append(host);
        if k % 3 == 0 { bad.resize(rand_int(r, host.len)); }
        else { let at = rand_int(r, host.len);  bad[at] = bad[at] ^ (1 << rand_int(r, 8) as! u32) as! u8; }
        if session::play_back(p, s3, w3, m3, c3, d, bad) { opened += 1; } else { no += 1; }
    }
    print("300 damaged recordings: ", no, " refused, ", opened, " opened (the damage was in padding, or in a region that is then as if nobody had been there)");
    assert(no > 150);
}
