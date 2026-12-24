// tests/session/save (WS8): at random ticks of wild play the world is saved, opened in a second world and compared; then both go on with
// the same orders. Half of the saves are autosaves, spread over many frames while the game goes on. Regions that nobody is near leave
// the memory and come back all the time. Nothing may differ, not even in what is still under way.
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

var d = data::Store { .. };       var w = world::World { .. };      var m = matter::Matter { .. };
var c = logic::Circuit { .. };    var s = session::Session { .. };
var w2 = world::World { .. };     var m2 = matter::Matter { .. };   var c2 = logic::Circuit { .. };    var s2 = session::Session { .. };
var r = rng { 4711 };                                               // another number as argument: another run
let FILE = "wild.agon";
let COPY = "copy.agon";                                             // the second world opens a copy: a file belongs to one session
var states: u64[>..] = [];                                         // of every tick: everything, then its parts
let PARTS = 6;
var strokes: u32[4] = [0; 4];
var seqs: u32[4] = [0; 4];
var files: u64[2] = [0; 2];
var long: i32 = 0;                                                  // points that the long stroke of player 1 still gets
var long_number: u32 = 900000;
var now = 0.0;                                                      // milliseconds of an invented clock

fn give(slot: u8, x: session::Command) {
    if slot == 0 { session::submit(s, x);  return; }
    seqs[slot] += 1;
    let o = session::Order { from: core::PlayerId { slot: slot }, seq: seqs[slot], command: x, .. };
    session::receive(s, o);
}
fn wild_tick() {
    if session::people(s).len > 3 { for slot: u8 in 0..4 { if slot != 1 || long == 0 { for k in 0..rand_int(r, 5) { give(slot, play::wild(s, w, c, r, slot, strokes[slot], files)); } } } }
    // Now and then a stroke of 2,000 points, which is taken back and done again: that is more than one tick can do.
    if long == 0 && s.tick % 170 == 20 { long_number += 1;  long = 2000;  give(1, session::Command.StrokeStart { stroke: long_number, brush: session::Stroke { radius: 200000, .. }, on: core::PieceId { .. }, at: play::place(r) }); }
    for k in 0..min(long, 60) { give(1, session::Command.StrokePoint { stroke: long_number, step: [rand_range(r, -200, 400) as i16, 10, 5], pressure: 200 });  long -= 1;  if long == 0 { give(1, session::Command.StrokeEnd { stroke: long_number });  for on in 0..2 { let entry = s.seats[1].next_entry - 1;  let whose = core::PlayerId { slot: 1 };  if on == 0 { give(1, session::Command.Undo { whose: whose, entry: entry }); } else { give(1, session::Command.Redo { whose: whose, entry: entry }); } } } }
    play::tick(s, w, m, c);
    keep();
    now += 200.0;                                                   // so that an autosave begins every 300 ticks
    session::autosave(s, w, m, c, now);
}
fn keep() { states.push(play::state(s, w, m, c));  states.push(world::hash(w));  states.push(logic::hash(c));  states.push(matter::whole_hash(m));  states.push(s.mix);  states.push(play::own(s)); }
fn clear(file: const u8[:]) { for end in ["", ".old", ".part"] { let old = str(file, end);  if file_exists(old) { delete_file(old); } } }
fn open() -> bool {
    var bytes: u8[>..] = [];
    clear(COPY);
    return read_file(FILE, bytes) && write_file(COPY, bytes) && session::open(s2, w2, m2, c2, d, COPY, false);
}
fn compare(what: const u8[:]) {
    let at = (s2.tick - 1) * PARTS;
    if play::state(s2, w2, m2, c2) == states[at] { return; }
    print("DIFFERENT after ", what, " at tick ", s2.tick, ": world 1 is at ", s.tick);
    print("  equal: world ", world::hash(w2) == states[at + 1], ", logic ", logic::hash(c2) == states[at + 2], ", matter ", matter::whole_hash(m2) == states[at + 3], ", mix ", s2.mix == states[at + 4], ", own ", play::own(s2) == states[at + 5]);
    let list, there = session::list(s2, s2.tick);
    for &o in list { var one: u8[>..] = [];  session::put(one, o.command);  print("  order ", one[0], " of ", o.from.slot, " refused ", o.refused); }
    assert(false);
}
fn follow(to: i64) {                                                // world 2 gets the packed orders of world 1
    session::set_role(s2, session::Role.Guest);
    while s2.tick < to {
        let t = s2.tick + 1;
        let bytes, there = session::packed(s, t);
        assert(there);
        var one: u8[>..] = [];
        one.append(bytes);
        assert(session::take_packed(s2, t, one));
        play::tick(s2, w2, m2, c2);
        compare("orders");
    }
}
fn piece(content: const u8[:], out: u8[>..]&) { let none: u32[..1] = [];  session::piece_wrap(content, none, s, c, out); }

