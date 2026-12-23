// tests/net/pieces (WS8): a saved piece that only one device has gets into the world of all: placed by a guest, by the host, over a bad line, by
// somebody who may not, one that is no piece at all, and while the host vanishes. Two devices in one program: tests/net/pair.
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
fn must(good: bool, what: const u8[:]) {
    if good { return; }
    print("FAILED: ", what, "; host at ", pair::s.tick, " with ", pair::s.pieces.len, " files and ", pair::s.inbox.len, " waiting orders, guest at ", pair::s2.tick, " of ", pair::s2.ahead_to, " with ", pair::s2.pieces.len, " files, ", pair::g.state, ", first wrong tick ", pair::wrong);
    exit(1);
}
// A piece with so many bytes that no packer makes smaller.
fn make(s: session::Session&, c: const logic::Circuit&, size: i64) -> u64 {
    var content: u8[>..] = [];
    for i in 0..size { content.push(rand_int(r, 256) as! u8); }
    var file: u8[>..] = [];  let nothing: u32[..1] = [];
    session::piece_wrap(content, nothing, s, c, file);
    return session::learn(s, file);
}
fn put(file: u64) -> session::Command { return session::Command.PlacePiece { id: core::PieceId { .. }, file: file, to: world::Piece { at: core::FinePos { cell: core::CellPos { y: 40, .. }, .. }, loose: true, .. } }; }
fn many(w: const world::World&) -> i64 { var n = 0;  for &t in w.things { if t.id > 16 { n += 1; } }  return n; }
// Frames until both have so many pieces, and in how many of them the guest did not get on.
fn wait_for(count: i64, most: i64) -> i64, i64 {
    var stood = 0;
    for i in 0..most {
        if many(pair::w) == count && many(pair::w2) == count { return i, stood; }
        let before = pair::s2.tick;
        pair::frame();
        if pair::s2.tick == before { stood += 1; }
    }
    return -1, stood;
}
var done: u32[>..] = [];   var refused: session::Refusal[>..] = [];             // the answers the guest got since the last `forget_answers`
fn listen() { session::finished(pair::s2, done, refused); }
fn forget_answers() { listen();  done.clear();  refused.clear(); }
fn waits(own: u32) -> bool { for &o in session::waiting(pair::s2) { if o.seq == own { return true; } }  return false; }
fn same(what: const u8[:]) {
    for i in 0..60 { pair::frame(); }
    must(pair::wrong == 0 && pair::s2.differed.len == 0 && pair::g.state == net::State.In && pair::s2.worlds == 1, what);
}

