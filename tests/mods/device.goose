// tests/mods/device.goose (WS2): files on the device of a test. The game waits until a file is really on the disk, which takes some 50 ms on the
// build machine; hundreds of files that are only there to be found do not need that.
import std;
import os;
import data from "../../src/data";
namespace device;

fn put(path: const u8[:], text: const u8[:]) {                    // ' stands for a double quote
    var t: u8[>..] = [];
    data::js(t, text);
    put_bytes(path, t);
}
fn put_bytes(path: const u8[:], bytes: const u8[:]) {
    var root: u8[>..] = [];
    assert(env("AGON_FILES", root));
    for i in path.len { if path[i] == '/' { make_dir(str(root, "/", path[..i])); } }
    assert(write_file(str(root, "/", path), bytes));
}
