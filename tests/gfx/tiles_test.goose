// tests/gfx/tiles_test.goose (WS1): each tile of the picture of the scene has room for all balls that lie in it, on fine and on coarse
// pictures, from the first step to the calm sea. A ball without room would be missing by chance, and the picture would flicker.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import gfx.check;
import vec;
import std;

let ROOM: i64 = 16384;                                                          // tiles in the largest of these pictures
fn fullest(c: const gfx::CheckScreen&, s: const gfx::CheckScene&, tiles: gfx::Handle, whole: float2, turn: f32) -> f32 {      // 1: a tile without any room left
    let view = gfx::check_view_part(whole, float2 { 0.5, 0.35 }, turn, 46.0);
    let across, down = gfx::check_view_tiles(view);
    let count = across as i64 * down;
    assert(count <= ROOM);
    var nothing: u8[>..] = [];
    for i in 0..count * 4 { nothing.push(0); }
    gfx::write_buffer(tiles, 0, nothing);
    gfx::barrier();
    gfx::check_scene_use(s);
    gfx::put(gfx::AT_CHECK + 9, c.balls);
    gfx::put(gfx::AT_CHECK + 14, tiles);
    gfx::run(c.view[0], gfx::flat(view), (gfx::CHECK_COUNT as u32 + 63) / 64);
    gfx::barrier();
    var got: u8[>..] = [];
    assert(gfx::read(gfx::read_later(tiles, 0, (count * 4) as! u64), got, true));
    var longest: i64 = 0;
    for i in 0..count { longest = max(longest, got[i * 4] as i64 + got[i * 4 + 1] as i64 * 256 + got[i * 4 + 2] as i64 * 65536); }
    assert(longest > 10);
    return longest as! f32 / view.most as f32;
}
fn main() {
    gfx::headless_width = 64;
    gfx::headless_height = 64;
    assert(gfx::init(true));
    let tiles = gfx::buffer((ROOM * 512 * 4) as! u64);
    var s = gfx::CheckScene { .. };
    var c = gfx::CheckScreen { .. };
    gfx::check_scene_open(s);
    gfx::check_screen_open(c);
    // 5 pixels for each cell (the coarsest), a phone at its coarsest and at its best, a window
    let sizes = [float2 { 230.0, 500.0 }, float2 { 256.0, 554.0 }, float2 { 540.0, 1200.0 }, float2 { 1280.0, 720.0 }];
    var full: f32[4] = [0.0; 4];
    for t in 0..121 {
        gfx::frame_begin();
        if t == 0 { gfx::check_scene_step(s); } else { gfx::check_scene_tick(s); }                     // what stands in front of what is known after the first step
        if t < 4 || t % 5 == 0 {
            for i in 0..4 { full[i] = max(full[i], fullest(c, s, tiles, sizes[i], 0.75 + 0.35 * sin(t as f32))); }
        }
        gfx::frame_end();
    }
    var line: u8[>..] = [];
    format(line, "the fullest tile, in percent of its room:");
    for i in 0..4 { format(line, " "); format_flt(line, full[i] * 100.0, 0); }
    print(line);
    for i in 0..4 { assert(full[i] < 0.95); }
}
