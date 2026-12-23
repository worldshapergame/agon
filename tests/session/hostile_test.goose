// tests/session/hostile (WS8): commands with values nobody would send: from noise, from valid ones with wrong bits, and with the ends of every range.
// Whatever a stranger sends, the host refuses it or does something harmless. This runs with every check of the debug mode.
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
var r = rng { 77 };
var seq: u32 = 0;
var taken = 0;
var bent = 0;

fn begin() {
    play::start(s, w, m, c, d, 5);
    session::set_role(s, session::Role.Host);
    for i in 0..3 { session::enter(s, "x", session::Right.Owner); }     // everything is allowed: the worst case
    play::tick(s, w, m, c);
    seq = 0;
}
fn send(x: session::Command) {
    seq += 1;
    let o = session::Order { from: core::PlayerId { slot: 1 }, seq: seq, command: x, .. };
    if session::receive(s, o) { taken += 1; }
}
fn ::main() {
    begin();
    var file: u8[>..] = [];
    let none: u32[..1] = [];
    session::piece_wrap("chair", none, s, c, file);
    let files: u64[1] = [session::learn(s, file)];
    var strokes: u32 = 0;
    let ends: u8[8] = [0, 1, 127, 128, 255, 254, 64, 3];
    for round in 0..60000 {
        // Good ones in between, so that there is always something to damage.
        if round % 4 == 0 { send(play::wild(s, w, c, r, 1, strokes, files)); }
        var one: u8[>..] = [];
        if round % 3 == 0 {
            for k in 0..rand_int(r, 60) + 1 { one.push(if rand_int(r, 2) == 0 { ends[rand_int(r, 8)] } else { rand_int(r, 256) as u8 }); }
            one[0] = rand_int(r, 40) as u8;
        } else {
            let good = play::wild(s, w, c, r, 1, strokes, files);
            session::put(one, good);
            for k in 0..rand_int(r, 4) + 1 { one[if one.len > 1 { rand_int(r, one.len - 1) + 1 } else { 0 }] = ends[rand_int(r, 8)]; }
        }
        var x: session::Command = session::Command.StrokeEnd { stroke: 0 };
        var from = binary::reader(one);
        if session::get(from, x) { bent += 1;  send(x); }
        if round % 8 == 0 { play::tick(s, w, m, c); }
        if w.items.len > 3000 || w.things.len > 1500 || c.items.len > 500 { begin(); }      // the toys are slow with many things
    }
    for k in 0..80 { play::tick(s, w, m, c); }
    for &p in s.crowd { assert(session::sane(p.at)); }
    for x in s.rules { assert(x - x == 0.0); }
    print(bent, " damaged commands could be read, ", taken, " of all were taken; the world still runs, tick ", s.tick);
}
