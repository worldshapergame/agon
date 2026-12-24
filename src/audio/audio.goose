// src/audio/audio.goose (WS1): decides what sounds. The mixer thread in native/audio/ makes the samples.
// Contract: docs/ARCHITECTURE.md §8.2, §10.6.
import vec;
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

extern fn c_start() -> bool = "audio_start";
extern fn c_wake() -> bool = "audio_wake";
extern fn c_volume(all: f32) = "audio_volume";
extern fn c_frame() = "audio_frame";
extern fn c_about(out: u8[>..]&) = "audio_about";

// ── The sounds: data kind `sounds` ──────────────────────────────────────────────────────

enum Wave { Sine, Triangle, Saw, Square }
enum Ring { None, Bar, Plate, Bell, Pot }                        // what is struck: each has its own high tones
enum Noise { None, White, Pink, Brown }                          // Brown is the deepest
struct Sound {                                                   // one item of sounds/
    tone: f32 = 440.0, wave: Wave = Wave.Sine, ring: Ring = Ring.None,
    noise: Noise = Noise.None, share: f32 = 1.0,                 // how much of it is noise
    pitch: f32[2] = [1.0, 1.0],                                  // each time another one between these two: 1 is `tone`, 2 an octave higher
    glide: f32 = 0.0,                                            // octaves per second
    attack: f32 = 0.005, hold: f32 = 0.0, decay: f32 = 0.2,
    low_pass: f32 = 20000.0, sharp: f32 = 0.0, loud: f32 = 0.5,
    reach: f32 = 4.0,                                            // so far away it is half as loud
}
struct Named { name: u8[..48] = "", sound: Sound = Sound { .. } }
// The same as mods/agon.base/sounds/base.json: `data` cannot read files yet (tests/audio/base_test.py compares both).
let BASE: Named[] = [
    Named { name: "tap", sound: Sound { tone: 1900.0, ring: Ring.Bar, noise: Noise.Pink, share: 0.25, pitch: [0.97, 1.03], attack: 0.002, decay: 0.045, low_pass: 5000.0, loud: 0.3, .. } },
    Named { name: "chime", sound: Sound { tone: 523.0, ring: Ring.Bell, decay: 0.9, low_pass: 6000.0, loud: 0.2, .. } },
];

// ── What sounds now ─────────────────────────────────────────────────────────────────────

let NEW: i64 = 8;                                                // so many sounds with a place begin in one picture, the loudest ones
let FAINT: f32 = 0.002;                                          // more quiet than this nobody hears it
let AIR: f32 = 343.0;                                            // metres that sound travels in a second

struct Wished { sound: i64 = 0, loud: f32 = 1.0, pitch: f32 = 1.0, wait: f32 = 0.0, placed: bool = false, at: core::CellPos = core::CellPos { .. } }
struct Heard { loud: f32 = 0.0, side: f32 = 0.0, low_pass: f32 = 20000.0, wait: f32 = 0.0 }                // one sound at the ear
struct Playing { voice: Voice = Voice { .. }, sound: i64 = 0, loud: f32 = 1.0, at: core::CellPos = core::CellPos { .. }, left: f32 = 0.0 }      // left: seconds
struct Order { kind: i32 = 0, voice: Voice = Voice { .. } }
root struct Mixer {
    volume: f32 = 1.0, effects: f32 = 1.0,                       // the two sliders: everything, and what has a place in the world
    // private
    sounds: Named[>..] = [], wishes: Wished[>..] = [], playing: Playing[>..] = [], orders: Order[>..] = [], last: u32 = 0,
}

fn create(a: Mixer&) -> bool { return c_start(); }
fn reload(a: Mixer&, d: const data::Store&) {                    // sounds/
    a.sounds.clear();
    a.wishes.clear();                                            // their numbers could mean other sounds now
    for &b in BASE { a.sounds.push(b); }
    var rows: data::Row<Sound>[>..] = [];
    if !data::table<Sound>(d, "sounds", rows) { return; }
    for &r in rows {
        let i = find(a, r.name);
        if i < 0 { a.sounds.push(Named { name: r.name, sound: r.value }); } else { a.sounds[i].sound = r.value; }
    }
}
fn find(a: const Mixer&, name: const u8[:]) -> i64 {
    for i in 0..a.sounds.len { if a.sounds[i].name == name { return i; } }
    return -1;
}
fn touch(a: Mixer&, name: const u8[:], volume: f32 = 1.0, pitch: f32 = 1.0, wait: f32 = 0.0) {              // no place: buttons and notes. An unknown name is silent
    let i = find(a, name);
    if i >= 0 && a.wishes.len < 256 { a.wishes.push(Wished { sound: i, loud: volume, pitch: pitch, wait: wait, .. }); }
}
fn play(a: Mixer&, name: const u8[:], at: core::CellPos, volume: f32 = 1.0) {
    let i = find(a, name);
    if i >= 0 && a.wishes.len < 256 { a.wishes.push(Wished { sound: i, loud: volume, placed: true, at: at, .. }); }
}
fn wake(a: const Mixer&) { if a.volume > 0.0 { c_wake(); } }     // a finger is down: the loudspeaker is open before the first sound, not after it
fn hush(a: Mixer&) {                                             // another world: what sounded in the old one ends
    a.wishes.clear();
    for &p in a.playing { p.loud = 0.0; }
}
fn about(out: u8[>..]&) { c_about(out); }                        // the loudspeaker in words

