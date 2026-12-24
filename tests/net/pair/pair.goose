// tests/net/pair (WS8): two devices in one program for tests: a host `h` with its world `s, w, m, c`, a guest `g` with `s2, w2, m2, c2`, and a line
// between them that loses, doubles, delays and mixes up packets. `frame` is one frame on both; it compares the two worlds after every tick.
import std;
import vec;
import core;
import data;
import world;
import matter;
import logic;
import session;
import net;
import play;
namespace pair;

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
var stuck = false;                                      // the guest's device is too slow: it draws and hears, but no tick gets done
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
    while !stuck && session::open_tick(s2, w2, m2) {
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
    if frames < 0 { print(what, ": FAILED: state ", g.state, " \"", g.problem, "\", step ", g.step, ", host's peer ", h.peers[0].stage);
        for k in 0..16 { if s.guests[k].how != session::Coming.No || h.peers[k].stage != net::Stage.Free { print("  slot ", k, ": ", s.guests[k].how, " joined ", s.guests[k].joined, "; peer ", k, ": ", h.peers[k].stage, " who ", h.peers[k].who.slot); } }
        print("  ", session::people(s).len, " people, at most ", session::rule(s, "players"));
        exit(1);
    }
    expected = 0;
    wrong = 0;
    print(what, ": in after ", frames, " frames, world of ", s.guests[g.peers[0].who.slot].size, " bytes, tick ", s2.tick, " of ", s.tick, "; picture ", h.peers[0].picture, " and ", g.peers[0].picture);
    assert(h.peers[0].picture == g.peers[0].picture && h.peers[0].name[..] == "Ana" && g.world[..] == "Island");
}
