// tests/session/file (WS8): the world file itself. Saving costs what changed; a file that was cut off or damaged anywhere opens to a state
// that really was, or says that it cannot; a file made by a stranger cannot do harm; save points, going back, tidying up, sections of others.
import std;
import vec;
import os;
import binary;
import dictionary;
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
var r = rng { 1234 };                                               // another number as argument: another run
let FILE = "form.agon";
let COPY = "form2.agon";
struct Saved { tick: i64 = 0, state: u64 = 0, end: i64 = 0 }
var saves: Saved[>..] = [];
var strokes: u32 = 0;
let files: u64[1] = [77];

fn clear(file: const u8[:]) { for end in ["", ".old", ".part"] { let old = str(file, end);  if file_exists(old) { delete_file(old); } } }
fn wild(n: i64) { for i in 0..n { for k in 0..rand_int(r, 6) { session::submit(s, play::wild(s, w, c, r, 0, strokes, files)); }  play::tick(s, w, m, c); } }
fn state() -> u64 { return play::state(s, w, m, c); }
fn state2() -> u64 { return play::state(s2, w2, m2, c2); }
fn save() -> i64 {                                                  // bytes that it cost
    let before = s.end;
    session::save(s, w, m, c);
    assert(s.trouble.len == 0);
    saves.push(Saved { tick: s.tick, state: state(), end: s.end });
    return s.end - before;
}
fn open2(bytes: const u8[:]) -> bool {
    clear(COPY);
    assert(write_file(COPY, bytes));
    return session::open(s2, w2, m2, c2, d, COPY, false);
}
fn whole() -> i64 { file.clear();  assert(read_file(FILE, file));  return file.len; }
var file: u8[>..] = [];

fn economy() {
    clear(FILE);
    w.far = 2;
    w2.far = 2;
    play::wide = 4;
    assert(session::open(s, w, m, c, d, FILE, true));
    play::tick(s, w, m, c);
    for k in 0..600 { let on = core::PieceId { .. };  session::submit(s, session::Command.AddShape { id: core::EditId { .. }, edit: play::shape(r, on) });  if k % 60 == 59 { play::tick(s, w, m, c); } }
    play::ticks(s, w, m, c, 3);
    let first = save();
    play::tick(s, w, m, c);
    let nothing = save();
    session::submit(s, session::Command.AddShape { id: core::EditId { .. }, edit: play::shape(r, core::PieceId { .. }) });
    play::tick(s, w, m, c);
    let one = save();
    print("600 shapes in ", s.sections.len, " sections: first save ", first, " bytes, again without a change ", nothing, ", with one more shape ", one);
    assert(nothing < first / 2 && one < first / 2);
    // The same by the fields of the index: only these sections are new.
    var new = 0;
    for &x in s.sections { if x.at >= saves[1].end { new += 1;  assert(x.name != "world" || x.key.level == 127 || x.key.level == 0); } }
    print("  new sections in the last one: ", new);
    assert(new <= 5);
}

fn cut_off() {
    for k in 0..7 { wild(20);  save(); }
    let size = whole();
    var opened = 0;
    var refused = 0;
    for k in 0..300 {
        let at = if k < 40 { size - 1 - k * 7 } else { rand_int(r, size) };
        var newest = -1;
        for &x, i in saves { if x.end <= at { newest = i; } }
        let fine = open2(file[..at]);
        if newest < 0 { assert(!fine && s2.trouble.len > 0);  refused += 1;  continue; }
        assert(fine);
        if s2.tick != saves[newest].tick || state2() != saves[newest].state { print("cut at ", at, " of ", size, ": tick ", s2.tick, " instead of ", saves[newest].tick);  assert(false); }
        opened += 1;
        // It can be played and saved again.
        if k % 20 == 0 { play::ticks(s2, w2, m2, c2, 3);  session::save(s2, w2, m2, c2);  assert(s2.trouble.len == 0 || at != saves[newest].end);  let tick = s2.tick;  let was = state2();  assert(session::open(s2, w2, m2, c2, d, COPY, false) && s2.tick == tick && state2() == was); }
    }
    print("cut off at 300 places: ", opened, " times the save before it, ", refused, " times there was none and it said so");
}

