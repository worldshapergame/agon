// tests/matter/cloth_test.goose (WS4): cloth and rope. A cloth held at two corners hangs and does not get longer than it may; a rope carries
// a weight; both tear when they are pulled too far. And they come to rest: then they cost nothing, until something hits them.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import world from "../../src/world";
import data from "../../src/data";
import solid from "../../src/solid";
import matter from "../../src/matter";
import std;
import .files;
extern fn c_close() = "gfx_close";

struct Pair { a: i32 = 0, b: i32 = 0 }
struct Thing { name: u8[..40] = "", first: i32 = 0, count: i32 = 0, one: i64 = 0, end: i64 = 0, low: f64 = 0.0, high: f64 = 0.0, longest: f64 = 0.0, mean: f64 = 0.0, torn: i32 = 0, fast: f64 = 0.0 }

fn hold(m: matter::Matter&, born: i32) { m.births[born * 28 + 26] = m.births[born * 28 + 26] | matter::HELD; }
// Threads of what was placed since `from`: read from the rows, so that the test looks at the same threads as the solver.
fn threads(m: const matter::Matter&, t: Thing&, pairs: Pair[>..]&) {
    t.one = pairs.len;
    var who: i32[>..] = [];
    for i in 0..m.ties.len / matter::TIE_SENT { who.push(-1); }
    for i in 0..m.births.len / 28 { let n = m.births[i * 28 + 27]; if n < 0 { who[n & 0x7fffffff] = i as i32; } }
    for i in t.first..t.first + t.count {
        let n = m.births[i * 28 + 27];
        if n >= 0 { continue; }
        for k in 0..12 { let o = if k < 4 || k > 7 { m.ties[(n & 0x7fffffff) as i64 * matter::TIE_SENT + k] } else { 0 };  if o > 0xffff { continue; } if o > 0 && who[o - 1] > i { pairs.push(Pair { a: i, b: who[o - 1] }); } }
    }
    t.end = pairs.len;
}
fn measure(t: Thing&, all: const Pair[:], bits: const matter::Bit[:]) {
    let pairs = all[t.one..t.end];
    t.low = 100.0;  t.high = -100.0;  t.longest = 0.0;  t.mean = 0.0;  t.torn = 0;  t.fast = 0.0;
    for i in t.first..t.first + t.count { let b .= bits[i];  t.low = matter::least(t.low, b.at[1]);  t.high = matter::most(t.high, b.at[1]);  t.fast += (abs(b.speed[0]) + abs(b.speed[1] + 9.81 / 360.0) + abs(b.speed[2])) / t.count; }
    for p in pairs {
        var d2 = 0.0;
        for a in 0..3 { let d = bits[p.a].at[a] - bits[p.b].at[a];  d2 += d * d; }
        let long = sqrt(d2) / 0.03125 - 1.0;                       // stretch, a share of its length
        t.longest = matter::most(t.longest, long);
        t.mean += long / pairs.len;
        if long > 0.6 { t.torn += 1; }                             // no thread that holds is ever that long
    }
}

// The same cloth and rope, once with their particles in another order: every number has to come out the same, to the last bit.
fn hash_after(rows: const data::Row<matter::MaterialRecipe>[:], mixed: bool) -> u64 {
    var m = matter::Matter { .. };
    matter::create(m, 1000);
    matter::materials_take(m, rows);
    let cloth, _ = matter::find(m, "cloth");
    let rope, _ = matter::find(m, "rope");
    matter::ground_box(m, [-2.0, -1.0, -2.0], [4.0, 0.0, 4.0]);
    matter::place_box(m, 0, [0, 8, 0], [10, 1, 10], cloth, 293.0);
    hold(m, 0);
    matter::place_box(m, 0, [24, 4, 4], [1, 16, 1], rope, 293.0);
    if mixed { matter::births_mix(m); }
    var work = matter::Work { .. };
    for t in 0..40 { work = matter::tick_whole(m, t, true); }
    assert(work.faults == 0);
    matter::solver_close(m);
    return work.hash;
}