fn ::main() {
    if arg_count() > 1 { var n: u64 = 0;  var text: u8[>..] = [];  arg(1, text);  for x in text { n = n * 10 + x - 48; }  r = rng { n }; }
    clear(FILE);
    play::wide = 7;                                                 // about 16 x 16 regions
    w.far = 1;
    w2.far = 1;
    matter::slow = 2;                                               // the chip needs some calls for its answer, also for a save
    assert(session::open(s, w, m, c, d, FILE, true));
    play::tick(s, w, m, c);
    keep();
    session::set_role(s, session::Role.Host);
    var one: u8[>..] = [];
    piece("chair", one);
    files[0] = session::learn(s, one);
    one.clear();
    piece("bad one", one);
    files[1] = session::learn(s, one);
    for i in 0..3 { let who, room = session::enter(s, ["Ana", "Ben", "Zoë"][i], session::Right.Builder);  assert(room); }

    var saves = 0;   var autos = 0;   var live = 0;   var busy = 0;   var paused = 0;   var coming = 0;   var away = 0;   var stashed = 0;   var most_away = 0;   var moving = 0;
    var seen: i64 = -1;                                             // the newest index that was looked at
    while saves < 14 || autos < 8 {
        wild_tick();
        most_away = max(most_away, s.far);
        if s.stashed > 0 { stashed += 1; }
        // An autosave is over: what is in the file is the state of the tick when it began.
        if !s.saving && s.newest >= 0 && s.newest != seen {
            seen = s.newest;
            autos += 1;
            assert(open());
            assert(s2.tick == s.save_tick && s2.tick < s.tick);
            compare("an autosave");
            follow(s.tick);
        }
        // At random, but also when a big change is half done, while everything stands still, while a stroke is under way.
        let special = (busy < 3 && s.busy) || (paused < 3 && s.run == session::Running.Off);
        if s.tick < 60 || (rand_int(r, 130) > 0 && !special) { continue; }
        saves += 1;
        if s.busy { busy += 1; }
        if s.run == session::Running.Off { paused += 1; }
        if m.results.len > 0 { coming += 1; }
        if m.grains.len > 0 { moving += 1; }
        if s.far > 0 { away += 1; }
        for &x in s.seats { for &k in x.strokes { if k.live { live += 1; } } }
        session::save(s, w, m, c);
        assert(s.trouble.len == 0);
        seen = s.newest;
        assert(open());
        assert(s2.tick == s.tick);
        compare("a save");
        for k in 0..100 { wild_tick(); }
        follow(s.tick);
        seen = s.newest;
    }
    print(saves, " saves (", busy, " with a big change half done, ", paused, " paused, ", coming, " with results on their way, ", moving, " with moving grains, ", away, " with regions only in the file) and ", autos, " autosaves");
    print("strokes under way in saves: ", live, ", ticks with regions waiting for the next save: ", stashed, ", most regions away at once: ", most_away);
    assert(busy > 0 && paused > 0 && coming > 5 && moving > 5 && away > 5 && live > 5 && stashed > 50 && most_away > 20);
    print("tick ", s.tick, ": ", w.items.len, " shapes in memory, ", s.sections.len, " sections, file of ", s.end, " bytes; every tick of the second world was equal");
    // A world from before 0.0.28: nobody could have matter then, and that part of its file is empty. It opens, and everything else is there.
    matter::mute = true;
    session::save(s, w, m, c);
    matter::mute = false;
    assert(open());
    assert(s2.tick == s.tick && world::hash(w2) == world::hash(w) && logic::hash(c2) == logic::hash(c) && play::own(s2) == play::own(s) && m2.grains.len == 0);
    print("a file whose part for matter is empty opens: ", w2.items.len, " shapes in memory, ", s2.sections.len, " sections");
}
