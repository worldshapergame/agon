// tests/gfx/misuse_test.goose (WS1): wrong calls of gfx give a line in the log. They never crash, never disturb what comes
// after them, and never reach the driver: the checker of Vulkan would complain, and that fails a test.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import gfx.check;
import vec;
import std;

let WORK = "common/check/order.comp STEP=0";

fn main() {
    gfx::headless_width = 64;
    gfx::headless_height = 64;
    assert(gfx::init(true));
    let none = gfx::Handle { .. };
    let push: u32[1] = [7];
    let four = bytes_of(push);
    var got: u8[>..] = [];

    // Before the first frame, and handles that are empty, of the wrong kind or destroyed.
    let numbers = gfx::buffer(16384);
    let small = gfx::buffer(1);                          // at least 16 bytes
    let work = gfx::compute(WORK, 4);
    let gone = gfx::buffer(64);
    let picture = gfx::texture(gfx::TextureInfo { width: 8, height: 8, format: gfx::Format.Rgba8 });
    let deep = gfx::texture(gfx::TextureInfo { width: 4, height: 4, depth: 4, format: gfx::Format.R32f });
    gfx::destroy(gone);
    gfx::destroy(gone);
    gfx::destroy(none);                                  // nothing to destroy is fine, without a line
    for wrong in [none, gone, work, picture, gfx::Handle { index: 4000000, generation: 1 }] {
        gfx::write_buffer(wrong, 0, four);
        assert(gfx::read_later(wrong, 0, 4) == 0);
        gfx::run_indirect(work, four, wrong, 0);
    }
    for wrong in [none, gone, numbers, picture] {
        gfx::run(wrong, four, 1);
        gfx::draw(wrong, four, 3);
        let ready, worked = gfx::is_ready(wrong);
        assert(ready && !worked);
    }
    gfx::write_texture(numbers, four);

    // Places and sizes that do not fit.
    gfx::write_buffer(numbers, 16384, four);
    gfx::write_buffer(numbers, 0xfffffffffffffffe, four);
    gfx::write_buffer(small, 16, four);
    gfx::write_buffer(numbers, 0, "");
    assert(gfx::read_later(numbers, 16383, 2) == 0 && gfx::read_later(numbers, 0xffffffffffffffff, 2) == 0 && gfx::read_later(numbers, 0, 0) == 0);
    assert(!gfx::read(0, got, true) && !gfx::read(123456, got, true) && got.len == 0);
    gfx::write_texture(picture, four);
    assert(gfx::buffer(0xffffffffffff).index == 0);
    assert(gfx::texture(gfx::TextureInfo { width: 0 }).index == 0 && gfx::texture(gfx::TextureInfo { width: 1000000 }).index == 0);
    assert(gfx::texture(gfx::TextureInfo { width: 100000, height: 4, depth: 4 }).index == 0);

    // Numbers without a resource, or with one of the wrong kind.
    gfx::put(gfx::AT_CHECK, none);
    gfx::run(work, four, 1);
    gfx::put(gfx::AT_CHECK, picture);
    gfx::run(work, four, 1);
    gfx::put(gfx::AT_CHECK, work);                       // a pipeline has no number
    gfx::put(80, numbers);
    gfx::put(64, numbers);                               // the screen's own
    let formats = gfx::compute("common/check/format.comp KIND=0 DEEP=0", 4);
    gfx::put(gfx::AT_CHECK, small);
    for wrong in [none, deep, numbers] {
        gfx::put(gfx::AT_CHECK + 1, wrong);
        gfx::put(gfx::AT_CHECK + 2, wrong);
        gfx::run(formats, four, 1);
    }
    let float = gfx::texture(gfx::TextureInfo { width: 8, height: 8, format: gfx::Format.R32f });
    gfx::put(gfx::AT_CHECK + 1, float);
    gfx::put(gfx::AT_CHECK + 2, float);
    gfx::run(formats, four, 1);                          // the shader wants rgba8
    gfx::put(gfx::AT_CHECK, numbers);
    gfx::destroy(float);                                 // takes itself out of the table
    gfx::run(formats, four, 1);

    // Shaders that are not there, broken, of another kind, or with other push data.
    for name in ["no/such.comp", "", "common/check/show.vert"] {
        let bad = gfx::compute(name);
        var ready = false;
        while !ready { let now, worked = gfx::is_ready(bad); assert(!worked); ready = now; }
        gfx::run(bad, "", 1);
        gfx::destroy(bad);
    }
    let mixed = gfx::graphics("common/check/show.frag", "common/check/show.vert");
    let less = gfx::compute(WORK, 0);                    // its push block has 4 bytes
    let more = gfx::compute(WORK, 132);
    let odd = gfx::compute(WORK, 7);
    for bad in [mixed, less, more, odd] { gfx::run(bad, four, 1); gfx::draw(bad, four, 3); gfx::destroy(bad); }
    gfx::run(work, "", 1);
    gfx::run(work, "12345678", 1);
    let sand: u32[100] = [0xffffffff; 100];
    let nearly: u32[8] = [0x07230203, 0x00010300, 0, 10, 0, 0x00020011, 1, 0];
    for bytes in [bytes_of(sand), bytes_of(nearly), "abc", ""] { gfx::run(gfx::compute_from_spirv(bytes), "", 1); }

    // How much.
    gfx::run(work, four, 0);
    gfx::run(work, four, 1, 0, 1);
    gfx::run(work, four, 0xffffffff);
    gfx::run_indirect(work, four, numbers, 2);
    gfx::run_indirect(work, four, numbers, 16376);
    gfx::barrier();
    gfx::barrier();
    gfx::flush();
    gfx::flush();

    // Frames in a strange order, long names, and more passes than there are places for times.
    let screen = gfx::graphics("common/check/show.vert", "common/check/show.frag");
    for i in 0..5 {
        gfx::frame_end();                                // without a beginning
        gfx::draw(screen, "", 3);                        // outside
        gfx::frame_begin();
        gfx::frame_begin();
        gfx::pass("a name that is much longer than twenty-four letters");
        for k in 0..300 { gfx::pass(if k % 2 == 0 { "one" } else { "two" }); }
        gfx::pass("");
        gfx::screen_begin();
        gfx::screen_begin();
        gfx::draw(screen, "", 3);                        // its picture is not there
        gfx::draw(screen, "", 0);
        gfx::draw(work, four, 3);
        gfx::run(screen, "", 1);
        gfx::run(work, four, 64);                        // inside the screen: runs before the first draw
        let ticket = gfx::screenshot();
        assert(ticket != 0 && gfx::screenshot() == ticket);                     // one per frame
        assert(!gfx::read(ticket, got, true));                                  // its frame is still being recorded
        gfx::frame_end();
        assert(gfx::read(ticket, got, true) && got.len == 64 * 64 * 4);
        assert(!gfx::read(ticket, got, true));                                  // a ticket is good for one time
        got.clear();
    }

    // After all of that everything still works, and what is destroyed while it is in use lives until its work is done.
    assert(gfx::check_order());
    let want: u8[8] = [7, 0, 0, 0, 8, 0, 0, 0];
    for i in 0..40 {
        let short = gfx::buffer(4096);
        gfx::put(gfx::AT_CHECK, short);
        gfx::run(work, four, 16);
        let ticket = gfx::read_later(short, 0, 8);
        gfx::destroy(short);
        if i % 3 == 0 { gfx::frame_end(); gfx::frame_begin(); }
        if i % 5 == 0 { assert(gfx::read(ticket, got, true) && got == want); got.clear(); }
    }
    // Tables that fill up: handles of destroyed things are used again, but old handles stay wrong.
    let first = gfx::buffer(16);
    gfx::destroy(first);
    for i in 0..3000 { gfx::destroy(gfx::buffer(16)); if i % 200 == 0 { gfx::frame_end(); gfx::frame_begin(); } }
    assert(gfx::read_later(first, 0, 4) == 0);
    assert(gfx::check_order());
    print("wrong calls: all of them were refused, and the work after them is right");
}
