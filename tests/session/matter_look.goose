// tests/session/matter_look.goose (WS8): for tests/session/matter_window.py. Two files that the whole game has written: a.agon, and b.agon, which it wrote later after opening a.agon.
// Opens a.agon, lets the ticks pass that lie between them, and compares every bit of loose matter with that of b.agon.
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import logic from "../../src/logic";
import matter from "../../src/matter";
import session from "../../src/session";
import solid from "../../src/solid";
import world from "../../src/world";
import std;
import files from "../matter";
import bits from "./bits";
extern fn c_close() = "gfx_close";

var d = data::Store { .. };
var w = world::World { .. };   var m = matter::Matter { .. };   var c = logic::Circuit { .. };   var s = session::Session { .. };
var w2 = world::World { .. };  var m2 = matter::Matter { .. };  var c2 = logic::Circuit { .. };  var s2 = session::Session { .. };
var signals: logic::Signal[>..] = [];

fn tick(s: session::Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&) {
    s.due = 1;
    gfx::frame_begin();
    while !session::open_tick(s, w, m) { gfx::flush(); }
    session::run_tick(s, w, m, c, signals);
    gfx::frame_end();
    signals.clear();
}
fn begin(s: session::Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&, file: const u8[:], rows: data::Row<matter::MaterialRecipe>[>..]&) {
    matter::create(m, 60000);
    matter::materials_take(m, rows);
    if session::open(s, w, m, c, d, file, false) { return; }
    print(file, " does not open: ", s.trouble);                             // which part it was
    let at = session::index_before(file, s.held, session::bytes_in(file, s.held));
    print("index at ", at, ", state ", session::load_state(s, w, m, c, at), ", tick ", s.tick, ", shapes ", w.kept.len);
    var bytes: u8[>..] = [];
    s.file.clear();  s.file.append(file);
    print("load again ", session::load_state(s, w, m, c, at), ", matter part there ", session::part_of(s, "matter", session::NOWHERE, bytes), " ", bytes.len, " bytes, read ", matter::read(m, bytes));
    bytes.clear();  print("logic part there ", session::part_of(s, "logic", session::NOWHERE, bytes), " ", bytes.len, " bytes, read ", logic::read(c, bytes));
    bytes.clear();  print("world part there ", session::part_of(s, "world", session::REST_KEY, bytes), " ", bytes.len, " bytes, read ", world::read(w, bytes));
    assert(false);
}
fn ::main() {
    assert(gfx::init(true));
    var rows: data::Row<matter::MaterialRecipe>[>..] = [];
    assert(files::read("assets/base/matter", rows));
    begin(s, w, m, c, "a.agon", rows);
    let first = bits::stock(m);  let from = s.tick;
    bits::say(m, s.tick, "the first file", first);
    begin(s2, w2, m2, c2, "b.agon", rows);
    let later = bits::stock(m2);
    bits::say(m2, s2.tick, "the second file, saved by the game after opening the first", later);
    assert(s2.tick > from && first.bits > 0);
    while s.tick < s2.tick { tick(s, w, m, c); }
    let here = bits::stock(m);
    bits::say(m, s.tick, "the first file after the same ticks", here);
    print("shapes in the world: ", w.kept.len, " and ", w2.kept.len, "; ticks between the files: ", s2.tick - from);
    print(if here.sum == later.sum { "every bit is the same" } else { "the bits are NOT the same" });
    assert(here.bits == later.bits && here.kinds == later.kinds && here.kg == later.kg && here.sum == later.sum && w.kept.len == w2.kept.len);
    matter::solver_close(m);  matter::solver_close(m2);
    c_close();
    print("ok");
}
