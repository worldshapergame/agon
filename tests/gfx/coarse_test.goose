// tests/gfx/coarse_test.goose (WS1): a slow chip draws the scene with fewer pixels. The player must see the same: no lines, dots or
// holes that the fine picture does not have. Pictures of both and of where they differ stay in the folder of the test.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import gfx.check;
import vec;
import std;

let W: i64 = 1080;                                                              // a phone held upright
let H: i64 = 2400;
let BLOCK: i64 = 8;                                                             // pixels: compared is the mean of so many by so many
fn shot(s: const gfx::CheckScene&, c: gfx::CheckScreen&, coarse: u32, turn: f32, out: u8[>..]&) {
    c.coarse = coarse;
    gfx::frame_begin();
    gfx::check_view(c, s, float2 { 0.5, 0.35 }, turn, 46.0);
    let marks: gfx::CheckMark[>..] = [];
    gfx::check_show(c, marks);
    let ticket = gfx::screenshot();
    gfx::frame_end();
    out.clear();
    assert(gfx::read(ticket, out, true) && out.len == W * H * 4);
}
fn mean(p: const u8[:], x: i64, y: i64, k: i64) -> f32 {                        // of one colour of one block
    var sum: i64 = 0;
    for j in 0..BLOCK { for i in 0..BLOCK { sum += p[((y * BLOCK + j) * W + x * BLOCK + i) * 4 + k]; } }
    return sum as! f32 / (BLOCK * BLOCK) as f32;
}
fn main() {
    gfx::headless_width = W as! u32;
    gfx::headless_height = H as! u32;
    assert(gfx::init(true));
    var s = gfx::CheckScene { .. };
    var c = gfx::CheckScreen { .. };
    gfx::check_scene_open(s);
    gfx::check_screen_open(c);
    var fine: u8[>..] = [];
    var rough: u8[>..] = [];
    let moments: i64[3] = [3, 20, 70];
    var t = 0;
    for m in 0..3 {
        while t < moments[m] {
            gfx::frame_begin();
            gfx::check_scene_tick(s);
            gfx::frame_end();
            t += 1;
        }
        let turn = 0.75 + 0.35 * sin(m as f32 * 2.0);
        shot(s, c, 0, turn, fine);
        shot(s, c, 3, turn, rough);
        var name: u8[..32] = "";
        format(name, "fine-", t, ".png");
        assert(host::png_write(name, fine, W as! i32, H as! i32));
        name.clear();
        format(name, "coarse-", t, ".png");
        assert(host::png_write(name, rough, W as! i32, H as! i32));
        var worst: f32 = 0.0;
        var many: i64 = 0;
        var seen: i64 = 0;
        for y in 0..H / BLOCK {
            for x in 0..W / BLOCK {
                var most: f32 = 0.0;
                for k in 0..3 { most = max(most, abs(mean(fine, x, y, k) - mean(rough, x, y, k))); }
                worst = max(worst, most);
                if most > 24.0 { many += 1; }
                if most > 0.0 { seen += 1; }
            }
        }
        var line: u8[>..] = [];
        format(line, "tick ", t, ": largest difference ");
        format_flt(line, worst, 1);
        format(line, " of 255; ", many, " of ", seen, " places differ by more than 24");
        print(line);
        assert(seen > 4000 && worst < 66.0 && many * 50 < seen);               // with a dark edge around everything, half a pixel aside: 94, and 6 of 100 places
    }
}
