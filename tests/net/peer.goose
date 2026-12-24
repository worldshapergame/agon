// tests/net/peer (WS8): one device of tools/nettest.py: a host or a guest in a process of its own, with real sockets and 60 frames per second.
//   peer KEY=VALUE...   name=Ana   host=1 or to=127.0.0.1:5000   seconds=30   seed=3   play=player, wild or quiet   file=ana.ticks
//                       goes_on=1 (a host lets the others go on without it)   gives=1 (who leads gives the world back to player 0 three seconds after it came)
//                       piece=100000 piece_at=5 (places a saved piece of so many bytes, which only this device has, after so many seconds)
//                       leave=12 back=15 (seconds after its start)   spoil=10 (changes its own world by hand then)   edits=0 (a host builds so many shapes first)
// It writes every tick that it has run into `file` (age 4, tick 8, state 8, time 8, own delay 4: 32 bytes), and at the end one line of JSON.
import std;
import os;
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

var d = data::Store { .. };       var w = world::World { .. };      var m = matter::Matter { .. };    var c = logic::Circuit { .. };
var s = session::Session { .. };  var n = net::Net { .. };          var r = rng { 1 };
var none: u64[1] = [1];           var strokes: u32 = 0;
var piece: u32 = 0;               var piece_since = 0.0;              var piece_ms = -1.0;  var piece_no = -1;  var piece_no_ms = 0.0;    // its own saved piece: the command that placed it, when, how long until it stood there
var log: u8[>..] = [];
var given: f64[4096] = [0.0; 4096];                                     // when own command number i was given
var delays: f64[>..] = [];        var delay = 0.0;                      // milliseconds from giving a command to its effect in the own world
var frames = 0;                   var net_ms = 0.0;                   var net_worst = 0.0;    var run_ms = 0.0;    var run_worst = 0.0;    var late = 0;
var ticks = 0;                    var stood = 0;                      var longest = 0;        var standing = 0;    // frames of a guest without a new tick

fn option(key: const u8[:], out: u8[>..]&) -> bool {
    for i in 1..arg_count() {
        var a: u8[>..] = [];
        arg(i, a);
        if a.len > key.len && a[..key.len] == key && a[key.len] == '=' { out.clear();  out.append(a[key.len + 1..]);  return true; }
    }
    return false;
}
fn number(key: const u8[:], otherwise: i64) -> i64 { var t: u8[>..] = [];  if !option(key, t) { return otherwise; }  let v, ok = parse_int(t);  return if ok { v } else { otherwise }; }

fn give(x: session::Command) { let own = session::submit(s, x);  given[own % 4096] = clock() * 1000.0; }