// A cloth of 75 x 75 cm on two corners, one of 50 x 50 cm that falls to the ground, a rope with 4 kg. All come to rest. Then iron falls on the
// one that hangs. The same again in a world where whoever rests stays in the list: every hash is equal, so sleeping changes nothing.
fn resting_world(m: matter::Matter&, rows: const data::Row<matter::MaterialRecipe>[:], sleeps: bool, all: Thing[>..]&, pairs: Pair[>..]&) {
    matter::create(m, 10000);
    matter::materials_take(m, rows);
    m.sleeps = sleeps;
    let cloth, _ = matter::find(m, "cloth");
    let rope, _ = matter::find(m, "rope");
    let iron, _ = matter::find(m, "iron");
    matter::ground_box(m, [-8.0, -1.0, -8.0], [16.0, 0.0, 16.0]);
    var a = Thing { name: "75 cm, held at two corners" };
    a.count = matter::place_box(m, 0, [0, 56, 0], [24, 1, 24], cloth, 293.0);
    hold(m, 0);  hold(m, 23);
    threads(m, a, pairs);
    all.push(a);
    var b = Thing { name: "50 cm, falls to the ground", first: a.count };
    b.count = matter::place_box(m, 0, [0, 8, 64], [16, 1, 16], cloth, 293.0);
    threads(m, b, pairs);
    all.push(b);
    var c = Thing { name: "rope with 4 kg", first: m.births.len as i32 / 28 };
    c.count = matter::place_box(m, 0, [64, 48, 8], [1, 24, 1], rope, 293.0);
    hold(m, c.first + 23);
    let w = m.births.len / 28;
    matter::place_box(m, 0, [63, 46, 7], [3, 2, 3], iron, 293.0);
    matter::tie_to_rope(m, w + 3 * 2 + 3 + 1, c.first, 1, 0, m.recipes[rope]);
    threads(m, c, pairs);
    all.push(c);
    matter::births_mark(m);
}
fn resting(rows: const data::Row<matter::MaterialRecipe>[:]) {
    var m = matter::Matter { .. };
    var n = matter::Matter { .. };
    var all: Thing[>..] = [];  var pairs: Pair[>..] = [];
    var all2: Thing[>..] = [];  var pairs2: Pair[>..] = [];
    resting_world(m, rows, true, all, pairs);
    resting_world(n, rows, false, all2, pairs2);
    var bits: matter::Bit[>..] = [];
    var words: i32[>..] = [];
    var rest: i64 = -1;  var awake_ms = 0.0;  var asleep_ms = 0.0;  var worst = 0.0;  var other = 0;  var woke = 0;
    let falls: i64 = 420;                      // then the iron comes
    for t: i64 in 0..falls + 90 {
        if t == falls { let iron, _ = matter::find(m, "iron");  matter::place_box(m, 0, [10, 60, 2], [4, 4, 4], iron, 293.0, [0.0, -2.0, 0.0]);  matter::place_box(n, 0, [10, 60, 2], [4, 4, 4], iron, 293.0, [0.0, -2.0, 0.0]); }
        let start = host::now_ms();
        let work = matter::tick_whole(m, t, t % 10 == 9);
        let ms = host::now_ms() - start;
        let same = matter::tick_whole(n, t, t % 10 == 9);
        assert(work.faults == 0);
        if rest < 0 && work.awake == 0 { rest = t; }
        if t >= 60 && t < 120 { awake_ms += ms / 60.0; }
        if t >= falls - 60 && t < falls { asleep_ms += ms / 60.0; }
        if t > falls && work.awake > woke { woke = work.awake; }
        if t % 10 != 9 { continue; }
        if same.hash != work.hash { other += 1; }
        if t >= falls { continue; }
        matter::look(m, bits, words);
        sort(bits) { x, y => x.mark < y.mark };
        for &b in all { measure(b, pairs, bits); }
        worst = matter::most(worst, all[0].longest);
        if t != 29 && t != 59 && t != 119 && t != falls - 1 { continue; }
        print("tick ", t + 1, ": ", work.awake, " of ", work.particles, " awake, ", work.asleep, " asleep");
        for b in all { print("    ", b.name, ": from ", b.low * 100.0, " to ", b.high * 100.0, " cm, longest thread +", b.longest * 100.0, " %, mean ", b.mean * 100.0, " %"); }
    }
    print("everything rests from tick ", rest, " on; ", awake_ms, " ms per tick while it moves, ", asleep_ms, " at rest; the longest thread of the 75 cm cloth on the way +", worst * 100.0, " %; the iron woke ", woke, " particles; hashes that differ from a world without sleep: ", other);
    assert(rest > 0 && rest < 400 && asleep_ms < awake_ms * 0.1 && woke > 500 && other == 0);
    assert(worst < 0.15 && all[0].longest < 0.12 && all[0].torn == 0 && all[1].high < 0.12 && all[1].torn == 0 && all[2].torn == 0 && all[2].low > 1.45);
    matter::solver_close(m);
    matter::solver_close(n);
}

