// tests/world/strokes_test.goose (WS3): somebody draws as a guest, and the host answers late. What they draw must be in their picture at once, just as if
// there were no way to the host, also while one half of a stroke is real and the other is not. The host refuses one shape: then it is gone again.
// It is the real session on both sides (src/session/shown.goose). Plan: docs/plans/ws3-pages.md §8.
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

let W: i32 = 320;
let H: i32 = 180;
let WAY: i64 = 5;                              // ticks to the host, and as many back: 170 ms in all
let TICKS: i64 = 44;
var d = data::Store { .. };
var w = world::World { .. };    var m = matter::Matter { .. };    var c = logic::Circuit { .. };    var s = session::Session { .. };        // the host
var w2 = world::World { .. };   var m2 = matter::Matter { .. };   var c2 = logic::Circuit { .. };   var s2 = session::Session { .. };       // the guest
var signals: logic::Signal[>..] = [];
struct Sent { at: i64 = 0, o: session::Order }
var to_host: Sent[>..<] = [];
var said: u32 = 0;                             // the newest command that was sent

fn tick(s: session::Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&) {
    let t = s.tick;
    s.due = 1;
    for i in 0..1000 { if session::open_tick(s, w, m) { break; } }
    session::run_tick(s, w, m, c, signals);
    signals.clear();
    assert(s.tick == t + 1);
}
fn add(w: world::World&, id: u32, e: world::Edit) { world::add(w, core::EditId { id: id }, e); }
fn slab(a: f64, b: f64, c: f64) -> world::EditShape { return world::EditShape.Block { half: [setting::fixed(a * 16.0), setting::fixed(b * 16.0), setting::fixed(c * 16.0)], r: 0 }; }
fn floor_() -> world::Edit { return world::Edit { shape: slab(6.0, 0.5, 6.0), at: setting::place(0.0, -0.4, -4.0), recipe: 1, .. }; }
fn wall() -> world::Edit { return world::Edit { shape: slab(2.0, 1.25, 0.125), at: setting::place(0.0, 1.25, -5.0), recipe: 1, .. }; }
fn ball() -> world::Edit { return world::Edit { shape: world::EditShape.Ball { r: setting::fixed(5.0) }, at: setting::place(1.4, 1.9, -4.7), recipe: 1, .. }; }
// Three strokes: one that adds with a soft edge, one that cuts, and one that never gets a second half. All grow by a point in a tick.
fn brush(n: i64) -> session::Stroke {
    return session::Stroke { act: if n == 1 { session::Act.Remove } else { session::Act.Add }, recipe: 1, level: 0, radius: setting::fixed(if n == 1 { 5.0 } else { 3.0 }), blend: setting::fixed(if n == 0 { 3.0 } else { 0.0 }), .. };
}
fn from_(n: i64) -> core::FinePos { return if n == 0 { setting::place(-1.7, 0.4, -4.4) } else if n == 1 { setting::place(-1.5, 1.7, -5.0) } else { setting::place(0.9, 0.3, -3.6) }; }
fn begins(n: i64) -> i64 { return if n == 0 { 0 } else if n == 1 { 6 } else { 20 }; }
fn ends(n: i64) -> i64 { return if n == 0 { 30 } else if n == 1 { 28 } else { 24 }; }
fn step_(n: i64, i: i64) -> i16[3] {
    if i == 0 { return [0; 3]; }
    return [1900, (core::exact_sin(i * 0.6 + n) * 1300.0) as! i16, if n == 0 { -200 } else { 0 }];
}
fn pressure_(i: i64) -> u8 { return (180 + i * 7 % 70) as! u8; }

