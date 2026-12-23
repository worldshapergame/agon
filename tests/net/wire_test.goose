// tests/net/wire (WS8): two ends in one program. The packets go through a line that loses, doubles, delays and mixes them up.
// 1. The handshake, also over a bad line; both sides show the same small picture; other versions, wrong cookies and foreign keys get nowhere.
// 2. A guest joins a world where things happen, and follows it: after every tick it is equal.
// 3. Changed, repeated and invented packets are thrown away and never stop the program.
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

var d = data::Store { .. };
var w = world::World { .. };      var m = matter::Matter { .. };    var c = logic::Circuit { .. };     var s = session::Session { .. };    var h = net::Net { .. };
var w2 = world::World { .. };     var m2 = matter::Matter { .. };   var c2 = logic::Circuit { .. };    var s2 = session::Session { .. };   var g = net::Net { .. };
var r = rng { 11 };
var now = 0.0;

// ── The line ────────────────────────────────────────────────────────────────────────────

struct Under { due: f64 = 0.0, to_host: bool = false, at: i64 = 0, size: i64 = 0 }
var way: Under[>..<] = [];
var bytes: u8[>..] = [];
var loses = 0.0;  var doubles = 0.0;  var takes = 20.0;  var differs = 5.0;  var cut = false;      // per packet; milliseconds
var carried = 0;  var gone = 0;
var changes = -1;                                                       // this byte of every packet to the host is changed on the way
var keeps = false;  var some: Under[>..] = [];  var kept: u8[>..] = [];  // copies of real packets, for whoever wants to send them again
let HOST = net::Address { port: 1 };       let GUEST = net::Address { port: 2 };
fn put_on_the_way(n: net::Net&, to_host: bool) {
    for &x in n.posts {
        let times = if cut || rand_flt(r) < loses { 0 } else if rand_flt(r) < doubles { 2 } else { 1 };
        if times == 0 { gone += 1; }
        for k in 0..times {
            way.push(Under { due: now + takes + rand_flt(r) * differs, to_host: to_host, at: bytes.len, size: x.size });
            bytes.append(n.post[x.from..x.from + x.size]);
        }
    }
    n.posts.clear();
    n.post.clear();
}
fn deliver() {
    loop {
        var first = -1;
        for &x, i in way { if x.due <= now && (first < 0 || x.due < way[first].due) { first = i; } }
        if first < 0 { break; }
        let x = way[first];
        way.remove_at(first);
        carried += 1;
        var one: u8[>..] = [];
        one.append(bytes[x.at..x.at + x.size]);
        if changes >= 0 && x.to_host && one.len > changes { one[changes] = one[changes] ^ 8; }
        if keeps { some.push(Under { to_host: x.to_host, at: kept.len, size: one.len, .. });  kept.append(one); }
        if x.to_host { net::packet_in(h, s, GUEST, one); } else { net::packet_in(g, s2, HOST, one); }
    }
    if way.len == 0 { bytes.clear(); }
}

// ── A frame on both devices ─────────────────────────────────────────────────────────────

