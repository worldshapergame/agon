// src/gfx/check.goose (WS1): the tests behind the page "Check this phone". Docs: docs/ARCHITECTURE.md §9.4, §11 rule 9.
// The same tests run in the cloud, without a window: tests/gfx/check_test.goose. Loaded only by who writes
// `import gfx.check;`.
import core;
import gfx;
import binary;
import vec;
namespace gfx;

let AT_CHECK: u32 = 65;                        // shaders/common/bindings.glsl

// ── Exact calculation: the graphics chip and the processor give the same bits ───────────

let CHECK_EXACT: u32 = 65536;
struct CheckCount { count: u32 }

// How many of the 262,144 numbers differ. Waits for the graphics chip.
fn check_exact() -> i64 {
    let made = compute("common/check/exact.comp", 4);
    let results = buffer(CHECK_EXACT as u64 * 16);
    put(AT_CHECK, results);
    run(made, flat(CheckCount { count: CHECK_EXACT }), CHECK_EXACT / 64);
    let ticket = read_later(results, 0, CHECK_EXACT as u64 * 16);
    var bytes: u8[>..] = [];
    read(ticket, bytes, true);
    destroy(results);
    destroy(made);
    if bytes.len != CHECK_EXACT * 16 { return CHECK_EXACT * 4; }
    var wrong = 0;
    for i in 0..CHECK_EXACT as i64 {
        let r = core::rand(0x000000070000002a, i, core::CellPos { x: i * 3 }, 1);
        let x = binary::f32_of_bits((r & 0x7fffff) | ((95 + (r >> 23) % 64) << 23));
        let dot = x * 0.3 + 1.5 * x + -x * (x * 0.7);
        let mine: u32[4] = [r, binary::bits_of_f32(core::exact_rcp(x)), binary::bits_of_f32(core::exact_rsq(x)), binary::bits_of_f32(dot)];
        for k in 0..4 { if check_word(bytes, i * 16 + k * 4) != mine[k] { wrong += 1; } }
    }
    return wrong;
}
fn check_word(bytes: const u8[:], at: i64) -> u32 {
    let b: u32[4] = [bytes[at], bytes[at + 1], bytes[at + 2], bytes[at + 3]];
    return b[0] | (b[1] << 8) | (b[2] << 16) | (b[3] << 24);
}

// ── Order of work and copies ────────────────────────────────────────────────────────────

let CHECK_NUMBERS: i64 = 4096;
struct CheckAdd { add: u32 }

fn check_order() -> bool {
    let bytes = CHECK_NUMBERS as u64 * 4;
    let numbers = buffer(bytes);
    let args = buffer(16);
    let work = compute("common/check/order.comp STEP=0", 4);
    let decide = compute("common/check/order.comp STEP=1");
    put(AT_CHECK, numbers);
    put(AT_CHECK + 1, args);
    var fine = check_same(read_later(numbers, 0, bytes), check_zeroes());       // new buffers begin as zeroes
    var mine: u32[>..] = [];
    for i in 0..CHECK_NUMBERS { mine.push(i as! u32 * 7); }
    write_buffer(numbers, 0, bytes_of(mine));
    var then: u32[>..] = [];
    var early: u32 = 0;
    for k in 0..20 {
        run(work, flat(CheckAdd { add: k as! u32 }), 64);
        for i in 0..CHECK_NUMBERS { mine[i] = mine[i] * 3 + k as! u32 + i as! u32; }
        if k == 5 { flush(); }
        if k == 10 {                           // copies in between put their barriers themselves
            early = read_later(numbers, 0, bytes);
            then.append(mine);
            let five: u32[100] = [5; 100];
            write_buffer(numbers, 400, bytes_of(five));
            write_buffer(numbers, 600, bytes_of(five));                         // on top of a part of the last one
            for i in 100..250 { mine[i] = 5; }
        } else { barrier(); }
    }
    run(decide, "", 1);
    barrier();
    run_indirect(work, flat(CheckAdd { add: 99 }), args, 4);                    // 32 groups: the first 2,048 numbers
    for i in 0..2048 { mine[i] = mine[i] * 3 + 99 + i as! u32; }
    let last = read_later(numbers, 0, bytes);
    fine = check_same(last, mine) && check_same(early, then) && fine;           // in another order than they were asked for
    destroy(numbers); destroy(args); destroy(work); destroy(decide);
    return fine;
}
fn check_zeroes() -> u32[>..] {
    var out: u32[>..] = [];
    for i in 0..CHECK_NUMBERS { out.push(0); }
    return out;
}
fn check_same(ticket: u32, want: const u32[:]) -> bool {
    var got: u8[>..] = [];
    return read(ticket, got, true) && got == bytes_of(want);
}

