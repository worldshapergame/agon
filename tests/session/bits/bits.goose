// tests/session/bits (WS8): what loose matter there is, bit by bit: for tests that compare a world before and after it was saved.
import std;
import vec;
import core from "../../../src/core";
import gfx from "../../../src/gfx";
import matter from "../../../src/matter";
namespace bits;

// Everything there is: how many bits and how many kg of each material, how high they lie, and a number over every word of every bit
struct Stock { bits: i64 = 0, kinds: i64[64] = [0; 64], kg: f64[64] = [0.0; 64], low: f64 = 1.0e9, high: f64 = -1.0e9, fast: f64 = 0.0, sum: u64 = 0 }
fn stock(m: matter::Matter&) -> Stock {
    var all: matter::Bit[>..] = [];  var words: i32[>..] = [];  var out = Stock { .. };
    gfx::frame_begin();  matter::look(m, all, words);  gfx::frame_end();
    out.bits = all.len;
    for &b in all {
        var side: f64 = 0.03125;
        for _ in b.level { side *= 2.0; }  for _ in -b.level { side *= 0.5; }
        out.kinds[b.recipe] += 1;
        out.kg[b.recipe] += b.mass / 65536.0 * 1000.0 * side * side * side;
        out.low = min(out.low, b.at[1]);  out.high = max(out.high, b.at[1]);
        out.fast = max(out.fast, sqrt(b.speed[0] * b.speed[0] + b.speed[1] * b.speed[1] + b.speed[2] * b.speed[2]));
    }
    // The chip sorts its list from time to time, so the order says nothing: each bit has its own number, and those are added up
    let per = if all.len > 0 { words.len / all.len } else { 0 };
    for i in 0..all.len { var h: u64 = 0xcbf29ce484222325;  for k in 0..per { h = (h ^ (words[i * per + k] as! u32)) * 0x100000001b3; }  out.sum = out.sum + h; }
    return out;
}
fn say(m: const matter::Matter&, tick: i64, what: const u8[:], x: const Stock&) {
    print(what, ": tick ", tick, ", ", x.bits, " bits, from ", x.low, " to ", x.high, " m, the fastest ", x.fast, " m/s");
    for i in 0..64 { if x.kinds[i] > 0 { print("    ", m.recipes[i].name, ": ", x.kinds[i], " bits, ", x.kg[i], " kg"); } }
}
