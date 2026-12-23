// tests/gfx/close_test.goose (WS1): Agon ends, or loses its driver, in the middle of making a shader. That happens to who closes it in the first seconds of a new
// version: shaders are made beside the game then. The thread that makes them must be at rest before anything goes that it uses; Vulkan's checker watches.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import std;
import os;

extern fn c_close() = "gfx_close";
extern fn c_lose_every(frames: i32) = "close_lose_every";

fn ask() -> gfx::Handle { return gfx::graphics("common/check/mark.vert", "common/check/mark.frag", 24); }

fn main() {
    gfx::headless_width = 64;
    gfx::headless_height = 64;
    for round in 0..12 {                       // at once, and up to some milliseconds later: in each part of the work
        assert(gfx::init(true));
        let h = ask();
        if round > 5 { sleep_ms(round - 5); }
        c_close();
    }
    c_lose_every(1);                           // from now on each frame finds the device lost
    assert(gfx::init(true));
    var h = gfx::Handle { .. };
    for round in 0..12 {
        gfx::destroy(h);
        h = ask();
        gfx::frame_begin();                    // here everything is made again
        assert(gfx::renewals() == (round + 1) as! u32);
        gfx::frame_end();
    }
    loop { let finished, worked = gfx::is_ready(h);  if finished { assert(worked);  break; } }
    c_close();
    print("closed 12 times and lost 12 times while a shader was being made");
}