// ── Memory ──────────────────────────────────────────────────────────────────────────────

let CHECK_MEMORY: u32 = 2097152;               // times 16 bytes: 32 MB
struct CheckMemory { from: Handle = Handle { .. }, to: Handle = Handle { .. }, copy: Handle = Handle { .. }, rates: Handle[5] = [Handle { .. }; 5] }
// What the chip can do besides copying: exact arithmetic, the same without exactness, sums in shared memory, reading here and there, and
// one place after the other. How many steps one run has, in millions.
let CHECK_RATES: i64 = 5;
let CHECK_RATE_STEPS: f32[5] = [67.108864, 67.108864, 16.777216, 4.194304, 2.097152];

fn check_memory_open(m: CheckMemory&) {
    m.from = buffer(CHECK_MEMORY as u64 * 16);
    m.to = buffer(CHECK_MEMORY as u64 * 16);
    m.copy = compute("common/check/copy.comp");
    m.rates = [compute("common/check/rate.comp KIND=0", 8), compute("common/check/rate_free.comp", 8), compute("common/check/rate.comp KIND=1", 8), compute("common/check/rate.comp KIND=2", 8),
        compute("common/check/rate.comp KIND=3", 8)];
}
fn check_rate_run(m: const CheckMemory&, kind: i64, times: i32) {
    put(AT_CHECK, m.from);
    put(AT_CHECK + 1, m.to);
    for i in 0..times { run(m.rates[kind], check_scene_push(), 1024); barrier(); }
}
fn check_memory_run(m: const CheckMemory&, times: i32) {  // reads and writes 32 MB each time
    put(AT_CHECK, m.from);
    put(AT_CHECK + 1, m.to);
    for i in 0..times { run(m.copy, "", CHECK_MEMORY / 64); barrier(); }
}
fn check_memory_close(m: CheckMemory&) { destroy(m.from); destroy(m.to); destroy(m.copy); for h in m.rates { destroy(h); } m = CheckMemory { .. }; }

// ── Image formats ───────────────────────────────────────────────────────────────────────

// For every format flat and deep: 0: fine, 1: this chip does not have it, else a sum of 2: wrong as an image, 4: wrong as a
// texture, 8: wrong between the pixels.
fn check_formats(out: i32[>..]&) {
    let all: Format[9] = [Format.Rgba8, Format.Rgb10a2, Format.Rgba16f, Format.Rg11b10f, Format.Rg16f, Format.R16f, Format.R32f, Format.R32ui, Format.Rgba32ui];
    let result = buffer(16);
    put(AT_CHECK, result);
    for kind in 0..9 { for deep in 0..2 {
        let picture = texture(TextureInfo { width: 16, height: if deep == 1 { 8 } else { 16 }, depth: if deep == 1 { 8 } else { 1 }, format: all[kind] });
        if picture.index == 0 { out.push(1); continue; }
        var name: u8[..64] = "";
        format(name, "common/check/format.comp KIND=", kind, " DEEP=", deep);
        let both = compute(name, 4);
        let nothing: u32[4] = [0; 4];
        write_buffer(result, 0, bytes_of(nothing));
        put(AT_CHECK + 1, picture);
        put(AT_CHECK + 2, picture);
        run(both, flat(CheckAdd { add: 0 }), 4, 4, 4);
        barrier();
        run(both, flat(CheckAdd { add: 1 }), 4, 4, 4);
        let ticket = read_later(result, 0, 16);
        var got: u8[>..] = [];
        var code = 0;
        if read(ticket, got, true) { for k in 0..3 { if check_word(got, k * 4) != 0 { code += 2 << k; } } } else { code = 14; }
        out.push(code as! i32);
        destroy(picture);
        destroy(both);
    } }
    destroy(result);
}

// ── The solver scene of docs/plans/ws4-solver-prototype.md ──────────────────────────────
// 25,536 particles: a column of water, a hot floating block of rubber, a pile of sand. Its results are known.

let CHECK_COUNT: i32 = 25536;
let CHECK_SIDE: i32 = 32;                      // the box has 32 x 32 x 32 cells
let CHECK_CELLS: i32 = 32768;
let CHECK_ENTRIES: i32 = 102144;               // particles and their mirror images
let CHECK_WORDS: i32 = 28;                     // of one particle in the buffer; 25 are used

struct CheckPush { n: i32 = 0, gravity: f32 = 0.0 }
struct CheckStep { n: i32 = 0, gravity: f32 = 0.0, record: i32 = 0 }             // record: the whole records are written too, not only what the next step needs
let CHECK_GRAVITY: f32 = 0.0012111111;         // 9.81 m/s2 in cells per step

