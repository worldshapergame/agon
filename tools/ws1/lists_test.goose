// tools/ws1/lists_test.goose (WS1): copy it to tests/gfx/zz_lists_test.goose and run `python3 scripts/test.py gfx/zz_lists`: it writes what lies in the
// cells of the solver scene at four moments into build/test/gfx-zz_lists/files. Put them into /tmp/ws1/lists for simcells.py and simfinal.py.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import gfx.check;
import std;
fn main() {
    gfx::headless_width = 64;
    gfx::headless_height = 64;
    assert(gfx::init(true));
    var s = gfx::CheckScene { .. };
    gfx::check_scene_open(s);
    let moments: i64[4] = [1, 40, 90, 180];
    var t = 0;
    for m in 0..4 {
        while t < moments[m] { gfx::frame_begin(); gfx::check_scene_tick(s); gfx::frame_end(); t += 1; }
        gfx::frame_begin();
        let a = gfx::read_later(s.others[2], 0, 32768 * 4);
        let b = gfx::check_scene_ask(s);
        gfx::frame_end();
        var got: u8[>..] = [];
        assert(gfx::read(a, got, true));
        var name: u8[..32] = "";
        format(name, "count-", t, ".bin");
        assert(host::storage_write(name, got));
        got.clear();
        assert(gfx::read(b, got, true));
        name.clear();
        format(name, "state-", t, ".bin");
        assert(host::storage_write(name, got));
    }
}