// What a player does: walks at up to 4.5 metres per second with short rests, looks around, draws for two of six seconds with 20 points per second,
// builds a shape every three seconds, takes one back now and then. A walk speeds up and turns like that of a body, and a hand trembles a little.
var x = 0.0;   var z = 0.0;   var vx = 0.0;   var vz = 0.0;                                       // cells, cells per second
var yaw = 0.0; var pitch = 0.0; var yaw_speed = 0.0; var pitch_speed = 0.0;                         // parts of a turn, per second
var hand = 0.0; var hand_speed = 14.0;                                                          // direction of the drawing hand; cells per second
var at = core::FinePos { cell: core::CellPos { y: 40, .. }, .. };
fn fine(v: f64) -> i64, i16 { let all = floor(v * 256.0) as! i64;  return all >> 8, ((all & 255) * 128) as! i16; }
fn act_like_a_player(i: i64) {
    let dt = 1.0 / 60.0;
    if i % 40 == 0 { yaw_speed = if rand_int(r, 3) == 0 { 0.0 } else { (rand_flt(r) - 0.5) * 0.5 };  pitch_speed = (rand_flt(r) - 0.5) * 0.1 - pitch * 0.4; }
    yaw += (yaw_speed + (rand_flt(r) - 0.5) * 0.02) * dt;                 // half a turn takes two seconds
    pitch = clamp(pitch + pitch_speed * dt, -0.24, 0.24);
    let speed = if i % 400 < 330 { 72.0 } else { 0.0 };
    let ax = cos(yaw * 6.283185) * speed - vx;   let az = sin(yaw * 6.283185) * speed - vz;
    let a = max(sqrt(ax * ax + az * az), 0.0001);
    let step = min(a, 200.0 * dt);                                        // 12 metres per second faster in every second
    vx += ax / a * step;   vz += az / a * step;
    x += vx * dt;          z += vz * dt;
    if i % 2 == 0 {
        let cx, sx = fine(x);   let cz, sz = fine(z);
        at = core::FinePos { cell: core::CellPos { x: cx, y: 40, z: cz }, sub: [sx, 0, sz] };
        give(session::Command.Pose { at: at, look: [((yaw * 4096.0) as! i64 << 4) as! i16, ((pitch * 4096.0) as! i64 << 4) as! i16], stance: 1 });
    }
    let k = i % 360;
    if k == 0 { strokes += 1;  give(session::Command.StrokeStart { stroke: strokes, brush: session::Stroke { recipe: 1, radius: 196608, amount: 65536, .. }, on: core::PieceId { .. }, at: at }); }
    if k > 0 && k < 120 && k % 3 == 0 {
        hand += (rand_flt(r) - 0.3) * 0.5;
        hand_speed = clamp(hand_speed + (rand_flt(r) - 0.5) * 4.0, 4.0, 30.0);
        let way = hand_speed * 1024.0 / 20.0;
        fn shaken(v: f64) -> i16 { return (v + (rand_flt(r) - 0.5) * 24.0) as! i16; }
        give(session::Command.StrokePoint { stroke: strokes, step: [shaken(cos(hand) * way), shaken(sin(hand) * way), shaken(0.0)], pressure: 200 });
    }
    if k == 120 { give(session::Command.StrokeEnd { stroke: strokes }); }
    if i % 180 == 170 { give(session::Command.AddShape { id: core::EditId { .. }, edit: play::shape(r, core::PieceId { .. }) }); }
    if i % 900 == 890 { give(session::Command.Undo { whose: s.me, entry: play::recent(s, s.me.slot, r) }); }
}
fn frame(now: f64, how: const u8[:], i: i64, guest: bool) {
    let a = clock();
    net::poll(n, s, now);
    let b = clock();
    if s.ready && (!guest || n.state == net::State.In || n.state == net::State.Hosting) && session::people(s).len > 0 {
        if how == "player" { act_like_a_player(i); }
        if how == "wild" { for k in 0..rand_int(r, 3) { give(play::wild(s, w, c, r, s.me.slot, strokes, none)); } }
    }
    session::clock(s, now, 60.0);
    let from = s.tick;
    while session::open_tick(s, w, m) {
        session::run_tick(s, w, m, c, play::out);
        play::out.clear();
        if !s.ready || s.tick == 0 || (guest && s.role == session::Role.Alone) { continue; }          // after leaving its copy of the world runs on alone
        ticks += 1;
        let state = play::state(s, w, m, c);
        binary::write_u32le(log, s.age);  binary::write_i64le(log, s.tick);  binary::write_u64le(log, state);  binary::write_f64le(log, time() * 1000.0);
        binary::write_u32le(log, clamp(delay * 100.0, 0.0, 4000000000.0) as! u32);
    }
    if guest && n.state == net::State.In { if s.tick == from { stood += 1;  standing += 1;  longest = max(longest, standing); } else { standing = 0; } }
    var done: u32[>..] = [];  var refused: session::Refusal[>..] = [];
    session::finished(s, done, refused);
    if piece != 0 && piece_ms < 0.0 && contains(done, piece) { piece_ms = (clock() - piece_since) * 1000.0; }
    for &no in refused { if piece != 0 && no.own == piece { piece_no = match no.why { Right => 0, Area => 1, Mod => 2, Gone => 3, Limit => 4 };  piece_no_ms = (clock() - piece_since) * 1000.0; } }
    for own in done { let took = clock() * 1000.0 - given[own % 4096];  if took < 60000.0 { delay = took;  delays.push(took); } }
    let e = clock();
    net::flush(n, s, now);
    let f = clock();
    session::autosave(s, w, m, c, now);
    let g = clock();
    let mine = (b - a + f - e) * 1000.0;
    let others = (e - b + g - f) * 1000.0;
    net_ms += mine;  net_worst = max(net_worst, mine);  run_ms += others;  run_worst = max(run_worst, others);
    frames += 1;
}
fn place_a_piece(size: i64) {                                               // one that only this device has, and that no packer makes smaller
    var content: u8[>..] = [];  var file: u8[>..] = [];  let nothing: u32[..1] = [];
    for i in 0..size { content.push(rand_int(r, 256) as! u8); }
    session::piece_wrap(content, nothing, s, c, file);
    piece_since = clock();
    piece = session::submit(s, session::Command.PlacePiece { id: core::PieceId { .. }, file: session::learn(s, file), to: world::Piece { at: core::FinePos { cell: core::CellPos { y: 40, .. }, .. }, loose: true, .. } });
}
fn at_part(list: f64[>..]&, part: f64) -> f64 { if list.len == 0 { return 0.0; }  sort(list);  return list[min((list.len * part) as! i64, list.len - 1)]; }

