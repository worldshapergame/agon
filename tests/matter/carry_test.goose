// tests/matter/carry_test.goose (WS4): one loose block in the real game: the real session, the real world, the real solver. The player takes it (command Hold), lifts it, holds it, carries it and
// lets go; it falls with its weight and lands on the ground. In the middle of a fall the world is saved and opened again. What counts is where the world says that the piece lies, for that is what is drawn and what bodies bump into. src/matter/loose.goose.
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
import .files;
extern fn c_close() = "gfx_close";

var d = data::Store { .. };  var w = world::World { .. };  var m = matter::Matter { .. };  var c = logic::Circuit { .. };  var s = session::Session { .. };
var signals: logic::Signal[>..] = [];
var w2 = world::World { .. };  var m2 = matter::Matter { .. };  var c2 = logic::Circuit { .. };  var s2 = session::Session { .. };        // the same, opened again
let FILE = "carry.agon";
let COPY = "carry2.agon";                      // a file belongs to one session
let NOBODY = core::PieceId { .. };
fn place(x: f64, y: f64, z: f64) -> core::FinePos { return matter::as_fine([x * 16.0, y * 16.0, z * 16.0]); }              // metres
fn fixed(cells: f64) -> i32 { return matter::half_up(cells * 65536.0); }
fn tick() { one_tick(s, w, m, c); }
fn one_tick(s: session::Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&) {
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
fn slab(half: f64[3], at: core::FinePos, on: core::PieceId, recipe: u32) {
    let e = world::Edit { op: world::EditOp.Add, shape: world::EditShape.Block { half: [fixed(half[0] * 16.0), fixed(half[1] * 16.0), fixed(half[2] * 16.0)], r: 0 }, on: on, at: at, recipe: recipe };
    session::submit_world(s, session::Command.AddShape { id: core::EditId { id: session::reserve(s) }, edit: e }, 0);
}
fn new_piece(at: core::FinePos) -> core::PieceId {
    var file: u8[>..] = [];
    session::piece_wrap([], [], s, c, file);
    var before: u32[>..] = [];
    for &p in w.pieces { before.push(p.id); }
    session::submit(s, session::Command.PlacePiece { id: NOBODY, file: session::learn(s, file), to: world::Piece { at: at, .. } });
    tick();
    for &p in w.pieces { if p.id > 16 && !contains(before, p.id) { return core::PieceId { id: p.id }; } }
    assert(false);
    return NOBODY;
}
fn middle(id: core::PieceId) -> f64[3] {       // metres, as the world has it
    let p, there = world::piece(w, id);
    assert(there);
    let a = matter::fine_place(p.at);
    return [a[0] / 16.0, a[1] / 16.0, a[2] / 16.0];
}
fn far(a: f64[3], b: f64[3]) -> f64 { return sqrt((a[0] - b[0]) * (a[0] - b[0]) + (a[1] - b[1]) * (a[1] - b[1]) + (a[2] - b[2]) * (a[2] - b[2])); }
fn degrees(id: core::PieceId) -> f64 {         // how far the piece is turned from upright; 114.6: two radians, small ones only
    let p, there = world::piece(w, id);
    return sqrt((p.turn.q[0] as f64) * p.turn.q[0] + (p.turn.q[1] as f64) * p.turn.q[1] + (p.turn.q[2] as f64) * p.turn.q[2]) / 16384.0 * 114.6;
}
fn ::main() {
    assert(gfx::init(true));
    clear(FILE);
    var rows: data::Row<matter::MaterialRecipe>[>..] = [];
    assert(files::read("assets/base/matter", rows));
    matter::create(m, 20000);
    matter::materials_take(m, rows);
    assert(session::open(s, w, m, c, d, FILE, true));
    if m.recipes.len < 3 { matter::materials_take(m, rows); }
    tick();
    session::set_role(s, session::Role.Host);
    let granite, known = matter::find(m, "granite");
    assert(known);
    // A table of granite, 1 m high, stands on the ground; the block of 25 cm lies on the ground beside it, loose.
    let H = 0.125;
    let from: f64[3] = [2.0, H, -3.0];
    let id = new_piece(place(from[0], from[1], from[2]));
    slab([H, H, H], place(0.0, 0.0, 0.0), id, granite);
    slab([0.5, 0.5, 0.5], place(4.0, 0.5, -3.0), NOBODY, granite);
    tick();
    session::submit(s, session::Command.SetPiece { id: id, to: world::Piece { at: place(from[0], from[1], from[2]), loose: true, .. } });
    for i in 0..5 { tick(); }
    print("the block is piece ", id.id, ", the solver has ", m.loose.len, " pieces and ", m.pieces, " numbers before anybody takes it");
    assert(m.loose.len == 0);
    // Taken by a point on its upper side, lifted by 1.5 m in a second, held for a second, carried over the table and let go there
    let grip = place(0.0, H, 0.0);
    var goal: f64[3] = from;
    fn hold(goal: f64[3], id: core::PieceId, grip: core::FinePos) { session::submit(s, session::Command.Hold { piece: id, grip: grip, to: place(goal[0], goal[1] + 0.125, goal[2]), on: true }); }
    var lag: f64 = 0.0;
    for t in 0..60 { goal[1] = from[1] + 1.5 * (t + 1) / 60.0;  hold(goal, id, grip);  tick();  lag = matter::most(lag, far(middle(id), goal)); }
    for t in 0..60 { hold(goal, id, grip);  tick(); }
    // What it weighs: the sum of its bits
    var all: matter::Bit[>..] = [];  var words: i32[>..] = [];
    gfx::frame_begin();  matter::look(m, all, words);  gfx::frame_end();
    var kg: f64 = 0.0;
    for &one in all { kg += one.mass / 65536.0 * 1000.0 * 0.03125 * 0.03125 * 0.03125; }
    print("lifted: at most ", lag * 100.0, " cm behind the hand on the way; after a second at rest ", far(middle(id), goal) * 1000.0, " mm from it, turned by ", degrees(id), " degrees; ", all.len, " bits, ", kg, " kg (a granite block of 25 cm: 41.4)");
    assert(far(middle(id), goal) < 0.002 && degrees(id) < 0.5 && all.len == 512 && abs(kg - 0.25 * 0.25 * 0.25 * m.recipes[granite].rest_density) < 0.05);
    let held = middle(id);
    // Let go: it falls. The world hears of it four ticks later
    session::submit(s, session::Command.Hold { piece: id, grip: grip, to: grip, on: false });
    var highs: f64[>..] = [];
    for t in 0..120 { tick();  highs.push(middle(id)[1]); }
    // From the first tick that shows a fall on, s = g t2 / 2. 18 ticks are 44.1 cm
    var first = 0;
    while first < 60 && held[1] - highs[first] < 0.0005 { first += 1; }
    let one = held[1] - highs[first + 9];  let two = held[1] - highs[first + 27];
    // with s = g (t + a)2 / 2 at two times, g comes out without knowing a
    let g = 2.0 * (sqrt(two) - sqrt(one)) * (sqrt(two) - sqrt(one)) / (18.0 / 60.0 * 18.0 / 60.0);
    print("let go: the world shows the fall ", first, " ticks later; it falls with ", g, " m/s2 (9.81 is right)");
    print("it lies: middle at ", highs[119] * 100.0, " cm (12.5 is right), beside where it fell from by ", far([held[0], 0.0, held[2]], [middle(id)[0], 0.0, middle(id)[2]]) * 1000.0, " mm, turned by ", degrees(id), " degrees; awake ", m.last.awake, ", asleep ", m.last.asleep);
    assert(abs(g - 9.81) < 0.2 && abs(highs[119] - H) < 0.01 && abs(highs[119] - highs[100]) < 0.0005);
    // Taken again and carried over the table: it lands there, 1 m higher
    goal = middle(id);
    for t in 0..60 { goal[1] += 1.4 / 60.0;  hold(goal, id, grip);  tick(); }
    let x0 = goal[0];
    for t in 0..60 { goal[0] = x0 + 2.0 * (t + 1) / 60.0;  hold(goal, id, grip);  tick(); }
    for t in 0..20 { hold(goal, id, grip);  tick(); }
    let over = middle(id);
    session::submit(s, session::Command.Hold { piece: id, grip: grip, to: grip, on: false });
    // While it falls the world is saved and opened again: another session, another world, only the file. Both must go on alike
    for t in 0..12 { tick(); }
    session::save(s, w, m, c);
    assert(s.trouble.len == 0);
    var bytes: u8[>..] = [];
    clear(COPY);
    assert(read_file(FILE, bytes) && write_file(COPY, bytes));
    matter::create(m2, 20000);
    matter::materials_take(m2, rows);
    assert(session::open(s2, w2, m2, c2, d, COPY, false));
    var alike = 0;  var bits = 0;  let at_save = middle(id);  var seen = 0;
    for t in 0..120 {
        tick();
        one_tick(s2, w2, m2, c2);
        let a .= m.loose[0];  let b .= m2.loose[0];
        if s.tick == s2.tick && a.at == b.at && a.turn == b.turn && a.spin == b.spin && a.heard == b.heard { alike += 1; }
        let of = m.now - 4;                    // the tick that both have surely read. m.last is the newest that one of them has read: that depends on how fast its graphics chip was
        let one .= m.loads[of % 16];  let two .= m2.loads[of % 16];
        if one.tick == of && two.tick == of && one.hash != 0 && one.hash == two.hash { bits += 1; }
        let p, there = world::piece(w, id);  let q, is = world::piece(w2, id);
        if there && is && p == q { seen += 1; }
    }
    // The world of the base does not write its pieces into the file yet (WS3 has it on a branch). Where it does, both worlds must show the piece at the same place, too
    let fresh, known_there = world::piece(w2, id);
    print("saved while it fell, at ", at_save[1], " m, and opened again: of 120 ticks the piece has the same place in ", alike, " and all bits are the same in ", bits, "; the opened world ", if known_there { "knows the piece" } else { "does not know the piece: it is not in its file" }, ", the same place in ", seen);
    assert(alike == 120 && bits == 120 && m2.loose.len == 1 && (!known_there || seen == 120));
    let on = middle(id);
    print("carried 2 m and let go at ", over, " m: it lies on the table at ", on, " m (its middle belongs at 1.125), turned by ", degrees(id), " degrees; still one piece here: ", m.loose.len);
    assert(abs(on[1] - 1.125) < 0.01 && abs(on[0] - over[0]) < 0.03 && m.loose.len == 1);
    // What the world shows is solid there: a ray from above meets the block on the table
    let h, hit = world::ray_from(w, place(on[0], 3.0, on[2]), float3 { 0.0, -1.0, 0.0 }, 5.0);
    print("a ray from 3 m down meets piece ", h.on.id, " after ", h.t, " m (1.75 is right)");
    assert(hit && h.on.id == id.id && abs(h.t - 1.75) < 0.012);
    matter::solver_close(m2);
    matter::solver_close(m);
    c_close();
}
