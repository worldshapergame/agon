// tools/ws1/parts_test.goose (WS1): what each part of a tick of the solver scene costs. Copy it to tests/gfx/zz_parts_test.goose and run `python3 scripts/test.py --show gfx/zz_parts`.
// Ticks 37 to 60, the ways to add up the cells in turns, so that a busy moment of the computer hits all of them. The numbers of the world at tick 60 are checked too.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import gfx.check;
import std;
struct Part { name: u8[..24], ms: f32[..256] }
var parts: Part[>..] = [];
fn note() {
    var times: gfx::PassTime[>..] = [];
    gfx::times(times);
    for t in times {
        var k: i64 = 0;
        while k < parts.len && parts[k].name != t.name { k += 1; }
        if k == parts.len { parts.push(Part { name: t.name, ms: [] }); }
        parts[k].ms.push(t.ms);
    }
}
fn main() {
    gfx::headless_width = 64;
    gfx::headless_height = 64;
    assert(gfx::init(true));
    var s = gfx::CheckScene { .. };
    gfx::check_scene_open(s);
    var got: u8[>..] = [];
    for t in 0..60 {
        gfx::frame_begin();
        s.way = t % gfx::CHECK_WAYS;
        gfx::check_scene_tick(s, true);
        gfx::screen_begin();                                       // a frame without one tells no times
        let done = gfx::read_later(s.others[2], 0, 4);
        gfx::frame_end();
        got.clear();
        assert(gfx::read(done, got, true));                        // waits until the tick is calculated
        if t >= 36 { note(); }
    }
    for k in 0..parts.len {
        let p = &parts[k];
        p.ms.sort();
        print(p.name, ": least ", p.ms[0], ", half ", p.ms[p.ms.len / 2], ", longest ", p.ms[p.ms.len - 1], " ms (", p.ms.len, ")");
    }
    gfx::frame_begin();
    let a = gfx::check_scene_ask(s);
    gfx::frame_end();
    var bytes: u8[>..] = [];
    assert(gfx::read(a, bytes, true));
    print(if gfx::check_scene_hash(bytes) == gfx::check_scene_known(60) { "tick 60: right" } else { "tick 60: WRONG" });
}