var strokes: u32 = 0;     var strokes2: u32 = 0;      var none: u64[1] = [1];
var acts = true;          var states: u64[>..] = [];   // of the host after each tick, from tick 0
var compared = 0;         var wrong: i64 = 0;         var expected = 0;       // check values that may differ
fn frame() {
    now += 1000.0 / 60.0;
    deliver();
    net::poll(h, s, now);
    if acts && s.ready { for k in 0..rand_int(r, 3) { session::submit(s, play::wild(s, w, c, r, 0, strokes, none)); } }
    session::clock(s, now, 60.0);
    while session::open_tick(s, w, m) { session::run_tick(s, w, m, c, play::out);  play::out.clear();  states.resize(s.tick + 1, 0);  states[s.tick] = play::state(s, w, m, c); }
    net::flush(h, s, now);
    session::autosave(s, w, m, c, now);
    put_on_the_way(h, false);

    net::poll(g, s2, now);
    if acts && g.state == net::State.In && session::people(s2).len > 1 { for k in 0..rand_int(r, 3) { session::submit(s2, play::wild(s2, w2, c2, r, s2.me.slot, strokes2, none)); } }
    session::clock(s2, now, 60.0);
    while session::open_tick(s2, w2, m2) {
        let t = s2.tick;
        session::run_tick(s2, w2, m2, c2, play::out);
        play::out.clear();
        if s2.role != session::Role.Guest || s2.tick == t && s2.tick == 0 { continue; }
        if s2.age != s.age || s2.tick >= states.len { continue; }          // the host went back to a save point, and this device does not know it yet
        compared += 1;
        if play::state(s2, w2, m2, c2) != states[s2.tick] && wrong == 0 { wrong = s2.tick; }
    }
    net::flush(g, s2, now);
    session::autosave(s2, w2, m2, c2, now);
    put_on_the_way(g, true);
}
fn start() {
    session::begin_world(s, w, m, c, d, 7, 0);
    states.clear();
    for i in 0..30 { frame(); }
    h.by_hand = true;  g.by_hand = true;
    h.world = "Island";  h.name = "Host";  g.name = "Ana";
    assert(net::host_open(h, s, false));
}
fn join() {
    way.clear();
    assert(net::join(g, "somewhere"));
    g.addresses.push(HOST);
}
fn until(state: net::State, frames: i64) -> i64 { for i in 0..frames { if g.state == state { return i; }  frame(); }  return if g.state == state { frames } else { -1 }; }

fn play_on(what: const u8[:], frames: i64) {
    let before = s2.tick;  let was = compared;  let sent = h.peers[0].bytes_out;  let sent2 = g.peers[0].bytes_out;  let lost = gone;
    for i in 0..frames { frame(); }
    if wrong != 0 || g.state != net::State.In || s2.differed.len != expected {
        print(what, ": FAILED: first wrong tick ", wrong, ", state ", g.state, " \"", g.problem, "\", ", s2.differed.len, " check values differ, host's peer ", h.peers[0].stage, ", guest at ", s2.tick, " of ", s.tick, ", lists up to ", s2.ahead_to);
        if s2.differed.len > 0 { print("  first: tick ", s2.differed[0].tick, " part ", s2.differed[0].part); }
        exit(1);
    }
    let took = frames / 60.0;
    print(what, ": ticks ", before, " to ", s2.tick, ", ", compared - was, " compared, all equal; the guest is ", s.tick - s2.tick, " ticks behind; down ", ((h.peers[0].bytes_out - sent) / took / 1000.0 * 10.0) as! i64 / 10.0,
        " KB/s, up ", ((g.peers[0].bytes_out - sent2) / took / 1000.0 * 10.0) as! i64 / 10.0, " KB/s, round trip ", g.peers[0].rtt as! i64, " ms, ", gone - lost, " packets lost, ", s2.compared, " check values equal");
}

