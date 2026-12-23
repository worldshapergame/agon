// tests/matter/sea_test.goose (WS4): a bay on the endless sea (bay.goose). It is still, then a swell of 1.2 m runs in for seven seconds,
// then it calms down again. Waves have to run up the beach, throw water up the cliff and run back; afterwards the bay has to hold
// the water it began with, at the level it began with. And in every look the sum has to be right to the last unit: what is
// here = what the sea gave - what it took back.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import world from "../../src/world";
import data from "../../src/data";
import solid from "../../src/solid";
import matter from "../../src/matter";
import bay;
import std;

fn show(t: i64, s: const bay::State&, work: const matter::Work&) {
    print("tick ", t, ": ", s.count, " particles, surface ", (s.level * 1000.0) as! i64, " mm, uneven ", (s.uneven * 1000.0) as! i64, " mm, speed ", (s.speed * 100.0) as! i64, " cm/s, on the beach ", (s.land * 1000.0) as! i64, " l up to x ", (s.shore * 100.0) as! i64, " cm, cliff up to ", (s.high * 100.0) as! i64, " cm, sea gave ", s.gave / 65536, " took ", s.took / 65536, ", off by ", s.mass + s.air - s.gave + s.took, " units, images ", work.images, " bricks ", work.bricks);
}
fn main() {
    assert(gfx::init(true));
    var m = matter::Matter { .. };
    matter::create(m, 10000);
    bay::build(m);
    m.rules.sea_wave_length = 20.0;
    var bits: matter::Bit[>..] = [];
    let start = host::now_ms();
    var still: bay::State = bay::State { .. };
    var most_land: f64 = 0.0;  var most_shore: f64 = 0.0;  var most_high: f64 = 0.0;  var least_shore: f64 = 100.0;
    for t: i64 in 0..840 {
        if t == 60 { m.rules.sea_waves = 1.2; }
        if t == 480 { m.rules.sea_waves = 0.0; }
        let work = matter::tick_whole(m, t, false);
        assert(work.faults == 0);
        if t % 12 != 11 { continue; }
        let s = bay::look(m, bits);
        assert(s.mass + s.air == s.gave - s.took);                                    // no water is lost, and none appears
        if t % 60 == 59 { show(t + 1, s, work); }
        if t == 59 { still = s; }
        if t > 200 && t < 480 {
            most_land = matter::most(most_land, s.land);  most_shore = matter::most(most_shore, s.shore);  most_high = matter::most(most_high, s.high);
            least_shore = matter::least(least_shore, s.shore);
        }
        if t == 839 {
            print("waves ran up to x = ", most_shore, " m and back to ", least_shore, " m, at most ", most_land * 1000.0, " l on the beach, drops at the cliff up to ", most_high, " m");
            print("before ", still.mass / 65536, " particles of water at ", still.level * 100.0, " cm, now ", s.mass / 65536, " at ", s.level * 100.0, " cm");
        }
    }
    print("840 ticks in ", host::now_ms() - start, " ms");
    matter::solver_close(m);
}
