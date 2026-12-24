// tests/render/store_test.goose (WS6): what a phone's driver made of the shaders is stored while the game runs, and read at the next start. Android ends an app without telling
// it, so nothing here closes the game before it looks at the file. The driver is one of store_test.c, slow like a phone's; the real one of the tests stores nothing.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import std;
import os;

extern fn c_begin(ms: i32, fresh: i32) = "store_begin";
extern fn c_slow() -> i32 = "store_slow";
extern fn c_opened_with() -> i32 = "store_opened_with";
extern fn c_at_once() -> i32 = "store_at_once";
extern fn c_bytes() -> i64 = "store_bytes";
extern fn c_close() = "gfx_close";
extern fn c_damage(at: i32, shorter: i32) = "store_damage";

let NAMES = ["render/sky.comp PASS=0", "render/sky.comp PASS=2", "render/filter.comp", "render/gather.comp", "render/tone.comp PASS=0", "render/tone.comp PASS=1"];

let WHOLE: i64 = 56 + 6 * 8;                                               // bytes of a file with all six: the head, and what this driver writes for each

fn make(wait: bool) -> f64 {                                               // all of them; the seconds until the last one is there
    let from = clock();
    var all: gfx::Handle[>..] = [];
    for name in NAMES { all.push(gfx::compute(name)); }
    if !wait { return 0.0; }
    for h in all { loop { let done, worked = gfx::is_ready(h);  if done { assert(worked);  break; }  sleep_ms(1); } }
    let took = clock() - from;
    let until = clock() + 20.0;
    while clock() < until && c_bytes() != WHOLE { sleep_ms(2); }           // the file is written right after the last one, and once or twice before that
    return took;
}

fn main() {
    gfx::headless_width = 64;
    gfx::headless_height = 64;
    assert(gfx::init(true));

    c_begin(300, 1);
    let first = make(true);
    let bytes = c_bytes();
    print("first start: ", round(first * 1000.0), " ms, ", c_slow(), " shaders made, up to ", c_at_once(), " at once; the file has ", bytes, " bytes, and the game still runs");
    assert(c_slow() == 6 && c_opened_with() == 0 && bytes == WHOLE);

    c_begin(300, 0);
    let second = make(true);
    print("second start: ", round(second * 1000.0), " ms, ", c_opened_with(), " shaders from the file, ", c_slow(), " made");
    assert(c_slow() == 0 && c_opened_with() == 6 && c_bytes() == bytes);              // (the seconds are not judged: the real driver behind it needs some of its own)

    // A file that is not whole, or of another driver, is not shown to the driver. All is made again, and the next file is right
    for wrong in 0..3 {
        if wrong == 0 { c_damage(70, 0); }                                 // in the driver's own bytes
        if wrong == 1 { c_damage(24, 0); }                                 // which maker of chips
        if wrong == 2 { c_damage(-1, 5); }                                 // written only in part
        c_begin(20, 0);
        assert(c_opened_with() == 0);
        make(true);
        assert(c_slow() == 6 && c_bytes() == bytes);
        c_begin(20, 0);
        assert(c_opened_with() == 6);
    }
    print("a damaged file, one of another chip and one written in part: made again, and right the next time");

    // Whoever gives up in the middle of a long first start keeps what is made until then
    c_begin(900, 1);
    make(false);
    let until = clock() + 10.0;
    while clock() < until && c_bytes() == 0 { sleep_ms(5); }
    let kept = c_slow();
    print("in the middle: the file is there after ", kept, " of 6 shaders were begun, ", c_bytes(), " bytes");
    assert(c_bytes() > 0 && c_bytes() < bytes);
    c_close();                                                             // it waits for the shader that is just being made; without that the program would end under the feet of its thread
}
