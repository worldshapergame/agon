// src/sandbox/record.goose (sandbox): the recorded beginning. A phone's driver needs some seconds for the shaders of the solver, but only at the very first start.
// During these seconds the screen shows the first seconds of the scene as this same solver calculated them before (tools/sandbox/record.py), and then the solver on the phone
// takes over from one of the states that were kept, in the middle of the motion. At every later start the shaders are there at once, and nothing recorded is shown.
//
// The file: "AGONREC1", then whole numbers of 32 bits: pictures, ticks between two of them, states, ticks between two states; then for each picture its first particle and how many; for each
// state its tick, first word and how many particles; then all particles of all pictures (2 words each, see shaders/sandbox/grain.vert), then all states (28 words for each particle, as in Matter.births).
import std;
import core;
import host;
import gfx;
import matter;
namespace sandbox;

let RECORD_FILE = "assets/base/sandbox/beginning.bin";
let RECORD_BASE: f64[3] = [16.0, 8.0, 16.0];   // where the corner of the tray lies in its numbers
let RECORD_HEAD: i64 = 6;                      // words
root struct Record { words: u32[>..] = [], pictures: i64 = 0, every: i64 = 0, states: i64 = 0, apart: i64 = 0, particles: i64 = 0, buffer: gfx::Handle = gfx::Handle { .. } }

fn record_word(bytes: const u8[:], i: i64) -> u32 { return bytes[i * 4] | (bytes[i * 4 + 1] as u32) << 8 | (bytes[i * 4 + 2] as u32) << 16 | (bytes[i * 4 + 3] as u32) << 24; }
fn record_open(r: Record&) -> bool {
    var bytes: u8[>..] = [];
    r.words.clear();  r.pictures = 0;
    if !host::storage_read(RECORD_FILE, bytes) || bytes.len < 64 || bytes[0..8] != "AGONREC1" { return false; }
    for i in 0..bytes.len / 4 { r.words.push(record_word(bytes, i)); }
    let states = r.words[4] as i64;  let pictures = r.words[2] as i64;
    let head = RECORD_HEAD + pictures * 2 + states * 3;
    if pictures < 1 || states < 1 || r.words.len < head { return false; }
    let last = RECORD_HEAD + (pictures - 1) * 2;
    r.particles = r.words[last] as i64 + r.words[last + 1];
    if r.words.len < head + r.particles * 2 { return false; }
    let end = RECORD_HEAD + pictures * 2 + (states - 1) * 3;
    if r.words.len < r.words[end + 1] + r.words[end + 2] as i64 * matter::WORDS { return false; }
    r.pictures = pictures;  r.every = r.words[3];  r.states = states;  r.apart = r.words[5];
    r.buffer = gfx::buffer(r.particles as u64 * 8);
    gfx::write_buffer(r.buffer, 0, bytes[head * 4..(head + r.particles * 2) * 4]);
    return true;
}
fn record_close(r: Record&) { if r.buffer.index != 0 { gfx::destroy(r.buffer); }  r.words.clear();  r.pictures = 0;  r.buffer = gfx::Handle { .. }; }
fn record_picture(r: const Record&, i: i64) -> u32, u32 { return r.words[RECORD_HEAD + i * 2], r.words[RECORD_HEAD + i * 2 + 1]; }        // the first of its particles, how many
fn record_length(r: const Record&) -> f64 { return (r.pictures * r.every); }                                                       // in ticks

// Hands a kept state to the solver as if it had just been placed. Regions: the scene lies in one region, whose place in the solver's list is not the one it had there.
fn record_give(r: const Record&, m: matter::Matter&, state: i64) {
    let row = RECORD_HEAD + r.pictures * 2 + state * 3;
    let from = r.words[row + 1] as i64;  let many = r.words[row + 2] as i64;
    let key = core::RegionKey { x: 0, y: 0, z: 0, level: 0 };
    let slot = matter::area_need(m, key, m.now + 120);
    matter::area_around(m, key, 0x7ffffff, 0xff, m.now + 120);
    matter::area_around(m, matter::area_up(key), 0x7ffffff, 0, m.now + 120);
    for i in 0..many * matter::WORDS {
        var x = r.words[from + i] as! i32;
        if i % matter::WORDS == 25 { x = (x & ~0x00ff0000) | slot << 16; }
        m.births.push(x);
    }
}
