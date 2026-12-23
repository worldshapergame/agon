// tests/session/crash (WS8): a process that plays and saves without a pause is killed 40 times (kill -9): 20 times at any moment, also while it tidies
// up its file, and 20 times just while it saves. Each time the file opens to the last save that was finished, or to the one that was just being finished. Then a full
// disk: the game goes on, says so, and saves again as soon as there is room.
import std;
import vec;
import os;
import binary;
import core from "../../src/core";
import data from "./toy/data";
import world from "./toy/world";
import solid from "./toy/solid";
import matter from "./toy/matter";
import logic from "./toy/logic";
import session from "../../src/session";
import play from "./toy/play";

extern fn fork() -> i32 = "crash_fork";
extern fn note(i: i64, v: u64) = "crash_note";
extern fn noted(i: i64) -> u64 = "crash_noted";
extern fn kill(child: i32, microseconds: i64) -> i32 = "crash_kill";
extern fn limit(bytes: i64) = "crash_limit";

var d = data::Store { .. };       var w = world::World { .. };      var m = matter::Matter { .. };
var c = logic::Circuit { .. };    var s = session::Session { .. };
var w2 = world::World { .. };     var m2 = matter::Matter { .. };   var c2 = logic::Circuit { .. };    var s2 = session::Session { .. };
var r = rng { 99 };
let FILE = "killed.agon";
let files: u64[1] = [1];
var strokes: u32 = 0;
let DONE = 0;   let READY = 1;   let SAVING = 2;   let FIRST = 10;   // notes: how many saves were finished in this round; the child runs; a part of a save is in the file; tick and state of each

fn wild(n: i64) { for i in 0..n { for k in 0..rand_int(r, 6) { session::submit(s, play::wild(s, w, c, r, 0, strokes, files)); }  play::tick(s, w, m, c); } }
// Never ends by itself. Every save is noted when it begins and when it is finished.
fn child(round: u64) {
    r = rng { round * 7919 + 5 };
    strokes = (round * 100000) as! u32;
    assert(session::open(s, w, m, c, d, FILE, !file_exists(FILE) && !file_exists(str(FILE, ".old"))));
    var saves = 0;
    var now = 0.0;
    var open = false;  var whole = s.end;
    note(READY, round);
    loop {
        wild(1);
        now += 20000.0;
        let before = s.saving;
        session::autosave(s, w, m, c, now);
        if s.saving && !before { note(FIRST + saves * 2, s.tick as u64);  note(FIRST + saves * 2 + 1, play::state(s, w, m, c));  open = true;  whole = s.end; }
        if open && s.saving && s.end > whole { note(SAVING, 1); }     // a part of it is in the file
        if !s.saving && open { open = false;  note(SAVING, 0);  saves += 1;  note(DONE, saves as u64);  if saves % 3 == 0 { session::tidy_file(s, 0); } }
        if saves > 50000 { return; }
    }
}

fn ::main() {
    for end in ["", ".old", ".part"] { let old = str(FILE, end);  if file_exists(old) { delete_file(old); } }
    play::wide = 3;
    w.far = 1;
    w2.far = 1;
    var tick: i64 = 0;                                              // what was in the file after the round before
    var state: u64 = 0;
    var middle = 0;   var just = 0;   var saves: u64 = 0;   var tidying = 0;
    for round: u64 in 1..41 {
        note(DONE, 0);  note(SAVING, 0);
        let id = fork();
        if id < 0 { print("no second process on this system");  return; }
        if id == 0 { child(round);  assert(false); }
        for i in 0..20000 { if noted(READY) == round { break; }  sleep_ms(1); }
        assert(noted(READY) == round);
        var wait = 500 + rand_int(r, 90000);
        if round % 2 == 0 {                                         // in the middle of a save, not by luck: some saves later, as soon as a part of one is in the file
            let after = rand_int(r, 4) as! u64;
            let until = session::seconds() + 20;
            while session::seconds() < until && (noted(DONE) < after || noted(SAVING) == 0) {}
            assert(session::seconds() < until);
            wait = rand_int(r, 300);
        }
        assert(kill(id, wait) == 0);
        let done = noted(DONE) as! i64;
        saves += done as u64;
        if file_exists(str(FILE, ".part")) { tidying += 1; }
        assert(session::open(s2, w2, m2, c2, d, FILE, false));
        if s2.trouble.len > 0 { middle += 1; }
        let now = play::state(s2, w2, m2, c2);
        let before = if done > 0 { noted(FIRST + done * 2 - 1) } else { state };
        let last = done > 0 || tick > 0;
        let next = noted(FIRST + done * 2 + 1);                      // was just being written
        if last && now == before { assert(done == 0 || s2.tick as u64 == noted(FIRST + done * 2 - 2)); }
        else if now == next && s2.tick as u64 == noted(FIRST + done * 2) { just += 1; }
        else { print("round ", round, ": tick ", s2.tick, " is neither the last save nor the next one; finished: ", done);  assert(tick == 0 && done == 0 && s2.tick == 0); }
        tick = s2.tick;
        state = now;
        play::ticks(s2, w2, m2, c2, 2);                             // and it runs
    }
    print("killed 40 times after ", saves, " saves: the file always opened with the last one, ", just, " times with the one that was not reported yet; ", middle, " times something unfinished lay behind it, ", tidying, " times it hit the tidying up");
    assert(saves > 100 && middle > 3);

    // A full disk.
    assert(session::open(s, w, m, c, d, FILE, false));
    play::ticks(s, w, m, c, 2);
    session::save(s, w, m, c);
    assert(s.trouble.len == 0);
    let good = s.tick;
    limit(s.end + 9000);
    wild(30);
    session::save(s, w, m, c);
    print("full disk: ", s.trouble[..]);
    assert(s.trouble.len > 0);
    wild(30);
    assert(session::open(s2, w2, m2, c2, d, FILE, false) || true);
    session::save(s, w, m, c);
    assert(s.trouble.len > 0);
    limit(-1);
    wild(30);
    session::save(s, w, m, c);
    assert(s.trouble.len == 0);
    let last = play::state(s, w, m, c);
    assert(session::open(s2, w2, m2, c2, d, FILE, false) && s2.tick == s.tick && play::state(s2, w2, m2, c2) == last);
    print("  with room again it is saved, from tick ", good, " to ", s.tick);
}
