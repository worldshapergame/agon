// tests/matter/hole_test.goose (WS4): somebody digs a ditch into the cliff of the bay (bay.goose), 10 m long and 2.5 m deeper than the
// sea. It has to fill to the sea's level and then stop. The sea does not sink: it gives what the ditch takes, exact to the last unit.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import world from "../../src/world";
import data from "../../src/data";
import solid from "../../src/solid";
import matter from "../../src/matter";
import bay;
import std;

fn main() {
    assert(gfx::init(true));
    var m = matter::Matter { .. };
    matter::create(m, 10000);
    bay::build(m);
    var bits: matter::Bit[>..] = [];
    let start = host::now_ms();
    let ticks: i64 = 900;
    var before = bay::State { .. };  var last = bay::State { .. };
    var inside: f64 = 0.0;  var level: f64 = 0.0;
    for t: i64 in 0..ticks {
        if t == 60 { matter::ground_box(m, [19.0, -2.5, 2.0], [30.0, 7.0, 4.0], 0, world::EditOp.Remove); }
        let work = matter::tick_whole(m, t, false);
        assert(work.faults == 0);
        if t % 60 != 59 { continue; }
        last = bay::look(m, bits);
        assert(last.mass + last.air == last.gave - last.took);
        var top: f64[20 * 4] = [-2.5; 80];                                            // highest water in every column of the ditch
        inside = 0.0;  level = 0.0;
        for b in bits {
            if b.at[2] < 2.0 || b.at[0] < 20.0 { continue; }
            assert(b.at[0] < 30.01 && b.at[1] > -2.51);                               // it stays in the ditch
            inside += b.mass / 65536.0;
            let c = clamp(((b.at[0] - 20.0) * 2.0) as! i32, 0, 19) * 4 + clamp(((b.at[2] - 2.0) * 2.0) as! i32, 0, 3);
            if b.at[1] > top[c] { top[c] = b.at[1]; }
        }
        for h in top { level += (h + 0.125) / 80.0; }
        if t == 59 { before = last; }
        print("tick ", t + 1, ": in the ditch ", inside as! i64, " particles, surface ", (level * 1000.0) as! i64, " mm, in the bay ", (last.level * 1000.0) as! i64, " mm, speed ", (last.speed * 100.0) as! i64, " cm/s, sea gave ", last.gave / 65536, " took ", last.took / 65536);
    }
    print(ticks, " ticks in ", host::now_ms() - start, " ms");
    matter::solver_close(m);
    let room: f64 = 10.0 * 2.0 * 2.5 * 64.0;   // particles that fill the ditch to the sea's line
    print("the ditch has room for ", room, " particles below the line; now there are ", inside);
    assert(abs(inside - room) < room * 0.06);
    assert(abs(level) < 0.06 && abs(last.level - before.level) < 0.04);               // both at the sea's line
    assert(abs((last.mass - before.mass) as f64 / 65536.0 - inside) < room * 0.05);   // what the ditch holds came from the sea
}
