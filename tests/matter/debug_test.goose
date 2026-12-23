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
    var m = matter::Matter { .. };
    matter::create(m, 10000);
    m.gravity = 9.81 / 4.0;
    m.recipes.push(matter::test_recipe("rubber"));
    matter::place_box(m, 0, [0, 64, 0], [4, 8, 8], 0, 293.0, [0.0; 3], true);
    matter::place_box(m, 0, [4, 64, 0], [24, 8, 8], 0, 293.0);
    var bits: matter::Bit[>..] = [];
    var words: i32[>..] = [];
    for t in 0..181 {
        let work = matter::tick_whole(m, t, false);
        if t == 60 || t == 180 {
            matter::look(m, bits, words);
            print("tick ", t);
            for i in 0..28 {               // columns along the beam
                var y = 0.0;  var top = 0.0;  var low = 0.0;  var xy = 0.0;  var jt = 0.0;  var jl = 0.0;  var x = 0.0;  var slope = 0.0;
                for j in 0..8 { for k in 0..8 {
                    let b .= bits[i * 64 + j * 8 + k];
                    y += (b.at[1] * 16.0 - 32.25 - j * 0.5) / 64.0;  x += b.at[0] * 16.0 / 64.0;
                    if j == 7 { top += b.shape[0] / 8.0;  jt += b.volume / 8.0; }
                    if j == 0 { low += b.shape[0] / 8.0;  jl += b.volume / 8.0; }
                    xy += b.shape[3] / 64.0;
                } }
                print("  column ", i, " x ", x, " down ", y, " xx top ", top, " low ", low, " xy ", xy, " J top ", jt, " low ", jl);
            }
        }
    }
    matter::solver_close(m);
}