fn come(what: const u8[:]) {
    join();
    let sent = h.peers[0].bytes_out;
    let frames = until(net::State.In, 1200);
    if frames < 0 { print(what, ": FAILED: state ", g.state, " \"", g.problem, "\", step ", g.step, ", host's peer ", h.peers[0].stage);  exit(1); }
    expected = 0;
    wrong = 0;
    print(what, ": in after ", frames, " frames, world of ", s.guests[g.peers[0].who.slot].size, " bytes, tick ", s2.tick, " of ", s.tick, "; picture ", h.peers[0].picture, " and ", g.peers[0].picture);
    assert(h.peers[0].picture == g.peers[0].picture && h.peers[0].name[..] == "Ana" && g.world[..] == "Island");
}
// A guest whose world is not the host's any more notices it, asks for the state once more and goes on.
fn spoil() {
    let before = s2.tick;
    let worlds = s2.worlds;
    s2.mix = s2.mix ^ 1;
    var frames = 0;
    var stood = 0;
    while s2.worlds == worlds && frames < 1200 { let t = s2.tick;  frame();  frames += 1;  if s2.tick == t { stood += 1; } }
    assert(s2.worlds == worlds + 1 && s2.differed.len == expected + 1 && wrong != 0);
    print("spoiled at tick ", before, ": noticed with tick ", s2.differed[expected].tick, " (part ", s2.differed[expected].part, "), the right state after ", frames, " frames, of which ", stood, " without a new tick");
    expected += 1;
    wrong = 0;
}
fn back() {
    let from = s.tick;
    let age = s.age;
    var names: u8[>..] = [];  let many = session::save_points(s, names);
    if !session::go_back(s, "before") { print("FAILED: no such save point among ", many, ": ", names, "; trouble \"", s.trouble, "\"");  exit(1); }
    var frames = 0;
    while (s.age == age || s2.age != s.age || g.state != net::State.In) && frames < 1200 { frame();  frames += 1; }
    if s2.age != s.age || s.age != age + 1 {
        print("FAILED: went back ", s.age - age, " times, host at ", s.tick, " \"", s.trouble, "\", guest at ", s2.tick, ", age ", s2.age, " of ", s.age, ", state ", g.state, " \"", g.problem, "\", guest is ", s.guests[1].how, " first ", s.guests[1].first, " size ", s.guests[1].size, " posted ", s.guests[1].posted,
            ", worlds ", s2.worlds, ", next list ", g.next_list, " of age ", g.age, ", wish ", s.wish_image, ", comes ", s.image_comes, ", saving ", s.saving);
        exit(1);
    }
    print("the host went back from tick ", from, " to a save point: the guest has that state after ", frames, " frames, tick ", s2.tick, " of ", s.tick);
    wrong = 0;
}
fn refused(what: const u8[:], sentence: const u8[:]) {
    join();
    let frames = until(net::State.Lost, 700);
    print(what, ": after ", frames, " frames \"", g.problem, "\"");
    assert(frames >= 0 && g.problem[..] == sentence);
}

// Somebody who sees every packet, but has no key.
fn attack(count: i64) {
    keeps = true;
    for i in 0..60 { frame(); }
    keeps = false;
    let in1 = h.peers[0].bytes_in;  let in2 = g.peers[0].bytes_in;
    var one: u8[>..] = [];
    for i in 0..count {
        one.clear();
        var to_host = rand_int(r, 2) == 0;
        let how = rand_int(r, 4);
        if how == 0 { for k in 0..rand_int(r, 200) { one.push(rand_int(r, 256) as! u8); } }                         // anything
        else {
            let x = some[rand_int(r, some.len)];
            to_host = x.to_host;
            one.append(kept[x.at..x.at + x.size]);
            if how == 1 { to_host = to_host == (rand_int(r, 8) != 0); }                                             // a real one again, perhaps to the side that wrote it
            if how == 2 { let at = rand_int(r, one.len);  one[at] = one[at] ^ (1 as u8) << rand_int(r, 8) as! u8; }
            if how == 3 { one.resize(rand_int(r, one.len)); }
        }
        if to_host { net::packet_in(h, s, GUEST, one); } else { net::packet_in(g, s2, HOST, one); }
    }
    h.posts.clear();  h.post.clear();  g.posts.clear();  g.post.clear();                                            // answers to first hellos
    assert(h.peers[0].bytes_in == in1 && g.peers[0].bytes_in == in2);
    print(count, " invented, repeated, changed and shortened packets: none was taken");
}
// Somebody who is let in and then writes nonsense, with the right key: frames that look right, but are not.
fn nonsense(n: net::Net&) {
    let p .= n.peers[0];
    n.text.clear();
    for k in 0..1 + rand_int(r, 3) {
        let what = rand_int(r, 8);
        if what == 0 { for j in 0..rand_int(r, 60) { n.text.push(rand_int(r, 256) as! u8); }  continue; }
        if what == 1 { n.text.push(3);  for j in 0..4 { n.text.push(rand_int(r, 256) as! u8); }  continue; }
        let orders = what < 5;
        var one: u8[>..] = [];
        if !orders { one.push(rand_int(r, 8) as! u8);  if one[0] == 4 { one.push(rand_int(r, 6) as! u8); } }
        for j in 0..rand_int(r, 80) { one.push(if rand_int(r, 3) == 0 { rand_int(r, 256) as! u8 } else { rand_int(r, 4) as! u8 }); }
        n.text.push(if orders { 1 } else { 2 });
        let place = if orders { n.lists_start + n.lists.len - p.orders.base } else { net::out_end(p.parcels) };      // where the other side waits for more
        session::put_whole(n.text, if rand_int(r, 10) == 0 { (1 as u64) << rand_int(r, 64) as! u64 } else { place as! u64 });
        binary::write_u16le(n.text, (one.len + 1) as! u16);
        n.text.push(one.len as! u8);
        n.text.append(one);
    }
    net::send_text(n, 0, net::Kind.Data);
}

