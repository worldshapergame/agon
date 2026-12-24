// tests/matter/sea_test.goose (WS4): a bay on the endless sea (bay.goose). It is still, then a swell of 1.2 m runs in for nine
// seconds, then it calms down again. Waves have to run up the beach, throw water up the cliff and run back; afterwards the bay has to
// hold the water it began with, at the level it began with. And in every look the sum has to be right to the last unit: what is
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
extern fn c_close() = "gfx_close";

fn show(t: i64, s: const bay::State&, work: const matter::Work&, ms: f64) {
    print("tick ", t, ": ", s.count, " particles, surface ", (s.level * 1000.0) as! i64, " mm, uneven ", (s.uneven * 1000.0) as! i64, " mm, speed ", (s.speed * 100.0) as! i64, " cm/s, on the beach ", (s.land * 1000.0) as! i64, " l up to x ", (s.shore * 100.0) as! i64, " cm, cliff up to ", (s.high * 100.0) as! i64, " cm, sea gave ", s.gave / 65536, " took ", s.took / 65536, ", off by ", s.mass + s.air - s.gave + s.took, " units; awake ", work.awake, ", held ", work.held, ", asleep ", work.asleep, ", ", ms, " ms per tick");
}
// How far waves run up a smooth beach is known: Hunt (1959) measured height x slope / root of (height / length) above the still line. This swell is 1.2 m high and
// 20 m long and the beach rises 1 m in 5, so 1.2 x 0.2 / root of (1.2 / 20) = 0.98 m higher, and 4.9 m farther along the sand than the still line at 28 m.
let REAL: f64 = 33.0;
fn main() {
    assert(gfx::init(true));
    var m = matter::Matter { .. };
    matter::create(m, 10000);
    bay::build(m);
    m.rules.sea_wave_length = 20.0;
    var bits: matter::Bit[>..] = [];
    let start = host::now_ms();
    let storm: i64 = 60;  let calm: i64 = 600;  let ticks: i64 = 1536;
    var still = bay::State { .. };  var last = bay::State { .. };
    var slept: f64 = 0.0;
    var ms: f64 = 0.0;  var skipped: f64 = 0.0;
    var land: f64 = 0.0;  var shore: f64 = 0.0;  var high: f64 = 0.0;  var back: f64 = 100.0;
    for t: i64 in 0..ticks {
        if t == storm { m.rules.sea_waves = 1.2; }
        if t == calm { m.rules.sea_waves = 0.0; }
        let began = host::now_ms();
        let work = matter::tick_whole(m, t, false);
        ms += (host::now_ms() - began) / 60.0;
        if t >= storm && t < calm { skipped += work.asleep as f64 / work.particles / (calm - storm); }
        assert(work.faults == 0);
        slept = work.asleep as f64 / work.particles;
        if t % 12 != 11 { continue; }
        last = bay::look(m, bits);
        assert(last.mass + last.air == last.gave - last.took);                        // no water is lost, and none appears
        if t % 60 == 59 { show(t + 1, last, work, ms);  ms = 0.0; }
        if t == storm - 1 { still = last; }
        if t > storm && t < calm + 480 {       // the last wave that the storm sent in needs six seconds to the beach: it arrives at tick 960
            land = matter::most(land, last.land);  high = matter::most(high, last.high);
            shore = matter::most(shore, last.shore);
        }
        if t > calm + 480 { back = matter::least(back, last.shore); }
    }
    print("waves ran up to x = ", shore, " m and back to ", back, " m, at most ", land * 1000.0, " l on the beach, drops at the cliff up to ", high, " m");
    print("before ", still.mass / 65536, " particles of water at ", still.level * 100.0, " cm, now ", last.mass / 65536, " at ", last.level * 100.0, " cm");
    print("in the storm ", skipped * 100.0, " % of the particles sleep");
    print(ticks, " ticks in ", host::now_ms() - start, " ms");
    // The drops at the ground lie evenly again. For a long time nearly all of the lowest half metre lay squashed in its lowest 12 cm once deep water had moved
    var low = 0;  var deep = 0;
    for b in bits { if b.at[0] > 10.0 && b.at[0] < 18.0 && b.at[2] > 2.0 && b.at[1] < -3.5 { deep += 1;  if b.at[1] < -3.875 { low += 1; } } }
    print("of ", deep, " drops in the lowest 50 cm of the deep water ", low, " lie in the lowest 12 cm");
    matter::solver_close(m);
    assert(abs(still.level) < 0.03 && still.uneven < 0.05 && still.speed < 0.08);     // the still sea is flat, at its line, and rests
    // The real figure is 33 m (REAL, above). The limit was 29.8 until 2026-12-24; that held only because water that ran uphill was braked by a friction that does not
    // exist, and because the test stopped looking before the last wave came. Now the bed is sand of 1 mm (Manning and Strickler), and the owner decided on
    // 2026-12-24: nature wins over the old number, waves may reach 34 m, and the swell stays 1.2 m high. The limits did not move: a third of the way off at most.
    print("nature: x = ", REAL, " m; here ", shore, " m, so ", (shore - REAL) * 100.0, " cm farther along the sand, ", (shore - REAL) * 20.0, " cm higher");
    assert(shore > 31.5 && shore < 34.7 && land > 1.0 && back < 29.0);
    assert(last.land < 0.05);                                                         // no water stays lying on dry land: at most three drops of 16 l at its edge (right: none)
    assert(high > 0.8);                                                               // the swell is 0.6 m high above the line: it splashes higher
    assert(abs(last.level) < 0.025);                                                  // the level is at the sea's line
    assert(abs((last.mass - still.mass) as f64) < still.mass * 0.015);                // and so is the amount
    assert(deep > 400 && low * 2 < deep);
    assert(slept > 0.9);                                                              // and the bay sleeps again
    c_close();                                 // or a shader that is still being built in the background is cut off
}