fn check_scene_push() -> u8[..128] { return flat(CheckPush { n: CHECK_COUNT, gravity: CHECK_GRAVITY }); }

fn check_scene_particles(out: i32[>..]&) {
    check_scene_block(out, 4, 4, 4, 16, 28, 48, 0, 65536, 76800);
    check_scene_block(out, 18, 14, 6, 12, 12, 12, 1, 40960, 153600);
    check_scene_block(out, 18, 4, 18, 12, 16, 12, 2, 122880, 76800);
    assert(out.len == CHECK_COUNT * CHECK_WORDS);
}
fn check_scene_block(out: i32[>..]&, x: i32, y: i32, z: i32, nx: i32, ny: i32, nz: i32, kind: i32, mass: i32, heat: i32) {
    let one: i32 = 4194304;                    // no stretch
    for i in 0..nx { for j in 0..ny { for k in 0..nz {
        let at: i32[3] = [x * 1048576 + 262144 + i * 524288, y * 1048576 + 262144 + j * 524288, z * 1048576 + 262144 + k * 524288];
        out.append([at[0], at[1], at[2], one,   0, 0, 0, heat,   0, 0, 0, 0,   0, 0, 0, 0,   0, 0, 0, 0,   one, one, one, 0,   mass, kind, 0, 0]);
    } } }
}

// The arrangement for the chips of phones (shaders/common/check/fast.comp), with four ways to add up the particles of a cell.
let CHECK_WAYS: i64 = 4;
let CHECK_WAY_NAMES: u8[..16][4] = ["nine nodes", "three nodes", "not sorted", "columns"];
// The last way is for a processor that draws the pictures itself, on a computer or a virtual phone without a graphics chip. A chip of a phone is not asked to try it: 2716 instructions
// with every register it has on an Adreno 810, against 1171.
fn check_ways() -> i64 { let info = device_info();  return if info.name.len >= 8 && info.name[..8] == "llvmpipe" { CHECK_WAYS } else { CHECK_WAYS - 1 }; }
struct CheckScene {
    state: Handle = Handle { .. }, others: Handle[8] = [Handle { .. }; 8], sort: Handle[3] = [Handle { .. }; 3], start: Handle = Handle { .. }, cells: Handle[4] = [Handle { .. }; 4],
    nodes: Handle[2] = [Handle { .. }; 2], particles: Handle[2] = [Handle { .. }; 2], way: i64 = 0, step: i32 = 0, tick: i32 = 0,
}
fn check_ready(shaders: const Handle[:]) -> bool {         // they are compiled, or never will be: nobody has to wait for them
    for h in shaders { let finished, worked = is_ready(h); if !finished { return false; } }
    return true;
}
fn check_way_ready(s: const CheckScene&, way: i64) -> bool { return check_ready([s.cells[way], s.nodes[way / 3], s.particles[way / 3]]); }
fn check_scene_ready(s: const CheckScene&) -> bool { return check_ready([s.start, s.cells[0], s.nodes[0], s.particles[0]]) && check_ready(s.sort); }
fn check_scene_open(s: CheckScene&) { check_scene_shaders(s); check_scene_begin(s); }
fn check_scene_shaders(s: CheckScene&) {                  // returns at once, they are compiled beside the game
    s.start = compute("common/check/fast.comp PASS=0", 12);
    s.cells = [compute("common/check/fast.comp PASS=1", 12), compute("common/check/fast.comp PASS=4", 12), compute("common/check/fast.comp PASS=5", 12), Handle { .. }];
    s.nodes[0] = compute("common/check/fast.comp PASS=2", 12);
    s.particles[0] = compute("common/check/fast.comp PASS=3", 12);
    if check_ways() == CHECK_WAYS {
        s.cells[3] = compute("common/check/fast.comp PASS=6", 12);
        s.nodes[1] = compute("common/check/fast.comp PASS=7", 12);
        s.particles[1] = compute("common/check/fast.comp PASS=8", 12);
    }
    s.sort = [compute("common/check/sort.comp PASS=0", 8), compute("common/check/sort.comp PASS=1", 8), compute("common/check/sort.comp PASS=2", 8)];
}
fn check_scene_begin(s: CheckScene&) {                    // from tick 0, also for the second time
    s.tick = 0;
    s.step = 0;
    check_scene_empty(s);
    s.state = buffer(CHECK_COUNT as u64 * CHECK_WORDS as u64 * 4);
    let sizes: u64[8] = [(CHECK_CELLS * 16 + CHECK_COUNT * 8) as u64 * 64, (CHECK_CELLS + CHECK_COUNT * 8) as u64 * 4, CHECK_CELLS as u64 * 4, (3 * 512 + 8192) * 4,    // entries, chains, counts, live and the counts of sort.comp
        512 * 324 * 16, CHECK_CELLS as u64 * 16, CHECK_CELLS as u64 * 4, CHECK_COUNT as u64 * 48];                    // windows, nodes, heat, what a step needs of each particle
    for i in 0..8 { s.others[i] = buffer(sizes[i]); }
    check_scene_use(s);
    var particles: i32[>..] = [];
    check_scene_particles(particles);
    write_buffer(s.state, 0, bytes_of(particles));
    run(s.start, flat(CheckStep { n: CHECK_COUNT, gravity: CHECK_GRAVITY }), (CHECK_COUNT as u32 + 63) / 64);
    barrier();
}
fn check_scene_use(s: const CheckScene&) {                // other tests use the same numbers
    put(AT_CHECK, s.state);
    for i in 0..8 { put(AT_CHECK + 1 + i as! u32, s.others[i]); }
}
// 1/360 s. named: each pass is measured on its own; record: after this step somebody looks (a picture, a hash). In the last step of a tick always.
fn check_scene_step(s: CheckScene&, named: bool = false, record: bool = true) {
    let sort_push = check_scene_push();
    let push = flat(CheckStep { n: CHECK_COUNT, gravity: CHECK_GRAVITY, record: if record || s.step == 5 { 1 } else { 0 } });
    let groups = (CHECK_COUNT as u32 + 63) / 64;
    let own = if s.way == 3 { 1 } else { 0 };
    let sorts = s.step == 0;                              // once in a tick, beside the passes for the cells and the nodes, which do not touch it
    if sorts { if named { pass("sort"); } run(s.sort[0], sort_push, groups); barrier(); }
    if named { var name: u8[..24] = "";  format(name, "cells ", s.way);  pass(name); }        // the time of each way for itself
    if sorts { run(s.sort[1], sort_push, 1); }
    run(s.cells[s.way], push, 512);
    barrier();
    if named { pass(if own == 0 { "nodes" } else { "nodes 3" }); }
    if sorts { run(s.sort[2], sort_push, groups); }
    run(s.nodes[own], push, 512);
    barrier();
    if named { pass(if own == 0 { "particles" } else { "particles 3" }); }
    run(s.particles[own], push, groups);
    barrier();
    s.step += 1;
    if s.step == 6 { s.step = 0; s.tick += 1; }
}
fn check_scene_tick(s: CheckScene&, named: bool = false) { for i in 0..6 { check_scene_step(s, named, false); } }
fn check_scene_empty(s: CheckScene&) {
    destroy(s.state);
    for h in s.others { destroy(h); }
}
fn check_scene_close(s: CheckScene&) {
    check_scene_empty(s);
    for h in s.cells { destroy(h); }
    for h in s.sort { destroy(h); }
    for h in [s.start, s.nodes[0], s.nodes[1], s.particles[0], s.particles[1]] { destroy(h); }
    s = CheckScene { .. };
}
fn check_scene_ask(s: const CheckScene&) -> u32 { return read_later(s.state, 0, CHECK_COUNT as u64 * CHECK_WORDS as u64 * 4); }

