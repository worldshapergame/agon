// src/world/memory.goose (WS3): the one memory of the exact world: words of 32 bits that the processor and the chip read alike.
// Everything that decides where matter is lies in here: the landscape, the edits, and the index that finds them. So there is no
// second copy that could differ. The numbers of the words are in shaders/world/layout.glsl; both must stay equal.
import binary;
import core;
import gfx;
namespace world;

let HEAD: i64 = 192;                           // words at the beginning with fixed meaning
let PART: i64 = 256;                           // so many words are sent to the chip together

// A piece of memory of at least so many words. Sizes are powers of two, so a piece that comes back always fits somebody.
fn room(w: World&, words: i64) -> i64 {
    if w.mem.len == 0 { w.mem.resize(HEAD, 0); }
    let size = class_of(words);
    let at = w.free[size];
    if at != 0 {
        w.free[size] = w.mem[at];
        return at;
    }
    let end = w.mem.len;
    w.mem.resize(end + (1 << size), 0);
    let parts = (w.mem.len + PART - 1) / PART;
    w.clock += 1;
    if w.stamps.len < parts { w.stamps.resize(parts, w.clock); }
    for i in end / PART..parts { w.stamps[i] = w.clock; }              // the chip does not know these words yet, not even that they are 0
    return end;
}
fn leave(w: World&, at: i64, words: i64) {
    let size = class_of(words);
    put(w, at, w.free[size] as! u32);
    w.free[size] = at;
}
fn class_of(words: i64) -> i64 {
    var size = 3;                              // at least 8 words, so every place is a multiple of 8
    while (1 << size) < words { size += 1; }
    return size;
}

fn put(w: World&, at: i64, v: u32) {
    if w.mem[at] == v { return; }
    w.mem[at] = v;
    w.clock += 1;
    w.stamps[at / PART] = w.clock;
}
fn put(w: World&, at: i64, v: i32) { put(w, at, v as! u32); }
fn put(w: World&, at: i64, v: f32) { put(w, at, binary::bits_of_f32(v)); }
fn put_bytes(w: World&, at: i64, from: const u8[:]) {
    for i in 0..from.len / 4 {
        put(w, at + i, binary::u32le(from, i * 4));
    }
}
fn word_f(w: const World&, at: i64) -> f32 { return binary::f32_of_bits(w.mem[at]); }
fn word_i(w: const World&, at: i64) -> i32 { return w.mem[at] as! i32; }

// ── On the chip ─────────────────────────────────────────────────────────────────────────

struct Chip { buffer: gfx::Handle = gfx::Handle { .. }, words: i64 = 0, world: u32 = 0, clock: i64 = 0 }   // clock: everything up to this change is there
var chip = Chip { .. };

// Sends what changed. Call it in every frame before a shader asks; when nothing changed it does nothing.
fn feed(w: const World&) {
    if chip.world != w.number || chip.words < w.mem.len {
        if chip.words < w.mem.len {
            if chip.words > 0 { gfx::destroy(chip.buffer); }
            chip.words = 1 << 18;
            while chip.words < w.mem.len + w.mem.len / 4 { chip.words = chip.words * 2; }
            chip.buffer = gfx::buffer((chip.words * 4) as u64);
            gfx::put(gfx::AT_WORLD, chip.buffer);
        }
        chip.world = w.number;
        chip.clock = w.clock;
        gfx::write_buffer(chip.buffer, 0, bytes_of(w.mem));
        return;
    }
    if chip.clock == w.clock { return; }
    var i = 0;
    while i < w.stamps.len {
        if w.stamps[i] <= chip.clock { i += 1; continue; }
        let from = i;
        while i < w.stamps.len && w.stamps[i] > chip.clock { i += 1; }
        let end = if i * PART < w.mem.len { i * PART } else { w.mem.len };
        gfx::write_buffer(chip.buffer, (from * PART * 4) as u64, bytes_of(w.mem[from * PART..end]));
    }
    chip.clock = w.clock;
}
