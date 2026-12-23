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

// What comes 30 times a second, with steps of every size: small ones, sudden ones, none, going on like the last one, and such that no short form can hold.
var at_last: i64[25] = [0; 25];   var last_way: i64[25] = [0; 25];    var stances: u8[5] = [0; 5];      // per player: place 3, look 2 (0 to 4 of the first five blocks), and so on
var hand_at: i64[15] = [0; 15];   var hand_way: i64[15] = [0; 15];    var steps: i64[15] = [0; 15];
fn go(at: i64[>..]&, way: i64[>..]&, bits: i64, grain: i64) {             // the next values: everything goes on, or not, and a rest of so many bits
    let on = rand_int(r, 2);
    for i in 0..at.len {
        way[i] = way[i] * on + (if bits == 0 { 0 } else { rand_range(r, -(1 << bits - 1), 1 << bits) }) * grain;
        at[i] += way[i];
    }
}
fn place_of(v: const i64[>..]&) -> core::FinePos { return session::tidy(core::CellPos { .. }, [v[0], v[1], v[2]]); }
fn smooth(slot: u8, strokes: u32&) -> session::Command {
    let i = slot as i64;
    let k = rand_int(r, 10);
    let bits = rand_int(r, 18);
    var at: i64[>..] = [];  var way: i64[>..] = [];
    if k < 5 {
        for j in i * 5..i * 5 + 3 { at.push(at_last[j]);  way.push(last_way[j]); }
        go(at, way, bits, if rand_int(r, 20) == 0 { 1 } else { 128 });       // sometimes finer than a short form can say
        var look: i64[>..] = [];  var turn: i64[>..] = [];
        for j in i * 5 + 3..i * 5 + 5 { look.push(at_last[j]);  turn.push(last_way[j]); }
        go(look, turn, rand_int(r, 13), if rand_int(r, 5) == 0 { 1 } else { 16 });
        for j in 0..3 { at_last[i * 5 + j] = at[j];  last_way[i * 5 + j] = way[j]; }
        for j in 0..2 { at_last[i * 5 + 3 + j] = look[j];  last_way[i * 5 + 3 + j] = turn[j]; }
        if rand_int(r, 30) == 0 { stances[i] = rand_int(r, 6) as! u8; }
        return session::Command.Pose { at: place_of(at), look: [session::around(look[0]) as! i16, session::around(look[1]) as! i16], stance: stances[i] };
    }
    let more = (rand_int(r, 40) / 39) as! u32;                              // now and then another stroke, another piece
    if k < 7 {
        for j in i * 3..i * 3 + 3 { at.push(hand_at[j]);  way.push(hand_way[j]); }
        go(at, way, bits, 128);
        for j in 0..3 { hand_at[i * 3 + j] = at[j];  hand_way[i * 3 + j] = way[j]; }
        return session::Command.Hold { piece: core::PieceId { id: 70 + more }, grip: core::FinePos { .. }, to: place_of(at), on: rand_int(r, 20) > 0 };
    }
    for j in i * 3..i * 3 + 3 { at.push(steps[j]);  way.push(0); }
    if rand_int(r, 2) == 0 { for &x in at { x = 0; } }
    go(at, way, min(bits, 17), 1);
    for j in 0..3 { steps[i * 3 + j] = clamp(at[j], -32768, 32767); }
    return session::Command.StrokePoint { stroke: 900 + more, step: [steps[i * 3] as! i16, steps[i * 3 + 1] as! i16, steps[i * 3 + 2] as! i16], pressure: if rand_int(r, 3) == 0 { rand_int(r, 256) as! u8 } else { 200 } };
}
var heads: i64[256] = [0; 256];                                         // how often each short form was written
var counting = session::Trail { .. };
fn count_form(o: const session::Order&) {
    var list = [copy(o)];
    list[0].refused = false;
    list[0].seq = counting.of[o.from.slot].last + 1;
    var out: u8[>..] = [];
    session::put_list(out, list, counting);
    heads[if out[1] == session::STANCE { out[3] } else { out[1] }] += 1;     // after the head of the group
}
fn random_list(out: session::Order[>..]&, tick: i64, strokes: u32&, seqs: u32[16]&) {
    let files: u64[2] = [1, 5];
    out.clear();
    for slot: u8 in 0..5 {
        for k in 0..rand_int(r, 5) {
            seqs[slot] += if rand_int(r, 6) == 0 { rand_int(r, 1000) as u32 + 1 } else { 1 };
            var o = session::Order { tick: tick, from: core::PlayerId { slot: slot }, seq: seqs[slot], command: if rand_int(r, 3) == 0 { play::wild(s, w, c, r, 1, strokes, files) } else { smooth(slot, strokes) }, .. };
            if rand_int(r, 9) == 0 { o.refused = true; }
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
        for &o in list { if o.from.slot < 16 { count_form(o); } }
        assert(session::get_list(from, t, back, here) && from.pos == one.len && back.len == list.len);
        for &o, i in back { assert(o.seq == list[i].seq && o.from.slot == list[i].from.slot && o.refused == list[i].refused && o.tick == t); }
        var trail1: u8[>..] = [];  var trail2: u8[>..] = [];
        session::put(trail1, there);  session::put(trail2, here);
        assert(same(trail1, trail2));
        var again = before;
        var two: u8[>..] = [];
        session::put_list(two, back, again);
        assert(same(one, two));
        for n in 0..one.len {                                       // cut anywhere: noticed
            var part = binary::reader(one[..n]);
            var trail = before;
            back.clear();
            assert(!session::get_list(part, t, back, trail) || back.len < list.len);     // between two groups: fewer orders; else damaged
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
fn forms() {                                                              // 57 and 63 are never needed: every single step fits into 16 bits also without "goes on"
    for k in 40..140 { if (k < 76 || k >= 80) && k != 57 && k != 63 && heads[k] == 0 { print("never written: ", k);  exit(1); } }
    print("all 94 short forms were written and read again");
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
    fn size(o: session::Order&, trail: session::Trail&) -> i64 {
        o.seq += 1;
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
    o.command = session::Command.Pose { at: core::FinePos { cell: core::CellPos { x: 2501, y: 130, z: -7002 }, sub: [256, 16384, 0] }, look: [12112, -3000], stance: 1 };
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
    // One of the bytes is the head of the group: whose orders, how many.
    print("bytes in a list of their own: empty ", out.len, ", first pose ", first, ", pose ", pose, ", stroke start ", start, ", point ", point, ", shape ", shape, ", knob ", knob);
    assert(out.len == 0 && pose <= 7 && start <= 34 && point <= 8 && shape <= 37 && knob <= 10);

    // A walk, a drawing hand and a carried piece, as they really come: each a little different from the last.
    var bytes: i64[3] = [0; 3];
    var v = 0.0;  var x = 0.0;
    o.command = session::Command.Hold { piece: core::PieceId { id: 5000 }, grip: at, to: at, on: true };
    let grab = size(o, trail);
    for i in 0..300 {
        let a = i * 0.05;
        v = min(v + 6.0, 72.0);                                             // cells per second: 4.5 metres
        x += v / 30.0;
        let there = core::FinePos { cell: core::CellPos { x: floor(x) as! i64, y: 40, z: floor(x * 0.7) as! i64 }, sub: [(fract(x) * 256.0) as! i16 * 128, 0, (fract(x * 0.7) * 256.0) as! i16 * 128] };
        o.command = session::Command.Pose { at: there, look: [((sin(a * 0.3) * 1000.0) as! i64 * 16) as! i16, ((sin(a) * 200.0) as! i64 * 16) as! i16], stance: 1 };
        bytes[0] += size(o, trail);
        o.command = session::Command.StrokePoint { stroke: 40, step: [(cos(a) * 800.0 + rand_flt(r) * 20.0) as! i16, (sin(a) * 800.0 + rand_flt(r) * 20.0) as! i16, 0], pressure: 200 };
        bytes[1] += size(o, trail);
        o.command = session::Command.Hold { piece: core::PieceId { id: 5000 }, grip: at, to: there, on: true };
        bytes[2] += size(o, trail);
    }
    print("on average, with the head of the group: pose ", bytes[0] / 300.0, ", point ", bytes[1] / 300.0, ", carrying ", bytes[2] / 300.0, " (its first ", grab, ")");
    assert(bytes[0] < 7 * 300 && bytes[1] < 6 * 300 && bytes[2] < 7 * 300);
}

fn ::main() {
    play::start(s, w, m, c, d, 3);
    every_command();
    host_commands();
    lists();
    forms();
    noise();
    sizes();
}
