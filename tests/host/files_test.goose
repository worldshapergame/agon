// tests/host/files_test.goose (WS1): Agon's folder, archives, pictures, compression, hash.
import core from "../../src/core";
import host from "../../src/host";
import std;

fn same(name: const u8[:], want: const u8[:]) -> bool {
    var got: u8[>..] = [];
    return host::storage_read(name, got) && got == want;
}
fn noise(n: i64) -> u8[>..] {
    var out: u8[>..] = [];
    for i in 0..n { out.push(core::rand(9, i, core::CellPos { .. }, 0) as! u8); }
    return out;
}
fn hex(h: core::Hash, out: u8[>..]&) { for b in h.bytes { format_uint(out, b, 16, 2, '0'); } }

fn storage() {
    assert(host::storage_write("worlds/dune.agon", "first"));
    assert(same("worlds/dune.agon", "first"));
    assert(host::storage_time("worlds/dune.agon") > 0 && host::storage_time("worlds/none.agon") == 0);
    // Written in the background: a read right after it sees the newest state, and the last one wins.
    for i in 0..50 {
        var text: u8[>..] = [];
        format(text, "state ", i);
        host::storage_write_later("worlds/dune.agon", text);
        host::storage_write_later("worlds/other.agon", text);
        if i == 20 { assert(same("worlds/dune.agon", text)); }
    }
    assert(same("worlds/dune.agon", "state 49") && same("worlds/other.agon", "state 49"));
    let big = noise(3000000);
    host::storage_write_later("big/a/b.bin", big);
    assert(same("big/a/b.bin", big));
    assert(host::storage_write("empty.txt", "") && same("empty.txt", ""));
    assert(host::storage_write("worlds/Grüße 1.agon", "x"));                    // names may hold any letters
    var names: u8[>..] = [];
    assert(host::storage_list("worlds", names) == 3 && names == "Grüße 1.agon\ndune.agon\nother.agon\n");
    names.clear();
    assert(host::storage_list("", names) == 3 && names == "big/\nempty.txt\nworlds/\n");
    assert(host::storage_remove("big") && host::storage_time("big/a/b.bin") == 0 && host::storage_list("big", names) == 0);
}

fn names() {                                   // nothing may leave the folder, and every name must also work on Windows
    for bad in split("../out.txt|worlds/../../out.txt|/tmp/agon-out.txt|C:\\out.txt|a\\b|a//b|a/./b|a/|.|..|con|worlds/nul.txt|COM1.agon|a.|a |a:b|a*b|a?b|a\"b|a<b|assets/docs/x.md", '|') {
        if host::storage_write(bad, "x") { print("this name should be refused: ", bad); assert(false); }
        assert(!host::storage_remove(bad));
    }
    assert(host::storage_write("a.b.c/.hidden", "x") && host::storage_write("concert.txt", "x") && host::storage_write("a/com12.txt", "x"));
    var text: u8[>..] = [];
    assert(host::storage_read("assets/docs/version.txt", text) && starts_with(text, "0."));        // what comes with the game
    assert(!host::storage_read("assets/../test.c", text));
}