// The same scene as WS4's test first had it (solver.comp): lists of particles per cell, one thread for each node. Same numbers, but
// ten and more times the work for a phone. The page measures it for comparison.
struct CheckOld { state: Handle = Handle { .. }, used: Handle = Handle { .. }, args: Handle = Handle { .. }, others: Handle[7] = [Handle { .. }; 7],
    pass: Handle[5] = [Handle { .. }; 5], count: Handle = Handle { .. }, tick: i32 = 0 }
fn check_old_open(s: CheckOld&, state: const u8[:] = "") {
    s.pass[0] = compute("common/check/solver.comp PASS=0", 8);
    s.pass[1] = compute("common/check/solver.comp PASS=1", 8);
    s.pass[2] = compute("common/check/solver.comp PASS=2", 8);
    s.pass[3] = compute("common/check/solver.comp PASS=3", 8);
    s.pass[4] = compute("common/check/solver.comp PASS=4", 8);
    s.count = compute("common/check/args.comp");
    check_old_begin(s, state);
}
fn check_old_begin(s: CheckOld&, state: const u8[:] = "") { // state: what check_scene_ask gave: goes on from there
    s.tick = 0;
    check_old_empty(s);
    s.args = buffer(24);
    s.state = buffer(CHECK_COUNT as u64 * CHECK_WORDS as u64 * 4);
    s.used = buffer(16 + CHECK_CELLS as u64 * 4);
    let sizes: u64[7] = [CHECK_ENTRIES as u64 * 80, CHECK_ENTRIES as u64 * 4, CHECK_CELLS as u64 * 4, CHECK_CELLS as u64 * 4,   // entries, next, head, slot
        CHECK_CELLS as u64 * 27 * 32, CHECK_CELLS as u64 * 16, CHECK_CELLS as u64 * 4];                                         // sums, nodes, heat
    for i in 0..7 { s.others[i] = buffer(sizes[i]); }
    check_old_use(s);
    if state.len > 0 { write_buffer(s.state, 0, state); } else {
        var particles: i32[>..] = [];
        check_scene_particles(particles);
        write_buffer(s.state, 0, bytes_of(particles));
    }
    var none: i32[>..] = [];
    for i in 0..CHECK_CELLS { none.push(-1); }
    write_buffer(s.others[2], 0, bytes_of(none));
    write_buffer(s.others[3], 0, bytes_of(none));
    run(s.pass[0], check_scene_push(), (CHECK_COUNT as u32 + 63) / 64);
    barrier();
}
fn check_old_use(s: const CheckOld&) {
    put(AT_CHECK, s.state);
    put(AT_CHECK + 1, s.others[0]);
    put(AT_CHECK + 2, s.others[1]);
    put(AT_CHECK + 3, s.others[2]);
    put(AT_CHECK + 4, s.others[3]);
    put(AT_CHECK + 5, s.used);
    put(AT_CHECK + 6, s.others[4]);
    put(AT_CHECK + 7, s.others[5]);
    put(AT_CHECK + 8, s.others[6]);
    put(AT_CHECK + 9, s.args);
}
fn check_old_tick(s: CheckOld&) {
    let push = check_scene_push();
    let nothing: i32[2] = [0, 0];
    for step in 0..6 {
        run(s.count, "", 1);
        barrier();
        run_indirect(s.pass[1], push, s.args, 0);                               // one group per used cell
        barrier();
        run(s.pass[2], push, 8, 8, 8);
        barrier();
        run_indirect(s.pass[4], push, s.args, 12);
        write_buffer(s.used, 0, bytes_of(nothing));
        run(s.pass[3], push, (CHECK_COUNT as u32 + 63) / 64);
        barrier();
    }
    s.tick += 1;
}
fn check_old_empty(s: CheckOld&) {
    destroy(s.state);
    destroy(s.used);
    destroy(s.args);
    for i in 0..7 { destroy(s.others[i]); }
}
fn check_old_close(s: CheckOld&) {
    check_old_empty(s);
    destroy(s.count);
    for i in 0..5 { destroy(s.pass[i]); }
    s = CheckOld { .. };
}

