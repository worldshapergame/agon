// tests/gfx/check_test.goose (WS1): the tests of the page "Check this phone", on whatever graphics chip this computer has.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import gfx.check;
import std;

fn exact() {
    let wrong = gfx::check_exact();
    print("exact: ", wrong, " of 262144 numbers differ");
    assert(wrong == 0);
}

fn formats() {
    var codes: i32[>..] = [];
    gfx::check_formats(codes);
    print("formats, flat and deep: ", codes);
    assert(codes.len == 18);
    for c in codes { assert(c == 0); }
}

fn scene(way: i64, ticks: i32) {               // all ways to calculate it give the same world; way -1: the first one, for comparison
    var s = gfx::CheckScene { .. };
    var old = gfx::CheckOld { .. };
    if way < 0 { gfx::check_old_open(old); } else { gfx::check_scene_open(s); s.way = way; }
    var known = 0;
    var took: gfx::PassTime[>..] = [];
    for tick in 1..ticks + 1 {
        gfx::frame_begin();
        gfx::pass("matter");
        if way < 0 { gfx::check_old_tick(old); } else { gfx::check_scene_tick(s, true); }
        if gfx::check_scene_known(tick as! i32) != 0 {
            let ticket = gfx::read_later(if way < 0 { old.state } else { s.state }, 0, gfx::CHECK_COUNT as u64 * 112);
            var bytes: u8[>..] = [];
            assert(gfx::read(ticket, bytes, true));
            let hash = gfx::check_scene_hash(bytes);
            var text: u8[>..] = [];
            format(text, "tick ", tick, " hash ");
            format_uint(text, hash, 16, 16, '0');
            if hash != gfx::check_scene_known(tick as! i32) { print(text, " WRONG, way ", way); }
            assert(hash == gfx::check_scene_known(tick as! i32));
            known += 1;
        }
        gfx::screen_begin();
        gfx::frame_end();
        took.clear();
        gfx::times(took);
    }
    print(if way < 0 { "the first way" } else { gfx::CHECK_WAY_NAMES[way][..] }, ": ", known, " ticks as known, ms in one tick: ", took);
    assert(known >= 3);
    if way < 0 { gfx::check_old_close(old); } else { gfx::check_scene_close(s); }
}

fn main() {
    assert(gfx::init(true));
    let d = gfx::device_info();
    print(d.name, ", exact: ", gfx::is_exact());
    exact();
    assert(gfx::check_order());
    formats();
    for way in -1..gfx::CHECK_WAYS { scene(way, if way == 0 { 25 } else { 10 }); }
}
