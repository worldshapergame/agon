// tests/net/heir (WS8): the host goes away and the others go on; somebody comes back and keeps its world.
// Plan: docs/plans/ws8-packets-and-joining.md §6c. Four devices in one program; between them a line that loses, delays and mixes up packets.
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
import net from "../../src/net";
import play from "../session/toy/play";

var d = data::Store { .. };       var r = rng { 5 };      var now = 0.0;
var w0 = world::World { .. };     var m0 = matter::Matter { .. };    var c0 = logic::Circuit { .. };     var s0 = session::Session { .. };    var n0 = net::Net { .. };
var w1 = world::World { .. };     var m1 = matter::Matter { .. };    var c1 = logic::Circuit { .. };     var s1 = session::Session { .. };    var n1 = net::Net { .. };
var w2 = world::World { .. };     var m2 = matter::Matter { .. };    var c2 = logic::Circuit { .. };     var s2 = session::Session { .. };    var n2 = net::Net { .. };
var w3 = world::World { .. };     var m3 = matter::Matter { .. };    var c3 = logic::Circuit { .. };     var s3 = session::Session { .. };    var n3 = net::Net { .. };
let NAMES: u8[..8][4] = ["Host", "Ana", "Ben", "Cleo"];

// ── The lines ───────────────────────────────────────────────────────────────────────────

struct Under { due: f64 = 0.0, from: i64 = 0, to: i64 = 0, at: i64 = 0, size: i64 = 0 }
var way: Under[>..<] = [];        var bytes: u8[>..] = [];
var loses = 0.05;                 var takes = 20.0;       var differs = 15.0;
var runs: bool[4] = [true; 4];    var cut: bool[16] = [false; 16];                    // this device runs; from * 4 + to: nothing gets through
fn put_on_the_way(n: net::Net&, from: i64) {
    for &x in n.posts {
        let to = x.to.port as i64 - 1;
        if to < 0 || to > 3 || cut[from * 4 + to] || rand_flt(r) < loses { continue; }
        way.push(Under { due: now + takes + rand_flt(r) * differs, from: from, to: to, at: bytes.len, size: x.size });
        bytes.append(n.post[x.from..x.from + x.size]);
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
        if !runs[x.to] || cut[x.from * 4 + x.to] { continue; }
        var one: u8[>..] = [];
        one.append(bytes[x.at..x.at + x.size]);
        let from = net::Address { port: (x.from + 1) as! u16 };
        if x.to == 0 { net::packet_in(n0, s0, from, one); }
        if x.to == 1 { net::packet_in(n1, s1, from, one); }
        if x.to == 2 { net::packet_in(n2, s2, from, one); }
        if x.to == 3 { net::packet_in(n3, s3, from, one); }
    }
    if way.len == 0 { bytes.clear(); }
}

// ── A frame on every device ─────────────────────────────────────────────────────────────

