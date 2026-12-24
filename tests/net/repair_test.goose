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
    var bent = false;
    while (if lies { frames < 300 } else { pair::s2.worlds == worlds && frames < 1200 }) {
        pair::frame();
        frames += 1;
        if lies && !bent && pair::s2.mine_bytes.len > 0 { bent = true;  for &b in pair::s2.mine_bytes { b = b ^ 1; } }        // what it kept is not what it has named
    }
    assert(pair::s2.worlds > worlds && pair::wrong != 0 && bent == lies);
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
    let named = pair::s2.pieces.len;
    let small, frames = repair(false);
    print("one shape is wrong: ", small, " bytes repair it, the whole world was ", whole, "; right again after ", frames, " frames; ", pair::s2.filled, " regions and pieces stayed");
    assert(pair::s2.filled > named && small * 10 < whole * 6);                       // half of this world is the file of the piece; the other half lies in the piece itself, which belongs to no region
    pair::play_on("after the repair", 300);
    let again, soon = repair(false);
    print("once more after 5 s: ", again, " bytes, so this time everything came");
    assert(again > whole / 2 + small / 2);
    pair::play_on("after that", 900);
    let before = pair::s2.differed.len;
    let big, longer = repair(true);
    print("the guest names bytes that it does not have: noticed ", pair::s2.differed.len - before, " times, then everything came, ", big, " bytes");
    assert(big > whole / 2 + small / 2);
    pair::play_on("after that", 600);
}
