// tests/matter/state_test.goose (WS4): matter is written as bytes and read again in a fresh solver. From there on both go on, and every tick
// must be equal. While everything moves, while a part of it sleeps, with the sea, and with a cloth. And bytes that are cut off or changed are refused.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import world from "../../src/world";
import data from "../../src/data";
import solid from "../../src/solid";
import matter from "../../src/matter";
import std;
import .bay;
extern fn c_close() = "gfx_close";

// One tick as the game does it, with two sensors. Returns what `late` said: answers of sensors and events, as one number.
fn go(m: matter::Matter&, w: const world::World&, tick: i64) -> u64 {
    let acts = matter::Acts { .. };
    var late = matter::Late { .. };
    let senses: matter::Sense[2] = [matter::Sense { id: 1, at: core::FinePos { cell: core::CellPos { x: 3, y: 2, z: 3 } }, what: matter::Sensing.Heat, reach: 2 * 65536 },
        matter::Sense { id: 2, at: core::FinePos { cell: core::CellPos { x: 3, y: 2, z: 3 } }, what: matter::Sensing.Fill, reach: 2 * 65536 }];
    gfx::frame_begin();
    while !matter::late(m, tick, late) { gfx::flush(); }
    matter::step(m, w, tick, acts, senses, 10000);
    gfx::frame_end();
    var h: u64 = late.events.len as! u64;
    for r in late.readings { h = (h ^ (r.id as u64 << 32 | r.value as! u32)) * 1099511628211;  heard += 1; }
    for e in late.events { match e { Hit x => { h = (h ^ (x.at.x * 31 + x.at.y * 7 + x.force as! i64) as! u64) * 1099511628211;  heard += 1; }, _ => { heard += 1; } } }
    return h;
}
var heard = 0;                                 // answers and events in all
fn hash_of(m: matter::Matter&, tick: i64) -> u64 { loop { let h, ok = matter::hash(m, tick);  if ok { return h; } } return 0; }
// Runs `before` ticks, saves, runs on in the old one and in a new one, and compares.
fn both(m: matter::Matter&, name: const u8[:], before: i64, after: i64, at_once: bool) -> i64 {
    let w = world::World { .. };
    for t in 0..before { go(m, w, t); }
    heard = 0;
    var bytes: u8[>..] = [];
    var asked = 0;
    var old: u64[>..] = [];  var said: u64[>..] = [];
    var t = before;
    // The save is asked for after the last tick. The game goes on meanwhile, or it asks again and again in the same frame.
    while !matter::write(m, bytes) { asked += 1;  if !at_once { said.push(go(m, w, t));  old.push(hash_of(m, t));  t += 1; } }
    while t < before + after { said.push(go(m, w, t));  old.push(hash_of(m, t));  t += 1; }
    let there = m.last;
    var n = matter::Matter { .. };
    let start = host::now_ms();
    assert(matter::read(n, bytes));
    let read_in = host::now_ms() - start;
    let sleeping = n.last.asleep;
    var equal = 0;
    for i in 0..after {
        let says = go(n, w, before + i);
        let h = hash_of(n, before + i);
        if h == old[i] && h != 0 && says == said[i] { equal += 1; } else if equal == i { print("    tick ", before + i, " is the first that differs: ", h, " instead of ", old[i], "; said ", says, " instead of ", said[i]); }
    }
    print(name, ": saved after tick ", before - 1, ", ", bytes.len, " bytes for ", there.particles, " particles, ", sleeping, " of them asleep a little before; asked ", asked + 1, " times; read in ", read_in, " ms; ", equal, " of ", after, " ticks after it equal, also what sensors and events said (", heard, "); now awake ", there.awake, " and ", n.last.awake, ", asleep ", there.asleep, " and ", n.last.asleep);
    let gave, took = matter::sea_account(m, 3);
    let gave2, took2 = matter::sea_account(n, 3);
    assert(m.fault == 0 && n.fault == 0 && equal == after && there.particles == n.last.particles && gave == gave2 && took == took2);
    for l: i32 in -6..4 { assert(matter::air_mass(m, l) == matter::air_mass(n, l)); }
    // Damaged: always no, and what was there stays.
    var hurt = 0;
    if at_once {
        for k in 0..40 {
            var other = copy(bytes);
            if k % 2 == 0 { other[(k * 7919 + 13) * 911 % other.len] ^= 1 << (k % 8) as! u8; } else { let to = bytes.len * k / 41;  while other.len > to { other.pop(); } }
            if !matter::read(n, other) { hurt += 1; }
        }
        go(n, w, before + after);  go(m, w, before + after);
        print("    damaged or cut off: ", hurt, " of 40 refused, and the matter that was there goes on as before");
        assert(hurt == 40 && hash_of(n, before + after) == hash_of(m, before + after));
    }
    matter::solver_close(n);
    return bytes.len;
}
fn main() {
    assert(gfx::init(true));
    // A world without matter: the answer is there at once
    var none = matter::Matter { .. };
    let w = world::World { .. };
    go(none, w, 0);
    let h, ok = matter::hash(none, 0);
    var bytes: u8[>..] = [];
    assert(ok && h == 0 && matter::write(none, bytes) && matter::read(none, bytes));
    print("no matter: hash 0 and there, ", bytes.len, " bytes");
    for k: i32 in 0..4 {
        var m = matter::Matter { .. };
        matter::create(m, 10000);
        if k < 3 { matter::scene_build(m, k); } else { bay::build(m);  m.rules.sea_waves = 0.6; }
        both(m, if k == 0 { "water, rubber and sand" } else if k == 1 { "fire, steam and a breaking beam" } else if k == 2 { "cells of three sizes" } else { "the bay with waves" }, 30, if k < 2 { 40 } else { 30 }, k == 0);
        matter::solver_close(m);
    }
    // A part of it sleeps: a stone and sand that lie still for two seconds, then a stone falls beside them
    var m = matter::Matter { .. };
    matter::create(m, 10000);
    for name in ["water", "stone", "sand"] { m.recipes.push(matter::test_recipe(name)); }
    matter::ground_box(m, [-4.0, -1.0, -4.0], [8.0, 0.0, 8.0]);
    matter::place_box(m, 0, [0, 0, 0], [8, 6, 8], 1, 293.0);
    matter::place_box(m, 0, [40, 0, 0], [8, 4, 8], 1, 293.0);
    matter::place_box(m, 0, [40, 60, 40], [4, 4, 4], 1, 293.0);
    both(m, "stones, most of them asleep", 120, 40, false);
    matter::solver_close(m);
    // A cloth that swings at one corner: its threads are part of the state
    var c = matter::Matter { .. };
    matter::create(c, 10000);
    c.recipes.push(matter::MaterialRecipe { name: "cloth", rest_density: 500.0, shear_modulus: 1.0e6, bulk_modulus: 1.0e7, stretch_limit: 0.25, melt_start: 6000.0, melt_end: 6100.0, boil_start: 9000.0, boil_end: 9000.0 });
    matter::ground_box(c, [-4.0, -1.0, -4.0], [8.0, 0.0, 8.0]);
    matter::place_box(c, 0, [0, 20, 0], [12, 1, 12], 0, 293.0);
    c.births[26] = c.births[26] | matter::HELD;
    both(c, "a cloth held at one corner", 30, 40, false);
    assert(c.ties_sent == 144);
    matter::solver_close(c);
    // A cloth that lies on the ground and sleeps when it is saved. An iron that was thrown up at the start comes down on it afterwards and wakes it
    var d = matter::Matter { .. };
    matter::create(d, 10000);
    d.recipes.push(matter::MaterialRecipe { name: "cloth", rest_density: 500.0, shear_modulus: 1.0e6, bulk_modulus: 1.0e7, stretch_limit: 0.25, melt_start: 6000.0, melt_end: 6100.0, boil_start: 9000.0, boil_end: 9000.0 });
    d.recipes.push(matter::test_recipe("stone"));
    matter::ground_box(d, [-4.0, -1.0, -4.0], [8.0, 0.0, 8.0]);
    matter::place_box(d, 0, [0, 1, 0], [12, 1, 12], 0, 293.0);
    matter::place_box(d, 0, [4, 36, 4], [4, 4, 4], 1, 293.0, [0.0, 10.0, 0.0]);
    both(d, "a cloth that sleeps", 120, 40, false);
    matter::solver_close(d);
    c_close();
}