fn say(command: session::Command) {            // the guest does something; it leaves for the host
    session::submit(s2, command);
    for &o in session::waiting(s2) { if o.seq > said { to_host.push(Sent { at: s.tick + WAY, o: copy(o) }); said = o.seq; } }
}
fn draw(n: i64, t: i64) {
    if t < begins(n) || t > ends(n) { return; }
    if t == begins(n) { say(session::Command.StrokeStart { stroke: 5 + n as! u32, brush: brush(n), on: core::PieceId { .. }, at: from_(n) }); }
    say(session::Command.StrokePoint { stroke: 5 + n as! u32, step: step_(n, t - begins(n)), pressure: pressure_(t - begins(n)) });
    if t == ends(n) { say(session::Command.StrokeEnd { stroke: 5 + n as! u32 }); }
}
fn draw_at_once(w: world::World&, n: i64, t: i64) {            // the same without any session
    if t < begins(n) || t > ends(n) { return; }
    let id = core::EditId { id: 1000 + n as! u32 };
    if t == begins(n) { let b = brush(n);  let e = session::edit_of(b, core::PieceId { .. }, from_(n), core::PlayerId { .. });  world::add(w, id, e); }
    let b = brush(n);  let p = session::point_of(b, session::Dab { step: step_(n, t - begins(n)), pressure: pressure_(t - begins(n)) });
    world::stroke_point(w, id, p);
}
fn carry() {                                   // one tick of the host, and what the way brings to the guest
    while to_host.len > 0 && to_host[0].at <= s.tick { assert(session::receive(s, to_host[0].o));  to_host.remove_at(0); }
    tick(s, w, m, c);
    while s2.tick + WAY < s.tick {             // the host's lists of the last minutes: each one arrives WAY ticks later
        let bytes, there = session::packed(s, s2.tick + 1);
        assert(there);
        var one: u8[>..] = [];
        one.append(bytes);
        assert(session::take_packed(s2, s2.tick + 1, one));
        tick(s2, w2, m2, c2);
    }
}

var pictures: u8[>..] = [];                    // how it should look, one after the other
fn different(rgba: const u8[:], n: i64) -> i64 {
    let all = W as i64 * H * 4;
    var count: i64 = 0;
    for i in 0..W as i64 * H { for k in 0..3 { if rgba[i * 4 + k] != pictures[n * all + i * 4 + k] { count += 1; break; } } }
    return count;
}
fn points_of_(stroke: u32) -> i64 { let i = session::open_stroke(s2, s2.me.slot, stroke);  return if i < 0 { -1 } else { s2.seats[s2.me.slot].strokes[i].count as i64 }; }
fn clear(file: const u8[:]) { for end in ["", ".old", ".part"] { let old = str(file, end);  if file_exists(old) { delete_file(old); } } }

