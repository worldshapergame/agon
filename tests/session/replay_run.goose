// tests/session/replay_run (WS8): the program behind tools/replay.py, with the packages of the game itself and no window.
//
//   test FILE                 plays a recording again; exit code 0: every check value is equal
//   test FILE --change TICK   the same, but with one bit changed in the orders from this tick on: must end with "differs"
//   test --make FILE TICKS    plays by itself for so many ticks and makes a recording of it
import std;
import vec;
import os;
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import data from "../../src/data";
import world from "../../src/world";
import solid from "../../src/solid";
import matter from "../../src/matter";
import logic from "../../src/logic";
import session from "../../src/session";

var d = data::Store { .. };       var w = world::World { .. };      var m = matter::Matter { .. };
var c = logic::Circuit { .. };    var s = session::Session { .. };  var p = session::Playback { .. };
var signals: logic::Signal[>..] = [];
var now = 0.0;
let PARTS = ["edits and bricks", "matter", "solids", "circuits"];

// One frame of the game without a picture, as fast as it goes.
fn frame(play: bool) {
    gfx::frame_begin();
    now += 1000.0 / 60.0;
    session::clock(s, now, 60.0);
    while session::open_tick(s, w, m) { session::run_tick(s, w, m, c, signals);  signals.clear(); }
    gfx::frame_end();
}
fn replay(file: const u8[:], change: i64) -> i32 {
    var bytes: u8[>..] = [];
    if !read_file(file, bytes) { print("cannot read ", file);  return 2; }
    if !session::play_back(p, s, w, m, c, d, bytes) { print(file, " is no recording, or it is damaged");  return 2; }
    print(file, ": ", bytes.len, " bytes, ticks ", p.from, " to ", p.to, ", ", p.lists.len, " bytes of orders, ", p.checks.len, " check values");
    if !p.same { print("made by a program that calculates differently: a difference says nothing"); }
    if change > 0 {
        for i in max(change - p.from - 1, 0)..p.starts.len {
            let next = if i + 1 < p.starts.len { p.starts[i + 1] } else { p.lists.len };
            if next - p.starts[i] > 12 { p.lists[next - 1] = p.lists[next - 1] ^ 1;  print("one bit changed in tick ", p.from + 1 + i);  break; }
        }
    }
    var parts: i64[4] = [0; 4];
    for &x in p.checks { for i in 0..4 { parts[i] += ((x.have as i64) >> i) & 1; } }
    print("  check values with edits and bricks ", parts[0], ", matter ", parts[1], ", solids ", parts[2], ", circuits ", parts[3]);
    let start = host::now_ms();
    var still = 0;
    var last = -1;
    loop {
        if !session::feed(p, s) { print("the orders of tick ", s.ahead_to + 1, " are damaged: it differs");  return 1; }
        frame(true);
        let v = session::compare(p, s, m);
        if v.tick > 0 { print("differs from tick ", max(v.tick - 29, p.from + 1), " to ", v.tick, " on: ", PARTS[v.part]);  return 1; }
        if s.tick >= p.to && p.compared == p.checks.len { break; }
        still = if s.tick == last { still + 1 } else { 0 };
        last = s.tick;
        if still > 2000 { print("it does not go on after tick ", s.tick, "; ", p.compared, " check values were equal");  return 1; }
    }
    let took = host::now_ms() - start;
    print("equal: ", p.to - p.from, " ticks, ", p.compared, " check values, in ", took as! i64, " ms (", ((p.to - p.from) * 1000.0 / 60.0 / max(took, 1.0)) as! i64, " times as fast as played)");
    return 0;
}

// ── Making one: a player who builds, changes, takes back, looks around ──────────────────

fn at(r: rng&) -> core::FinePos { return core::FinePos { cell: core::CellPos { x: rand_range(r, -100, 200), y: rand_range(r, 0, 30), z: rand_range(r, -100, 200) }, .. }; }
fn make(file: const u8[:], ticks: i64) -> i32 {
    var r = rng { 5 };
    if !session::open(s, w, m, c, d, "", true) { return 2; }
    session::save_point(s, "start");
    var stroke: u32 = 0;
    while s.tick < ticks {
        let k = rand_int(r, 40);
        if k == 0 { stroke += 1;  session::submit(s, session::Command.StrokeStart { stroke: stroke, brush: session::Stroke { act: session::Act.Add, radius: 131072, .. }, on: core::PieceId { .. }, at: at(r) }); }
        if k > 0 && k < 9 { session::submit(s, session::Command.StrokePoint { stroke: stroke, step: [rand_int(r, 400) as i16, 0, rand_int(r, 400) as i16], pressure: 200 }); }
        if k == 9 { session::submit(s, session::Command.StrokeEnd { stroke: stroke }); }
        if k == 10 { session::submit(s, session::Command.AddShape { id: core::EditId { .. }, edit: world::Edit { shape: world::EditShape.Ball { r: 262144 }, at: at(r), .. } }); }
        if k == 11 { session::submit(s, session::Command.Undo { whose: s.me, entry: 1 + rand_int(r, 30) as u32 }); }
        if k == 12 { session::submit(s, session::Command.Rule { rule: 3, value: rand_flt(r) }); }
        if s.tick % 2 == 0 { session::submit(s, session::Command.Pose { at: core::FinePos { cell: core::CellPos { x: s.tick / 20, .. }, sub: [(s.tick % 20 * 128) as i16, 0, 0] }, look: [(s.tick % 30000) as i16, 0], stance: 0 }); }
        frame(false);
        session::autosave(s, w, m, c, now);
    }
    for i in 0..20 { gfx::frame_begin();  session::autosave(s, w, m, c, now);  session::ask_checks(s, m);  gfx::frame_end(); }
    var bytes: u8[>..] = [];
    session::recording(s, bytes);
    if bytes.len == 0 || !write_file(file, bytes) { print("no recording was made: ", s.trouble[..]);  return 2; }
    print(file, ": ", bytes.len, " bytes, ", s.tick, " ticks");
    return 0;
}

fn number(i: i64, otherwise: i64) -> i64 {
    var text: u8[>..] = [];
    if i < arg_count() { arg(i, text); }
    let n, ok = parse_int(text);
    return if ok { n } else { otherwise };
}
fn ::main() {
    var first: u8[>..] = [];  var second: u8[>..] = [];
    if arg_count() < 2 { print("which file?");  exit(2); }
    arg(1, first);
    if arg_count() > 2 { arg(2, second); }
    if !host::init() || !gfx::init(true) { print("no graphics chip and no software in its place");  exit(2); }
    exit(if first == "--make" { make(second, number(3, 600)) } else { replay(first, if second == "--change" { number(3, 1) } else { 0 }) });
}
