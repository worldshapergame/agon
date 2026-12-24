// tests/matter/hole_test.goose (WS4): somebody digs a ditch into the cliff of the bay (bay.goose), 5 m long and 2.5 m deeper than the
// sea. It has to fill to the sea's level and then stop. The sea does not sink: it gives what the ditch takes, exact to the last unit.
// The ditch begins exactly at the old face of the cliff beside it, as in a world of blocks: nothing invisible may stay there.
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

fn main() {
    assert(gfx::init(true));
    var m = matter::Matter { .. };
    matter::create(m, 10000);
    bay::build(m);
    var bits: matter::Bit[>..] = [];
    let start = host::now_ms();
    let ticks: i64 = 900;
    var before = bay::State { .. };  var last = bay::State { .. };
    var inside: f64 = 0.0;  var high: f64 = 0.0;  var full: i64 = 0;
    let room: f64 = 5.0 * 2.0 * 2.5 * 64.0;    // particles that fill the ditch to the sea's line
    for t: i64 in 0..ticks {
        if t == 60 { matter::ground_box(m, [19.0, -2.5, 2.0], [25.0, 7.0, 4.0], 0, world::EditOp.Remove); }
        let work = matter::tick_whole(m, t, false);
        assert(work.faults == 0);
        if t % 60 != 59 { continue; }
        last = bay::look(m, bits);
        assert(last.mass + last.air == last.gave - last.took);
        inside = 0.0;  high = -2.5;
        for b in bits {
            if b.at[2] < 2.0 || b.at[0] < 20.0 { continue; }
            assert(b.at[0] < 25.01 && b.at[1] > -2.51);                               // it stays in the ditch
            inside += b.mass / 65536.0;
            high = matter::most(high, b.at[1]);
        }
        if t == 59 { before = last; }
        if full == 0 && inside > room * 0.95 { full = t + 1; }
        print("tick ", t + 1, ": in the ditch ", inside as! i64, " particles, highest at ", (high * 100.0) as! i64, " cm, surface of the bay ", (last.level * 1000.0) as! i64, " mm, speed ", (last.speed * 100.0) as! i64, " cm/s, sea gave ", last.gave / 65536, " took ", last.took / 65536);
    }
    print(ticks, " ticks in ", host::now_ms() - start, " ms");
    matter::solver_close(m);
    print("the ditch has room for ", room, " particles below the line; now there are ", inside, "; almost full after ", (full - 60) / 60.0, " s, highest drop ", high, " m, bay ", before.level, " m before, ", last.level, " m now");
    assert(full > 0 && full < 60 + 6 * 60);    // in nature about 4 s
    assert(abs(inside - room) < room * 0.03 && high < 0.25);                          // to the sea's line, 7 cm more or less; no drop half a cell above it
    assert(abs(last.level) < 0.04);            // the bay is back at the sea's line
    assert(abs((last.mass - before.mass) as f64 / 65536.0 - inside) < before.mass / 65536.0 * 0.02);      // what the ditch holds came from the sea; the bay keeps its own, to 2 %: it begins 3 cm above the line and ends 1 cm below
    c_close();                                 // or a shader that is still being built in the background is cut off
}