fn ::main() {
    var text: u8[>..] = [];
    let seconds = number("seconds", 10);
    let leaves = number("leave", -1);  let returns = number("back", -1);  var spoils = number("spoil", -1);
    r = rng { number("seed", 1) as! u64 };
    if option("name", text) { n.name = session::fitted_name(text); }
    var how: u8[>..] = [];
    if !option("play", how) { how.append("player"); }
    var to: u8[>..] = [];
    let guest = option("to", to);
    var begun = clock();  var start_ms = 0.0;
    var joined_at = -1.0;  var asked_at = 0.0;  var took_to_join = -1.0;  var joins = 0;  var size = 0;  var down: i64 = 0;  var up: i64 = 0;  var in_since = 0.0;  var in_ms = 0.0;
    if !guest {
        session::begin_world(s, w, m, c, d, 7, 0);
        n.world = "Test";
        for i in 0..number("edits", 0) { if i % 60 == 0 { session::clock(s, i * 1.0, 60.0);  while session::open_tick(s, w, m) { session::run_tick(s, w, m, c, play::out);  play::out.clear(); } }  give(session::Command.AddShape { id: core::EditId { .. }, edit: play::shape(r, core::PieceId { .. }) }); }
        if !net::host_open(n, s, number("nearby", 0) == 1) { print("no: ", n.problem);  exit(2); }
        if number("goes_on", 0) == 1 { let rule, there = session::rule_number(s, "goes_on");  session::submit_world(s, session::Command.Rule { rule: rule, value: 1.0 }, 0); }
        print("port ", net::port(n));
        flush_stdout();
        start_ms = (clock() - begun) * 1000.0;
        begun = clock();                                                    // its time counts from here, like that of the guests
    }
    var i = 0;
    var next = begun;
    var problem: u8[..120] = "";
    var led_at = 0.0;  var owner_since = -1.0;                               // when this guest began to lead, by the clock of the wall
    loop {
        let now = clock();
        let since = now - begun;
        if since >= seconds { break; }
        if guest {
            let away = leaves >= 0 && since >= leaves && (returns < 0 || since < returns);
            if away && n.state != net::State.Off { down += n.peers[0].bytes_in;  up += n.peers[0].bytes_out;  net::leave(n, s);  joined_at = -1.0; }
            if !away && n.state == net::State.Off { asked_at = now;  let ok = net::join(n, to);  joins += 1;  if !ok { print("no: ", n.problem);  exit(2); } }
            if n.hosting && led_at == 0.0 { led_at = time() * 1000.0; }
            if n.hosting && number("gives", 0) == 1 {
                if !n.family[0].can { owner_since = -1.0; } else if owner_since < 0.0 { owner_since = now; } else if now - owner_since > 3.0 { let ok = net::give(n, s, core::PlayerId { slot: 0 });  owner_since = now; }
            }
            if n.state == net::State.In && joined_at < 0.0 { joined_at = now;  took_to_join = max(took_to_join, (now - asked_at) * 1000.0); }
            if n.state == net::State.Lost { problem = n.problem;  break; }
            if n.state == net::State.In { in_ms += 1000.0 / 60.0; }
            var line: u8[>..] = [];                                         // what the player reads at the top of the screen
            if net::news(n, line) { print("news ", (time() * 1000.0) as! i64, " ", line);  flush_stdout(); }
        }
        if spoils >= 0 && since >= spoils && w.items.len > 0 && s.differed.len == 0 && s.compared > 0 { let x .= w.items[0];  x.e.recipe = x.e.recipe ^ 1;  spoils = -1; }
        if number("piece", 0) > 0 && piece == 0 && since >= number("piece_at", 5) && session::person(s, s.me) != null && (!guest || n.state == net::State.In) { place_a_piece(number("piece", 0)); }
        frame(now * 1000.0, how, i, guest);
        i += 1;
        next += 1.0 / 60.0;
        if clock() > next + 0.001 { late += 1; }
        if clock() > next + 0.25 { next = clock(); }
        while clock() < next { sleep_ms(1); }
    }
    down += n.peers[0].bytes_in;  up += n.peers[0].bytes_out;
    let compared = s.compared;  let differed = s.differed.len;  let state = n.state;  let rtt = n.peers[0].rtt;  let lost = n.peers[0].packets_lost;  let sent = n.peers[0].packets_out;  let worlds = s.worlds;
    let last = s.tick;  let files = s.pieces.len;  let leads = n.hosting;  let slot = s.me.slot;
    net::leave(n, s);
    if option("file", text) { let ok = write_file(text, log); }
    print("{\"name\": \"", n.name, "\", \"frames\": ", frames, ", \"late\": ", late, ", \"ticks\": ", ticks, ", \"last\": ", last, ", \"net_ms\": ", net_ms / frames, ", \"net_worst\": ", net_worst, ", \"run_ms\": ", run_ms / frames, ", \"run_worst\": ", run_worst,
        ", \"joins\": ", joins, ", \"join_ms\": ", took_to_join, ", \"down\": ", down, ", \"up\": ", up, ", \"in_ms\": ", in_ms, ", \"compared\": ", compared, ", \"differed\": ", differed, ", \"worlds\": ", worlds,
        ", \"files\": ", files, ", \"piece_ms\": ", piece_ms, ", \"piece_no\": ", piece_no, ", \"piece_no_ms\": ", piece_no_ms, ", \"start_ms\": ", start_ms, ", \"slot\": ", slot, ", \"leads\": ", if leads { 1 } else { 0 }, ", \"led_at\": ", led_at, ", \"stood\": ", stood, ", \"longest\": ", longest, ", \"rtt\": ", rtt, ", \"lost\": ", lost, ", \"sent\": ", sent,
        ", \"delay\": ", at_part(delays, 0.5), ", \"delay95\": ", at_part(delays, 0.95), ", \"delay_worst\": ", at_part(delays, 1.0), ", \"commands\": ", delays.len, ", \"problem\": \"", problem, "\"}");
    if problem.len > 0 { exit(3); }
}
