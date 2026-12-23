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

fn main() {
    assert(gfx::init(true));
    let ticks: i32[3] = [1, 10, 40];
    let known: u64[9] = [0x1e6917a99148646d, 0x3813827683bdc77a, 0xaecb63e8768caf10,
        0x5ecc321025c8fa52, 0x4f1f1cc73078a8e6, 0x504d3461f94171bc,
        0xa3353c5b08c88560, 0x270aff773b88440c, 0x66c5cd5a82febe25];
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
}