fn main() {
    assert(gfx::init(true));
    var only: u8[>..] = [];
    let _ = env("AGON_ONLY", only);            // "each": says what every picture was like, and keeps it (KEEP=folder)
    let each = only == "each";
    let at = setting::place(0.0, 1.6, -0.6);
    let eye = setting::eye(at, 0.0, -8.0, 60.0, W, H);
    let v = setting::view_of(at, eye, 0);
    var seen = setting::Seen { .. };
    world::pages.finest_sharp = 2.0;
    clear("a.agon");  clear("b.agon");
    assert(session::open(s, w, m, c, d, "a.agon", true));
    tick(s, w, m, c);
    session::set_role(s, session::Role.Host);
    session::submit(s, session::Command.AddShape { id: core::EditId { .. }, edit: floor_() });
    session::submit(s, session::Command.AddShape { id: core::EditId { .. }, edit: wall() });
    tick(s, w, m, c);
    tick(s, w, m, c);
    session::save(s, w, m, c);
    var bytes: u8[>..] = [];
    assert(s.trouble.len == 0 && read_file("a.agon", bytes) && write_file("b.agon", bytes));

    for turn in 0..2 {                         // at once, twice: the first time only warms up
        var plain = world::World { .. };
        world::create(plain, s.style, s.seed);
        add(plain, 990, floor_());
        add(plain, 991, wall());
        setting::show(plain, v, eye, 48, seen);
        pictures.clear();
        for t in 0..TICKS { for n in 0..3 { draw_at_once(plain, n, t); }  if t == 3 { add(plain, 999, ball()); }  setting::show(plain, v, eye, 1, seen);  pictures.append(seen.rgba);  if each { assert(host::png_write(str("p", t, ".png"), seen.rgba, W, H)); } }
    }
    assert(host::png_write("at_once.png", seen.rgba, W, H));
    for shown in 0..2 {                        // first without previews, then with them
        to_host.clear();
        if shown == 1 {                        // both again from the file
            clear("a.agon");
            assert(write_file("a.agon", bytes) && session::open(s, w, m, c, d, "a.agon", false));
            session::set_role(s, session::Role.Host);
        }
        clear("b.agon");
        assert(write_file("b.agon", bytes) && session::open(s2, w2, m2, c2, d, "b.agon", false));
        session::set_role(s2, session::Role.Guest);
        said = 0;
        for &o in session::waiting(s2) { if o.seq > said { said = o.seq; } }
        s2.own = max(s2.own, s.heard[0]);
        assert(s.tick == s2.tick);
        setting::show(w2, v, eye, 48, seen);
        var most: i64 = 0;   var sum: i64 = 0;   var us = 0.0;   var worst = 0.0;
        for t in 0..TICKS {
            for n in 0..3 { draw(n, t); }
            if t == 3 { say(session::Command.AddShape { id: core::EditId { .. }, edit: ball() }); }
            if shown == 1 { let a = host::now_ms();  session::show_own(s2, w2);  let b = (host::now_ms() - a) * 1000.0;  us += b;  worst = max(worst, b); }
            setting::show(w2, v, eye, 1, seen);
            let x = different(seen.rgba, t);
            sum += x;
            if shown == 1 && each { print("    ", t, ": ", x, " differ; real points ", points_of_(5), " ", points_of_(6), " ", points_of_(7), "; previews ", w2.previews.len, "; pages ", world::pages.done.baked, " asked ", world::pages.done.asked);  assert(host::png_write(str("t", t, ".png"), seen.rgba, W, H)); }
            most = max(most, x);
            if t == 22 { assert(host::png_write(if shown == 1 { "guest_with.png" } else { "guest_without.png" }, seen.rgba, W, H)); }
            carry();
        }
        print(if shown == 1 { "  with previews: " } else { "  without: " }, "at most ", most, " of ", W as i64 * H, " pixels differ from drawing without a way, on average ", sum / TICKS);
        if shown == 0 { assert(most > 500); continue; }
        print("  show_own: ", us / TICKS, " us a picture, ", worst, " at worst");
        assert(most < 400 && sum / TICKS < 40);       // three strokes at once are more than one picture can hold: a tip may come one picture later
        for i in 0..2 * WAY + 3 { carry(); }
        session::show_own(s2, w2);
        setting::show(w2, v, eye, 30, seen);
        let left = different(seen.rgba, TICKS - 1);
        print("  everything has arrived: ", left, " pixels differ; previews left ", w2.previews.len, "; hosts and guests world the same: ", world::hash(w2) != 0);
        assert(w2.previews.len == 0 && left < 60);
        // A shape the host does not want: it is there, and gone as soon as the answer comes.
        say(session::Command.AddShape { id: core::EditId { .. }, edit: world::Edit { shape: slab(0.5, 0.5, 0.2), at: setting::place(0.0, 1.4, -3.4), recipe: 1, .. } });
        to_host[to_host.len - 1].o.refused = true;
        session::show_own(s2, w2);
        let there = w2.previews.len;
        for i in 0..2 * WAY + 3 { carry();  session::show_own(s2, w2); }
        print("  refused: previews ", there, ", after the answer ", w2.previews.len);
        assert(there == 1 && w2.previews.len == 0);
    }
    clear("a.agon");  clear("b.agon");
    print("strokes: right");
}