fn main() {
    var rows: data::Row<matter::MaterialRecipe>[>..] = [];
    assert(gfx::init(true) && files::read("assets/base/matter", rows));
    let one = hash_after(rows, false);
    let other = hash_after(rows, true);
    print("the same cloth with its particles in another order: ", one, " and ", other);
    assert(one == other && one != 0);
    var m = matter::Matter { .. };
    matter::create(m, 10000);
    matter::materials_take(m, rows);
    let cloth, _ = matter::find(m, "cloth");
    let rope, _ = matter::find(m, "rope");
    let iron, _ = matter::find(m, "iron");
    matter::ground_box(m, [-8.0, -1.0, -8.0], [16.0, 0.0, 16.0]);
    var all: Thing[>..] = [];
    var pairs: Pair[>..] = [];

    // a cloth of 50 x 50 cm, flat in the air, held at two corners
    var a = Thing { name: "cloth held at two corners", first: 0 };
    a.count = matter::place_box(m, 0, [0, 40, 0], [16, 1, 16], cloth, 293.0);
    hold(m, 0);  hold(m, 15);
    threads(m, a, pairs);
    all.push(a);
    // a rope of 75 cm with a weight of iron at its end: 4 kg, and half a ton
    for i: i64 in 0..2 {
        var b = Thing { name: if i == 0 { "rope with 4 kg" } else { "rope with half a ton" }, first: m.births.len as i32 / 28 };
        b.count = matter::place_box(m, 0, [64 + i * 64, 48, 8], [1, 24, 1], rope, 293.0);
        hold(m, b.first + 23);
        let w = m.births.len / 28;
        let wide: i64 = if i == 0 { 3 } else { 13 };
        let tall: i64 = if i == 0 { 2 } else { 13 };
        let made = matter::place_box(m, 0, [64 + i * 64 - wide / 2, 48 - tall, 8 - wide / 2], [wide as! i32, tall as! i32, wide as! i32], iron, 293.0);
        matter::tie_to_rope(m, w + (wide / 2) * tall * wide + (tall - 1) * wide + wide / 2, b.first, 1, 0, m.recipes[rope]);
        print(b.name, ": ", made * 7870 * 0.0000305, " kg");
        threads(m, b, pairs);
        all.push(b);
        if i == 1 { all.push(Thing { name: "that half a ton", first: w as! i32, count: made, one: pairs.len, end: pairs.len }); }
    }
    // a cloth held all around, and a block of iron, 120 kg, thrown on it at 43 km/h
    var c = Thing { name: "cloth with iron thrown on it", first: m.births.len as i32 / 28 };
    c.count = matter::place_box(m, 0, [0, 40, 96], [16, 1, 16], cloth, 293.0);
    for k: i32 in 0..16 { hold(m, c.first + k);  hold(m, c.first + 15 * 16 + k);  hold(m, c.first + k * 16);  hold(m, c.first + k * 16 + 15); }
    threads(m, c, pairs);
    all.push(c);
    var d = Thing { name: "that iron", first: m.births.len as i32 / 28, one: pairs.len, end: pairs.len };
    d.count = matter::place_box(m, 0, [4, 42, 100], [8, 8, 8], iron, 293.0, [0.0, -12.0, 0.0]);
    all.push(d);
    matter::births_mark(m);

    let start = host::now_ms();
    var bits: matter::Bit[>..] = [];
    var words: i32[>..] = [];
    let ticks: i64 = 240;
    var most_hang = 0.0;  var most_rope = 0.0;  var early = 0;
    for t in 0..ticks {
        let work = matter::tick_whole(m, t, false);
        if work.faults != 0 { print("FAULTS ", work.faults, " in tick ", t); }
        assert(work.faults == 0);
        if t % 10 != 9 { continue; }
        matter::look(m, bits, words);
        sort(bits) { x, y => x.mark < y.mark };
        for &b in all { measure(b, pairs, bits); }
        most_hang = matter::most(most_hang, all[0].longest);
        most_rope = matter::most(most_rope, all[1].longest);
        if t != 9 && t != 29 && t != 59 && t != 119 && t != ticks - 1 { continue; }
        print("tick ", t + 1, ", ", bits.len, " particles, ", work.particles, " in the list, ", (host::now_ms() - start) / (t + 1), " ms per tick");
        for b in all { print("    ", b.name, ": from ", b.low * 100.0, " to ", b.high * 100.0, " cm, longest thread +", b.longest * 100.0, " %, mean ", b.mean * 100.0, " %, torn ", b.torn, " of ", b.end - b.one, ", ", b.fast * 100.0, " cm/s"); }
    }
    print("longest thread in four seconds: cloth +", most_hang * 100.0, " % (it tears at 25), rope +", most_rope * 100.0, " % (at 12)");
    let hang .= all[0];
    assert(hang.torn == 0 && most_hang < 0.1 && hang.high < 1.3 && hang.low < 1.1 && hang.low > 0.4);          // it hangs down from its corners
    assert(all[1].torn == 0 && most_rope < 0.12 && all[1].low > 1.45);                       // the weight hangs where it was
    assert(all[2].torn > 0 && all[3].high < 1.2);                                            // too much: it tears where the weight is tied on, and that lies on the ground
    assert(all[4].torn > 20);                                                                // the iron goes through
    assert(all[5].high < 0.7);
    matter::solver_close(m);
    resting(rows);
    c_close();                                 // or a shader that is still being built in the background is cut off
}
