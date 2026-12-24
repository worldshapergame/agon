// tests/session/clock (WS8): how many ticks run per frame, at every screen rate, with hiccups, and as a guest behind an uneven network.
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
var r = rng { 3 };

fn frame(now: f64, hz: f32) -> i64 {                                // the ticks of one frame, as the main loop runs them
    session::clock(s, now, hz);
    var n = 0;
    while session::open_tick(s, w, m) { session::run_tick(s, w, m, c, play::out);  n += 1; }
    assert(s.due == 0 || s.role == session::Role.Guest);
    return n;
}
fn screens() {
    for hz in [30.0, 48.0, 59.94, 60.0, 72.0, 90.0, 120.0, 144.0, 240.0] {
        play::start(s, w, m, c, d, 1);
        s.last_ms = -1.0;
        s.over = 0.0;
        let first = s.tick;
        var now = 1000.0;
        var most = 0;
        var odd = 0;                                                // frames with another number of ticks than one, at about 60 Hz
        let frames = (hz * 60.0) as! i64;
        for i in 0..frames {
            now += 1000.0 / hz;
            let n = frame(now + (rand_flt(r) - 0.5) * 2.0, hz as f32);     // the clock is read up to 1 ms too early or late
            most = max(most, n);
            if n != 1 { odd += 1; }
        }
        let ran = s.tick - first;
        print(hz, " Hz: ", ran, " ticks in a minute, at most ", most, " in a frame");
        if hz > 57.0 && hz < 63.0 { print("    frames that were not exactly one tick: ", odd); }
        assert(abs(ran - 3600) <= 3 && most <= 3);
        if hz > 57.0 && hz < 63.0 { assert(odd <= 5); }
    }
}
fn hiccups() {
    play::start(s, w, m, c, d, 1);
    s.last_ms = -1.0;
    s.over = 0.0;
    frame(0.0, 60.0);
    let a = s.tick;
    // A tenth of a second is made up for within a few frames.
    var now = 100.0;
    var most = 0;
    for i in 0..20 { most = max(most, frame(now, 60.0));  now += 1000.0 / 60.0; }
    assert(s.tick - a >= 23 && s.tick - a <= 26 && most <= 4);
    // Ten seconds asleep are not.
    let b = s.tick;
    now += 10000.0;
    for i in 0..60 { frame(now, 60.0);  now += 1000.0 / 60.0; }
    assert(s.tick - b < 70);
    // A clock that jumps back stops nothing.
    let e = s.tick;
    for i in 0..60 { frame(500.0 + i * 16.7, 60.0); }
    assert(s.tick - e >= 57 && s.tick - e <= 64);
    // A device that needs 100 ms per frame: 4 ticks each, the world runs slower.
    let f = s.tick;
    now = 100000.0;
    for i in 0..60 { frame(now, 10.0);  now += 100.0; }
    assert(s.tick - f >= 236 && s.tick - f <= 246);
}
// The host sends a packet with two ticks 30 times a second; each is on its way for `delay` ms and up to `uneven` more.
fn guest(delay: f64, uneven: f64, hz: f64, slow_clock: f64) {
    play::start(s, w, m, c, d, 1);
    session::set_role(s, session::Role.Guest);
    s.last_ms = -1.0;
    session::travel(s, delay as f32, (uneven / 4.0) as f32);
    let none: session::Order[..1] = [];
    var arrivals: f64[>..] = [];
    let first = s.tick;
    for k in 0..1800 { arrivals.push(k * 33.333333 + delay + rand_flt(r) * uneven); }
    var got = 0;
    var waits = 0;                                                  // frames without a tick after the start
    var odd = 0;                                                    // frames with another number than one
    var least = 1000;
    var far = 0;
    var ran = 0;
    let frames = (hz * 58.0) as! i64;
    for i in 0..frames {
        let now = i * 1000.0 / hz;
        while got < arrivals.len && arrivals[got] <= now { for k in 0..2 { session::take_list(s, s.ahead_to + 1, none); }  got += 1; }
        let before = s.tick;
        let n = frame(now * slow_clock, hz as f32);
        assert(n <= 8 && s.tick <= s.ahead_to);
        if now > 5000.0 && n != 1 { odd += 1; }
        if now > 5000.0 {
            if n == 0 && hz < 61.0 { waits += 1; }
            let reserve = s.ahead_to - s.tick;
            least = min(least, reserve);
            far = max(far, reserve);
            ran += n;
        }
    }
    let should = ((frames * 1000.0 / hz - 5000.0) * 0.06) as! i64;
    print("  guest at ", hz, " Hz, ", delay, " ms, uneven by ", uneven, " ms, own clock x ", slow_clock, ": ", least, " to ", far, " ticks behind, ", ran, " ticks instead of ", should, ", frames without one: ", waits, ", with another number than one: ", odd);
    assert(abs(ran - should) <= 12 && far <= 14 && waits <= (if uneven > 60.0 { 60 } else { 8 }));
    if hz < 61.0 && uneven < 60.0 { assert(odd <= 12); }
}
// A phone that draws only a few pictures a second is a guest: the host does not wait for it, so in every picture it has to do all the ticks that the host has done meanwhile.
fn few_pictures(ms: f64) {
    play::start(s, w, m, c, d, 1);
    session::set_role(s, session::Role.Guest);
    s.last_ms = -1.0;
    session::travel(s, 40.0, 3.0);
    let none: session::Order[..1] = [];
    var far = 0;  var most = 0;  var sent = 0;
    let pictures = (120000.0 / ms) as! i64;                         // two minutes
    for i in 0..pictures {
        let now = i * ms;
        while sent < (now * 0.06) as! i64 { session::take_list(s, s.ahead_to + 1, none);  sent += 1; }
        most = max(most, frame(now, 60.0));
        far = max(far, s.ahead_to - s.tick);                         // after its ticks: so far behind is what it shows
    }
    print("  guest with one picture in ", ms, " ms: at most ", far, " ticks behind in two minutes, at most ", most, " ticks in a picture");
    assert(far <= 40);
}
// The same in real time, with a picture and a tick that cost something, and already far behind, as after the first picture of the land. The host makes 60 ticks a second and does not wait.
fn busy(ms: f64) { let until = time() + ms / 1000.0;  while time() < until {} }
fn slow_device(picture_ms: f64, tick_ms: f64, behind_s: f64, most_s: f64) {
    play::start(s, w, m, c, d, 1);
    session::set_role(s, session::Role.Guest);
    s.last_ms = -1.0;
    session::travel(s, 40.0, 3.0);
    let none: session::Order[..1] = [];
    let first = s.tick;  let began = time();
    var caught = -1.0;  var pictures = 0;  var slowest = 0.0;  var far = 0.0;  var ran = 0;
    while time() - began < (if caught < 0.0 { most_s } else { caught + 3.0 }) {
        let now = time() - began;
        while s.ahead_to - first < ((now + behind_s) * 60.0) as! i64 { session::take_list(s, s.ahead_to + 1, none); }
        session::clock(s, now * 1000.0, 60.0);
        while session::open_tick(s, w, m) { session::run_tick(s, w, m, c, play::out);  ran += 1;  busy(tick_ms); }
        busy(picture_ms);
        pictures += 1;
        slowest = max(slowest, (time() - began - now) * 1000.0);
        let late = session::behind(s);
        if caught < 0.0 && late < 2.0 { caught = time() - began; }
        if caught >= 0.0 { far = max(far, late); }
    }
    print("  guest, ", picture_ms, " ms for a picture and ", tick_ms, " ms for a tick, ", behind_s, " s behind: under 2 s after ", caught, " s, then at most ", far, " s; ", ran, " ticks in ", pictures, " pictures, the slowest ", slowest, " ms");
    assert(caught >= 0.0 && far < 2.0);
}
fn catching_up() {
    play::start(s, w, m, c, d, 1);
    session::set_role(s, session::Role.Guest);
    s.last_ms = -1.0;
    session::travel(s, 20.0, 5.0);
    let none: session::Order[..1] = [];
    for k in 0..1200 { session::take_list(s, s.ahead_to + 1, none); }        // twenty seconds behind, as after a break
    var frames = 0;
    var next = 0.0;
    while s.ahead_to - s.tick > 12 {
        let now = frames * 16.6667;
        if now >= next { session::take_list(s, s.ahead_to + 1, none);  next += 16.6667; }
        assert(frame(now, 60.0) <= 8);
        frames += 1;
        assert(frames < 400);
    }
    print("twenty seconds behind: caught up after ", frames, " frames");
}

fn ::main() {
    screens();
    hiccups();
    guest(10.0, 3.0, 60.0, 1.0);
    guest(80.0, 30.0, 60.0, 1.0);
    guest(40.0, 10.0, 60.0, 1.002);                                 // clocks of two devices are never quite the same
    guest(40.0, 10.0, 60.0, 0.998);
    guest(40.0, 10.0, 120.0, 1.0);
    guest(150.0, 100.0, 60.0, 1.0);
    few_pictures(100.0);
    few_pictures(170.0);                                            // seen on the virtual phone: 6 pictures a second
    few_pictures(400.0);
    few_pictures(900.0);
    slow_device(200.0, 0.2, 20.0, 4.0);                             // the virtual phone: a world without loose matter
    slow_device(200.0, 5.0, 6.0, 8.0);                              // ticks that cost something
    slow_device(60.0, 5.0, 6.0, 8.0);
    slow_device(10.0, 1.0, 6.0, 8.0);                               // draws well: 8 in a picture are enough
    catching_up();
}
