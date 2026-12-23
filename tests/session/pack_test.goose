// tests/session/pack (WS8): orders as bytes: everything comes back as it was, damage is noticed, nothing ever stops the program.
import std;
import vec;
import binary;
import core from "../../src/core";
import data from "./toy/data";
import world from "./toy/world";
import solid from "./toy/solid";
import matter from "./toy/matter";
import logic from "./toy/logic";
import session from "../../src/session";
import play from "./toy/play";

var d = data::Store { .. };       var w = world::World { .. };      var m = matter::Matter { .. };
var c = logic::Circuit { .. };    var s = session::Session { .. };
var r = rng { 11 };

fn same(a: const u8[:], b: const u8[:]) -> bool { return a.len == b.len && a == b; }

// Every kind of command, thousands of times: packed, unpacked, packed again: the same bytes, and nothing left over.
fn every_command() {
    var strokes: u32 = 0;
    let files: u64[2] = [1, 0xffffffffffffffff];
    var kinds: i32[64] = [0; 64];
    for i in 0..20000 {
        let x = play::wild(s, w, c, r, 1, strokes, files);
        var one: u8[>..] = [];
        session::put(one, x);
        kinds[one[0]] += 1;
        var back: session::Command = session::Command.StrokeEnd { stroke: 0 };
        var from = binary::reader(one);
        assert(session::get(from, back) && from.pos == one.len);
        var two: u8[>..] = [];
        session::put(two, back);
        assert(same(one, two));
        assert(session::fits(x) == session::fits(back));
        // Cut anywhere: damaged, never something else.
        if i % 20 == 0 { for n in 0..one.len { var part = binary::reader(one[..n]);  assert(!session::get(part, back)); } }
    }
    for k in 0..26 { if k != 24 && k != 27 { assert(kinds[k] > 0); } }
}

// The commands only a host gives, with their texts and people.
fn host_commands() {
    let person = session::Person { who: core::PlayerId { slot: 3 }, name: "Zoë ✦ 日本", right: session::Right.Player, hosting: true, at: core::FinePos { cell: core::CellPos { x: -5, y: 1 << 60, z: 7 }, sub: [1, 32767, 0] },
        look: [-32768, 16384], stance: 2, body: 0xdeadbeefcafebabe, placed: 99 };
    var one: u8[>..] = [];
    let join: session::Command = session::Command.Join { person: person };
    session::put(one, join);
    var back: session::Command = session::Command.StrokeEnd { stroke: 0 };
    var from = binary::reader(one);
    assert(session::get(from, back));
    var right = false;
    match back { Join j => { right = j.person.name[..] == "Zoë ✦ 日本" && j.person.at.cell.y == 1 << 60 && j.person.look[0] == -32768 && j.person.body == 0xdeadbeefcafebabe && j.person.right == session::Right.Player && j.person.hosting && j.person.placed == 99; }, _ => {} }
    assert(right);
}