// The sum of one hash per particle over its 25 numbers, so the order of the particles does not matter.
fn check_scene_hash(bytes: const u8[:]) -> u64 {
    let order: i64[25] = [0, 1, 2, 4, 5, 6, 8, 9, 10, 12, 13, 14, 16, 17, 18, 20, 21, 22, 11, 15, 19, 3, 7, 24, 25];
    var all: u64 = 0;
    for p in 0..bytes.len / (CHECK_WORDS as i64 * 4) {
        var h: u64 = 7;
        for k in order { h = check_scene_mix(h ^ check_word(bytes, (p * CHECK_WORDS + k) * 4)); }
        all += h;
    }
    return all;
}
fn check_scene_mix(h: u64) -> u64 {
    var x = h ^ (h >> 33);
    x = x * 0xff51afd7ed558ccd;
    x = x ^ (x >> 33);
    x = x * 0xc4ceb9fe1a85ec53;
    return x ^ (x >> 33);
}
// The short test at the first start and after a change of the driver (docs/ARCHITECTURE.md §11 rule 9): does this chip
// calculate the same world as all others? Inside a frame, before the screen pass.
fn check_self() -> bool {
    if !is_exact() || check_exact() > 0 { return false; }
    var s = CheckScene { .. };
    check_scene_open(s);
    for i in 0..10 { check_scene_tick(s); }
    var bytes: u8[>..] = [];
    let fine = read(check_scene_ask(s), bytes, true) && check_scene_hash(bytes) == check_scene_known(10);
    check_scene_close(s);
    return fine;
}
// What the hash must be after some ticks; 0: not known.
fn check_scene_known(tick: i32) -> u64 {
    return match tick {
        1 => 0x8ee655d574460a31, 2 => 0xb2374e0e8b5bcad4, 10 => 0xfb09eb4b1c18a781, 25 => 0x82c4909b94f71d9b, 60 => 0xb8979f6b29710ef9,
        180 => 0xf07efba4873ae891, _ => 0,
    };
}