var acts = true;
var strokes: u32[4] = [0; 4];     let none: u64[1] = [1];
var states: u64[>..] = [];        // of tick t on device i: t * 4 + i
var led: bool[4] = [false; 4];    var first_clock = -1;                                 // what the newest host remembered when it began
var compared = 0;                 var stood: i64[4] = [0; 4];
fn step(i: i64, n: net::Net&, s: session::Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&) {
    if !runs[i] { return; }
    net::poll(n, s, now);
    var there = false;
    for &p in session::people(s) { if p.who.slot == s.me.slot { there = true; } }
    if acts && there && s.ready && (n.state == net::State.In || n.state == net::State.Hosting) {
        for k in 0..rand_int(r, 3) {
            let x = play::wild(s, w, c, r, s.me.slot, strokes[i], none);
            let allowed = match x { Rule => false, _ => true };             // the rules of this test stay as they are
            if allowed { session::submit(s, x); }
        }
    }
    let leads = s.ready && s.role == session::Role.Host && !s.open && !n.gathering;
    if leads && !led[i] { first_clock = clock_of(s); }
    led[i] = leads;
    if leads {                                                              // what a mod remembers, new in every tick: only the host knows it
        var t: u8[>..] = [];
        format_int(t, s.tick);
        session::keep(s, "mod:clock", t);
    }
    session::clock(s, now, 60.0);
    let from = s.tick;
    while session::open_tick(s, w, m) {
        session::run_tick(s, w, m, c, play::out);
        play::out.clear();
        if s.tick * 4 + 4 > states.len { states.resize(s.tick * 4 + 4, 0); }
        states[s.tick * 4 + i] = play::state(s, w, m, c);
    }
    if s.tick == from { stood[i] += 1; }
    net::flush(n, s, now);
    session::autosave(s, w, m, c, now);
    put_on_the_way(n, i);
}
fn frame() {
    now += 1000.0 / 60.0;
    deliver();
    step(0, n0, s0, w0, m0, c0);
    step(1, n1, s1, w1, m1, c1);
    step(2, n2, s2, w2, m2, c2);
    step(3, n3, s3, w3, m3, c3);
}
fn frames(count: i64) { for i in 0..count { frame(); } }
fn show(what: const u8[:]) {
    fn one(i: i64, n: const net::Net&, s: const session::Session&) {
        print("  ", NAMES[i], ": ", if runs[i] { "runs" } else { "is gone" }, ", ", n.state, " \"", n.problem, "\", role ", s.role, ", slot ", s.me.slot, ", tick ", s.tick, ", lists to ", s.ahead_to, ", worlds ", s.worlds, ", host slot ", s.host.slot, ", ", session::people(s).len, " people, peer ", n.peers[0].stage, ", calls ", n.calling, " step ", n.step, ", goodbye ", n.said_goodbye, ", gathering ", n.gathering);
    }
    print(what);
    one(0, n0, s0);  one(1, n1, s1);  one(2, n2, s2);  one(3, n3, s3);
}
fn must(good: bool, what: const u8[:]) { if !good { show(str("FAILED: ", what));  exit(1); } }

// From this tick on every device that runs has the same world as the others, tick by tick.
fn compare(from: i64) {
    for t in from..states.len / 4 {
        var first = -1;
        for i in 0..4 {
            if !runs[i] || states[t * 4 + i] == 0 { continue; }
            if first < 0 { first = i;  continue; }
            compared += 1;
            if states[t * 4 + i] != states[t * 4 + first] { show(str("FAILED: tick ", t, " is different on ", NAMES[i], " and ", NAMES[first]));  exit(1); }
        }
    }
}
fn clean_states(from: i64) { for k in from * 4..states.len { states[k] = 0; } }
fn come(n: net::Net&, s: session::Session&, to: i64) {
    assert(net::join(n, "somewhere"));
    n.addresses.push(net::Address { port: (to + 1) as! u16 });
    var k = 0;
    while n.state != net::State.In && k < 1200 { frame();  k += 1; }
    must(n.state == net::State.In, "somebody did not come in");
}
fn everybody_in(count: i64) -> bool {                                      // all that run play in one world with so many people, and nobody waits
    var good = true;
    fn one(i: i64, n: const net::Net&, s: const session::Session&, count: i64) -> bool {
        return !runs[i] || (n.state == net::State.In || n.state == net::State.Hosting && !n.gathering) && session::people(s).len == count && session::role(s) == (if n.hosting { session::Role.Host } else { session::Role.Guest });
    }
    var hosts = 0;                                                          // and exactly one of them leads
    if runs[0] && n0.hosting { hosts += 1; }  if runs[1] && n1.hosting { hosts += 1; }  if runs[2] && n2.hosting { hosts += 1; }  if runs[3] && n3.hosting { hosts += 1; }
    return hosts == 1 && one(0, n0, s0, count) && one(1, n1, s1, count) && one(2, n2, s2, count) && one(3, n3, s3, count);
}
fn wait_for(count: i64, most: i64) -> i64 { for k in 0..most { if everybody_in(count) { return k; }  frame(); }  return -1; }
// What mods remember: how old is the clock here? And the section with this name: how many bytes, and the sum of them.
fn clock_of(s: const session::Session&) -> i64 { var t: u8[>..] = [];  if !session::kept(s, "mod:clock", t) { return -1; }  let v, ok = parse_int(t[..]);  return if ok { v } else { -1 }; }
fn memory_of(s: const session::Session&, name: const u8[:]) -> i64, u64 { var t: u8[>..] = [];  let there = session::kept(s, name, t);  return t.len, hash(t[..]); }
fn same_memory(name: const u8[:], len: i64) -> bool {
    let a, x = memory_of(s0, name);  let b, y = memory_of(s1, name);  let c, z = memory_of(s2, name);  let e, v = memory_of(s3, name);
    return a == len && b == len && c == len && e == len && x == y && x == z && x == v;
}
fn worlds() -> i64 { return s0.worlds + s1.worlds + s2.worlds + s3.worlds; }
fn allow(yes: bool) {
    let rule, there = session::rule_number(s0, "goes_on");
    assert(there);
    session::submit_world(s0, session::Command.Rule { rule: rule, value: if yes { 1.0 } else { 0.0 } }, 0);
    frames(90);
}