fn random_list(out: session::Order[>..]&, tick: i64, strokes: u32&, seqs: u32[16]&) {
    let files: u64[2] = [1, 5];
    out.clear();
    for slot: u8 in 0..5 {
        for k in 0..rand_int(r, 5) {
            seqs[slot] += if rand_int(r, 6) == 0 { rand_int(r, 1000) as u32 + 1 } else { 1 };
            var o = session::Order { tick: tick, from: core::PlayerId { slot: slot }, seq: seqs[slot], command: play::wild(s, w, c, r, 1, strokes, files), .. };
            if rand_int(r, 9) == 0 { o.refused = true;  o.why = session::Why.Gone; }
            out.push(o);
        }
    }
    if rand_int(r, 3) == 0 { out.push(session::Order { tick: tick, from: core::PlayerId { slot: 255 }, seq: 1, command: session::Command.Knob { part: core::PartId { id: 70 }, knob: 1, value: -5 }, .. }); }
}
fn lists() {
    var strokes: u32 = 0;
    var seqs: u32[16] = [0; 16];
    var there = session::Trail { .. };
    var here = session::Trail { .. };
    var list: session::Order[>..] = [];
    for t in 0..3000 {
        random_list(list, t, strokes, seqs);
        let before = here;
        var one: u8[>..] = [];
        session::put_list(one, list, there);
        var back: session::Order[>..] = [];
        var from = binary::reader(one);
        assert(session::get_list(from, t, back, here) && from.pos == one.len && back.len == list.len);
        for &o, i in back { assert(o.seq == list[i].seq && o.from.slot == list[i].from.slot && o.refused == list[i].refused && o.why == list[i].why && o.tick == t); }
        for k in 0..16 { assert(world::place_hash(there.at[k]) == world::place_hash(here.at[k])); }
        var again = before;
        var two: u8[>..] = [];
        session::put_list(two, back, again);
        assert(same(one, two));
        for n in 0..one.len {                                       // cut anywhere: noticed
            var part = binary::reader(one[..n]);
            var trail = before;
            back.clear();
            assert(!session::get_list(part, t, back, trail) || part.pos != one.len);
        }
        // One wrong bit: another list or a damaged one, never a crash.
        if one.len > 0 {
            let at = rand_int(r, one.len);
            one[at] = one[at] ^ (1 << (rand_int(r, 8) as u8)) as! u8;
            var part = binary::reader(one);
            var trail = before;
            back.clear();
            session::get_list(part, t, back, trail);
            for &o in back { session::fits(o.command); }
        }
    }
}
fn noise() {
    var bytes: u8[>..] = [];
    var kept = 0;
    for i in 0..60000 {
        bytes.clear();
        for k in 0..rand_int(r, 80) + 1 { bytes.push(if rand_int(r, 3) == 0 { rand_int(r, 4) as u8 } else { rand_int(r, 256) as u8 }); }
        var from = binary::reader(bytes);
        var list: session::Order[>..] = [];
        var trail = session::Trail { .. };
        if session::get_list(from, 5, list, trail) { kept += 1; }
        assert(from.pos <= bytes.len);
        for &o in list { session::fits(o.command); }
        var x: session::Command = session::Command.StrokeEnd { stroke: 0 };
        from = binary::reader(bytes);
        if session::get(from, x) { session::fits(x); }
    }
    print("of 60,000 pieces of noise ", kept, " were a list");
}

// How big things are: docs/MULTIPLAYER.md §4 counts with these.
fn sizes() {
    fn size(o: const session::Order&, trail: session::Trail&) -> i64 {
        let list = [copy(o)];
        var out: u8[>..] = [];
        session::put_list(out, list, trail);
        return out.len;
    }
    var trail = session::Trail { .. };
    let me = core::PlayerId { slot: 1 };
    let at = core::FinePos { cell: core::CellPos { x: 2500, y: 130, z: -7000 }, sub: [128, 16384, 0] };
    var o = session::Order { from: me, seq: 70000, command: session::Command.Pose { at: at, look: [12000, -3000], stance: 1 }, .. };
    let first = size(o, trail);
    o.command = session::Command.Pose { at: core::FinePos { cell: core::CellPos { x: 2501, y: 130, z: -7002 }, sub: [256, 16384, 0] }, look: [12100, -3000], stance: 1 };
    let pose = size(o, trail);
    o.command = session::Command.StrokeStart { stroke: 40, brush: session::Stroke { tool: 3, recipe: 12, radius: 262144, amount: 65536, .. }, on: core::PieceId { .. }, at: at };
    let start = size(o, trail);
    o.command = session::Command.StrokePoint { stroke: 40, step: [900, -1200, 300], pressure: 200 };
    let point = size(o, trail);
    o.command = session::Command.AddShape { id: core::EditId { .. }, edit: world::Edit { at: at, recipe: 3, .. } };
    let shape = size(o, trail);
    o.command = session::Command.Knob { part: core::PartId { id: 3000 }, knob: 2, value: 700 };
    let knob = size(o, trail);
    let none: session::Order[..1] = [];
    var out: u8[>..] = [];
    session::put_list(out, none, trail);
    // 6 of the bytes are the frame of a list with one group: number of groups, slot, first number, count, head.
    print("bytes in a list of their own: empty ", out.len, ", first pose ", first, ", pose ", pose, ", stroke start ", start, ", point ", point, ", shape ", shape, ", knob ", knob);
    assert(out.len == 1 && pose <= 18 && start <= 36 && point <= 17 && shape <= 40 && knob <= 14);
}

fn ::main() {
    play::start(s, w, m, c, d, 3);
    every_command();
    host_commands();
    lists();
    noise();
    sizes();
}