// ── Seeing it: the scene as a picture, with letters and boxes on top ────────────────────
// Only for the page "Check this phone" and for tests, as long as there is no `ui`: a font of straight strokes.

struct CheckView { size: float2, middle: float2, scale: f32, turn: f32, count: i32, shift: i32, most: i32, top: f32, tall: f32 }     // the push block of view.comp
struct CheckShow { from: float2 = float2 { 0.0, 0.0 }, extent: float2 = float2 { 1.0, 1.0 }, used: float2 = float2 { 1.0, 1.0 }, edge: float2 = float2 { 0.0, 0.0 } }     // of show.frag
struct CheckMark { at: float2, size: float2, glyph: u32, colour: u32, unit: f32, thick: f32 }     // mark.glsl
struct CheckPart { clip: float4 = float4 { -1.0e6, -1.0e6, 1.0e6, 1.0e6 }, first: u32 = 0, count: u32 = 0 }     // some marks, cut at these edges: left, top, right, bottom
struct CheckLetters { mark: Handle = Handle { .. }, marks: Handle = Handle { .. }, font: Handle = Handle { .. } }
struct CheckScreen {
    view: Handle[3] = [Handle { .. }; 3], show: Handle = Handle { .. }, dots: Handle = Handle { .. }, picture: Handle = Handle { .. },
    balls: Handle = Handle { .. }, tiles: Handle = Handle { .. }, count: i64 = 0, room: i64 = 0,
    letters: CheckLetters = CheckLetters { .. }, width: u32 = 0, height: u32 = 0, place: CheckShow = CheckShow { .. }, coarse: u32 = 0,          // coarse: 1 and more: for a slow chip
}
let CHECK_MARKS: i64 = 4096;                   // most letters and boxes in one frame
// Every letter from "!" to "~": points of a grid, 5 wide and 9 high (0 top, 6 bottom of the capitals). "," lifts the pen.
let CHECK_FONT = """
    2024,2626|1012,3032|1016,3036,0242,0444|413010010213334445361605,2026|4006,0010110100,3545463635|
    4612112031320405162644|2022|30121436|10323416|2125,0244,4204|2125,0343|2617|1333|2626|4006|
    103041453616050110|112026,1636|01103041420646|0110304142334445361605,3313|300444,3036|400002324345361605|40200205163645443303|004016|
    103041423313020110,1304051636454433|06264441301001021343|2222,2525|2222,2516|411345|0242,0444|013305|01103041422324,2626|
    343222131424344341301001051636|062046,1434|00063645443303,0030414233|4130100105163645|00062644422000|40000646,0333|400006,0333|
    41301001051636454323|0006,4046,0343|2026,1030,1636|4045361605|0006,400346|000646|0600234046|06004640|103041453616050110|
    06003041423303|103041453616050110,3447|06003041423303,2346|413010010213334445361605|0040,2026|000516364540|002640|0016233640|
    0046,4006|002340,2326|00400646|30101636|0046|10303616|022042|0747|1021|12324346,453616051444|0006,023243453606|
    4332120305163645|4046,421203051646|044443321203051636|40302126,1232|42473818,421203051646|0006,02324346|2226,2020|
    32372818,3030|0006,420446|202536|0206,02122326,23324346|0206,02324346|123243453616050312|0208,023243453606|
    4248,421203051646|0206,031232|43321203143445361605|202536,1232|02051646,4246|022642|0216243642|0246,4206|
    0205163645,42473818|02420646|30212213242536|2027|10212233242516|03123443
    """;