fn ::main() {
    start();
    session::save_point(s, "before");
    for i in 0..60 { frame(); }
    come("a good line");
    play_on("a good line", 1200);
    spoil();
    play_on("after that", 300);
    loses = 0.1;  doubles = 0.05;  takes = 60.0;  differs = 60.0;
    play_on("one packet in ten is lost, 60 to 120 ms each way", 1800);
    cut = true;
    for i in 0..300 { frame(); }
    cut = false;
    for i in 0..120 { frame(); }
    play_on("after a break of 5 seconds", 600);
    back();
    play_on("after going back", 300);
    net::leave(g, s2);
    put_on_the_way(g, true);
    for i in 0..60 { frame(); }
    assert(session::people(s).len == 1 && h.peers[0].stage == net::Stage.Free && session::role(s2) == session::Role.Alone);
    come("again, over the bad line");
    play_on("over the bad line", 600);
    spoil();
    play_on("after that", 300);
    loses = 0.0;  doubles = 0.0;  takes = 20.0;  differs = 5.0;
    attack(100000);
    play_on("after the attack", 300);
    net::remove(h, g.peers[0].who, false);
    for i in 0..60 { frame(); }
    print("sent away: \"", g.problem, "\"");
    assert(g.state == net::State.Lost && session::people(s).len == 1);
    net::leave(g, s2);
    changes = 0;
    refused("another version", "The host has another version of Agon. Update both to play together.");
    changes = net::HEAD + 1;
    refused("another calculation", "The two versions of Agon calculate differently. Update both to play together.");
    changes = net::HEAD + 40;
    refused("somebody changes the packets", "The host does not answer any more.");
    cut = true;
    refused("nobody there", "Nobody answers there. Is the world open to others, and are both in the same network?");
    cut = false;
    changes = -1;
    let players, there = session::rule_number(s, "players");
    session::submit(s, session::Command.Rule { rule: players, value: 1.0 });
    for i in 0..5 { frame(); }
    refused("a full world", "This world is full.");
    session::submit(s, session::Command.Rule { rule: players, value: 8.0 });
    for i in 0..5 { frame(); }
    acts = false;
    var closed = 0;  var closed2 = 0;
    for i in 0..300 {
        if g.state != net::State.In { net::leave(g, s2);  put_on_the_way(g, true);  for k in 0..10 { frame(); }  join();  assert(until(net::State.In, 600) >= 0); }
        let from_guest = i % 2 == 0;
        for k in 0..3 { if from_guest { if g.peers[0].stage != net::Stage.Free { nonsense(g);  put_on_the_way(g, true); } } else if h.peers[0].stage != net::Stage.Free { nonsense(h);  put_on_the_way(h, false); } }
        for k in 0..12 { frame(); }
        if g.state != net::State.In { if from_guest { closed += 1; } else { closed2 += 1; } }
    }
    print("300 times nonsense with the right key: the host sent the guest away ", closed, " times, the guest left the host ", closed2, " times, nothing crashed");
    acts = true;
    net::leave(g, s2);
    put_on_the_way(g, true);
    for i in 0..20 { frame(); }
    come("and after all that");
    play_on("and after all that", 300);
}
