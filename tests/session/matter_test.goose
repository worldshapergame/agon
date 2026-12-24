// tests/session/matter_test.goose (WS8): a world with real matter is saved, closed and opened again, and the matter is the same: the real session, the real world, the real solver.
// Water and sand are poured, some of the sand is dug away again, and a hole is dug into the land. What counts is every single bit of matter: its place, speed, heat, weight and material.
// "Closed" means closed: the first world is gone before the second one is opened, which knows only the file. Then both histories go on, and each tick has to be the same.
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
import vec;
import os;
import files from "../matter";
extern fn c_close() = "gfx_close";

var d = data::Store { .. };
var w = world::World { .. };   var m = matter::Matter { .. };   var c = logic::Circuit { .. };   var s = session::Session { .. };       // the first one
var w2 = world::World { .. };  var m2 = matter::Matter { .. };  var c2 = logic::Circuit { .. };  var s2 = session::Session { .. };      // opened again
var signals: logic::Signal[>..] = [];
let FILE = "matter.agon";  let COPY = "matter2.agon";
let AFTER = 180;                                // ticks that both go on after the save

fn place(x: f64, y: f64, z: f64) -> core::FinePos { return matter::as_fine([x * 16.0, y * 16.0, z * 16.0]); }              // metres
fn cells(metres: f64) -> i32 { return matter::half_up(metres * 16.0 * 65536.0); }
fn tick(s: session::Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&) {
    let t = s.tick;
    s.due = 1;
    gfx::frame_begin();
    while !session::open_tick(s, w, m) { gfx::flush(); }
    session::run_tick(s, w, m, c, signals);
    gfx::frame_end();
    signals.clear();
    assert(s.tick == t + 1 && m.fault == 0);
}
fn clear(file: const u8[:]) { for end in ["", ".old", ".part"] { let old = str(file, end);  if file_exists(old) { delete_file(old); } } }
fn use_brush(b: matter::Brush) { session::submit(s, session::Command.Matter { brush: b }); }
fn hash_of(m: const matter::Matter&, of: i64) -> u64 { let one .= m.loads[of % 16];  return if one.tick == of { one.hash } else { 0 }; }     // of a tick that has surely been read: four ticks ago
// Everything there is: how many bits and how many kg of each material, how high they lie, and a number over every word of every bit
struct Stock { bits: i64 = 0, kinds: i64[64] = [0; 64], kg: f64[64] = [0.0; 64], low: f64 = 1.0e9, high: f64 = -1.0e9, fast: f64 = 0.0, sum: u64 = 0 }
fn stock(m: matter::Matter&) -> Stock {
    var all: matter::Bit[>..] = [];  var words: i32[>..] = [];  var out = Stock { .. };
    gfx::frame_begin();  matter::look(m, all, words);  gfx::frame_end();
    out.bits = all.len;
    for &b in all {
        var side: f64 = 0.03125;
        for _ in b.level { side *= 2.0; }  for _ in -b.level { side *= 0.5; }
        out.kinds[b.recipe] += 1;
        out.kg[b.recipe] += b.mass / 65536.0 * 1000.0 * side * side * side;
        out.low = min(out.low, b.at[1]);  out.high = max(out.high, b.at[1]);
        out.fast = max(out.fast, sqrt(b.speed[0] * b.speed[0] + b.speed[1] * b.speed[1] + b.speed[2] * b.speed[2]));
    }
    // The chip sorts its list from time to time, so the order says nothing: each bit has its own number, and those are added up
    let per = if all.len > 0 { words.len / all.len } else { 0 };
    for i in 0..all.len { var h: u64 = 0xcbf29ce484222325;  for k in 0..per { h = (h ^ (words[i * per + k] as! u32)) * 0x100000001b3; }  out.sum = out.sum + h; }
    return out;
}
fn say(m: const matter::Matter&, tick: i64, what: const u8[:], x: const Stock&) {
    print(what, ": tick ", tick, ", ", x.bits, " bits, from ", x.low, " to ", x.high, " m, the fastest ", x.fast, " m/s");
    for i in 0..64 { if x.kinds[i] > 0 { print("    ", m.recipes[i].name, ": ", x.kinds[i], " bits, ", x.kg[i], " kg"); } }
}
fn ::main() {
    assert(gfx::init(true));
    clear(FILE);  clear(COPY);
    var rows: data::Row<matter::MaterialRecipe>[>..] = [];
    assert(files::read("assets/base/matter", rows));
    fn begin(s: session::Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&, file: const u8[:], fresh: bool, rows: data::Row<matter::MaterialRecipe>[>..]&) {
        matter::create(m, 60000);
        matter::materials_take(m, rows);
        assert(session::open(s, w, m, c, d, file, fresh));
        if m.recipes.len < 3 { matter::materials_take(m, rows); }
    }
    begin(s, w, m, c, FILE, true, rows);
    tick(s, w, m, c);
    session::set_role(s, session::Role.Host);
    let water, a = matter::find(m, "water");
    let sand, b = matter::find(m, "sand");
    assert(a && b);
    // Two balls of water and two of sand, one after the other, with a push to the side, so that they mix
    for i in 0..2 {
        use_brush(matter::Brush { at: place(0.6, 1.5 + 0.2 * i, 0.0), radius: cells(0.5), amount: 65536, recipe: water, heat: 290 * 256, move: [-30000, 0, 0] });
        use_brush(matter::Brush { at: place(-0.6, 1.5 + 0.2 * i, 0.0), radius: cells(0.5), amount: 65536, recipe: sand, heat: 300 * 256, move: [30000, 0, 0] });
        for t in 0..20 { tick(s, w, m, c); }
    }
    let poured = stock(m);
    say(m, s.tick, "poured", poured);
    assert(poured.kinds[water] > 1000 && poured.kinds[sand] > 1000);
    // Dug: a part of what was poured is taken out, and a hole is cut into the land
    use_brush(matter::Brush { kind: matter::BrushKind.Take, at: place(-0.4, (poured.low + poured.high) * 0.5, 0.0), radius: cells(0.4), amount: 65536 });
    let hole = world::Edit { op: world::EditOp.Remove, shape: world::EditShape.Ball { r: cells(0.8) }, at: place(3.0, 0.0, 0.0), .. };
    session::submit(s, session::Command.AddShape { id: core::EditId { .. }, edit: hole });
    for t in 0..10 { tick(s, w, m, c); }
    let dug = stock(m);
    say(m, s.tick, "dug", dug);
    assert(dug.bits < poured.bits && dug.kinds[water] > 0 && dug.kinds[sand] > 0);
    let shapes = w.kept.len;
    // Saved in full motion. The file is copied, so that the first world can go on: it says what has to come
    session::save(s, w, m, c);
    assert(s.trouble.len == 0);
    let before = stock(m);  let saved_at = s.tick;
    var bytes: u8[>..] = [];
    assert(read_file(FILE, bytes) && write_file(COPY, bytes));
    var hashes: u64[>..] = [];
    for t in 0..AFTER { tick(s, w, m, c);  hashes.push(hash_of(m, s.tick - 5)); }
    let later = stock(m);
    matter::solver_close(m);                                              // closed: from here on there is only the file
    begin(s2, w2, m2, c2, COPY, false, rows);
    let back = stock(m2);
    say(m2, s2.tick, "opened again", back);
    print("the file: ", bytes.len, " bytes; shapes in the world ", shapes, " and ", w2.kept.len);
    assert(s2.tick == saved_at && w2.kept.len == shapes);
    assert(back.bits == before.bits && back.kinds == before.kinds && back.kg == before.kg && back.sum == before.sum);
    var alike = 0;  var known = 0;
    for t in 0..AFTER { tick(s2, w2, m2, c2);  let h = hash_of(m2, s2.tick - 5);  if h != 0 && hashes[t] != 0 { known += 1;  if h == hashes[t] { alike += 1; } } }
    let end = stock(m2);
    say(m2, s2.tick, "three seconds later", end);
    print("the same in ", alike, " of ", known, " ticks after the save");
    assert(known >= AFTER - 10 && alike == known && end.sum == later.sum && end.kg == later.kg);
    matter::solver_close(m2);
    c_close();
    print("ok");
}
