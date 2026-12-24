// tests/player/play (WS8): keys, mouse and fingers move the body, the camera is its eyes, and the others get at most 30 poses per second in
// the short forms. With the real session and the toy world of tests/session/toy.
import std;
import vec;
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
import player from "../../src/player";
import play from "../session/toy/play";

var d = data::Store { .. };       var w = world::World { .. };      var m = matter::Matter { .. };    var c = logic::Circuit { .. };
var s = session::Session { .. };  var p = player::Player { .. };    var view = core::View { .. };     var u = ui::Ui { .. };
var now = 0.0;                    var hz = 60.0;
var list: host::Event[>..] = [];                                        // of the next frame
var poses = 0;                    var bytes: i64 = 0;                 var stances: u32 = 0;

fn must(good: bool, what: const u8[:]) { if !good { print("FAILED: ", what);  exit(1); } }
fn near(a: f64, b: f64, by: f64) -> bool { return abs(a - b) <= by; }
fn me() -> const session::Person& { return session::people(s)[0]; }
fn metres(v: core::FinePos, axis: i32) -> f64 { return ((if axis == 0 { v.cell.x } else if axis == 1 { v.cell.y } else { v.cell.z }) + v.sub[axis] / 32768.0) * 0.0625; }
fn key(name: const u8[:], down: bool) { list.push(host::Event.Key { name: name, down: down, repeat: false, held: 0 }); }
fn mouse(x: f32, y: f32) { list.push(host::Event.Mouse { x: x, y: y, buttons: 0, wheel: 0.0 }); }
fn finger(what: i32, id: i32, x: f32, y: f32) {
    let f = host::Pointer { id: id, x: x, y: y, .. };
    if what == 0 { list.push(host::Event.PointerDown { p: f }); } else if what == 1 { list.push(host::Event.PointerMove { p: f }); } else { list.push(host::Event.PointerUp { p: f, cancelled: false }); }
}
fn frame() {
    now += 1000.0 / hz;
    player::frame(p, s, w, view, list, (1.0 / hz) as f32);
    list.clear();
    session::clock(s, now, hz as f32);
    while session::open_tick(s, w, m) {
        let before = me_or_nothing();
        session::run_tick(s, w, m, c, play::out);  play::out.clear();
        let some, there = session::packed(s, s.tick);
        bytes += some.len;
        if session::people(s).len == 0 { continue; }
        let x = me();
        if x.at != before.at || x.look != before.look || x.stance != before.stance {
            poses += 1;
            stances = stances | (1 as u32) << x.stance as! u32;
            for i in 0..3 { must(x.at.sub[i] % 128 == 0, "a place is rounded to 1/256 cell"); }
            must(x.look[0] % 16 == 0 && x.look[1] % 16 == 0, "a look is rounded to 1/4096 turn");
        }
    }
}
fn me_or_nothing() -> session::Person { return if session::people(s).len > 0 { copy(me()) } else { session::Person { .. } }; }
fn frames(n: i64) { for i in 0..n { frame(); } }

