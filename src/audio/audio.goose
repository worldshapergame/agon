// src/audio/audio.goose (WS1): decides what sounds. The mixer thread in native/audio/ makes the samples.
// Contract: docs/ARCHITECTURE.md §8.2, §10.6.
import core;
import data;
import matter;
import logic;
namespace audio;

// One sound, the same 64 bytes as `Voice` in native/abi.h. The mixer brings every number into its limits.
struct Voice {
    id: u32 = 0,                                                 // to change or end it later; 0: nobody will. The same id again takes its place
    wave: u32 = 0,                                               // 0: sine, 1: triangle, 2: saw, 3: square
    colour: u32 = 0,                                             // of the noise: 0: white, 1: pink, 2: brown
    ring: u32 = 0,                                               // 0: one tone; the strongest tones of 1: a bar, 2: a plate, 3: a bell, 4: a pot
    noise: f32 = 0.0,                                            // how much of it is noise
    pitch: f32 = 440.0,
    glide: f32 = 0.0,                                            // octaves per second
    attack: f32 = 0.005,                                         // seconds, like the next two
    hold: f32 = 0.0,                                             // below 0: until its end is ordered
    decay: f32 = 0.2,
    low_pass: f32 = 20000.0,                                     // Hz: what is above it gets dull
    sharp: f32 = 0.0,                                            // 0 to 0.95: how much the filter stresses its edge
    loud: f32 = 0.5,                                             // 0 to 1
    side: f32 = 0.0,                                             // -1: left, 1: right
    wait: f32 = 0.0,                                             // seconds until it begins, at most 1
    file: u32 = 0                                                // for the files of mods, later
}
let BEGIN: i32 = 0;
let CHANGE: i32 = 1;                                             // loudness, side, pitch and low_pass
let END: i32 = 2;
let END_ALL: i32 = 3;                                            // a world was closed
extern fn c_order(kind: i32, voice: const u8[:]) -> bool = "audio_order";
fn order(kind: i32, v: const Voice&) -> bool {                   // false: 256 orders are waiting
    let one: Voice[1] = [v];
    return c_order(kind, bytes_of(one));
}

root struct Mixer { volume: f32 = 1.0 /* private: voices, event tables, decoded files */ }

fn create(a: Mixer&) -> bool { return true; }
fn reload(a: Mixer&, d: const data::Store&) { }                  // sounds/
fn play(a: Mixer&, name: const u8[:], at: core::CellPos, volume: f32 = 1.0) { }
fn frame(a: Mixer&, ear: const core::View&, matter_events: const matter::Event[:], signals: const logic::Signal[:],
         dt: f32) { }