fn frame(a: Mixer&, ear: const core::View&, matter_events: const matter::Event[:], signals: const logic::Signal[:],
         dt: f32) {
    a.orders.clear();
    decide(a, ear, dt, a.orders);
    c_volume(a.volume * a.volume);                               // a slider in the middle sounds half as loud
    for &o in a.orders { if o.kind != BEGIN || (a.volume > 0.0 && c_wake()) { order(o.kind, o.voice); } }
    c_frame();
}

// Everything that `frame` decides, without a loudspeaker, so that a test can read it.
fn decide(a: Mixer&, ear: const core::View&, dt: f32, out: Order[>..]&) {
    // What sounds already moves when the player does.
    var i = 0;
    while i < a.playing.len {
        a.playing[i].left -= dt;
        if a.playing[i].left <= 0.0 { a.playing.remove_at(i); continue; }
        let p = &a.playing[i];
        let h = heard(a, p.sound, p.loud, p.at, ear);
        if abs(h.loud - p.voice.loud) > 0.03 * p.voice.loud + 0.0005 || abs(h.side - p.voice.side) > 0.03 || abs(h.low_pass - p.voice.low_pass) > 0.1 * p.voice.low_pass {
            p.voice.loud = h.loud; p.voice.side = h.side; p.voice.low_pass = h.low_pass;
            out.push(Order { kind: CHANGE, voice: p.voice });
        }
        i += 1;
    }
    // Equal sounds close together are one sound with the strength of all: a thousand grains are one rustle.
    var many: Playing[>..] = [];
    for &w in a.wishes {
        if !w.placed { out.push(Order { kind: BEGIN, voice: voice(a, w.sound, Heard { loud: a.sounds[w.sound].sound.loud * w.loud, low_pass: a.sounds[w.sound].sound.low_pass, wait: w.wait, .. }, w.pitch) }); continue; }
        let h = heard(a, w.sound, w.loud, w.at, ear);
        if h.loud < FAINT { continue; }
        var joined = false;
        for &m in many {
            if m.sound != w.sound || length(core::metres(w.at, m.at)) > 1.0 { continue; }
            let both = sqrt(m.loud * m.loud + w.loud * w.loud);
            if w.loud > m.loud { m.at = w.at; }
            m.loud = both;
            joined = true;
            break;
        }
        if !joined { many.push(Playing { sound: w.sound, loud: w.loud, at: w.at, .. }); }
    }
    a.wishes.clear();
    for &m in many { m.voice.loud = heard(a, m.sound, m.loud, m.at, ear).loud; }
    sort(many) { x, y => x.voice.loud > y.voice.loud };
    for k in 0..min(many.len, NEW) {
        let m = &many[k];
        let h = heard(a, m.sound, m.loud, m.at, ear);
        m.voice = voice(a, m.sound, h, 1.0);
        m.voice.id = next(a);
        m.left = h.wait + m.voice.attack + m.voice.hold + m.voice.decay;
        out.push(Order { kind: BEGIN, voice: m.voice });
        a.playing.push(m);
    }
}
fn next(a: Mixer&) -> u32 { a.last = if a.last == 0xffffffff { 1 } else { a.last + 1 }; return a.last; }        // never 0
fn voice(a: Mixer&, sound: i64, h: Heard, pitch: f32) -> Voice {
    let s = a.sounds[sound].sound;
    let chance = (core::rand(0, next(a), core::CellPos { .. }, 0) & 0xffff) as f32 / 65535.0;
    return Voice {
        wave: match s.wave { Sine => 0, Triangle => 1, Saw => 2, Square => 3 }, ring: match s.ring { None => 0, Bar => 1, Plate => 2, Bell => 3, Pot => 4 },
        colour: match s.noise { Pink => 1, Brown => 2, _ => 0 }, noise: if s.noise == Noise.None { 0.0 } else { s.share },
        pitch: s.tone * pitch * (s.pitch[0] + (s.pitch[1] - s.pitch[0]) * chance), glide: s.glide, attack: s.attack, hold: s.hold, decay: s.decay,
        low_pass: h.low_pass, sharp: s.sharp, loud: h.loud, side: h.side, wait: h.wait, ..
    };
}
// How a sound arrives: weaker and duller with the distance, a little duller from behind, and later. A step beside the ear is in the middle.
fn heard(a: const Mixer&, sound: i64, loud: f32, at: core::CellPos, ear: const core::View&) -> Heard {
    let s = a.sounds[sound].sound;
    let way = core::metres(at, ear.anchor) - ear.position;
    let far = length(way);
    let right = cross(ear.forward, ear.up);
    let near = far + 0.5;
    let turned = dot(way, right) / (near * max(length(right), 0.001));
    let behind = max(-dot(way, ear.forward) / (near * max(length(ear.forward), 0.001)), 0.0);
    return Heard {
        loud: min(s.loud * loud * a.effects * a.effects * s.reach / (s.reach + far), 1.0), side: clamp(turned * 0.85, -1.0, 1.0),
        low_pass: min(s.low_pass, 20000.0 / (1.0 + far / 60.0)) * (1.0 - 0.4 * behind), wait: min(far / AIR, 1.0),
    };
}
