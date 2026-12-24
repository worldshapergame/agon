// tests/matter/chips_test.goose (WS4): the solver gives the same matter also on a chip that decides otherwise where Vulkan leaves it open.
// Every shader of a tick is rewritten (chips_test.c): a whole number that does not fit into a decimal becomes the neighbour that this computer
// does not take. Until 24 December 2026 that changed all three reference scenes; a phone (Adreno 810) had shown other sums for all three.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import world from "../../src/world";
import data from "../../src/data";
import solid from "../../src/solid";
import matter from "../../src/matter";
import std;
extern fn c_close() = "gfx_close";
extern fn c_other(name: const u8[:], push: u32, out: gfx::Handle&) = "chips_compute";
extern fn c_changed() -> u32 = "chips_changed";

fn other(shader: const u8[:]) -> gfx::Handle {
    var h = gfx::Handle { .. };
    c_other(shader, 16, h);
    return h;
}
fn main() {
    assert(gfx::init(true));
    var m = matter::Matter { .. };
    matter::create(m, 10000);
    let g .= m.gpu;
    for k in 0..4 { var n: u8[>..] = [];  format(n, "matter/begin.comp PASS=", k);  g.begin[k] = other(n); }
    for k in 0..5 { var n: u8[>..] = [];  format(n, "matter/bricks.comp PASS=", k);  g.brick[k] = other(n); }
    for k in 0..7 { var n: u8[>..] = [];  format(n, "matter/change.comp PASS=", k);  g.change[k] = other(n); }
    g.finish = other("matter/end.comp");
    g.step[1] = other("matter/step.comp PASS=0 HEAT=1 SEA=0 EDGE=0");
    g.step[2] = other("matter/step.comp PASS=1 HEAT=0 SEA=0 EDGE=0");
    g.step[3] = other("matter/step.comp PASS=4 HEAT=0 SEA=0 EDGE=0");
    g.step[4] = other("matter/step.comp PASS=2 HEAT=0 SEA=0 EDGE=0");
    g.step[5] = other("matter/step.comp PASS=2 HEAT=1 SEA=0 EDGE=0");
    g.step[6] = other("matter/step.comp PASS=3 HEAT=0 SEA=0 EDGE=0");
    g.step[7] = other("matter/step.comp PASS=3 HEAT=1 SEA=0 EDGE=0");
    g.step[10] = other("matter/step.comp PASS=0 HEAT=1 SEA=0 EDGE=1");
    g.step[11] = other("matter/step.comp PASS=3 HEAT=0 SEA=0 EDGE=1");
    g.step[12] = other("matter/step.comp PASS=3 HEAT=1 SEA=0 EDGE=1");
    g.step[15] = other("matter/step.comp PASS=5 HEAT=0 SEA=0 EDGE=0");
    print(c_changed(), " conversions rewritten");
    assert(c_changed() > 100);                 // else this test tests nothing
    var wrong = 0;
    for scene: i32 in 0..matter::SCENES {
        let work = matter::check_in(m, scene, 40, false);
        let good = work.hash == matter::check_known(scene) && work.faults == 0;
        var text: u8[>..] = [];
        format_uint(text, work.hash, 16, 16, '0');
        print(matter::scene_name(scene), ": ", text, if good { " as known" } else { " NOT the known one" }, ", faults ", work.faults);
        if !good { wrong += 1; }
    }
    matter::solver_close(m);
    assert(wrong == 0);
    c_close();
}
