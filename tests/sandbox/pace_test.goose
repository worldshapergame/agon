// tests/sandbox/pace_test.goose (sandbox): how the sandbox finds the speed that a phone can keep. Phones are made up: a tick costs so much, a picture so much, the display shows 60 pictures in
// a second. Without a graphics chip: this is only about the numbers. What a real phone does was not measured (docs/plans/matter-sandbox.md).
import core from "../../src/core";   import host from "../../src/host";   import gfx from "../../src/gfx";
import data from "../../src/data";   import world from "../../src/world";   import solid from "../../src/solid";   import matter from "../../src/matter";
import sandbox from "../../src/sandbox";
import std;

struct Told { rate: f64 = 0.0, frame: f64 = 0.0, worst: f64 = 0.0, back: f64 = 0.0, plain: f64 = 0.0 /* so much of the last ten seconds in the cheaper picture */ }
fn phone(name: const u8[:], tick_ms: f64, picture_ms: f64, stall: f64, seconds: f64) -> Told {   // stall: for so many seconds everything takes 45 ms, as while a driver makes shaders
    var s = sandbox::Sandbox { .. };
    s.lives = true;
    var o = Told { .. };
    var t = 0.0;  var due = 0.0;  var ms = 16.7;  var ticks = 0;  var frames = 0;  var last_part = 0.0;
    var chip = 0.0;                            // when the chip is done with what it has
    var shown: f64[4] = [0.0; 4];              // when the last pictures came onto the display
    let beat = 1000.0 / 60.0;
    while t < seconds * 1000.0 {
        sandbox::pace(s, ms);
        due = min(due + ms / 1000.0 * s.rate, 2.0);
        var work = picture_ms;
        let ends = t > (seconds - 10.0) * 1000.0;
        if due >= 1.0 { due -= 1.0;  work += tick_ms;  if ends { ticks += 1; } }
        if t < stall * 1000.0 { work = 45.0; }
        chip = max(chip, t) + work;
        let seen = max(ceil(chip / beat), round(shown[3] / beat) + 1.0) * beat;                 // the display takes one at each of its beats
        for i in 0..3 { shown[i] = shown[i + 1]; }
        shown[3] = seen;
        let next = max(t + 1.0, shown[1]);     // three pictures are under way at most: then the program waits
        ms = next - t;  t = next;
        if ends { frames += 1;  last_part += ms;  if s.plain { o.plain += ms / 10000.0; }  o.worst = max(o.worst, ms); }
        if s.rate < 59.0 { o.back = t / 1000.0; }
    }
    o.rate = ticks / 10.0;  o.frame = last_part / frames;
    print(name, ": ", round(o.rate), " ticks and ", round(1000.0 / o.frame), " pictures in a second at the end, full speed again after ", round(o.back * 10.0) / 10.0, " s, plain pictures ", round(o.plain * 100.0), " %");
    return o;
}
fn main() {
    let fast = phone("a tick in 7 ms", 7.0, 3.0, 0.0, 20.0);
    assert(fast.rate > 59.0 && fast.back == 0.0 && fast.plain == 0.0);
    let stalled = phone("the same, but busy for the first 4 s", 7.0, 3.0, 4.0, 40.0);
    assert(stalled.rate > 59.0 && stalled.back < 16.0 && stalled.plain == 0.0);        // and the full picture is back too
    let slow = phone("a tick in 24 ms", 24.0, 3.0, 0.0, 60.0);
    assert(slow.rate > 26.0 && slow.frame < 21.0 && slow.plain > 0.8);         // time runs slower, the pictures keep coming
    let near = phone("a tick in 15 ms", 15.0, 3.0, 0.0, 60.0);
    assert(near.rate > 42.0 && near.frame < 21.0);
    let weak = phone("a tick in 60 ms", 60.0, 5.0, 0.0, 60.0);
    assert(weak.rate >= 10.0);
}
