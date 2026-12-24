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
    let known: u64[9] = [0xdaaffce305af7fde, 0x6f42e061a0194468, 0x9c8010b2ec1b4ed6,
                         0x0521d7a1126faccf, 0x5e0a7a23d2d388b1, 0x2cf9f840f5064355,
                         0x59442edf0f1b7acb, 0x6a3f86dc09050934, 0x714ab7ae81e6c69b];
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
