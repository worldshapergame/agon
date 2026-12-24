// native/mod/agonc.goose (WS2): the compiler of mods. It runs inside the game: inside.c is around it, so
// that a mistake in it cannot hurt the game. host::compile starts it: agonc <job> <folder>. What it prints are the messages; code 0 means that it worked.
//   agonc code <folder>     reads job.txt and the code of all mods, writes unit.c for libagonmod. Design: docs/MODDING.md §21, §22
//   agonc shader <folder>   reads job.txt and the shader hooks of all mods, writes shaders.bin (shaders.cpp). docs/MODDING.md §23
//   agonc patch             comes later (docs/WORKSTREAMS.md §5, step 7)
// A message is one line: error or note, number of the mod, file, line, sentence, with tabs between them. When some mods have mistakes,
// the others are compiled without them, and the exit code is still 0.
import std;
import os;
import words;
import loader;
import explain;

extern fn agonc_compile(root: const u8[:], reserve: i64, loops: const u8[:], c: u8[>..]&, problems: u8[>..]&) -> bool;
extern fn agonc_hold(on: bool);                                   // while files are read and written nobody may leave the job (inside.c)
extern fn agonc_shaders(job: const u8[:], said: u8[>..]&, result: u8[>..]&) -> bool;

let SDK = embed_file("agon.goose");
let RESERVE: i64 = 16 * 1024 * 1024;                              // most bytes of one list of a mod
// Counts the rounds of all loops of the mods. agon_stop, in libagonmod, ends the call.
let LOOPS = """
extern void agon_stop(void);
int32_t agon_rounds;
#define for(...) for (__VA_ARGS__) if (--agon_rounds < 0) agon_stop(); else
""";

export fn agonc_work() -> i64 {                                   // no main and no exit(): the game goes on
    let all = args();
    if all.len != 3 { return 2; }
    let job = all[1];
    if job == "patch" { print("error\t-1\t\t0\tthis version of Agon cannot build engine patches yet"); return 3; }
    if job == "shader" { return shader(all[2]); }
    if job != "code" { print("error\t-1\t\t0\tagonc does not know the job ", job); return 2; }
    return code(all[2]);
}

fn code(folder: const u8[:]) -> i64 {
    var j = loader::Job { .. };
    agonc_hold(true);
    let there = loader::read(j, folder, SDK);
    agonc_hold(false);
    if !there { print("error\t-1\tjob.txt\t0\tthere is nothing to compile in this folder"); return 2; }
    library();
    loader::check(j);
    var c: u8[>..] = [];
    var done = false;
    while !done {                                                 // each round takes out at least one mod
        loader::spread(j);
        if loader::healthy(j) == 0 { break; }
        loader::put_files(j);
        loader::put_root(j);
        var problems: u8[>..] = [];
        c = [];
        done = agonc_compile("unit.goose", RESERVE, LOOPS, c, problems);
        if !done && !loader::explain(j, problems[..]) { break; }
    }
    write_stdout(j.said[..]);
    if !done { return 1; }
    loader::put_tail(j, c);
    let path = str(folder, "/unit.c");
    agonc_hold(true);
    let written = write_file_atomic(path[..], c[..]);
    agonc_hold(false);
    if !written { print("error\t-1\tunit.c\t0\tthe result cannot be written"); return 1; }
    return 0;
}

fn shader(folder: const u8[:]) -> i64 {
    var job: u8[>..] = [];
    let from = str(folder, "/job.txt");
    let path = str(folder, "/shaders.bin");
    agonc_hold(true);
    let there = read_file(from[..], job);
    agonc_hold(false);
    if !there { print("error\t-1\tjob.txt\t0\tthere is nothing to compile in this folder"); return 2; }
    var said: u8[>..] = [];
    var result: u8[>..] = [];
    let fine = agonc_shaders(job[..], said, result);
    write_stdout(said[..]);
    if !fine { return 1; }
    agonc_hold(true);
    let written = write_file_atomic(path[..], result[..]);
    agonc_hold(false);
    if !written { print("error\t-1\tshaders.bin\t0\tthe result cannot be written"); return 1; }
    return 0;
}

// Everything that code of mods may import: files of the standard library that only calculate, and what the loader itself needs.
fn library() {
    loader::agonc_text("agon.goose", SDK);
    loader::agonc_text("fields.goose", embed_file("fields.goose"));
    loader::agonc_text("lib/std.goose", embed_file("lib/std.goose"));
    loader::agonc_text("lib/math.goose", embed_file("lib/math.goose"));
    loader::agonc_text("lib/vec.goose", embed_file("lib/vec.goose"));
    loader::agonc_text("lib/mat.goose", embed_file("lib/mat.goose"));
    loader::agonc_text("lib/quat.goose", embed_file("lib/quat.goose"));
    loader::agonc_text("lib/dictionary.goose", embed_file("lib/dictionary.goose"));
    loader::agonc_text("lib/slot_pool.goose", embed_file("lib/slot_pool.goose"));
    loader::agonc_text("lib/slice_pool.goose", embed_file("lib/slice_pool.goose"));
    loader::agonc_text("lib/slice_pool_internal.goose", embed_file("lib/slice_pool_internal.goose"));
    loader::agonc_text("lib/regex.goose", embed_file("lib/regex.goose"));
    loader::agonc_text("lib/base64.goose", embed_file("lib/base64.goose"));
    loader::agonc_text("lib/csv.goose", embed_file("lib/csv.goose"));
}