// 8 words for each letter, two strokes in each: x and y of the beginning, x and y of the end, 4 bits each; 0xffff: no more.
fn check_strokes(out: u32[>..]&) {
    let from = out.len;
    for i in 0..96 * 8 { out.push(0xffffffff); }
    var letter = 1;
    var stroke = 0;
    var last: u32 = 0;
    var down = false;
    var i = 0;
    while i < CHECK_FONT.len {
        let c = CHECK_FONT[i];
        if c < '0' || c > '9' {
            if c == '|' { letter += 1; stroke = 0; }
            if c != 10 { down = false; }       // a new line in the table means nothing
            i += 1;
        } else {
            let p = (c - '0') | ((CHECK_FONT[i + 1] - '0') as u32 << 4);
            if down {
                let at = from + letter * 8 + stroke / 2;
                let half = (last | (p << 8)) << (stroke % 2 * 16) as! u32;
                out[at] = (out[at] & ~(0xffff << (stroke % 2 * 16) as! u32)) | half;
                stroke += 1;
            }
            last = p;
            down = true;
            i += 2;
        }
    }
}
// Adds a line of text. height: of the capitals, in points. Returns where it ends.
fn check_text(marks: CheckMark[>..]&, x: f32, y: f32, height: f32, colour: u32, text: const u8[:], bold: bool = false) -> f32 {
    let unit = check_unit(height);
    let grid = host::scale();
    let top = if grid < 2.0 { (floor(y * grid) + 0.5) / grid } else { y };
    var at = x;
    for c in text {
        let lo, hi = check_sides(c);
        if lo <= hi {
            let from = if grid < 2.0 { (floor(at * grid) + 0.5) / grid } else { at };
            marks.push(CheckMark { at: float2 { from - (lo + 1.0) * unit, top - unit }, size: float2 { unit * 6.0, unit * 10.0 },
                glyph: c - 32, colour: colour, unit: unit, thick: if bold { 0.62 } else { 0.4 } });
            at += (hi - lo + 2) * unit;
        } else { at += unit * 3.5; }
    }
    return at;
}
fn check_width(height: f32, text: const u8[:]) -> f32 {   // how long the line will be
    var units: f32 = 0.0;
    for c in text { let lo, hi = check_sides(c); units += if lo <= hi { hi - lo + 2.0 } else { 3.5 }; }
    return units * check_unit(height);
}
// One step in the grid of the letters, in points. On the coarse display of a PC the strokes stand in the middle of whole
// pixels, else they get blurred.
fn check_unit(height: f32) -> f32 {
    let grid = host::scale();
    return if grid < 2.0 { max(round(height / 3.0 * grid), 2.0) / 2.0 / grid } else { height / 6.0 };
}
fn check_sides(c: u8) -> u32, u32 {            // the first and the last column of a letter; the first behind the last: a space
    if c <= 32 || c > 126 { return 1, 0; }
    if c >= '0' && c <= '9' { return 0, 4; }   // numbers stand below each other
    let strokes = check_letters();
    let letter: u32 = c - 32;                  // as u8 the place in the table would wrap around
    var lo: u32 = 4;
    var hi: u32 = 0;
    for k in 0..16 {
        let s = (strokes[letter * 8 + k / 2] >> (k % 2 * 16) as! u32) & 0xffff;
        if s == 0xffff { break; }
        lo = min(lo, min(s & 15, (s >> 8) & 15));
        hi = max(hi, max(s & 15, (s >> 8) & 15));
    }
    return lo, hi;
}
fn check_box(marks: CheckMark[>..]&, x: f32, y: f32, w: f32, h: f32, radius: f32, colour: u32) {
    marks.push(CheckMark { at: float2 { x, y }, size: float2 { w, h }, glyph: 0, colour: colour, unit: 1.0, thick: radius });
}
var check_table: u32[>..] = [];
fn check_letters() -> const u32[:] {
    if check_table.len == 0 { check_strokes(check_table); }
    return check_table;
}

fn check_letters_open(l: CheckLetters&) {
    l.mark = graphics("common/check/mark.vert", "common/check/mark.frag", 24);
    l.marks = buffer(CHECK_MARKS as u64 * 32);
    l.font = buffer(96 * 32);
    write_buffer(l.font, 0, bytes_of(check_letters()));
}
fn check_letters_close(l: CheckLetters&) {
    for h in [l.mark, l.marks, l.font] { destroy(h); }
    l = CheckLetters { .. };
}
// Draws marks into the screen pass, in the order of the parts.
fn check_letters_draw(l: const CheckLetters&, marks: const CheckMark[:], parts: const CheckPart[:]) {
    put(AT_CHECK + 12, l.marks);
    put(AT_CHECK + 13, l.font);
    let most = min(marks.len, CHECK_MARKS);
    write_buffer(l.marks, 0, bytes_of(marks[..most]));
    for p in parts {
        if p.first >= most { continue; }
        draw(l.mark, flat(p), 6, min(p.count as i64, most - p.first) as! u32);
    }
}

