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
    let known: u64[9] = [0x0bcf92816e3db143, 0xf17a3fd93256127e, 0x22ca4bc3c30f0e8f,
        0xd93588abd8336fa3, 0x9cbe2e7852b50a7c, 0xd33beb191f8e0587,
        0x5c96783c79ac2bf7, 0x6278328d9d737b61, 0xf9823cdd817ac093];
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
