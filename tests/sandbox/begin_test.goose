// tests/sandbox/begin_test.goose (sandbox): the first start of a phone, whose driver still makes the shaders: the recorded beginning is shown, and then the solver takes over in the middle of
// the motion. Nothing may jump: for every material the middle of all its particles is compared, before and after. Pictures of both moments are left in the folder of the test.
import core from "../../src/core";   import host from "../../src/host";   import gfx from "../../src/gfx";
import data from "../../src/data";   import world from "../../src/world";   import solid from "../../src/solid";   import matter from "../../src/matter";
import sandbox from "../../src/sandbox";
import finger;
import std;
extern fn c_close() = "gfx_close";

fn main() {
    finger::open(0.01);                        // as if the shaders were late
    assert(!finger::s.lives && sandbox::rec.pictures > 0);
    var words: u32[>..] = [];
    words.append(sandbox::rec.words[..]);      // the solver lets go of it when it takes over
    let pictures = sandbox::rec.pictures;  let states = sandbox::rec.states;  let every = sandbox::rec.every;  let apart = sandbox::rec.apart;
    while finger::s.shows < 40.0 { finger::frame(); }
    finger::picture("recorded.png");
    finger::free = true;
    while !finger::s.lives { finger::frame(); }
    assert(finger::s.tick == 1);               // its first tick is in the same picture: no empty tray in between
    finger::free = false;
    let at = finger::s.hands_at;
    print("the solver took over after ", at, " ticks of the recording");
    assert(at % apart == 0.0 && at >= 60.0);
    finger::frames(2);
    finger::picture("taken-over.png");
    matter::look(sandbox::stuff, finger::bits, finger::words);
    let ticks = finger::s.tick;
    let row = sandbox::RECORD_HEAD + (min((at / every) as! i64, pictures) - 1) * 2;          // a slow driver sees its end again and again: then it goes on from there
    let first = words[row] as i64;  let many = words[row + 1] as i64;
    let head = sandbox::RECORD_HEAD + pictures * 2 + states * 3;
    print("then: ", many, " particles, now: ", finger::bits.len, ", ", ticks, " ticks later");
    for kind in 0..sandbox::stuff.recipes.len {
        var was: f64[3] = [0.0; 3];  var is: f64[3] = [0.0; 3];  var n = 0;  var k = 0;
        for i in 0..many {
            let a = words[head + (first + i) * 2];  let b = words[head + (first + i) * 2 + 1];
            if (b >> 16 & 63) as i64 != kind { continue; }
            n += 1;
            was[0] += (a & 65535) / 512.0 - sandbox::RECORD_BASE[0];  was[1] += (a >> 16) / 512.0 - sandbox::RECORD_BASE[1];  was[2] += (b & 65535) / 512.0 - sandbox::RECORD_BASE[2];
        }
        for &b in finger::bits { if b.recipe as i64 == kind { k += 1;  for a in 0..3 { is[a] += b.at[a] * 16.0 - sandbox::TRAY[a]; } } }
        if n < 20 { continue; }
        var far = 0.0;
        for a in 0..3 { far = max(far, abs(was[a] / n - is[a] / max(k, 1))); }
        print("   ", sandbox::stuff.recipes[kind].name, ": ", n, " and ", k, ", their middle moved by ", round(far * 1000.0) / 1000.0, " cells");
        assert(far < 0.6 && abs(k - n) < n / 4 + 10);
    }
    assert(sandbox::stuff.last.faults == 0);
    finger::frames(60);
    assert(sandbox::stuff.last.faults == 0 && finger::s.tick > 50);
    c_close();
}
