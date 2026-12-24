// src/matter/chip.goose (WS4): does this chip do each single operation of the solver as the computer does? For the page "Check this phone": when matter comes out differently
// there, this names the operation. Loaded only by who writes `import matter.chip;`. shaders/matter/chip.comp is the other half and has the same sums.
import core;
import gfx;
import binary;
namespace matter;

let CHIP_MANY: i64 = 4096;
let CHIP_PLACE: u32 = 65;                      // AT_CHECK in shaders/common/bindings.glsl: the buffers of that page
let CHIP_NAMES: const u8[:][11] = ["large whole numbers to decimals, as the chip likes", "the same without a sign", "the same as the solver does it", "sums that round", "four sums at once",
    "decimals to whole numbers", "counting bits", "single values of a row", "reading what was just written", "reading what another thread clears later", "lists of many threads"];
// These may differ: Vulkan leaves them open, and the solver does not rest on them any more. They are said all the same, for they tell what this chip does.
let CHIP_MAY: bool[11] = [true, true, false, false, false, false, false, false, false, true, false];

// Adds one line to `out`: "Operations of matter: all as known", or how many of 4096 differ in which one. false: one differs that must not. Has its own buffer, so it needs no matter and touches none.
fn chip_told(out: u8[>..]&) -> bool {
    let bytes = CHIP_MANY as u64 * 8 * 16;
    var nothing: u32[>..] = [];
    for i in 0..CHIP_MANY * 32 { nothing.push(0); }
    let told = gfx::buffer(bytes);
    gfx::write_buffer(told, 0, bytes_of(nothing));
    gfx::put(CHIP_PLACE, told);
    let made: gfx::Handle[2] = [gfx::compute("matter/chip.comp PASS=0", 16), gfx::compute("matter/chip.comp PASS=1", 16)];
    for k in 0..2 { gfx::run(made[k], gfx::flat(Push { .. }), CHIP_MANY as! u32 / 64);  gfx::barrier(); }
    var got: u8[>..] = [];
    let ticket = gfx::read_later(told, 0, bytes);
    gfx::read(ticket, got, true);
    for k in 0..2 { gfx::destroy(made[k]); }
    gfx::destroy(told);
    var differ: i64[11] = [0; 11];
    if got.len != bytes as i64 { format(out, "Operations of matter: no answer\n");  return false; }
    var lists: i64[256] = [0; 256];
    for i in 0..CHIP_MANY {
        let r = ((i + 1) * 2654435769) as! u32;
        let x = (r as! i32) >> (i & 7);
        let f = ((r >> 8) as! i32) as f32 * 0.000000059604644775390625 - 0.5;
        let v: f32[4] = [f, f * 0.37, 1.0 - f, f * f];
        let large = binary::bits_of_f32(x as! f32);
        if word(got, i * 4) != large { differ[0] += 1; }
        if word(got, i * 4 + 1) != binary::bits_of_f32(r as! f32) { differ[1] += 1; }
        if word(got, i * 4 + 2) != large { differ[2] += 1; }
        let sum: f32 = f * 0.4142136 + 12582912.0;
        if word(got, i * 4 + 3) != binary::bits_of_f32(sum) { differ[3] += 1; }
        var same = true;
        for k in 0..4 { let w: f32 = v[k] * 0.7310586 + v[3 - k] * f;  if word(got, (CHIP_MANY + i) * 4 + k) != binary::bits_of_f32(w) { same = false; } }
        if !same { differ[4] += 1; }
        let a: f32 = f * 1.0e6;
        let b: f32 = f * 2.0e9;
        let whole: f32 = a + (if a < 0.0 { -0.5 } else { 0.5 });
        if word(got, (2 * CHIP_MANY + i) * 4) != (whole as! i32) as! u32 || word(got, (2 * CHIP_MANY + i) * 4 + 1) != (b as! i32) as! u32 { differ[5] += 1; }
        var ones: u32 = 0;  var lowest: u32 = 32;
        for k in 0..32 { if ((r >> k) & 1) != 0 { ones += 1;  if lowest == 32 { lowest = k as! u32; } } }
        if word(got, (2 * CHIP_MANY + i) * 4 + 2) != ones || word(got, (2 * CHIP_MANY + i) * 4 + 3) != lowest { differ[6] += 1; }
        if word(got, 3 * CHIP_MANY * 4 + i) != r { differ[7] += 1; }
        if word(got, (5 * CHIP_MANY + i) * 4) != ((r as i64 + i) & 0xffffffff) as! u32 || word(got, (5 * CHIP_MANY + i) * 4 + 1) != ((x as i64 + 7) & 0xffffffff) as! u32 { differ[8] += 1; }
        if word(got, (5 * CHIP_MANY + i) * 4 + 2) != ((i / 64 * 64 + 1) * 2654435769) as! u32 { differ[9] += 1; }
        lists[i & 255] += i + 1 - word(got, (5 * CHIP_MANY + i) * 4 + 3);
    }
    for k in 0..256 { if lists[k] != word(got, (7 * CHIP_MANY + k) * 4) { differ[10] += 1; } }
    format(out, "Operations of matter:");
    var fine = true;
    var any = false;
    for k in 0..11 {
        if differ[k] == 0 { continue; }
        format(out, if any { ", " } else { " " }, CHIP_NAMES[k], ": ", differ[k], " of ", if k == 10 { 256 } else { CHIP_MANY }, if CHIP_MAY[k] { " differ (allowed)" } else { " WRONG" });
        any = true;
        if !CHIP_MAY[k] { fine = false; }
    }
    format(out, if any { "\n" } else { " all as known\n" });
    return fine;
}
