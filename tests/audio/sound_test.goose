// tests/audio/sound_test.goose (WS1): which sounds begin, how loud, on which side, and how many. `decide` says it without a loudspeaker.
import vec;
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import data from "../../src/data";
import world from "../../src/world";
import solid from "../../src/solid";
import matter from "../../src/matter";
import logic from "../../src/logic";
import audio from "../../src/audio";
import std;

var a = audio::Mixer { .. };
var orders: audio::Order[>..] = [];
let ANCHOR = core::CellPos { x: 40000000000, y: 7, z: -40000000000 };        // far out: places are exact there too
fn at(x: f32, y: f32, z: f32) -> core::CellPos { return core::cell_of(float3 { x, y, z }, ANCHOR).cell; }
fn ear(forward: float3) -> core::View { return core::View { anchor: ANCHOR, position: float3 { 0.0, 0.0, 0.0 }, forward: forward, .. }; }
let AHEAD = float3 { 0.0, 0.0, -1.0 };
fn decide(forward: float3 = AHEAD, dt: f32 = 0.016) { let view = ear(forward); orders.clear(); audio::decide(a, view, dt, orders); }
fn near(x: f32, y: f32, share: f32 = 0.01) -> bool { return abs(x - y) <= share * max(abs(x), abs(y)) + 0.001; }
fn one(x: f32, y: f32, z: f32, volume: f32 = 1.0) -> audio::Voice {            // a chime there, alone
    audio::play(a, "chime", at(x, y, z), volume);
    decide();
    assert(orders.len == 1 && orders[0].kind == audio::BEGIN);
    let v = orders[0].voice;
    decide(AHEAD, 100.0);                                                       // until it has ended
    assert(orders.len == 0 && a.playing.len == 0);
    return v;
}

fn main() {
    let d = data::Store { .. };
    audio::reload(a, d);

    // Without a place: in the middle, and never quite the same twice
    audio::touch(a, "tap");
    audio::touch(a, "no such sound");
    audio::play(a, "", at(0.0, 0.0, 0.0));
    decide();
    assert(orders.len == 1 && orders[0].voice.side == 0.0 && orders[0].voice.wait == 0.0 && near(orders[0].voice.loud, 0.3));
    let first = orders[0].voice.pitch;
    audio::touch(a, "tap", 0.5, 2.0, 0.25);
    decide();
    assert(near(orders[0].voice.loud, 0.15) && orders[0].voice.wait == 0.25 && orders[0].voice.pitch > 1.9 * first && orders[0].voice.pitch < 2.2 * first && orders[0].voice.pitch != 2.0 * first);

    // Places
    let here = one(0.0, 0.0, 0.0);
    let right = one(10.0, 0.0, 0.0);
    let left = one(-10.0, 0.0, 0.0);
    let ahead = one(0.0, 0.0, -10.0);
    let behind = one(0.0, 0.0, 10.0);
    print("here ", here.loud, ", 10 m to the right: loud ", right.loud, ", side ", right.side, ", dull from ", right.low_pass, " Hz, after ", right.wait, " s; behind from ", behind.low_pass, " Hz");
    assert(near(here.loud, 0.2) && here.side == 0.0 && here.wait < 0.001);
    assert(near(one(0.0, 4.0, 0.0).loud, 0.1, 0.02));                           // `reach`: half as loud
    assert(right.side > 0.7 && right.side < 0.86 && near(right.side, -left.side, 0.03) && abs(ahead.side) < 0.01 && abs(behind.side) < 0.01);
    assert(near(right.wait, 10.0 / 343.0, 0.02) && near(right.loud, left.loud, 0.02));
    assert(behind.low_pass < 0.7 * ahead.low_pass && one(0.0, 0.0, -300.0).low_pass < 3500.0);
    assert(one(0.0, 0.0, -900.0, 50.0).wait == 1.0);

    // Too far to be heard: nothing is ordered
    audio::play(a, "chime", at(0.0, 0.0, -9000.0));
    decide();
    assert(orders.len == 0 && a.playing.len == 0);

    // Many close together are one, with the strength of all
    for i in 0..100 { audio::play(a, "chime", at(i * 0.002, 0.0, -20.0), 0.1); }
    decide();
    assert(orders.len == 1);
    let together = orders[0].voice.loud;
    decide(AHEAD, 100.0);
    assert(near(together, one(0.0, 0.0, -20.0).loud, 0.03));

    // Many at many places: the eight loudest, and the loudest one first
    for i in 0..60 { audio::play(a, "chime", at(0.0, 0.0, -3.0 * (60 - i))); }
    decide();
    assert(orders.len == 8);
    let loudest = orders[0].voice.loud;
    let eighth = orders[7].voice.loud;
    for i in 1..8 { assert(orders[i].voice.loud < orders[i - 1].voice.loud && orders[i].voice.id != orders[i - 1].voice.id); }
    decide(AHEAD, 100.0);
    assert(near(loudest, one(0.0, 0.0, -3.0).loud) && near(eighth, one(0.0, 0.0, -24.0).loud));

    // Who turns around hears it move. Who stands still orders nothing
    audio::play(a, "chime", at(10.0, 0.0, 0.0));
    decide();
    let id = orders[0].voice.id;
    decide();
    assert(orders.len == 0 && id != 0);
    decide(float3 { 0.0, 0.0, 1.0 });
    assert(orders.len == 1 && orders[0].kind == audio::CHANGE && orders[0].voice.id == id && orders[0].voice.side < -0.7);

    // Another world: it ends. The tap on the button that led there does not
    audio::play(a, "chime", at(1.0, 0.0, 0.0));
    audio::hush(a);
    audio::touch(a, "tap");
    decide();
    assert(orders.len == 2 && orders[0].kind == audio::CHANGE && orders[0].voice.loud == 0.0 && orders[1].kind == audio::BEGIN && orders[1].voice.loud > 0.1);
    decide(AHEAD, 100.0);

    // The slider "Effects" is for what has a place
    a.effects = 0.5;
    assert(near(one(0.0, 0.0, 0.0).loud, 0.05));
    a.effects = 0.0;
    audio::play(a, "chime", at(0.0, 0.0, 0.0));
    audio::touch(a, "chime");
    decide();
    assert(orders.len == 1 && near(orders[0].voice.loud, 0.2));

    // Without a window nobody hears anything, and nothing waits
    let view = ear(AHEAD);
    for i in 0..1000 { audio::play(a, "chime", at(0.0, 0.0, 0.0)); audio::frame(a, view, [], [], 0.016); }
}
