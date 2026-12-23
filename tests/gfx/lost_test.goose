// tests/gfx/lost_test.goose (WS1): the graphics driver gives up again and again. Handles stay, what the processor wrote stays,
// what shaders calculated is empty, the known world comes out again, and no memory gets lost. The loss is pretended: the
// device is healthy, so this shows that everything is made again, not what a broken driver does.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import gfx.check;
import vec;
import std;

extern fn c_lose_every(frames: i32) = "lose_every";
extern fn c_chip_memory() -> u64 = "chip_memory";
extern fn c_close() = "gfx_close";

let COUNT: i64 = 8388608;                      // bytes that copy.comp moves here: 512 groups of 64 times 16
let GROUPS: u32 = 8192;

fn holds(b: gfx::Handle, want: const u8[:]) -> bool {
    var got: u8[>..] = [];
    return gfx::read(gfx::read_later(b, 0, want.len as! u64), got, true) && got == want;
}

fn main() {
    c_lose_every(2);
    gfx::headless_width = 320;
    gfx::headless_height = 200;
    assert(gfx::init(true));
    var bytes: u8[>..] = [];
    for i in 0..COUNT { bytes.push(((i * 7 + i / 256) & 255) as! u8); }
    var nothing: u8[>..] = [];
    for i in 0..COUNT { nothing.push(0); }

    let kept = gfx::buffer(COUNT as! u64);     // only written by the processor, in two parts
    gfx::write_buffer(kept, 0, bytes[..5000]);
    gfx::write_buffer(kept, 5000, bytes[5000..]);
    let made = gfx::buffer(COUNT as! u64);     // written by a shader
    let copy = gfx::compute("common/check/copy.comp");
    let wrong = gfx::compute("there/is/none.comp");                              // a mistake stays a mistake
    var s = gfx::CheckScene { .. };
    var c = gfx::CheckScreen { .. };
    gfx::check_scene_open(s);
    gfx::check_screen_open(c);
    var before: u8[>..] = [];                  // the picture of the frame before
    var used: u64 = 0;
    var old: u32 = 0;
    let start = host::now_ms();
    for frame in 1..25 {
        gfx::frame_begin();                    // every second one finds the device lost
        let lost = frame % 2 == 0;
        assert(gfx::renewals() == (frame / 2) as! u32);
        if lost {
            var got: u8[>..] = [];
            assert(!gfx::read(old, got, true));                                 // it was on its way when the driver gave up
            assert(holds(kept, bytes) && holds(made, nothing));
        }
        gfx::put(gfx::AT_CHECK, kept);
        gfx::put(gfx::AT_CHECK + 1, made);
        gfx::run(copy, "", GROUPS);
        assert(holds(made, bytes));
        let finished, worked = gfx::is_ready(wrong);
        assert(finished && !worked);

        gfx::check_scene_begin(s);             // the known world
        for i in 0..2 {
            gfx::check_scene_tick(s);
            var state: u8[>..] = [];
            assert(gfx::read(gfx::check_scene_ask(s), state, true));
            assert(gfx::check_scene_hash(state) == gfx::check_scene_known(s.tick));
        }

        gfx::check_view(c, s, float2 { 0.5, 0.5 }, 0.6);                        // the same picture, letters included
        var marks: gfx::CheckMark[>..] = [];
        gfx::check_text(marks, 10.0, 10.0, 12.0, 0xffffffff, "Still here");
        gfx::check_show(c, marks);
        let shot = gfx::screenshot();
        gfx::frame_end();
        var picture: u8[>..] = [];
        assert(gfx::read(shot, picture, true) && picture.len == 320 * 200 * 4);
        assert(before.len == 0 || picture == before);
        before.clear();
        before.append(picture);

        if frame == 4 { used = c_chip_memory(); }
        if frame > 4 && lost { assert(c_chip_memory() == used); }
        let next = gfx::read_later(kept, 0, 64);
        assert(next != old);
        old = next;
    }
    var line: u8[>..] = [];
    format(line, "12 lost devices, ");
    format_flt(line, (host::now_ms() - start) / 12.0, 0);
    format(line, " ms from one to the next, ", used / 1048576, " MB on the chip each time");
    print(line);
    c_close();
}
