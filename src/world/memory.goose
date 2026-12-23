// src/world/memory.goose (WS3): the one memory of the exact world: words of 32 bits that the processor and the chip read alike.
// Everything that decides where matter is lies in here: the landscape, the edits, and the index that finds them. So there is no
// second copy that could differ. The numbers of the words are in shaders/world/layout.glsl; both must stay equal.
import binary;
import core;
import gfx;
namespace world;

let HEAD: i64 = 192;                           // words at the beginning with fixed meaning
let PART: i64 = 256;                           // so many words are sent to the chip together

// A piece of memory of at least so many words. Sizes are powers of two and a piece begins at a multiple of its size. A large free
// piece is halved for those who need less; two halves that are free again become one. So the memory stays as large as what was
// needed at most, however often edits and regions come and go.
fn room(w: World&, words: i64) -> i64 {
    if w.mem.len == 0 { grow(w, HEAD); }
    let size = class_of(words);
    var have = size;
    while have < w.free.len && w.free[have] == 0 { have += 1; }
    if have < w.free.len {
        let at = w.free[have];
        unlink(w, at, have);
        while have > size { have -= 1; link(w, at + (1 << have), have); }
        return at;
    }
    // More memory. What lies before the next multiple of the size is free for others.
    var end = w.mem.len;
    let at = (end + (1 << size) - 1) >> size << size;
    grow(w, at + (1 << size));
    while end < at {
        var k: i64 = 3;
        while end & (1 << k) == 0 && end + (2 << k) <= at { k += 1; }
        link(w, end, k);
        end += 1 << k;
    }
    return at;
}
fn leave(w: World&, from: i64, words: i64) {
    var at = from;
    var size = class_of(words);
    while true {
        let other = at ^ (1 << size);          // the other half of the larger piece
        if other >= w.mem.len || w.holes[other >> 3] as i64 != size { break; }
        unlink(w, other, size);
        if other < at { at = other; }
        size += 1;
    }
    link(w, at, size);
}
fn grow(w: World&, words: i64) {
    let end = w.mem.len;
    assert(words < 2147483648);                // 8 GB
    w.mem.resize(words, 0);
    w.holes.resize((words + 7) >> 3, 0);
    let parts = (words + PART - 1) / PART;
    w.clock += 1;
    if w.stamps.len < parts { w.stamps.resize(parts, w.clock); }
    for i in end / PART..parts { w.stamps[i] = w.clock; }              // the chip does not know these words yet, not even that they are 0
}
// Free pieces of a size know the next and the last one. `holes`: the size of the free piece that begins at every eighth word.
fn link(w: World&, at: i64, size: i64) {
    let next = w.free[size];
    put(w, at, next as! u32);
    put(w, at + 1, 0 as u32);
    if next != 0 { put(w, next + 1, at as! u32); }
    w.free[size] = at;
    w.holes[at >> 3] = size as! u8;
}
fn unlink(w: World&, at: i64, size: i64) {
    let next = w.mem[at] as i64;
    let last = w.mem[at + 1] as i64;
    if last != 0 { put(w, last, next as! u32); } else { w.free[size] = next; }
    if next != 0 { put(w, next + 1, last as! u32); }
    w.holes[at >> 3] = 0;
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
