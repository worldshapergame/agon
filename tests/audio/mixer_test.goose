// tests/audio/mixer_test.goose (WS1): does Goose lay out a voice as C does? Everything else about the mixer is heard over its
// samples in mixer_test.c: pitch, time, sides, waiting, the limit, damaged records, speed, two threads.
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

extern fn c_shape(voice: const u8[:], bytes: i32) -> bool = "mixer_shape";
extern fn c_listen() = "mixer_listen";

fn main() {
    let one: audio::Voice[1] = [audio::Voice {
        id: 1, wave: 2, colour: 3, ring: 4, noise: 5.0, pitch: 6.0, glide: 7.0, attack: 8.0, hold: 9.0, decay: 10.0,
        low_pass: 11.0, sharp: 12.0, loud: 13.0, side: 14.0, wait: 15.0, file: 16
    }];
    assert(bytes_of(one).len == 64);
    assert(c_shape(bytes_of(one), 64));
    let endless = audio::Voice { hold: -1.0 };
    assert(audio::order(audio::BEGIN, endless));
    assert(audio::order(audio::END_ALL, endless));
    c_listen();
}