fn check_screen_open(c: CheckScreen&) {
    c.view[0] = compute("common/check/view.comp PART=0", 44);
    c.view[1] = compute("common/check/view.comp PART=1", 44);
    c.view[2] = compute("common/check/view.comp PART=2", 44);
    c.show = graphics("common/check/show.vert", "common/check/show.frag", 32);
    c.balls = buffer(CHECK_COUNT as u64 * 16);
    check_letters_open(c.letters);
}
// Records the picture of the scene; at half the size on the fine display of a phone, where nobody sees single pixels.
// middle: where on the screen, 0 to 1; turn: how far around, radians; cells: how many fit into the shorter side of the
// screen (the box has 26, 37 from corner to corner).
// What view.comp has to know for a picture of this size. It calculates only the part of the screen where matter can be: 19 cells to both
// sides, 28 up, 12 down; around it is only sky, and show.frag draws that. A tile is about half as large as a cell, or 8 pixels: then a ball
// lies in few tiles, and a tile has room for all its balls (tests/gfx/tiles_test.goose). What finds no room would be missing by chance.
fn check_view_part(whole: float2, middle: float2, turn: f32, cells: f32) -> CheckView {
    let scale = min(whole.x, whole.y) / cells;
    let left = clamp(floor(whole.x * middle.x - 19.0 * scale), 0.0, whole.x - 1.0);
    let top = clamp(floor(whole.y * middle.y - 28.0 * scale), 0.0, whole.y - 1.0);
    let size = float2 { clamp(ceil(whole.x * middle.x + 19.0 * scale), left + 1.0, whole.x) - left, clamp(ceil(whole.y * middle.y + 12.0 * scale), top + 1.0, whole.y) - top };
    var shift: i32 = 3;
    while (1 << shift) as f32 < scale * 0.4 && shift < 6 { shift += 1; }
    let reach = ((1 << shift) as f32 + 0.9 * scale) / scale;
    return CheckView { size: size, middle: float2 { whole.x * middle.x - left, whole.y * middle.y - top }, scale: scale, turn: turn, count: CHECK_COUNT, shift: shift,
        most: clamp(100.0 * reach * reach, 64.0, 511.0) as! i32, top: top, tall: whole.y };
}
fn check_view_tiles(v: const CheckView&) -> u32, u32 {                          // in a row, and rows
    let tile: u32 = (1 << v.shift) as! u32;
    return (v.size.x as! u32 + tile - 1) / tile, (v.size.y as! u32 + tile - 1) / tile;
}
fn check_view(c: CheckScreen&, s: const CheckScene&, middle: float2, turn: f32, cells: f32 = 46.0, empty: bool = false) { // empty: only what is behind the matter
    let w, h = surface_size();
    var part = c.coarse + 1;
    if host::scale() >= 2.0 { part += 1; }
    part = clamp((min(w, h) as f32 / cells / 5.0) as! u32, 1, part);            // never fewer than 5 pixels for a cell, unless the screen has no more
    let width = max(w / part, 1);
    let height = max(h / part, 1);
    if width != c.width || height != c.height {
        destroy(c.dots);
        destroy(c.picture);
        c.dots = texture(TextureInfo { width: width, height: height, format: Format.R32ui });
        c.picture = texture(TextureInfo { width: width, height: height, format: Format.Rgba8 });
        c.width = width;
        c.height = height;
    }
    let whole = float2 { width, height };
    let view = check_view_part(whole, middle, turn, cells);
    let used = float2 { view.size.x / whole.x, view.size.y / whole.y };
    c.place = CheckShow { from: float2 { middle.x - view.middle.x / whole.x, view.top / whole.y }, extent: used, used: used, edge: float2 { 0.5 / whole.x, 0.5 / whole.y } };
    let across, down = check_view_tiles(view);
    let count = across as i64 * down;
    if count != c.count || count * (view.most + 1) > c.room {                   // the numbers stand first and are zero between two pictures
        destroy(c.tiles);
        c.count = count;
        c.room = count * (view.most + 1);
        c.tiles = buffer(c.room as! u64 * 4);
    }
    if !empty { check_scene_use(s); }
    put(AT_CHECK + 9, c.balls);
    put(AT_CHECK + 10, c.dots);
    put(AT_CHECK + 11, c.picture);
    put(AT_CHECK + 14, c.tiles);
    let push = flat(view);
    if !empty {
        run(c.view[0], push, (CHECK_COUNT as u32 + 63) / 64);
        barrier();
        run(c.view[1], push, across, down);
        barrier();
    }
    run(c.view[2], push, (view.size.x as! u32 + 7) / 8, (view.size.y as! u32 + 7) / 8);
}
fn check_screen_ready(c: const CheckScreen&, empty: bool) -> bool {
    return check_ready([c.view[2], c.show]) && (empty || check_ready(c.view));
}
fn check_screen_close(c: CheckScreen&) {
    for i in 0..3 { destroy(c.view[i]); }
    for h in [c.show, c.dots, c.picture, c.balls, c.tiles] { destroy(h); }
    check_letters_close(c.letters);
    c = CheckScreen { .. };
}
// Draws the picture and everything in `marks`: inside the frame, before frame_end.
fn check_show(c: const CheckScreen&, marks: const CheckMark[:]) {
    screen_begin();
    draw(c.show, flat(c.place), 3);
    if marks.len > 0 { check_letters_draw(c.letters, marks, [CheckPart { count: marks.len as! u32, .. }]); }
}