fn archives() {
    let data = noise(100000);
    assert(host::storage_write("mod/mod.json", "{ \"id\": \"me.test\" }") && host::storage_write("mod/code/main.goose", "fn on_tick() {}"));
    assert(host::storage_write("mod/noise.bin", data));
    assert(host::zip_make("mod", "out/test.agonmod"));
    var first: u8[>..] = [];
    assert(host::storage_read("out/test.agonmod", first));
    assert(host::zip_make("mod/", "out/again.agonmod") && same("out/again.agonmod", first));       // the same folder gives the same bytes
    assert(host::zip_open("out/test.agonmod", "in/test", 1000000, 100));
    assert(same("in/test/mod.json", "{ \"id\": \"me.test\" }") && same("in/test/code/main.goose", "fn on_tick() {}") && same("in/test/noise.bin", data));
    // Too much, too many, damaged: refused, and nothing is left behind.
    assert(!host::zip_open("out/test.agonmod", "in/small", 50000, 100) && host::storage_time("in/small") == 0);
    assert(!host::zip_open("out/test.agonmod", "in/few", 1000000, 2) && host::storage_time("in/few") == 0);
    assert(!host::zip_open("mod/noise.bin", "in/none", 1000000, 100) && host::storage_time("in/none") == 0);
    // A name that leads outside, written over a harmless one of the same length.
    var evil: u8[>..] = [];
    evil.append(first);
    var changed = 0;
    for i in 0..evil.len - 8 { if evil[i..i + 8] == "mod.json" { evil[i] = '.'; evil[i + 1] = '.'; evil[i + 2] = '/'; changed += 1; } }
    assert(changed == 2 && host::storage_write("out/evil.agonmod", evil));
    assert(!host::zip_open("out/evil.agonmod", "in/evil", 1000000, 100) && host::storage_time("in/json") == 0 && host::storage_time("in/evil") == 0);
    // One wrong byte anywhere may never crash.
    for i in 0..400 {
        var broken: u8[>..] = [];
        broken.append(first);
        let r = core::rand(1, i, core::CellPos { .. }, 0);
        let near_end = broken.len - 1 - (r % 400);                              // where the list of names is
        broken[near_end] = broken[near_end] ^ ((r >> 16) % 255 + 1) as! u8;
        assert(host::storage_write("out/broken.agonmod", broken));
        host::zip_open("out/broken.agonmod", "in/broken", 1000000, 100);
        host::storage_remove("in/broken");
    }
}

fn pictures() {
    var picture: u8[>..] = [];
    for y in 0..37 { for x in 0..53 { picture.append([(x * 4) as! u8, (y * 6) as! u8, (x * y) as! u8, (255 - x) as! u8]); } }
    assert(host::png_write("shots/a.png", picture, 53, 37));
    var back: u8[>..] = [];
    let w, h = host::png_read("shots/a.png", back);
    assert(w == 53 && h == 37 && back == picture);
    assert(host::storage_write("shots/b.png", "no picture"));
    let none, zero = host::png_read("shots/b.png", back);
    assert(none == 0 && zero == 0);
    assert(!host::png_write("shots/c.png", picture, 54, 37));                   // fewer bytes than announced
}

fn squeezed() {
    var text: u8[>..] = [];
    for i in 0..20000 { format(text, "line ", i % 100, "\n"); }
    var small: u8[>..] = [];
    core::squeeze(text, small);
    assert(small.len < text.len / 20);
    var back: u8[>..] = [];
    assert(core::unsqueeze(small, back, text.len) && back == text);
    back.clear();
    assert(!core::unsqueeze(small, back, text.len - 1));                        // larger than allowed
    let hard = noise(70000);
    small.clear();
    back.clear();
    core::squeeze(hard, small);
    assert(core::unsqueeze(small, back, 70000) && back == hard);
    for i in 0..300 {                          // damage is noticed, never a crash
        var broken: u8[>..] = [];
        broken.append(small[..min(small.len, 3000)]);
        let r = core::rand(2, i, core::CellPos { .. }, 0);
        broken[r % broken.len] = broken[r % broken.len] ^ ((r >> 16) % 255 + 1) as! u8;
        var out: u8[>..] = [];
        assert(!core::unsqueeze(broken, out, 100000));
    }
    var nothing: u8[>..] = [];
    small.clear();
    core::squeeze("", small);
    assert(core::unsqueeze(small, nothing, 0) && nothing.len == 0);
    // Values from Python's hashlib.
    var a: u8[>..] = [];
    hex(core::hash_of("abc"), a);
    assert(a == "bddd813c634239723171ef3fee98579b94964e3bb1cb3e427262c8c068d52319");
    var all: u8[>..] = [];
    for i in 0..1280 { all.push(i as! u8); }
    a.clear();
    hex(core::hash_of(all), a);
    assert(a == "82628cbfc9689e234b0923a531f4578fe2e7138a03e2f81ed6cde97517336650");
}

fn main() {
    storage();
    names();
    archives();
    pictures();
    squeezed();
}
