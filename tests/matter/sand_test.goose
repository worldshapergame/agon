// tests/matter/sand_test.goose (WS4): sand in the open. A cube and a tower of sand fall apart into heaps. A heap must come to rest by itself, be about as
// wide as a cone with the slope of its friction angle (34 degrees), and then cost nothing.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import world from "../../src/world";
import data from "../../src/data";
import solid from "../../src/solid";
import matter from "../../src/matter";
import std;
extern fn c_close() = "gfx_close";

struct Heap { count: f64 = 0.0, wide: f64 = 0.0, far: f64 = 0.0, top: f64 = 0.0, middle: f64 = 0.0, speed: f64 = 0.0 }

fn main() {
    assert(gfx::init(true));
    var m = matter::Matter { .. };
    matter::create(m, 100000);
    matter::ground_box(m, [-8.0, -1.0, -8.0], [8.0, 0.0, 8.0]);
    m.recipes.push(matter::test_recipe("sand"));
    let names: u8[..8][2] = ["cube", "tower"];
    matter::place_box(m, 0, [-71, 0, -7], [14, 14, 14], 0, 293.0);                    // 44 cm high, its middle at x = -2 m
    matter::place_box(m, 0, [60, 0, -4], [8, 24, 8], 0, 293.0);                       // 75 cm high on 25 x 25 cm, x = 2 m
    var bits: matter::Bit[>..] = [];
    var words: i32[>..] = [];
    var all: Heap[2] = [Heap { .. }; 2];
    var rest = -1;
    let start = host::now_ms();
    for t in 0..660 {
        let work = matter::tick_whole(m, t, false);
        assert(work.faults == 0 && work.particles == 2744 + 1536);
        if work.awake > 0 { rest = -1; } else if rest < 0 { rest = t; }
        if t != 60 && t != 180 && t != 300 && t != 420 && t != 659 { continue; }
        matter::look(m, bits, words);
        for h in 0..2 {
            let x = if h == 0 { -2.0 } else { 2.0 };
            var one = Heap { .. };
            for b in bits {
                if b.at[0] * x < 0.0 { continue; }
                let r2 = (b.at[0] - x) * (b.at[0] - x) + b.at[2] * b.at[2];
                one.count += 1.0;  one.wide += r2;  one.middle += b.at[1];
                one.far = matter::most(one.far, sqrt(r2));  one.top = matter::most(one.top, b.at[1]);
                one.speed += sqrt(b.speed[0] * b.speed[0] + b.speed[2] * b.speed[2]);
            }
            one.wide = sqrt(one.wide / one.count);  one.middle = one.middle / one.count;  one.speed = one.speed / one.count;
            all[h] = one;
            print("tick ", t, ", ", names[h], ": width ", one.wide * 1000.0, " mm (root of the mean square), farthest grain ", one.far * 1000.0, " mm, top ", one.top * 1000.0, " mm, mean height ", one.middle * 1000.0, " mm, creeps ", one.speed * 1000.0, " mm/s; awake ", work.awake, " of ", work.particles);
        }
    }
    print("660 ticks in ", host::now_ms() - start, " ms; everything rests from tick ", rest, " on");
    matter::solver_close(m);
    for h in 0..2 {
        // Volume of a cone: pi / 3 x r^3 x slope. The root of the mean square distance from its middle is r x root of 0.3.
        let volume = all[h].count * 0.03125 * 0.03125 * 0.03125;
        let right = pow(volume * 3.0 / (3.14159265 * 0.6745085), 1.0 / 3.0) * 0.5477226;
        print(names[h], ": width ", all[h].wide * 1000.0, " mm; a cone with a slope of 34 degrees: ", right * 1000.0, " mm");
        assert(all[h].wide > right * 0.8 && all[h].wide < right * 1.35);
        assert(all[h].speed == 0.0 && all[h].top > 0.12);
    }
    assert(rest > 0 && rest < 600);            // it once crept on for ever, at 1 to 6 cm/s
    c_close();                                 // or a shader that is still being built in the background is cut off
}