fn ::main() {
    session::begin_world(s0, w0, m0, c0, d, 7, 0);
    n0.by_hand = true;  n1.by_hand = true;  n2.by_hand = true;  n3.by_hand = true;
    n0.name = "Host";   n1.name = "Ana";    n2.name = "Ben";    n3.name = "Cleo";
    frames(30);
    assert(net::host_open(n0, s0, false));
    come(n1, s1, 0);  come(n2, s2, 0);  come(n3, s3, 0);
    frames(120);
    must(everybody_in(4), "four players");

    // Not allowed: nobody learns where the others are, and the world ends for all when the host goes.
    must(!n1.has_secret && !n2.has_secret && !n3.has_secret, "a guest knows the others although it may not");
    allow(true);
    must(n1.has_secret && n1.family[2].can && n1.family[3].can && n3.family[1].can && n3.family[0].here && !n3.family[0].can, "the family is not known");
    must(n3.family[0].right == session::Right.Owner && n3.family[1].right == session::Right.Builder, "rights");
    frames(300);
    compare(1);

    // What mods remember reaches every guest within ten seconds, also much of it on a line that loses one packet in 20. What is gone goes everywhere.
    var much: u8[>..] = [];
    for i in 0..200000 { much.push(rand_int(r, 256) as! u8); }
    session::keep(s0, "mod:much", much);
    session::keep(s0, "mod:rain", "since noon");
    frames(780);
    must(same_memory("mod:much", 200000) && same_memory("mod:rain", 10), "what mods remember did not arrive");
    must(clock_of(s1) > s0.tick - 800 && clock_of(s1) == clock_of(s2) && clock_of(s1) == clock_of(s3), "a clock that is too old");
    session::keep(s0, "mod:rain", "");
    much[7] = much[7] ^ 1;
    let sent = n0.peers[0].bytes_out;
    frames(610);
    must(same_memory("mod:much", 200000) && same_memory("mod:rain", 0), "a section that is gone, and one that stays");
    print("what mods remember: 200 KB arrived everywhere on a bad line, a section that went is gone everywhere; the clock of Ana is ", s0.tick - clock_of(s1), " ticks old");

    // 1. A guest whose own line is broken for eight seconds calls the others. They have not lost the host, so nothing happens, and it goes on.
    let before = worlds();
    for i in 0..4 { cut[3 * 4 + i] = i == 0;  cut[i * 4 + 3] = i == 0; }
    frames(480);
    must(n3.calling >= 0 && n0.hosting && !n1.hosting && !n2.hosting, "a broken line is no reason for another host");
    cut = [false; 16];
    frames(180);
    must(everybody_in(4) && worlds() == before && n3.calling < 0 && session::role(s0) == session::Role.Host, "after the broken line");
    compare(1);
    print("a guest without a line for 8 seconds: nobody took over, it went on in its own world");

    // 2. The host vanishes, many times at different moments; here once with everything that follows.
    let last = s0.tick;
    let mine = s2.own;
    let remembered = clock_of(s1);
    runs[0] = false;
    let left_us = now;
    var plays = -1.0;                                                       // the first one plays on: Ben, who had missed nothing
    var took = -1;
    for k in 0..1200 {
        if plays < 0.0 && n1.hosting && !n1.gathering && n2.state == net::State.In && n2.peers[0].stage == net::Stage.In { plays = now - left_us; }
        if plays >= 0.0 && everybody_in(3) { took = k;  break; }
        frame();
    }
    must(took >= 0, "nobody took over");
    must(n1.hosting && s1.host.slot == s1.me.slot && !n2.hosting && !n3.hosting, "the wrong one took over");
    must(worlds() == before, "somebody needed a new state");
    let ticks_lost = last - first_clock;
    must(first_clock > 0 && first_clock >= remembered && ticks_lost < 200, "the next host remembers too little");
    print("what mods remember was ", ticks_lost, " ticks old when the host vanished");
    print("the host vanished at tick ", last, ": Ben plays on with Ana after ", (plays / 100.0) as! i64 / 10.0, " s, Cleo, who was still behind, after ", (took / 60.0 * 10.0) as! i64 / 10.0, " s; nobody needed a new state");
    let handed = s1.tick;
    must(handed <= last + 120, "tick");
    frames(700);                                                            // long enough for the first round of the new host
    must(s2.seats[s2.me.slot].last >= mine, "orders that were on their way are lost");
    compare(1);

    // 3. The next host goes on purpose: no waiting.
    must(net::say_goodbye(n1, s1), "a goodbye");
    for k in 0..60 { if net::everybody_knows(n1) { break; }  frame(); }
    let left_at = now;
    let clock1 = clock_of(s1);
    net::leave(n1, s1);
    put_on_the_way(n1, 1);
    runs[1] = false;
    let took2 = wait_for(2, 1200);
    must(took2 >= 0 && n2.hosting && worlds() - s1.worlds == before - s1.worlds, "Ben should be the host now");
    must(first_clock >= clock1 - 3, str("Ben should remember what Ana did: ", clock1, " and ", first_clock));
    print("Ana left on purpose: ", ((now - left_at) / 10.0) as! i64 / 100.0, " s later Ben is the host, nobody needed a new state");
    frames(300);
    compare(1);

    // 4. The owner comes back, is player 0 again, and takes the world back. Ben stays.
    runs[0] = true;
    clean_states(last - 10);
    net::leave(n0, s0);
    n0.posts.clear();  n0.post.clear();
    come(n0, s0, 2);
    frames(120);
    must(everybody_in(3) && s0.me.slot == 0 && session::people(s0)[0].right == session::Right.Owner, "the owner is back");
    let had = worlds();
    must(net::give(n2, s2, core::PlayerId { slot: 0 }), "give it back");
    let clock2 = s2.tick;
    frame();
    let took3 = wait_for(3, 1200);
    must(took3 >= 0 && n0.hosting && !n2.hosting && s2.host.slot == 0 && worlds() <= had + 1, "the owner should be the host");
    must(first_clock >= clock2 - 3, str("the owner should remember what Ben did: ", clock2, " and ", first_clock));
    must(same_memory("mod:much", 200000) || !runs[1], "much");
    print("the owner came back and took the world back after ", (took3 / 60.0 * 100.0) as! i64 / 100.0, " s; Ben and Cleo play on");
    frames(300);
    must(everybody_in(3), "three players");
    compare(s0.tick - 300);

    // 5. Ana comes back, too: her old place. Then the program of Ben is quick: it connects again without having left, and keeps its world.
    runs[1] = true;
    clean_states(handed);
    come(n1, s1, 0);
    frames(120);
    must(everybody_in(4) && s1.me.slot == 1, "Ana has her old place");
    let count = s2.worlds;
    come(n2, s2, 0);
    frames(120);
    must(everybody_in(4) && s2.worlds == count && s2.me.slot == 2, "Ben keeps his world");
    print("a new connection within half a minute: no new state");
    compare(s0.tick - 60);

    // Somebody who is sent away does not go on alone and calls nobody, and the others have a new secret.
    let secret = n3.secret;
    net::remove(n0, core::PlayerId { slot: 3 }, false);
    frames(420);
    must(n3.state == net::State.Lost && !n3.hosting && n3.calling < 0 && n3.peers[0].stage == net::Stage.Free, "Cleo was sent away");
    must(n1.state == net::State.In && n2.state == net::State.In && n1.secret[..] == n2.secret[..] && n1.secret[..] != secret[..], "a new secret");
    print("sent away: \"", n3.problem, "\"");
    clean_states(s0.tick);
    come(n3, s3, 0);
    frames(120);
    must(everybody_in(4), "Cleo may come again");

    // 6. Nobody may go on without the owner: the others are told so.
    allow(false);
    frames(60);
    net::leave(n0, s0);
    put_on_the_way(n0, 0);
    frames(60);
    print("not allowed: \"", n1.problem, "\"");
    must(n1.state == net::State.Lost && n2.state == net::State.Lost && n3.state == net::State.Lost, "the world should have ended");
    print(compared, " times the world after a tick was compared between two devices: all equal");
}
