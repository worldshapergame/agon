// tests/world/memory_test.goose (WS3): the memory of the exact world gives out pieces that never overlap, and after everything has
// come back it is one piece again. src/world/memory.goose
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import world from "../../src/world";
import setting from "./setting";

struct Piece { at: i64, words: i64, name: u32 }

fn main() {
    var w = world::World { .. };
    var have: Piece[>..] = [];
    var name: u32 = 1;
    var most = 0;
    var used = 0;
    for round in 0..6 {
        for step in 0..20000 {
            // First more and more, then less and less.
            if setting::within(20000) > step || have.len == 0 {
                let words = 1 + setting::within([20, 100, 40, 3000][setting::within(4)]);
                let at = world::room(w, words);
                assert(at >= world::HEAD && at + words <= w.mem.len);
                for i in 0..words { world::put(w, at + i, name); }
                have.push(Piece { at: at, words: words, name: name });
                name += 1;
                used += words;
                if used > most { most = used; }
            } else {
                let k = setting::within(have.len);
                let p = have[k];
                for i in 0..p.words { assert(w.mem[p.at + i] == p.name); }             // nobody else wrote into it
                world::leave(w, p.at, p.words);
                used -= p.words;
                have[k] = have[have.len - 1];
                let gone = have.pop();
            }
        }
        while have.len > 0 {
            let p = have.pop();
            for i in 0..p.words { assert(w.mem[p.at + i] == p.name); }
            world::leave(w, p.at, p.words);
            used -= p.words;
        }
        var free = 0;
        var pieces = 0;
        for k in 0..w.free.len { var at = w.free[k]; while at != 0 { free += 1 << k; pieces += 1; at = w.mem[at]; } }
        print("round ", round, ": at most ", most / 256, " KB in use, memory ", w.mem.len / 256, " KB, all given back: ", pieces, " free pieces, ", w.mem.len - free - world::HEAD, " words lost");
        assert(free + world::HEAD == w.mem.len && pieces < 40);
    }
    assert(w.mem.len < most * 5 / 2);
}
