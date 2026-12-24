// tests/matter/hop_test.goose (WS4): every solid of the base game falls 6 cm, a block of 25 cm. It hops, each hop is lower than the one before,
// and after two seconds iron and copper lie still, on the ground and not above it. Nothing may gain motion by touching the ground, wherever the ground lies between the cells.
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

let TICKS: i64 = 180;
let NAMES: const u8[:][8] = ["iron", "copper", "rubber", "granite", "glass", "ice", "wood", "ember"];
struct Block {
    name: u8[..16] = "", ground: f64 = 0.0, first: i32 = 0,
    before: f64 = 0.0, now: f64 = 0.0, peak: f64 = 99.0, rises: bool = false, hops: i32 = 0, higher: i32 = 0, gained: f64 = 0.0,
    speed: f64 = 0.0, still: i64 = -1, low: f64 = 0.0, cracked: i32 = 0, part: f64 = 0.0, peaks: f64[..12] = [],
}
fn main() {
    var rows: data::Row<matter::MaterialRecipe>[>..] = [];
    assert(gfx::init(true) && files::read("assets/base/matter", rows));
    var m = matter::Matter { .. };
    matter::create(m, 20000);
    matter::materials_take(m, rows);
    var all: Block[>..] = [];
    // Row 0: all eight on ground that lies on the edge of a cell. Row 1: iron on ground a quarter, a half and three quarters of a cell higher.
    for i: i64 in 0..11 {
        let high: f64 = if i < 8 { 0.0 } else { (i - 7) * 0.015625 };
        var b = Block { ground: high, first: m.births.len as i32 / 28 };
        b.name.append(NAMES[if i < 8 { i } else { 0 }]);
        let x: i64 = i % 8 * 32;  let z: i64 = i / 8 * 32;             // half cells: a metre apart
        matter::ground_box(m, [x / 32.0 - 0.375, high - 1.0, z / 32.0 - 0.375], [x / 32.0 + 0.625, high, z / 32.0 + 0.625]);
        let id, there = matter::find(m, b.name);
        assert(there && matter::place_box(m, 0, [x, 2, z], [8, 8, 8], id, if b.name == "ice" { 250.0 } else { 293.0 }) == 512);
        all.push(b);
    }
    matter::births_mark(m);
    var bits: matter::Bit[>..] = [];
    var words: i32[>..] = [];
    var asleep: i64 = -1;  var sleepers = 0;
    for t in 0..TICKS {
        let work = matter::tick_whole(m, t, false);
        assert(work.faults == 0);
        if asleep < 0 && work.awake == 0 { asleep = t + 1; }
        sleepers = work.asleep;
        matter::look(m, bits, words);
        for &b in all { b.before = b.now;  b.now = 0.0;  b.speed = 0.0;  b.cracked = 0;  b.part = 0.0;  b.low = 99.0; }
        for p in bits {
            let b .= all[p.mark / 512];
            b.now += (p.at[1] - b.ground) / 512.0;
            b.speed += abs(p.speed[1] + 9.81 / 360.0) / 512.0;       // the weight of the next step is in its motion already
            b.low = matter::least(b.low, p.at[1] - b.ground);
            b.part += p.damage / 512.0;
            if p.damage > 0.99 { b.cracked += 1; }
        }
        for &b in all {
            if b.now > b.before + 0.00001 { if t > 0 { b.rises = true; } }
            else if b.rises {                  // it is at its highest
                b.rises = false;
                b.hops += 1;
                if b.peaks.len < 12 { b.peaks.push(b.before * 100.0); }
                if b.before > b.peak + 0.0005 { b.higher += 1;  b.gained = matter::most(b.gained, b.before - b.peak); }
                b.peak = b.before;
            }
            if b.speed > 0.01 { b.still = -1; } else if b.still < 0 { b.still = t + 1; }
        }
    }
    print("middle of the block over the ground in cm, at the top of each hop (it starts at 18.75; lying flat is 12.5):");
    for b in all {
        print("  ", b.name, ", ground ", b.ground * 100.0, " cm: ", b.hops, " hops, ", b.higher, " higher than the one before (most ", b.gained * 100.0, " cm); still from tick ", b.still, ", then at ", b.now * 100.0, " cm, lowest bit ", b.low * 100.0, " cm; cracked ", b.cracked, " of 512, mean damage ", b.part);
        print("      ", b.peaks);
    }
    print("everything asleep from tick ", asleep, "; at the end ", sleepers, " of ", bits.len);
    for b in all {
        assert(b.higher == 0 && b.cracked == 0 && b.part < 0.05);
        assert(b.still > 0 && b.still <= 120);
        // It lies on the ground itself: its lowest bits a quarter of a cell above it (1.5625 cm, half their distance from each other), its middle at 12.5 cm.
        assert(abs(b.low * 100.0 - 1.5625) < 0.05);
        assert(abs(b.now * 100.0 - 12.5) < 0.75);
    }
    matter::solver_close(m);
    c_close();                                 // or a shader that is still being built in the background is cut off
}