fn ::main() {
    session::begin_world(s, w, m, c, d, 7, 0);
    p.playing = true;
    frames(60);
    must(p.body.ground && near(metres(me().at, 1), 0.0, 0.003), "stands on the ground");
    must(near(view.position.y, 1.65, 0.003) && near(view.forward.z, -1.0, 0.001) && player::hidden(p, s).id == 1, "the camera is the eyes");
    poses = 0;  bytes = 0;
    frames(120);
    must(poses == 0 && bytes == 0, "nobody hears of somebody who stands still");

    // Keys: ahead is -z at first. The place arrives in the exact world, with the body.
    key("w", true);
    frames(120);
    let z = metres(me().at, 2);
    must(z < -7.0 && z > -8.1 && near(metres(me().at, 0), 0.0, 0.01) && me().stance == player::WALKS, str("walks 4 m/s along -z: ", z));
    let body, there = world::piece(w, core::PieceId { id: 1 });
    must(there && body.at == me().at, "the body is where the player is");
    must(poses >= 59 && poses <= 61, str("30 poses per second: ", poses, " in 2 s"));
    print("walks straight ahead: ", poses, " poses in 2 s, ", bytes, " bytes in lists of their own");
    list.push(host::Event.Focus { focused: false });
    frames(60);
    let rest = metres(me().at, 2);
    frames(30);
    must(metres(me().at, 2) == rest && me().stance == player::STANDS, "without the focus all keys are up");
    // The mouse, as if it was caught: to the right is to the right.
    p.hands.caught = host::is_pc();
    if host::is_pc() {
        p.hands.has_mouse = false;
        mouse(100.0, 100.0);  frame();
        mouse(100.0 + 1.5707963 / 0.0022, 100.0);  frame();
        must(near(view.forward.x, 1.0, 0.001), str("a quarter of a turn to the right: ", view.forward.x));
        key("w", true);  frames(60);  key("w", false);  frames(30);
        must(metres(me().at, 0) > 3.5 && near(metres(me().at, 2), rest, 0.02), "and walks there");
    }
    // Fingers: left a stick, right looks; two short taps jump. What the UI has is not for the player.
    p.theirs[3] = true;
    finger(0, 3, 100.0, 500.0);  finger(1, 3, 100.0, 300.0);
    let still = me().at;
    frames(20);
    must(me().at == still, "a finger of the UI");
    p.theirs[3] = false;
    finger(0, 1, 200.0, 500.0);  finger(1, 1, 200.0, 440.0);
    frames(60);
    let v = player::long(player::flat(p.body.speed));
    must(near(v, 4.0, 0.05), str("the stick at its rim walks: ", v));
    finger(2, 1, 200.0, 440.0);  frames(30);                                // let go at the rim: from now on it runs
    finger(0, 1, 200.0, 500.0);  finger(1, 1, 200.0, 440.0);
    frames(60);
    must(near(player::long(player::flat(p.body.speed)), 8.0, 0.1), "runs after that");
    finger(1, 1, 200.0, 500.0 + 56.0 + 40.0);
    frames(30);
    must(p.body.low && me().stance == player::SNEAKS && view.position.y < 1.2, "far below the rim: sneaks");
    finger(2, 1, 200.0, 596.0);  frames(30);
    let yaw = p.yaw;
    finger(0, 2, 1000.0, 300.0);  finger(1, 2, 1100.0, 300.0);  finger(2, 2, 1100.0, 300.0);
    frame();
    must(near(yaw - p.yaw, 100.0 * view.fov_y_rad / (if host::screen().h > 0.0 { host::screen().h } else { 720.0 as f32 }), 0.001), "what is under the finger stays under it");
    finger(0, 2, 1000.0, 300.0);  frames(3);  finger(2, 2, 1000.0, 300.0);  frames(3);  finger(0, 2, 1000.0, 300.0);
    var top = 0.0;
    for i in 0..60 { frame();  top = max(top, metres(me().at, 1)); }
    finger(2, 2, 1000.0, 300.0);
    must(top > 1.1, str("two taps jump: ", top));
    print("keys, mouse and fingers move the body");

    // Like a person for a minute, with a finger that looks around: how many bytes does that cost the others?
    frames(60);
    poses = 0;  bytes = 0;
    var r = rng { 4 };
    var lx = 900.0;  var ly = 400.0;  var sx = 0.0;  var sy = 0.0;
    finger(0, 1, 200.0, 500.0);  finger(0, 2, lx as! f32, ly as! f32);
    for i in 0..3600 {
        if i % 90 == 0 { sx = (rand_flt(r) - 0.5) * 9.0;  sy = (rand_flt(r) - 0.5) * 2.0 - (ly - 400.0) * 0.01; }
        lx += sx;  ly += sy;
        finger(1, 2, lx as! f32, ly as! f32);
        if i % 200 == 0 { finger(1, 1, (200.0 + rand_flt(r) * 60.0 - 30.0) as! f32, (if i % 1000 < 800 { 440.0 } else { 500.0 }) as! f32); }
        if i % 500 == 499 { key("space", true); }  if i % 500 == 10 { key("space", false); }
        frame();
    }
    finger(2, 1, 200.0, 500.0);  finger(2, 2, lx as! f32, ly as! f32);
    print("a minute of walking, looking and jumping: ", poses, " poses, ", bytes as f64 / poses, " bytes each, alone in their lists");
    must(poses <= 1801 && bytes as f64 / poses < 9.0, "the short forms");

    // Other screens: never more than 30 poses per second.
    for f in [30.0, 90.0, 144.0] {
        hz = f;  frames(30);
        key("w", true);  frames(30);  poses = 0;
        frames((f * 4.0) as! i64);
        must(poses >= 112 && poses <= 121, str(poses, " poses in 4 s at ", f, " Hz"));
        print(f, " Hz: ", poses, " poses in 4 s");
        key("w", false);  frames(30);
    }
    hz = 60.0;

    // World code moves the player: the body goes there, and the next pose is from there.
    let far = core::FinePos { cell: core::CellPos { x: 1 << 40, y: 160, z: -77 }, .. };
    session::submit_world(s, session::Command.MovePlayer { who: core::PlayerId { slot: 0 }, to: far }, 0);
    frames(5);
    must(me().at.cell.x == 1 << 40 && me().at.cell.y > 140 && view.anchor.x == 1 << 40, "moved by world code");
    // Flying: V, up and down; whoever may not fly does not.
    key("v", true);  key("v", false);  key("space", true);
    frames(120);
    must(p.flying && metres(me().at, 1) > 25.0 && me().stance == player::FLIES, "flies up");
    key("space", false);
    session::submit_world(s, session::Command.SetRight { who: core::PlayerId { slot: 0 }, right: session::Right.Player }, 0);
    frames(5);
    must(!p.flying, "may not fly any more");
    frames(400);
    must(p.body.ground && near(metres(me().at, 1), 0.0, 0.003), "is down again");
    p.playing = false;
    let here = me().at;
    view.position = float3 { 30.0, 90.0, 4.0 };
    frames(10);
    must(me().at == here, "without the right to fly the body does not go with the camera of Build mode");
    session::submit_world(s, session::Command.SetRight { who: core::PlayerId { slot: 0 }, right: session::Right.Owner }, 0);
    frames(5);

    // Build mode: the head is where the camera is, and the others see that somebody builds.
    view.position = float3 { 3.0, 9.0, 4.0 };  view.forward = float3 { 0.0, -0.7071068, -0.7071068 };
    frames(10);
    must(near(metres(me().at, 1), metres(core::FinePos { cell: view.anchor }, 1) + 9.0 - 1.65, 0.003) && me().stance == player::BUILDS && near(me().look[1], -8192.0, 16.0), "the camera of Build mode");
    must(view.position.y == 9.0, "the player does not touch the camera of Build mode");
    must((stances | 1 << player::CLIMBS) == 0xff, str("all ways to stand but climbing were seen: ", stances));
    player::draw(p, s, view, u);
    print("Play and Build mode, moved by world code, flying");
    visits();
}
// "Go to Ana" of the page Play together: two metres beside her, with a view of what she sees, and never behind a wall.
fn visits() {
    // Build mode, too: whoever is put somewhere (a new world, a visit, world code) looks from there, and does not go back to where the camera was.
    let put = core::FinePos { cell: core::CellPos { x: 1 << 39, y: 480, z: 9 }, .. };
    session::submit_world(s, session::Command.MovePlayer { who: core::PlayerId { slot: 0 }, to: put }, 0);
    frames(20);
    must(!p.playing && me().at.cell == put.cell && view.anchor.x == put.cell.x && near(view.position.y + view.anchor.y * 0.0625, 31.65, 0.01), "the camera of Build mode goes along");
    let ana = core::PlayerId { slot: 1 };
    let there = core::FinePos { cell: core::CellPos { x: -(1 << 41), y: 0, z: 5000 }, .. };
    must(!session::visit(s, ana), "nobody is there yet");
    session::submit_world(s, session::Command.Join { person: session::Person { who: ana, name: "Ana", right: session::Right.Builder, at: there, look: [-16384, 0], .. } }, 0);
    frames(5);
    must(!session::visit(s, core::PlayerId { slot: 0 }), "nobody goes to oneself");
    must(session::visit(s, ana), "Ana is there");
    frames(5);
    let seen = view.forward;
    must(near(apart(there), 2.0, 0.01) && near(metres(me().at, 1), 0.0, 0.01), str("two metres beside her: ", apart(there)));
    must(near(seen.x, 1.0, 0.01) && me().at.cell.x < there.cell.x, "behind her, and looks the same way");
    // A wall right behind her: another side, on her side of the wall.
    let wall = core::CellPos { x: there.cell.x - 20, y: 0, z: there.cell.z };
    session::submit_world(s, session::Command.AddShape { id: core::EditId { .. }, edit: slab(wall, float3 { 2.0, 60.0, 200.0 }) }, 0);
    frames(5);
    must(session::visit(s, ana), "again");
    frames(5);
    must(near(apart(there), 2.0, 0.01) && me().at.cell.x > wall.x + 2, str("on her side of the wall: ", me().at.cell.x - there.cell.x));
    // In Play mode it is the same, and the body stands on the ground there.
    p.playing = true;  key("w", true);  frames(120);  key("w", false);  frames(30);
    must(apart(there) > 4.0 && session::visit(s, ana), "walked away");
    frames(60);
    must(near(apart(there), 2.0, 0.05) && p.body.ground, str("beside her in Play mode: ", apart(there)));
    let to_her = (metres(there, 0) - metres(me().at, 0)) * view.forward.x + (metres(there, 2) - metres(me().at, 2)) * view.forward.z;
    must(to_her > 1.9, "and looks at her");
    session::submit_world(s, session::Command.SetRight { who: core::PlayerId { slot: 0 }, right: session::Right.Player }, 0);
    frames(5);
    must(!session::visit(s, ana), "whoever may not fly cannot do it");
    print("Go to Ana: from 2^40 to 2^41 cells on the other side, two metres beside her, not behind the wall, in both modes");
}
fn slab(at: core::CellPos, half: float3) -> world::Edit {                    // half: cells
    fn c(v: f32) -> i32 { return (v * 65536.0) as! i32; }
    return world::Edit { shape: world::EditShape.Block { half: [c(half.x), c(half.y), c(half.z)], r: 0 }, at: core::FinePos { cell: at, .. }, .. };
}
fn apart(from: core::FinePos) -> f64 {
    var sum = 0.0;
    for i in [0, 2] { let a = me().at.cell;  let way = if i == 0 { a.x - from.cell.x } else { a.z - from.cell.z };  let more = (way + me().at.sub[i] / 32768.0) * 0.0625;  sum += more * more; }
    return sqrt(sum);
}
