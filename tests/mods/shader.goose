// tests/mods/shader.goose (WS2): runs shaders that agonc has built, on the software driver. Started by shader_test.py, which writes run.txt.
// One line for each shader: <file.spv> <width> <height> <from> <to>. The shader gets the words of <from>, one for each pixel, and its
// answer is written into <to>, at least four words.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import gfx.check;
import std;
import os;

fn part(line: const u8[:], number: i64) -> const u8[:] {
    var rest = line;
    for i in number { let _, r, _ = split_once(rest, ' '); rest = r; }
    let first, _, _ = split_once(rest, ' ');
    return first;
}

fn main() {
    gfx::headless_width = 64;
    gfx::headless_height = 64;
    assert(gfx::init(true));
    var list: u8[>..] = [];
    assert(read_file("run.txt", list));
    var at = 0;
    while at < list.len {
        var end = at;
        while end < list.len && list[end] != '\n' { end += 1; }
        let line = list[at..end];
        at = end + 1;
        var spirv: u8[>..] = [];
        var from: u8[>..] = [];
        var got: u8[>..] = [];
        let width, _ = parse_int(part(line, 1));
        let height, _ = parse_int(part(line, 2));
        let bytes = max(width * height * 4, 16);
        assert(read_file(part(line, 0), spirv) && read_file(part(line, 3), from));
        let numbers = gfx::buffer(bytes as! u64);
        let source = gfx::buffer(bytes as! u64);
        let work = gfx::compute_from_spirv(spirv[..], 8);
        gfx::put(gfx::AT_CHECK, numbers);
        gfx::put(gfx::AT_CHECK + 1, source);
        while true {                                               // built in the background
            let ready, worked = gfx::is_ready(work);
            if ready { assert(worked); break; }
        }
        let size: u32[2] = [width as! u32, height as! u32];
        gfx::frame_begin();
        gfx::write_buffer(source, 0, from[..]);
        let start = host::now_ms();
        gfx::run(work, bytes_of(size), (width as! u32 + 7) / 8, (height as! u32 + 7) / 8);
        let ticket = gfx::read_later(numbers, 0, bytes as! u64);
        gfx::frame_end();
        assert(gfx::read(ticket, got, true) && got.len == bytes);
        print(part(line, 0), " ", host::now_ms() - start);
        assert(write_file_atomic(part(line, 4), got[..]));
        gfx::destroy(work);
        gfx::destroy(numbers);
        gfx::destroy(source);
    }
}
