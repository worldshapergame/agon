// tests/gfx/screen_test.goose (WS1): the screen: picture, letters and boxes, on displays that are built in turned as in a phone.
// The player must always see the same.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import gfx.check;
import vec;
import std;

extern fn c_close() = "gfx_close";

fn pixel(shot: const u8[:], x: i64, y: i64) -> i64[3] {
    let at = (y * 400 + x) * 4;
    return [shot[at], shot[at + 1], shot[at + 2]];
}

fn look(turn: u32, out: u8[>..]&) {
    gfx::headless_width = 400;
    gfx::headless_height = 600;
    gfx::headless_turn = turn;
    assert(gfx::init(true));
    let w, h = gfx::surface_size();
    assert(w == 400 && h == 600);
    var s = gfx::CheckScene { .. };
    var c = gfx::CheckScreen { .. };
    gfx::check_scene_open(s);
    gfx::check_screen_open(c);
    var ticket: u32 = 0;
    for i in 0..5 {                            // more frames than may be under way
        gfx::frame_begin();
        gfx::pass("matter");
        gfx::check_scene_tick(s);
        gfx::pass("picture");
        gfx::check_view(c, s, float2 { 0.5, 0.5 }, 0.6, 32.0);
        var marks: gfx::CheckMark[>..] = [];
        gfx::check_box(marks, 20.0, 20.0, 60.0, 40.0, 0.0, 0xff0000ff);         // red, upper left
        gfx::check_box(marks, 340.0, 560.0, 40.0, 20.0, 0.0, 0xffff0000);       // blue, lower right
        gfx::check_text(marks, 100.0, 30.0, 20.0, 0xffffffff, "Agon");
        gfx::check_text(marks, 20.0, 500.0, 9.0, 0xffffffff, "The quick brown fox jumps over the lazy dog.");
        gfx::check_text(marks, 20.0, 520.0, 9.0, 0xff80ffff, "0123456789 (+-*/=) <>?!%&#@$ {[|]} ~^_`'\",;:", true);
        gfx::check_text(marks, 20.0, 540.0, 9.0, 0xffffffff, "THE QUICK BROWN FOX JUMPS OVER A LAZY DOG");
        gfx::check_show(c, marks);
        if i == 4 { ticket = gfx::screenshot(); }
        gfx::frame_end();
    }
    assert(gfx::read(ticket, out, true));
    assert(out.len == 400 * 600 * 4);
    assert(pixel(out, 30, 30) == [255, 0, 0] && pixel(out, 78, 58) == [255, 0, 0] && pixel(out, 82, 58) != [255, 0, 0]);
    assert(pixel(out, 350, 570) == [0, 0, 255] && pixel(out, 336, 570) != [0, 0, 255]);
    var times: gfx::PassTime[>..] = [];
    gfx::times(times);
    print("turn ", turn * 90, ": ", times);
    assert(times.len == 3 && times[0].name == "matter" && times[1].name == "picture" && times[2].name == "screen" && times[0].ms > 0.0);
    c_close();
}

fn main() {
    var first: u8[>..] = [];
    look(0, first);
    assert(host::png_write("upright.png", first, 400, 600));
    for turn in 1..4 {
        var other: u8[>..] = [];
        look(turn as! u32, other);
        var differ = 0;
        for i in 0..first.len { if abs(first[i] as i64 - other[i]) > 12 { differ += 1; } }
        var name: u8[..32] = "";
        format(name, "turned-", turn * 90, ".png");
        assert(host::png_write(name, other, 400, 600));
        print("  ", differ, " of ", first.len, " numbers look different");
        assert(differ < first.len / 500);      // only the edges of letters: their pixels are cut from another side
    }
}
