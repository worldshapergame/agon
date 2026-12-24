// tests/player/walk (WS8): the body: speeds, jumps at every frame rate, steps, slopes, walls, climbing, tunnels, flying at full speed, and
// never inside of anything. Plan: docs/plans/ws8-player.md. The world is the toy of tests/session/toy: flat ground, balls and turned blocks.
import std;
import vec;
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import ui from "../../src/ui";
import data from "../session/toy/data";
import world from "../session/toy/world";
import solid from "../session/toy/solid";
import matter from "../session/toy/matter";
import logic from "../session/toy/logic";
import session from "../../src/session";
import player from "../../src/player";

var w = world::World { .. };      var next: u32 = 100;      var r = rng { 3 };
var home = core::CellPos { .. };                                        // everything stands around this cell
let FRAME = 1.0 / 60.0;

fn fine(x: f64, y: f64, z: f64) -> core::FinePos {
    fn one(v: f64) -> i64, i16 { let all = floor(v * 16.0 * 32768.0) as! i64;  return all >> 15, (all & 32767) as! i16; }
    let a, sa = one(x);  let b, sb = one(y);  let c, sc = one(z);
    return core::FinePos { cell: core::CellPos { x: home.x + a, y: home.y + b, z: home.z + c }, sub: [sa, sb, sc] };
}
// A block: its middle and half its size in metres, turned around z by so many degrees.
fn slab(x: f64, y: f64, z: f64, hx: f64, hy: f64, hz: f64, turn: f64) {
    let a = turn * 0.008726646259971648;
    fn cells(v: f64) -> i32 { return (v * 16.0 * 65536.0) as! i32; }
    next += 1;
    let e = world::Edit { shape: world::EditShape.Block { half: [cells(hx), cells(hy), cells(hz)], r: 0 }, at: fine(x, y, z), turn: core::Turn { q: [0, 0, (sin(a) * 16384.0) as! i16, (cos(a) * 16384.0) as! i16] }, .. };  world::add(w, core::EditId { id: next }, e);
}
fn ball(x: f64, y: f64, z: f64, size: f64) { next += 1;  let e = world::Edit { shape: world::EditShape.Ball { r: (size * 16.0 * 65536.0) as! i32 }, at: fine(x, y, z), .. };  world::add(w, core::EditId { id: next }, e); }
fn empty() { world::create(w, 0, 1); }
fn stand(x: f64, y: f64, z: f64) -> player::Walker { var b = player::Walker { .. };  player::put(b, fine(x, y, z));  return b; }
fn x_of(b: const player::Walker&) -> f64 { return (b.base.x - home.x) * 0.0625 + b.at.x; }
fn y_of(b: const player::Walker&) -> f64 { return (b.base.y - home.y) * 0.0625 + b.at.y; }
fn z_of(b: const player::Walker&) -> f64 { return (b.base.z - home.z) * 0.0625 + b.at.z; }
// Ahead is along +x in these tests.
let EAST = -1.5707963267948966;
fn go(b: player::Walker&, m: const player::Moves&, wish: player::Wish, seconds: f64, frame: f64) {
    for i in 0..(seconds / frame + 0.5) as! i64 { player::move(b, w, m, wish, EAST, false, frame);  check(b, m, false); }
}
// The balls of the body are never inside of anything, and nothing is ever no number.
var deepest = 0.0;                var deep = 0;
fn check(b: const player::Walker&, m: const player::Moves&, flying: bool) {
    assert(b.at.x == b.at.x && b.at.y == b.at.y && b.at.z == b.at.z && b.speed.x == b.speed.x && b.speed.y == b.speed.y);
    let half = player::radius(m);
    for y in [player::lowest(b, m), player::tall(b, m) - half] {
        let d = player::free(b, w, player::Way { x: b.at.x, y: b.at.y + y, z: b.at.z }) - half;
        if d < deepest { deepest = d; }
        if d < -0.01 { deep += 1; }
    }
}
fn near(a: f64, b: f64, by: f64) -> bool { return abs(a - b) <= by; }
fn must(good: bool, what: const u8[:]) { if !good { print("FAILED: ", what);  exit(1); } }