fn wrong_bytes() {
    let size = whole();
    let newest = saves[saves.len - 1];
    var same = 0;   var older = 0;   var region = 0;   var refused = 0;
    var bad: u8[>..] = [];
    bad.append(file);
    for k in 0..400 {
        let at = rand_int(r, size);
        let was = bad[at];
        bad[at] = was ^ (1 << rand_int(r, 8)) as! u8;
        let fine = open2(bad);
        bad[at] = was;
        if !fine { assert(s2.trouble.len > 0);  refused += 1;  continue; }
        if s2.tick == newest.tick && state2() == newest.state { same += 1; }
        else {
            if s2.trouble.len == 0 { print("SILENT: byte ", at, " of ", size, ", tick ", s2.tick, " newest ", newest.tick, ", world ", world::hash(w) == world::hash(w2), ", logic ", logic::hash(c) == logic::hash(c2), ", matter ", matter::whole_hash(m) == matter::whole_hash(m2), ", own ", play::own(s) == play::own(s2), " far ", s2.far);  for &x in s.sections { if at >= x.at && at < x.at + x.size { print("  in ", x.name[..], " ", x.key.x, " ", x.key.y, " ", x.key.z, " ", x.key.level, " byte ", at - x.at); } }  for &x in saves { print("  save ", x.tick, " end ", x.end); } }
            assert(s2.trouble.len > 0);                             // it must not be silent about it
            var known = false;
            for &x in saves { if x.tick == s2.tick && x.state == state2() { known = true; } }
            if known { older += 1; } else { assert(s2.lost > 0);  region += 1; }
        }
        play::ticks(s2, w2, m2, c2, 3);
    }
    print("one wrong bit at 400 places: ", same, " times nothing was lost, ", older, " times an older save, ", region, " times a region from an older save, ", refused, " times refused");
    assert(same > 100 && older > 0);
}

// Files whose hashes are right but whose content is not: made by somebody who wants to do harm.
fn strangers() {
    whole();
    assert(open2(file));
    var plain: u8[>..] = [];
    assert(session::part_of(s2, "session", session::NOWHERE, plain));
    var index: u8[>..] = [];
    let end, there = session::index_bytes(COPY, "", s2.newest, index);
    assert(there);
    let start = whole();
    var refused = 0;   var opened = 0;
    for k in 0..500 {
        var out: u8[>..] = [];
        out.append(file);
        if k % 5 > 0 {                                              // the session's section, a few bytes changed
            var bad: u8[>..] = [];
            bad.append(plain);
            for i in 0..1 + rand_int(r, 4) { let at = if rand_int(r, 2) == 0 { rand_int(r, min(plain.len, 900)) } else { rand_int(r, plain.len) };  bad[at] = if rand_int(r, 3) == 0 { 255 } else { rand_int(r, 256) as u8 }; }
            session::put_record(out, bad);
            var i = session::Index { tick: 1, base: s2.newest, before: s2.newest, chain: 1, .. };
            var list: session::Section[..1] = [session::Section { name: "session", sum: hash(bad), at: start, size: out.len - start, plain: bad.len, fresh: true, .. }];
            let none: session::Point[..1] = [];
            let gone: session::Where[..1] = [];
            var bytes: u8[>..] = [];
            session::pack_index(bytes, i, none, list, gone);
            let place = out.len;
            session::put_record(out, bytes);
            out.append("AGONLAST");
            binary::write_i64le(out, place);
        } else {                                                    // the index
            var bad: u8[>..] = [];
            bad.append(index);
            for i in 0..1 + rand_int(r, 4) { bad[rand_int(r, bad.len)] = rand_int(r, 256) as u8; }
            session::put_record(out, bad);
            out.append("AGONLAST");
            binary::write_i64le(out, start);
        }
        assert(open2(out));                                         // at worst the save before it
        if s2.trouble.len == 0 { opened += 1; } else { refused += 1; }
        play::ticks(s2, w2, m2, c2, 4);
        session::save(s2, w2, m2, c2);
    }
    print("500 files with right hashes and wrong content: ", opened, " were taken and ran on, ", refused, " refused in favour of the save before it, no crash");
    assert(refused > 100 && opened > 10);
}