fn ::main() {
    pair::acts = false;
    pair::start();
    pair::come("a good line");
    for i in 0..60 { pair::frame(); }

    // The guest places something that the host has never seen: 300 KB.
    var sent = pair::g.peers[0].bytes_out;
    let house = make(pair::s2, pair::c2, 300000);
    session::submit(pair::s2, put(house));
    let took, stood = wait_for(1, 600);
    must(took >= 0, "a guest's piece did not arrive");
    same("after a guest's piece");
    print("a guest places a piece of 300 KB that only it has: there after ", took, " frames, ", (pair::g.peers[0].bytes_out - sent) / 1000, " KB sent, the guest stood still for ", stood, " frames");
    // Once more: nothing travels.
    sent = pair::g.peers[0].bytes_out;
    session::submit(pair::s2, put(house));
    let took1, stood1 = wait_for(2, 600);
    must(took1 >= 0 && took1 < 12 && pair::g.peers[0].bytes_out - sent < 3000, str("the second time: ", took1, " frames, ", pair::g.peers[0].bytes_out - sent, " bytes"));
    // The host places one: it waits until the guest has it, so the guest does not stand still.
    let tower = make(pair::s, pair::c, 300000);
    session::submit(pair::s, put(tower));
    let took2, stood2 = wait_for(3, 600);
    must(took2 >= 0, "the host's piece did not arrive");
    same("after the host's piece");
    print("the host places one of 300 KB: there after ", took2, " frames, the guest stood still for ", stood2, " frames");
    must(stood2 <= 3, "the guest stood still");

    // A slow and bad line, and a large piece: the piece comes later, but nobody stands still.
    pair::loses = 0.1;  pair::doubles = 0.05;  pair::takes = 60.0;  pair::differs = 60.0;
    for i in 0..60 { pair::frame(); }
    let large = make(pair::s, pair::c, 1000000);
    session::submit(pair::s, put(large));
    let took3, stood3 = wait_for(4, 3600);
    must(took3 >= 0, "a large piece over a bad line");
    same("after a large piece");
    print("1 MB over a bad line: there after ", took3, " frames, the guest stood still for ", stood3);
    must(stood3 < 60, "the guest stood still for a large piece");
    let castle = make(pair::s2, pair::c2, 300000);
    session::submit(pair::s2, put(castle));
    let took4, stood4 = wait_for(5, 3600);
    must(took4 >= 0, "a guest's large piece over a bad line");
    same("after a guest's large piece");
    print("300 KB from the guest over it: there after ", took4, " frames, the guest stood still for ", stood4);
    // Two large ones, one after the other, and a step meanwhile. The step overtakes them; still each of them gets its answer, and the second one is not given up
    // because the first one takes long.
    forget_answers();
    let one = session::submit(pair::s2, put(make(pair::s2, pair::c2, 700000)));
    let two = session::submit(pair::s2, put(make(pair::s2, pair::c2, 700000)));
    let step = session::submit(pair::s2, session::Command.Pose { at: core::FinePos { cell: core::CellPos { x: 5, y: 40, .. }, .. }, look: [0; 2], stance: 0 });
    for i in 0..90 { pair::frame(); }
    listen();
    must(contains(done, step) && !contains(done, one) && waits(one) && waits(two), "the step did not overtake the pieces, or they are forgotten");
    let took6, stood6 = wait_for(7, 7200);
    must(took6 >= 0, "two large pieces of a guest");
    for i in 0..60 { pair::frame(); }
    listen();
    must(contains(done, one) && contains(done, two) && refused.len == 0 && session::waiting(pair::s2).len == 0, "the answers for the two pieces");
    same("after two large pieces");
    print("two of 700 KB from the guest over it: there after ", took6 + 90, " frames, a step in between was not held up");
    pair::loses = 0.0;  pair::doubles = 0.0;  pair::takes = 20.0;  pair::differs = 5.0;
    for i in 0..60 { pair::frame(); }

    // The guest gets the whole state again while its own new piece is on its way: it still has it afterwards.
    let hut = make(pair::s2, pair::c2, 2000000);
    pair::s2.says = 4;  pair::s2.again = true;
    for i in 0..1200 { if session::arriving(pair::s2) > 0.6 { break; }  pair::frame(); }
    session::submit(pair::s2, put(hut));
    var new = -1;
    for i in 0..1200 { pair::frame();  if pair::s2.worlds == 2 { new = i;  break; } }
    must(new >= 0 && many(pair::w) == 7 && pair::s.pieces.len == 6, str("the new state did not come in the middle: after ", new, " frames"));
    let took5, stood5 = wait_for(8, 1200);
    must(took5 >= 0, "the piece after a new state");
    print("a new state after ", new, " frames, in the middle of 2 MB from the guest: the piece is there after ", took5, " more");
    for i in 0..60 { pair::frame(); }
    must(pair::wrong == 0 && pair::s2.differed.len == 0, "after the new state");

    // Not one: a hash that nobody has, from both sides. Refused by everybody, and nobody waits for ever.
    forget_answers();
    let own = session::submit(pair::s2, put(12345));
    session::submit(pair::s, put(54321));
    var after = -1;
    for i in 0..120 { pair::frame();  listen();  if refused.len > 0 && after < 0 { after = i; } }
    must(after >= 0 && refused.len == 1 && refused[0].own == own && refused[0].why == session::Why.Gone && many(pair::w) == 8, "a piece that nobody has");
    print("a piece that does not exist: refused after ", after, " frames");
    // Whoever may not build uploads nothing.
    session::submit(pair::s, session::Command.SetRight { who: pair::s2.me, right: session::Right.Player });
    for i in 0..30 { pair::frame(); }
    let secret = make(pair::s2, pair::c2, 300000);
    let before = pair::s.pieces.len;
    sent = pair::g.peers[0].bytes_out;
    let forged = session::Order { from: pair::s2.me, seq: 1000000, command: put(secret), .. };
    must(session::receive(pair::s, forged), "the host does not even hear it");       // as a changed game would send it
    for i in 0..60 { pair::frame(); }
    must(pair::s.pieces.len == before && many(pair::w) == 8 && pair::g.peers[0].bytes_out - sent < 20000, "a player without the right to build");
    same_worlds();

    // Damaged and invented parcels: never a crash, and a wrong file is never taken.
    session::submit(pair::s, session::Command.SetRight { who: pair::s2.me, right: session::Right.Builder });
    for i in 0..30 { pair::frame(); }
    var taken = 0;
    for i in 0..40000 {
        var one: u8[>..] = [];
        one.push((5 + rand_int(r, 4)) as! u8);
        binary::write_u64le(one, if rand_int(r, 2) == 0 { house } else { rand_int(r, 5) as! u64 });
        for k in 0..rand_int(r, 40) { one.push(if rand_int(r, 2) == 0 { rand_int(r, 256) as! u8 } else { rand_int(r, 3) as! u8 }); }
        if i % 500 == 0 { session::submit(pair::s2, put((i / 500 + 1) as! u64)); }
        let ok = if i % 2 == 0 { session::take_parcel(pair::s, pair::s2.me, one) } else { session::take_parcel(pair::s2, pair::s2.me, one) };
        if ok { taken += 1; }
        if i % 100 == 0 { pair::frame(); }
    }
    for i in 0..900 { pair::frame(); }
    must(many(pair::w) == 8 && pair::s.inbox.len == 0, "after nonsense");
    same_worlds();
    print("40,000 invented parcels, ", taken, " could be read: no crash, no wrong piece, both worlds equal");

    // The host vanishes while a piece is on its way to it. The guest goes on with the world, after 58 seconds, because nobody else is there who could
    // confirm it. Its piece gets its place there.
    let rule, there = session::rule_number(pair::s, "goes_on");
    session::submit_world(pair::s, session::Command.Rule { rule: rule, value: 1.0 }, 0);
    for i in 0..120 { pair::frame(); }
    pair::takes = 60.0;  pair::differs = 60.0;
    forget_answers();
    let last = session::submit(pair::s2, put(make(pair::s2, pair::c2, 2000000)));
    for i in 0..15 { pair::frame(); }
    must(there && waits(last) && many(pair::w) == 8, "the piece was there before the host could vanish");
    pair::cut = true;
    var led = -1;
    for i in 0..4000 { pair::frame();  if pair::g.hosting && many(pair::w2) == 9 { led = i;  break; } }
    for i in 0..30 { pair::frame(); }
    listen();
    must(led >= 0 && contains(done, last), "the piece of whoever leads now");
    print("the host vanished in the middle of 2 MB: after ", led, " frames the guest leads, and its piece is there");
}
fn same_worlds() { for i in 0..60 { pair::frame(); }  must(pair::wrong == 0 && pair::s2.differed.len == 0 && pair::g.state == net::State.In, "the worlds"); }