fn ::main() {
    let m = player::Moves { .. };
    let walks_only = player::Moves { climbs: false, .. };
    let ahead = player::Wish { ahead: 1.0, .. };

    // Speeds on flat ground, and that one stands still.
    empty();
    var b = stand(0.0, 0.5, 0.0);
    go(b, m, player::Wish { .. }, 1.0, FRAME);
    must(b.ground && near(y_of(b), 0.0, 0.003), "lands on the ground");
    for k in 0..3 {
        b = stand(0.0, 0.0, 0.0);
        let wish = player::Wish { ahead: 1.0, run: k == 1, sneak: k == 2, .. };
        go(b, m, wish, 1.0, FRAME);  let from = x_of(b);
        let before = world::asked;
        for i in 0..120 { player::move(b, w, m, wish, EAST, false, FRAME); }
        let each = (world::asked - before) / 120.0;
        let v = (x_of(b) - from) / 2.0;
        print(if k == 0 { "walks " } else if k == 1 { "runs " } else { "sneaks " }, v, " m/s, asks the world for ", each, " distances per frame");
        must(near(v, if k == 0 { 4.0 } else if k == 1 { 8.0 } else { 1.5 }, 0.02) && near(z_of(b), 0.0, 0.001) && near(y_of(b), 0.0, 0.003), "speed");
        go(b, m, player::Wish { .. }, 1.0, FRAME);  let still = x_of(b);
        go(b, m, player::Wish { .. }, 1.0, FRAME);
        must(near(x_of(b), still, 0.0001), "stands still");
    }
    // A jump is equally high at every frame rate, with any gravity.
    for g in [9.81, 1.62, 25.0] {
        for hz in [30.0, 60.0, 90.0, 144.0, 240.0] {
            let moon = player::Moves { gravity: g, .. };
            b = stand(0.0, 0.0, 0.0);
            go(b, moon, player::Wish { .. }, 0.2, 1.0 / hz);
            var top = 0.0;
            player::move(b, w, moon, player::Wish { jump: true, .. }, EAST, false, 1.0 / hz);
            for i in 0..(hz * 4.0) as! i64 { player::move(b, w, moon, player::Wish { .. }, EAST, false, 1.0 / hz);  top = max(top, y_of(b)); }
            must(near(top, 1.2, 0.025) && b.ground, str("jump of ", top, " at ", hz, " Hz, gravity ", g));
        }
    }
    print("jumps 1.2 m high at 30 to 240 Hz with three kinds of gravity");

    // Steps: 50 cm is walked up and down, 75 cm is not. Stairs of 20 cm.
    empty();
    slab(4.0, 0.0, 0.0, 1.0, 0.5, 5.0, 0.0);
    b = stand(0.0, 0.0, 0.0);
    var highest = 0.0;
    for i in 0..150 { go(b, walks_only, ahead, FRAME, FRAME);  highest = max(highest, y_of(b));  must(b.ground, "keeps the ground on a step"); }
    must(near(highest, 0.5, 0.005) && x_of(b) > 6.0 && near(y_of(b), 0.0, 0.003), "over a step of 50 cm");
    empty();
    slab(4.0, 0.0, 0.0, 1.0, 0.75, 5.0, 0.0);
    b = stand(0.0, 0.0, 0.0);
    go(b, walks_only, ahead, 3.0, FRAME);
    must(x_of(b) < 3.0 && y_of(b) < 0.01, "75 cm is too high for a step");
    go(b, walks_only, player::Wish { ahead: 1.0, jump: true, .. }, 0.1, FRAME);
    for i in 0..60 { go(b, walks_only, ahead, FRAME, FRAME);  if b.ground { break; } }
    must(x_of(b) > 3.0 && near(y_of(b), 0.75, 0.003), str("but not for a jump: ", x_of(b), " ", y_of(b)));
    empty();
    for i in 0..20 { slab(3.0 + i * 0.3 + 5.0, i * 0.1, 0.0, 5.0, (i + 1) * 0.1, 2.0, 0.0); }
    b = stand(0.0, 0.0, 0.0);
    go(b, walks_only, ahead, 2.5, FRAME);
    must(near(y_of(b), 4.0 * min((x_of(b) - 3.0) / 6.0 + 0.05, 1.0), 0.25), str("stairs: ", x_of(b), " ", y_of(b)));
    go(b, walks_only, player::Wish { ahead: -1.0, .. }, 3.0, FRAME);
    must(near(y_of(b), 0.0, 0.003), "down the stairs");
    print("steps: 50 cm yes, 75 cm only with a jump, stairs of 20 cm up and down");

    // Slopes: 45 degrees are walked up, and one does not slide down from there. 60 degrees are not, and one slides down.
    for steep in [30.0, 45.0, 60.0] {
        empty();
        slab(10.0 + 2.0 * sin(steep * 0.0174533), -2.0 * cos(steep * 0.0174533), 0.0, 10.0, 2.0, 5.0, steep);      // its upper side goes up from about x = 1.3
        b = stand(-2.0, 0.0, 0.0);
        go(b, walks_only, ahead, 4.0, FRAME);
        let y = y_of(b);
        if steep < 50.0 {
            must(y > 2.0 && b.ground, str("up a slope of ", steep));
            go(b, walks_only, player::Wish { .. }, 0.5, FRAME);  let rest = y_of(b);
            go(b, walks_only, player::Wish { .. }, 1.0, FRAME);
            must(near(y_of(b), rest, 0.002), str("stays on a slope of ", steep));
        } else {
            must(y < 1.0, str("a slope of ", steep, " is too steep: ", y));
            b = stand(10.0, 12.0, 0.0);
            go(b, walks_only, player::Wish { .. }, 6.0, FRAME);
            must(y_of(b) < 0.5, str("slides down: ", x_of(b), " ", y_of(b)));
        }
    }
    print("slopes: 30 and 45 degrees are walked up, 60 is slid down");

    // Walls: one glides along them; with the rule one climbs them and stands on top at the end.
    empty();
    slab(4.0, 0.0, 0.0, 1.0, 5.0, 50.0, 0.0);
    b = stand(0.0, 0.0, 0.0);
    go(b, walks_only, player::Wish { ahead: 0.7, side: 0.7, .. }, 3.0, FRAME);
    must(near(x_of(b), 2.7, 0.01) && z_of(b) > 6.0, str("along a wall: ", x_of(b), " ", z_of(b)));
    b = stand(0.0, 0.0, 0.0);
    var climbed = 0.0;
    for i in 0..360 { go(b, m, ahead, FRAME, FRAME);  if b.climbs { climbed += FRAME; }  if b.ground && y_of(b) > 4.9 { break; } }
    go(b, m, ahead, 0.1, FRAME);
    must(near(y_of(b), 5.0, 0.01) && b.ground && x_of(b) < 5.0, str("on top of the wall: ", x_of(b), " ", y_of(b)));
    print("climbs a wall of 5 m in ", climbed, " s and stands on it");
    must(near(climbed, 2.3, 0.3), "2 m/s, and the last part is a step");

    // A tunnel of 1.4 metres: only sneaking, and one does not stand up in it.
    empty();
    slab(5.0, 2.4, 0.0, 3.0, 1.0, 5.0, 0.0);
    b = stand(0.0, 0.0, 0.0);
    go(b, walks_only, ahead, 2.0, FRAME);
    must(x_of(b) < 2.0, "too low to walk in");
    go(b, walks_only, player::Wish { ahead: 1.0, sneak: true, .. }, 2.0, FRAME);
    must(x_of(b) > 2.5 && b.low, "sneaks in");
    go(b, walks_only, ahead, 1.0, FRAME);
    must(b.low, "cannot stand up in there");
    go(b, walks_only, ahead, 5.0, FRAME);
    must(!b.low && x_of(b) > 8.3, "stands up behind it");
    print("a tunnel of 1.4 m: only sneaking");

    // A roof ends a jump. Falling from high above, and flying at 60 m/s against a wall of 5 cm.
    empty();
    slab(0.0, 3.2, 0.0, 5.0, 1.0, 5.0, 0.0);
    b = stand(0.0, 0.0, 0.0);
    go(b, m, player::Wish { .. }, 0.2, FRAME);
    var top = 0.0;
    go(b, m, player::Wish { jump: true, .. }, FRAME, FRAME);
    for i in 0..60 { go(b, m, player::Wish { .. }, FRAME, FRAME);  top = max(top, y_of(b)); }
    must(near(top, 0.4, 0.02), str("the head stops at the roof: ", top));
    empty();
    slab(0.0, 5.0, 0.0, 5.0, 0.025, 5.0, 0.0);
    b = stand(0.0, 400.0, 0.0);
    go(b, m, player::Wish { .. }, 12.0, 0.1);
    must(near(y_of(b), 5.025, 0.01) && b.ground, str("falls 400 m onto a plate: ", y_of(b)));
    for hz in [10.0, 30.0, 60.0] {
        empty();
        slab(20.0, 5.0, 0.0, 0.025, 20.0, 20.0, 0.0);
        b = stand(0.0, 5.0, 0.0);
        for i in 0..(hz * 3.0) as! i64 { player::move(b, w, m, player::Wish { ahead: 1.0, run: true, .. }, EAST, true, 1.0 / hz);  check(b, m, true); }
        must(near(x_of(b), 19.675, 0.01), str("flies through a wall at ", hz, " Hz: ", x_of(b)));
    }
    b = stand(0.0, 3.0, 0.0);
    for i in 0..120 { player::move(b, w, m, player::Wish { up: -1.0, .. }, EAST, true, FRAME); }
    must(near(y_of(b), 0.0, 0.005), str("flies down to the ground, not into it: ", y_of(b)));
    for i in 0..30 { player::move(b, w, m, player::Wish { .. }, EAST, false, FRAME); }
    must(b.ground && near(y_of(b), 0.0, 0.003), "and stands there");
    print("falls at 80 m/s and flies at 60 m/s without going through 5 cm");

    // At random between 200 bodies; the same far away. Walking, jumping, sneaking, climbing, flying.
    var ends: f64[2] = [0.0; 2];
    var asked: i64 = 0;  var most: i64 = 0;
    for far in 0..2 {
        home = if far == 1 { core::CellPos { x: 1125899906842624, y: 0, z: -1125899906842624 } } else { core::CellPos { .. } };
        r = rng { 9 };
        empty();
        for i in 0..200 {
            let x = rand_flt(r) * 40.0 - 20.0;  let z = rand_flt(r) * 40.0 - 20.0;  let y = rand_flt(r) * rand_flt(r) * 6.0;  let size = 0.2 + rand_flt(r) * 1.5;
            if i % 2 == 0 { ball(x, y, z, size); } else { slab(x, y, z, size, 0.1 + rand_flt(r), size * 0.7, rand_flt(r) * 180.0); }
        }
        b = stand(0.0, 12.0, 0.0);
        var wish = player::Wish { .. };  var yaw = 0.0;  var flying = false;
        deepest = 0.0;  deep = 0;
        for i in 0..30000 {
            if rand_int(r, 40) == 0 { wish = player::Wish { side: rand_flt(r) * 2.0 - 1.0, ahead: rand_flt(r) * 1.5 - 0.5, up: rand_flt(r) * 2.0 - 1.0, run: rand_int(r, 2) == 0, sneak: rand_int(r, 4) == 0, jump: rand_int(r, 3) == 0 };  yaw = rand_flt(r) * 6.28; }
            if rand_int(r, 600) == 0 { flying = !flying; }
            if abs(x_of(b)) > 25.0 || abs(z_of(b)) > 25.0 || y_of(b) > 30.0 { b = stand(0.0, 12.0, 0.0); }
            let before = world::asked;
            player::move(b, w, m, wish, yaw, flying, if i % 100 == 0 { 0.1 } else { FRAME });
            asked += world::asked - before;  most = max(most, world::asked - before);
            check(b, m, flying);
            must(y_of(b) > -0.05, str("below the ground: ", y_of(b), " in frame ", i));
        }
        ends[far] = x_of(b) * 1000.0 + y_of(b) * 100.0 + z_of(b);
        print("30,000 frames at random between 200 bodies: at most ", -deepest * 1000.0, " mm inside of something, more than 10 mm ", deep, " times");
        must(deep == 0, "inside of something");
    }
    print("a frame asks the world for ", asked / 60000.0, " distances, at most ", most, " (10 Hz, flying at 60 m/s)");
    must(ends[0] == ends[1], str("far away it is another walk: ", ends[0], " ", ends[1]));
    print("2^50 cells away: exactly the same walk");
}