fn back_tick() {                                                    // the tick after which the world is back at a save point
    s.due = 1;
    for i in 0..100 { if session::open_tick(s, w, m) { break; } }
    var out: logic::Signal[>..] = [];
    session::run_tick(s, w, m, c, out);
}
fn points() {
    wild(10);
    session::save_point(s, "before the storm");
    session::autosave(s, w, m, c, 1000.0);                          // the wish becomes a save, a part per frame
    let tick = s.tick;
    let then = state();
    for i in 0..200 { wild(1);  session::autosave(s, w, m, c, 1001.0 + i); }
    var list: u8[>..] = [];
    assert(session::save_points(s, list) == 1 && list[..17] == "before the storm\t");
    let people = session::people(s).len;
    assert(!session::go_back(s, "never made"));
    assert(session::go_back(s, "before the storm"));
    back_tick();                                                    // a tick later than `later`: this one still ran
    assert(s.tick == tick && state() == then && s.age == 1);
    play::ticks(s, w, m, c, 5);
    assert(session::people(s).len == people && session::me(s).slot == 0);
    list.clear();
    assert(session::save_points(s, list) == 2);                     // where it was before going back is a point now
    let at = list.find("\n@");
    assert(at >= 0);
    var name: u8[>..] = [];
    name.append(list[at + 1..]);
    let stop = name.find("\t");
    assert(session::go_back(s, name[..stop]));
    back_tick();
    assert(s.tick == tick + 201 && s.age == 2);
    print("save point: back at tick ", tick, ", then forward again to tick ", s.tick);
    saves.clear();
    save();
}

fn tidying() {
    for k in 0..6 { wild(10);  save(); }
    let before = state();
    let size = whole();
    var counted: u8[>..] = [];
    assert(session::tidy_file(s, 0));
    let small = whole();
    assert(state() == before && file_exists(str(FILE, ".old")));
    assert(open2(file) && state2() == before);
    var list: u8[>..] = [];
    let n = session::save_points(s2, list);
    assert(n == session::save_points(s, counted) && list[..] == counted[..]);
    assert(session::load_state(s2, w2, m2, c2, s2.points[0].at) && s2.trouble.len == 0);
    // Cut off in between: the new file is not there yet, the old one is.
    assert(rename_file(FILE, "gone.agon"));
    clear(COPY);
    assert(rename_file(str(FILE, ".old"), str(COPY, ".old")));
    assert(session::open(s2, w2, m2, c2, d, COPY, false) && state2() == before);
    assert(!file_exists(str(COPY, ".old")));
    assert(rename_file("gone.agon", FILE));
    wild(5);
    save();
    print("tidied up: ", size, " bytes became ", small, "; every save point still works");
    assert(small < size * 3 / 4);
}

fn a_damaged_region() {
    // One region in three versions; the newest record of it is damaged.
    let here = session::people(s)[0].at;                            // near the player, so that it is needed at once
    for k in 0..3 {
        session::submit(s, session::Command.AddShape { id: core::EditId { .. }, edit: world::Edit { at: here, .. } });
        play::tick(s, w, m, c);
        save();
    }
    let i = session::section_index(s, "world", world::region_of(here.cell));
    assert(i >= 0);
    whole();
    file[s.sections[i].at + 40] = file[s.sections[i].at + 40] ^ 4;
    assert(open2(file));
    var missing = 0;
    for &x in w.items { if x.live && world::item(w2, x.id) < 0 { missing += 1; } }
    assert(s2.tick == s.tick && s2.lost == 1 && missing == 1);      // only the newest of the three shapes
    print("a damaged region: ", s2.trouble[..]);
}

fn sections() {
    session::keep(s, "mod:weather", "it rains");
    session::keep(s, "picture", "not really a picture");
    wild(1);
    save();
    wild(1);
    let cost = save();
    session::keep(s, "mod:weather", "");
    wild(1);
    save();
    var a = session::About { .. };
    assert(session::about(FILE, a));
    assert(a.name == "form" && a.tick == s.tick && a.bytes == s.end && a.things > 100);
    var out: u8[>..] = [];
    assert(session::section(FILE, "picture", out) && out[..] == "not really a picture");
    out.clear();
    assert(!session::section(FILE, "mod:weather", out));
    whole();
    assert(open2(file));
    assert(session::kept(s2, "picture", out) && !session::kept(s2, "mod:weather", out));
    assert(!session::about("no such file.agon", a));
    // A name that is taken, and somebody else who writes to the same file.
    assert(!session::open(s2, w2, m2, c2, d, FILE, true) && s2.trouble.len > 0);
    append_file(FILE, "0123456789abcdef");
    let end = s.end;
    session::save(s, w, m, c);
    assert(s.trouble.len > 0 && s.end == end);
    print("sections of others: ", a.name[..], ", tick ", a.tick, ", ", a.bytes, " bytes, ", a.things, " things. Two windows: ", s.trouble[..]);
}

fn ::main() {
    if arg_count() > 1 { var n: u64 = 0;  var text: u8[>..] = [];  arg(1, text);  for x in text { n = n * 10 + x - 48; }  r = rng { n }; }
    session::pretend = 1800000000;                                  // the time is in the file: the same one, so that every run is the same
    economy();
    cut_off();
    wrong_bytes();
    strangers();
    points();
    tidying();
    a_damaged_region();
    sections();
}
