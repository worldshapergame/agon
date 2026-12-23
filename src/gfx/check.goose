// src/gfx/check.goose (WS1): the tests behind the page "Check this phone". Docs: docs/ARCHITECTURE.md §9.4, §11.9.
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
struct CheckMemory { from: Handle = Handle { .. }, to: Handle = Handle { .. }, copy: Handle = Handle { .. } }

fn check_memory_open(m: CheckMemory&) {
    m.from = buffer(CHECK_MEMORY as u64 * 16);
    m.to = buffer(CHECK_MEMORY as u64 * 16);
    m.copy = compute("common/check/copy.comp");
}
fn check_memory_run(m: const CheckMemory&, times: i32) {  // reads and writes 32 MB each time
    put(AT_CHECK, m.from);
    put(AT_CHECK + 1, m.to);
    for i in 0..times { run(m.copy, "", CHECK_MEMORY / 64); barrier(); }
}
fn check_memory_close(m: CheckMemory&) { destroy(m.from); destroy(m.to); destroy(m.copy); m = CheckMemory { .. }; }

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

struct CheckScene { state: Handle = Handle { .. }, used: Handle = Handle { .. }, args: Handle = Handle { .. }, others: Handle[7] = [Handle { .. }; 7],
    pass: Handle[5] = [Handle { .. }; 5], count: Handle = Handle { .. }, tick: i32 = 0 }
struct CheckPush { n: i32 = 0, gravity: f32 = 0.0 }

