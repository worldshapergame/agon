// tests/net/repair (WS8): one region of a guest's world is wrong. The guest notices it and gets only what is wrong, not the whole world again. Then the same
// with a guest that names bytes it does not really have: it must end with the right world, too. Two devices in one program: tests/net/pair.
import std;
import vec;
import binary;
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import ui from "../../src/ui";
import data from "../session/toy/data";
import world from "../session/toy/world";
import solid from "../session/toy/solid";
import matter from "../session/toy/matter";
import logic from "../session/toy/logic";
import session from "../../src/session";
import net from "../../src/net";
import play from "../session/toy/play";
import pair from "./pair";

var r = rng { 21 };

// Something is wrong in the guest's world from now on. Returns the bytes of the state that repairs it, and the frames until then.
fn repair(lies: bool) -> i64, i64 {
    let worlds = pair::s2.worlds;
    let slot = pair::s2.me.slot;
    // One order of the host does not reach the world of the guest: a shape is missing there.
    assert(pair::w2.items.len > 0);
    pair::w2.items[pair::w2.items.len - 1].id += 100000;
    var frames = 0;
    while pair::s2.worlds == worlds && frames < 1200 {
        pair::frame();
        frames += 1;
        if lies { for &b in pair::s2.mine_bytes { b = b ^ 1; } }                     // what it kept is not what it has named
    }
    assert(pair::s2.worlds == worlds + 1 && pair::wrong != 0);
    let size = pair::s.guests[slot].size;
    pair::expected = pair::s2.differed.len;
    pair::wrong = 0;
    return size, frames;
}

fn ::main() {
    pair::start();
    for i in 0..1500 { pair::frame(); }
    var content: u8[>..] = [];  var file: u8[>..] = [];  let nothing: u32[..1] = [];
    for i in 0..300000 { content.push(rand_int(r, 256) as! u8); }
    session::piece_wrap(content, nothing, pair::s, pair::c, file);
    let house = session::learn(pair::s, file);
    session::submit(pair::s, session::Command.PlacePiece { id: core::PieceId { .. }, file: house, to: world::Piece { at: core::FinePos { cell: core::CellPos { y: 40, .. }, .. }, loose: true, .. } });
    for i in 0..60 { pair::frame(); }
    pair::come("a good line");
    let whole = pair::s.guests[pair::s2.me.slot].size;
    pair::play_on("before", 300);
    let small, frames = repair(false);
    print("one shape is wrong: ", small, " bytes repair it, the whole world was ", whole, "; right again after ", frames, " frames; ", pair::s2.filled, " regions and pieces stayed");
    assert(pair::s2.filled > 3 && small * 4 < whole);
    pair::play_on("after the repair", 900);
    let big, longer = repair(true);
    print("the guest names bytes that it does not have: ", big, " bytes, right again after ", longer, " frames");
    assert(big > whole / 2);
    pair::play_on("after that", 600);
}
