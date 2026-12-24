// tests/world/saved_test.goose (WS3): the real session with the real world. Somebody builds with strokes and shapes, takes back and does again; the
// world goes into a file, is opened again, and both go on with the same orders: every tick must have the same number, and the same matter.
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import logic from "../../src/logic";
import matter from "../../src/matter";
import session from "../../src/session";
import solid from "../../src/solid";
import world from "../../src/world";
import setting from "./setting";
import os;

var d = data::Store { .. };
var w = world::World { .. };    var m = matter::Matter { .. };    var c = logic::Circuit { .. };    var s = session::Session { .. };
var w2 = world::World { .. };   var m2 = matter::Matter { .. };   var c2 = logic::Circuit { .. };   var s2 = session::Session { .. };
var signals: logic::Signal[>..] = [];
let FILE = "built.agon";
let COPY = "built2.agon";                      // a file belongs to one session
var numbers: u64[>..] = [];                    // of the world after every tick

fn tick(s: session::Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&) {
    let t = s.tick;
    s.due = 1;
    for i in 0..1000 { if session::open_tick(s, w, m) { break; } }
    session::run_tick(s, w, m, c, signals);
    signals.clear();
    assert(s.tick == t + 1);
}
fn step() { tick(s, w, m, c); while numbers.len <= s.tick { numbers.push(0); } numbers[s.tick] = world::hash(w); }
fn clear(file: const u8[:]) { for end in ["", ".old", ".part"] { let old = str(file, end);  if file_exists(old) { delete_file(old); } } }

fn somewhere() -> core::FinePos { return world::fine_of(setting::near(world::Spot { .. }, 1200.0, 60.0, 1200.0)); }
var stroke: u32 = 0;
var shapes: core::EditId[>..] = [];
fn anything() {                                // what a finger does in one tick
    let what = setting::within(16);
    if what < 6 {                              // a stroke, its points spread over the next ticks
        stroke += 1;
        let acts = [session::Act.Add, session::Act.Add, session::Act.Remove, session::Act.Paint, session::Act.Flatten, session::Act.Smooth];
        let level = (setting::within(8) - 4) as! i8;
        let brush = session::Stroke { act: acts[setting::within(6)], recipe: (1 + setting::within(9)) as u32, level: level, radius: setting::fixed(4.0 + setting::unit() * 20.0), blend: setting::fixed(setting::unit() * 4.0), amount: 65536, along: [0, 16384, 0], .. };
        session::submit(s, session::Command.StrokeStart { stroke: stroke, brush: brush, on: core::PieceId { .. }, at: somewhere() });
        for i in 0..5 + setting::within(60) {
            let by: i16[3] = [(setting::swing() * 9000.0) as! i16, (setting::swing() * 3000.0) as! i16, (setting::swing() * 9000.0) as! i16];
            session::submit(s, session::Command.StrokePoint { stroke: stroke, step: by, pressure: (100 + setting::within(150)) as! u8 });
            if i % 8 == 0 { step(); }
        }
        session::submit(s, session::Command.StrokeEnd { stroke: stroke });
    } else if what < 9 {
        var one = setting::Drawn { .. };
        setting::any_edit(world::spot_of(somewhere()), setting::power(setting::within(12) - 4), setting::within(4), setting::any_op(false), setting::within(2) == 0, one);
        one.e.turn = core::Turn { q: [0, 11585, 0, 11585] };           // the session takes only true turns
        let id = core::EditId { id: session::reserve(s) };
        session::submit_world(s, session::Command.AddShape { id: id, edit: one.e }, 0);
        shapes.push(id);
    } else if what < 11 && shapes.len > 0 {
        let id = shapes[setting::within(shapes.len)];
        let e, here = world::edit(w, id);
        if here {
            var other = e;
            other.at = somewhere();
            if what == 9 { session::submit_world(s, session::Command.SetShape { id: id, edit: other }, 0); } else { session::submit_world(s, session::Command.RemoveShape { id: id }, 0); }
        }
    } else {                                   // take back, do again
        let history = session::history(s, s.me);
        if history.len > 0 {
            let e = copy(history[history.len - 1 - setting::within(min(history.len, 6))]);
            if e.undone { session::submit(s, session::Command.Redo { whose: s.me, entry: e.id }); } else { session::submit(s, session::Command.Undo { whose: s.me, entry: e.id }); }
        }
    }
    step();
}
fn matter_in(w: const world::World&) -> u64 {
    setting::begin(99);
    var h: u64 = 5;
    for i in 0..4000 { h = hash_combine(h, ::hash(world::distance(w, somewhere()))); }
    return h;
}
fn open() -> f64 {
    var bytes: u8[>..] = [];
    clear(COPY);
    assert(read_file(FILE, bytes) && write_file(COPY, bytes));
    let from = host::now_ms();
    assert(session::open(s2, w2, m2, c2, d, COPY, false));
    return host::now_ms() - from;
}
fn follow(to: i64) -> i64 {                    // the second one gets the packed orders of the first
    var wrong = 0;
    session::set_role(s2, session::Role.Guest);
    while s2.tick < to {
        let t = s2.tick + 1;
        let bytes, there = session::packed(s, t);
        assert(there);
        var one: u8[>..] = [];
        one.append(bytes);
        assert(session::take_packed(s2, t, one));
        tick(s2, w2, m2, c2);
        if world::hash(w2) != numbers[t] { wrong += 1; }
    }
    return wrong;
}

fn ::main() {
    assert(gfx::init(true));                   // matter lives on the chip
    clear(FILE);
    setting::begin(12);
    assert(session::open(s, w, m, c, d, FILE, true));
    step();
    session::set_role(s, session::Role.Host);
    let empty = matter_in(w);
    var failed = 0;
    for round in 0..4 {
        setting::begin(100 + round as! u32);
        for i in 0..120 { anything(); }
        for i in 0..30 { step(); }             // big changes take more than one tick
        session::save(s, w, m, c);
        assert(s.trouble.len == 0);
        let took = open();
        let good = s2.tick == s.tick && world::hash(w2) == numbers[s.tick] && matter_in(w2) == matter_in(w) && matter_in(w) != empty;
        var states: world::RegionState[>..] = [];
        world::regions(w2, states);
        // Both go on. What is undone now was built before the world was closed.
        setting::begin(200 + round as! u32);
        for i in 0..60 { anything(); }
        let wrong = follow(s.tick);
        let still = matter_in(w2) == matter_in(w);
        print("tick ", s2.tick, ": ", w.kept.len, " edits in ", states.len, " regions, file of ", s.end, " bytes, opened in ", took, " ms: ", if good { "the same" } else { "NOT the same" }, "; after that ", wrong, " ticks differ, matter ", if still { "the same" } else { "NOT the same" });
        if !good || wrong > 0 || !still { failed += 1; }
    }
    // The same place in memory for another world, and back.
    let number = world::hash(w);
    let filled = matter_in(w);
    session::save(s, w, m, c);
    clear(COPY);
    assert(session::open(s, w, m, c, d, COPY, true));
    let other = matter_in(w);
    assert(session::open(s, w, m, c, d, FILE, false));
    print("another world in between: ", if other == empty { "empty" } else { "NOT empty" }, "; back again: ", if world::hash(w) == number && matter_in(w) == filled { "the same" } else { "NOT the same" });
    assert(failed == 0 && other == empty && world::hash(w) == number && matter_in(w) == filled);
    clear(FILE);
    clear(COPY);
}