fn check_scene_open(s: CheckScene&) {
    s.pass[0] = compute("common/check/solver.comp PASS=0", 8);
    s.pass[1] = compute("common/check/solver.comp PASS=1", 8);
    s.pass[2] = compute("common/check/solver.comp PASS=2", 8);
    s.pass[3] = compute("common/check/solver.comp PASS=3", 8);
    s.pass[4] = compute("common/check/solver.comp PASS=4", 8);
    s.count = compute("common/check/args.comp");
    check_scene_begin(s);
}
fn check_scene_begin(s: CheckScene&) {                    // from tick 0, also for the second time
    s.tick = 0;
    check_scene_empty(s);
    s.args = buffer(24);
    s.state = buffer(CHECK_COUNT as u64 * CHECK_WORDS as u64 * 4);
    s.used = buffer(16 + CHECK_CELLS as u64 * 4);
    let sizes: u64[7] = [CHECK_ENTRIES as u64 * 80, CHECK_ENTRIES as u64 * 4, CHECK_CELLS as u64 * 4, CHECK_CELLS as u64 * 4,   // entries, next, head, slot
        CHECK_CELLS as u64 * 27 * 32, CHECK_CELLS as u64 * 16, CHECK_CELLS as u64 * 4];                                         // sums, nodes, heat
    for i in 0..7 { s.others[i] = buffer(sizes[i]); }
    check_scene_use(s);
    var particles: i32[>..] = [];
    check_scene_block(particles, 4, 4, 4, 16, 28, 48, 0, 65536, 76800);
    check_scene_block(particles, 18, 14, 6, 12, 12, 12, 1, 40960, 153600);
    check_scene_block(particles, 18, 4, 18, 12, 16, 12, 2, 122880, 76800);
    assert(particles.len == CHECK_COUNT * CHECK_WORDS);
    write_buffer(s.state, 0, bytes_of(particles));
    var none: i32[>..] = [];
    for i in 0..CHECK_CELLS { none.push(-1); }
    write_buffer(s.others[2], 0, bytes_of(none));
    write_buffer(s.others[3], 0, bytes_of(none));
    run(s.pass[0], check_scene_push(), (CHECK_COUNT as u32 + 63) / 64);
    barrier();
}
fn check_scene_use(s: const CheckScene&) {                // other tests use the same numbers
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
fn check_scene_push() -> u8[..128] { return flat(CheckPush { n: CHECK_COUNT, gravity: 0.0012111111 }); }   // 9.81 m/s2 in cells per step

fn check_scene_block(out: i32[>..]&, x: i32, y: i32, z: i32, nx: i32, ny: i32, nz: i32, kind: i32, mass: i32, heat: i32) {
    let one: i32 = 4194304;                    // no stretch
    for i in 0..nx { for j in 0..ny { for k in 0..nz {
        let at: i32[3] = [x * 1048576 + 262144 + i * 524288, y * 1048576 + 262144 + j * 524288, z * 1048576 + 262144 + k * 524288];
        out.append([at[0], at[1], at[2], one,   0, 0, 0, heat,   0, 0, 0, 0,   0, 0, 0, 0,   0, 0, 0, 0,   one, one, one, 0,   mass, kind, 0, 0]);
    } } }
}

fn check_scene_tick(s: CheckScene&) {                     // six steps of 1/360 s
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
fn check_scene_ask(s: const CheckScene&) -> u32 { return read_later(s.state, 0, CHECK_COUNT as u64 * CHECK_WORDS as u64 * 4); }

fn check_scene_empty(s: CheckScene&) {
    destroy(s.state);
    destroy(s.used);
    destroy(s.args);
    for i in 0..7 { destroy(s.others[i]); }
}
fn check_scene_close(s: CheckScene&) {
    check_scene_empty(s);
    destroy(s.count);
    for i in 0..5 { destroy(s.pass[i]); }
    s = CheckScene { .. };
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
// What the hash must be after some ticks; 0: not known.
fn check_scene_known(tick: i32) -> u64 {
    return match tick {
        1 => 0x8ee655d574460a31, 2 => 0xb2374e0e8b5bcad4, 10 => 0xfb09eb4b1c18a781, 25 => 0x82c4909b94f71d9b, 60 => 0xb8979f6b29710ef9,
        180 => 0xf07efba4873ae891, _ => 0,
    };
}

// ── Seeing it: the scene as a picture, with letters and boxes on top ────────────────────
// Only for the page "Check this phone" and for tests, as long as there is no `ui`: a font of straight strokes.

struct CheckView { size: float2, middle: float2, scale: f32, turn: f32, count: i32 }             // the push block of view.comp
struct CheckMark { at: float2, size: float2, glyph: u32, colour: u32, unit: f32, thick: f32 }     // mark.glsl
struct CheckScreen {
    view: Handle[3] = [Handle { .. }; 3], show: Handle = Handle { .. }, mark: Handle = Handle { .. },
    dots: Handle = Handle { .. }, picture: Handle = Handle { .. }, marks: Handle = Handle { .. }, font: Handle = Handle { .. },
    width: u32 = 0, height: u32 = 0,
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
    0046,4006|002340,2326|00400646|30101636|0046|10303616|022042|0747|1021|12324346,453616051444|0006,0312324345361605|
    4332120305163645|4046,4332120305163645|044443321203051636|40302126,1232|42473818,4332120305163645|0006,0312324346|2226,2020|
    32372818,3030|0006,420446|202536|0206,03122326,23324346|0206,0312324346|123243453616050312|0208,0312324345361605|
    4248,4332120305163645|0206,031232|43321203143445361605|202536,1232|0205163645,4246|022642|0216243642|0246,4206|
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
    let unit = height / 6.0;
    var at = x;
    for c in text {
        let lo, hi = check_sides(c);
        if lo <= hi {
            marks.push(CheckMark { at: float2 { at - (lo + 1.0) * unit, y - unit }, size: float2 { unit * 6.0, unit * 10.0 },
                glyph: c - 32, colour: colour, unit: unit, thick: if bold { 0.62 } else { 0.4 } });
            at += (hi - lo + 2) * unit;
        } else { at += unit * 3.5; }
    }
    return at;
}
fn check_width(height: f32, text: const u8[:]) -> f32 {   // how long the line will be
    var units: f32 = 0.0;
    for c in text { let lo, hi = check_sides(c); units += if lo <= hi { hi - lo + 2.0 } else { 3.5 }; }
    return units * height / 6.0;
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

fn check_screen_open(c: CheckScreen&) {
    c.view[0] = compute("common/check/view.comp PART=0", 28);
    c.view[1] = compute("common/check/view.comp PART=1", 28);
    c.view[2] = compute("common/check/view.comp PART=2", 28);
    c.show = graphics("common/check/show.vert", "common/check/show.frag");
    c.mark = graphics("common/check/mark.vert", "common/check/mark.frag");
    c.marks = buffer(CHECK_MARKS as u64 * 32);
    c.font = buffer(96 * 32);
    write_buffer(c.font, 0, bytes_of(check_letters()));
}
// Records the picture of the scene at half the size of the screen. middle: where on the screen, 0 to 1; turn: how far around,
// radians; cells: how many fit into the shorter side of the screen (the box has 32, 46 from corner to corner).
fn check_view(c: CheckScreen&, s: const CheckScene&, middle: float2, turn: f32, cells: f32 = 46.0) {
    let w, h = surface_size();
    let width = max(w / 2, 1);
    let height = max(h / 2, 1);
    if width != c.width || height != c.height {
        destroy(c.dots);
        destroy(c.picture);
        c.dots = texture(TextureInfo { width: width, height: height, format: Format.R32ui });
        c.picture = texture(TextureInfo { width: width, height: height, format: Format.Rgba8 });
        c.width = width;
        c.height = height;
    }
    check_scene_use(s);
    put(AT_CHECK + 10, c.dots);
    put(AT_CHECK + 11, c.picture);
    let size = float2 { width, height };
    let push = flat(CheckView { size: size, middle: float2 { size.x * middle.x, size.y * middle.y }, scale: min(size.x, size.y) / cells, turn: turn, count: CHECK_COUNT });
    run(c.view[0], push, (width + 7) / 8, (height + 7) / 8);
    barrier();
    run(c.view[1], push, (CHECK_COUNT as u32 + 63) / 64);
    barrier();
    run(c.view[2], push, (width + 7) / 8, (height + 7) / 8);
}
fn check_screen_close(c: CheckScreen&) {
    for i in 0..3 { destroy(c.view[i]); }
    for h in [c.show, c.mark, c.dots, c.picture, c.marks, c.font] { destroy(h); }
    c = CheckScreen { .. };
}
// Draws the picture and everything in `marks`: inside the frame, before frame_end.
fn check_show(c: const CheckScreen&, marks: const CheckMark[:]) {
    put(AT_CHECK + 12, c.marks);
    put(AT_CHECK + 13, c.font);
    screen_begin();
    let count = min(marks.len, CHECK_MARKS);
    write_buffer(c.marks, 0, bytes_of(marks[..count]));
    draw(c.show, "", 3);
    draw(c.mark, "", 6, count as! u32);
}
