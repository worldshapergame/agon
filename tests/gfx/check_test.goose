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

fn scene() {
    var s = gfx::CheckScene { .. };
    gfx::check_scene_open(s);
    var known = 0;
    let start = host::now_ms();
    while s.tick < 10 {
        gfx::frame_begin();
        gfx::check_scene_tick(s);
        if gfx::check_scene_known(s.tick) != 0 {
            let ticket = gfx::check_scene_ask(s);
            var bytes: u8[>..] = [];
            assert(gfx::read(ticket, bytes, true));
            let hash = gfx::check_scene_hash(bytes);
            var text: u8[>..] = [];
            format(text, "tick ", s.tick, " hash ");
            format_uint(text, hash, 16, 16, '0');
            print(text, " after ", host::now_ms() - start, " ms");
            assert(hash == gfx::check_scene_known(s.tick));
            known += 1;
        }
        gfx::frame_end();
    }
    assert(known == 3);
    gfx::check_scene_close(s);
}

fn main() {
    assert(gfx::init(true));
    let d = gfx::device_info();
    print(d.name, ", exact: ", gfx::is_exact());
    exact();
    assert(gfx::check_order());
    formats();
    scene();
}
