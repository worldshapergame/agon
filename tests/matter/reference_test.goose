// tests/matter/reference_test.goose (WS4): the reference scenes give the same hashes in every run, with the particles in another
// order, and on every driver: these numbers are the ones from docs/status/ws4.md. If the solver changes on purpose, take the new
// numbers that this test prints.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import world from "../../src/world";
import data from "../../src/data";
import solid from "../../src/solid";
import matter from "../../src/matter";
import std;
extern fn c_close() = "gfx_close";

fn main() {
    assert(gfx::init(true));
    let ticks: i32[3] = [1, 10, 40];
    let known: u64[9] = [0x67a6be429aff05b7, 0x75bef76b81c2075a, 0x431812c8839a51e5,
                         0x1f89354e01d3f52d, 0x4569a4a86ba4469f, 0x64aef7d148180cb8,
                         0x3090f062b29f0d87, 0x775dff5869f36325, 0x876f94700bc02f38];
    var driver: u8[>..] = [];
    gfx::driver(driver);
    print("driver: ", driver);
    var wrong = 0;
    var m = matter::Matter { .. };
    matter::create(m, 10000);
    for scene in 0..matter::SCENES {
        for k in 0..3 {
            let start = host::now_ms();
            let work = matter::check_in(m, scene, ticks[k], false);
            let hash = if work.faults == 0 { work.hash } else { 0 };
            let time = host::now_ms() - start;
            let mixed = if k == 1 { matter::check_in(m, scene, ticks[k], true).hash } else { hash };
            var text: u8[>..] = [];
            format_uint(text, hash, 16, 16, '0');
            let good = hash == known[scene * 3 + k];
            print("scene ", scene, " (", matter::scene_name(scene), ") after ", ticks[k], " ticks: 0x", text, if good { " as known" } else { " NOT the known one" }, if mixed == hash { "" } else { ", and another one when mixed" }, ", ", time / ticks[k], " ms per tick");
            if !good || mixed != hash || hash == 0 { wrong += 1; }
        }
    }
    matter::solver_close(m);
    assert(wrong == 0);
    c_close();                                 // or a shader that is still being built in the background is cut off
}
