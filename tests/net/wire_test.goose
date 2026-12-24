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
import pair from "./pair";

// A guest whose world is not the host's any more notices it, asks for the state once more and goes on.
fn spoil() {
    let before = pair::s2.tick;
    let worlds = pair::s2.worlds;
    pair::s2.mix = pair::s2.mix ^ 1;
    var frames = 0;
    var stood = 0;
    while pair::s2.worlds == worlds && frames < 1200 { let t = pair::s2.tick;  pair::frame();  frames += 1;  if pair::s2.tick == t { stood += 1; } }
    assert(pair::s2.worlds == worlds + 1 && pair::s2.differed.len == pair::expected + 1 && pair::wrong != 0);
    print("spoiled at tick ", before, ": noticed with tick ", pair::s2.differed[pair::expected].tick, " (part ", pair::s2.differed[pair::expected].part, "), the right state after ", frames, " frames, of which ", stood, " without a new tick");
    pair::expected += 1;
    pair::wrong = 0;
}
fn back() {
    let from = pair::s.tick;
    let age = pair::s.age;
    var names: u8[>..] = [];  let many = session::save_points(pair::s, names);
    if !session::go_back(pair::s, "before") { print("FAILED: no such save point among ", many, ": ", names, "; trouble \"", pair::s.trouble, "\"");  exit(1); }
    var frames = 0;
    while (pair::s.age == age || pair::s2.age != pair::s.age || pair::g.state != net::State.In) && frames < 1200 { pair::frame();  frames += 1; }
    if pair::s2.age != pair::s.age || pair::s.age != age + 1 {
        print("FAILED: went back ", pair::s.age - age, " times, host at ", pair::s.tick, " \"", pair::s.trouble, "\", guest at ", pair::s2.tick, ", age ", pair::s2.age, " of ", pair::s.age, ", state ", pair::g.state, " \"", pair::g.problem, "\", guest is ", pair::s.guests[1].how, " first ", pair::s.guests[1].first, " size ", pair::s.guests[1].size, " posted ", pair::s.guests[1].posted,
            ", worlds ", pair::s2.worlds, ", next list ", pair::g.next_list, " of age ", pair::g.age, ", wish ", pair::s.wish_image, ", comes ", pair::s.image_comes, ", saving ", pair::s.saving);
        exit(1);
    }
    print("the host went back from tick ", from, " to a save point: the guest has that state after ", frames, " frames, tick ", pair::s2.tick, " of ", pair::s.tick);
    pair::wrong = 0;
}
fn refused(what: const u8[:], sentence: const u8[:]) {
    pair::join();
    let frames = pair::until(net::State.Lost, 700);
    print(what, ": after ", frames, " frames \"", pair::g.problem, "\"");
    assert(frames >= 0 && pair::g.problem[..] == sentence);
}

// Somebody who sees every packet, but has no key.
fn attack(count: i64) {
    pair::keeps = true;
    for i in 0..60 { pair::frame(); }
    pair::keeps = false;
    let in1 = pair::h.peers[0].bytes_in;  let in2 = pair::g.peers[0].bytes_in;
    var one: u8[>..] = [];
    for i in 0..count {
        one.clear();
        var to_host = rand_int(pair::r, 2) == 0;
        let how = rand_int(pair::r, 4);
        if how == 0 { for k in 0..rand_int(pair::r, 200) { one.push(rand_int(pair::r, 256) as! u8); } }                         // anything
        else {
            let x = pair::some[rand_int(pair::r, pair::some.len)];
            to_host = x.to_host;
            one.append(pair::kept[x.at..x.at + x.size]);
            if how == 1 { to_host = to_host == (rand_int(pair::r, 8) != 0); }                                             // a real one again, perhaps to the side that wrote it
            if how == 2 { let at = rand_int(pair::r, one.len);  one[at] = one[at] ^ (1 as u8) << rand_int(pair::r, 8) as! u8; }
            if how == 3 { one.resize(rand_int(pair::r, one.len)); }
        }
        if to_host { net::packet_in(pair::h, pair::s, pair::GUEST, one); } else { net::packet_in(pair::g, pair::s2, pair::HOST, one); }
    }
    pair::h.posts.clear();  pair::h.post.clear();  pair::g.posts.clear();  pair::g.post.clear();                                            // answers to first hellos
    assert(pair::h.peers[0].bytes_in == in1 && pair::g.peers[0].bytes_in == in2);
    print(count, " invented, repeated, changed and shortened packets: none was taken");
}
// Somebody who is let in and then writes nonsense, with the right key: frames that look right, but are not.
fn nonsense(n: net::Net&) {
    let p .= n.peers[0];
    n.text.clear();
    for k in 0..1 + rand_int(pair::r, 3) {
        let what = rand_int(pair::r, 8);
        if what == 0 { for j in 0..rand_int(pair::r, 60) { n.text.push(rand_int(pair::r, 256) as! u8); }  continue; }
        if what == 1 { n.text.push(3);  for j in 0..4 { n.text.push(rand_int(pair::r, 256) as! u8); }  continue; }
        let orders = what < 5;
        var one: u8[>..] = [];
        if !orders { one.push(rand_int(pair::r, 15) as! u8);  if rand_int(pair::r, 3) == 0 { one[0] = 4; }  if one[0] == 4 { one.push(rand_int(pair::r, 11) as! u8); } }
        for j in 0..rand_int(pair::r, 80) { one.push(if rand_int(pair::r, 3) == 0 { rand_int(pair::r, 256) as! u8 } else { rand_int(pair::r, 4) as! u8 }); }
        n.text.push(if orders { 1 } else { 2 });
        let place = if orders { n.lists_start + n.lists.len - p.orders.base } else { net::out_end(p.parcels) };      // where the other side waits for more
        session::put_whole(n.text, if rand_int(pair::r, 10) == 0 { (1 as u64) << rand_int(pair::r, 64) as! u64 } else { place as! u64 });
        session::put_whole(n.text, (one.len + 1) as! u64);
        n.text.push(one.len as! u8);
        n.text.append(one);
    }
    net::send_text(n, 0, net::Kind.Data);
}

fn ::main() {
    pair::start();
    session::save_point(pair::s, "before");
    for i in 0..60 { pair::frame(); }
    pair::come("a good line");
    pair::play_on("a good line", 1200);
    spoil();
    pair::play_on("after that", 300);
    pair::loses = 0.1;  pair::doubles = 0.05;  pair::takes = 60.0;  pair::differs = 60.0;
    pair::play_on("one packet in ten is lost, 60 to 120 ms each way", 1800);
    pair::cut = true;
    for i in 0..300 { pair::frame(); }
    pair::cut = false;
    for i in 0..120 { pair::frame(); }
    pair::play_on("after a break of 5 seconds", 600);
    back();
    pair::play_on("after going back", 300);
    net::leave(pair::g, pair::s2);
    pair::put_on_the_way(pair::g, true);
    for i in 0..60 { pair::frame(); }
    assert(session::people(pair::s).len == 1 && pair::h.peers[0].stage == net::Stage.Free && session::role(pair::s2) == session::Role.Alone);
    pair::come("again, over the bad line");
    pair::play_on("over the bad line", 600);
    spoil();
    pair::play_on("after that", 300);
    pair::loses = 0.0;  pair::doubles = 0.0;  pair::takes = 20.0;  pair::differs = 5.0;
    attack(100000);
    pair::play_on("after the attack", 300);
    net::remove(pair::h, pair::g.peers[0].who, false);
    for i in 0..60 { pair::frame(); }
    print("sent away: \"", pair::g.problem, "\"");
    assert(pair::g.state == net::State.Lost && session::people(pair::s).len == 1);
    net::leave(pair::g, pair::s2);
    pair::changes = 0;
    refused("another version", "The host has another version of Agon. Update both to play together.");
    pair::changes = net::HEAD + 1;
    refused("another calculation", "The two versions of Agon calculate differently. Update both to play together.");
    pair::changes = net::HEAD + 40;
    refused("somebody changes the packets", "The host does not answer any more.");
    pair::cut = true;
    refused("nobody there", "Nobody answers there. Is the world open to others, and are both in the same network?");
    pair::cut = false;
    pair::changes = -1;
    let players, there = session::rule_number(pair::s, "players");
    session::submit(pair::s, session::Command.Rule { rule: players, value: 1.0 });
    for i in 0..5 { pair::frame(); }
    refused("a full world", "This world is full.");
    session::submit(pair::s, session::Command.Rule { rule: players, value: 8.0 });
    for i in 0..5 { pair::frame(); }
    pair::acts = false;
    var closed = 0;  var closed2 = 0;
    for i in 0..300 {
        if pair::g.state != net::State.In { net::leave(pair::g, pair::s2);  pair::put_on_the_way(pair::g, true);  for k in 0..10 { pair::frame(); }  pair::join();  assert(pair::until(net::State.In, 600) >= 0); }
        let from_guest = i % 2 == 0;
        for k in 0..3 { if from_guest { if pair::g.peers[0].stage != net::Stage.Free { nonsense(pair::g);  pair::put_on_the_way(pair::g, true); } } else if pair::h.peers[0].stage != net::Stage.Free { nonsense(pair::h);  pair::put_on_the_way(pair::h, false); } }
        for k in 0..12 { pair::frame(); }
        if pair::g.state != net::State.In { if from_guest { closed += 1; } else { closed2 += 1; } }
    }
    print("300 times nonsense with the right key: the host sent the guest away ", closed, " times, the guest left the host ", closed2, " times, nothing crashed");
    net::leave(pair::g, pair::s2);
    pair::put_on_the_way(pair::g, true);
    for i in 0..20 { pair::frame(); }
    pair::come("and after all that");
    pair::acts = true;                                                      // only now: an Undo of the host may take back its own last deed, and that is the rule `players` above
    pair::play_on("and after all that", 300);
    damaged_memory();
    pair::play_on("and after that, too", 200);
}
// The host orders one rule, and nobody else does anything until it counts.
fn order_rule(name: string, value: f32) {
    let rule, there = session::rule_number(pair::s, name);
    assert(there);
    session::submit_world(pair::s, session::Command.Rule { rule: rule, value: value }, 0);
    let acted = pair::acts;
    pair::acts = false;
    for i in 0..30 { pair::frame(); }
    pair::acts = acted;
    assert(session::rule(pair::s, name) == value);
}
// What mods remember, changed or cut by somebody who has the right key: it is taken whole or not at all, and never into what belongs to the session itself.
fn damaged_memory() {
    session::keep(pair::s, "mod:rain", "since noon");
    session::keep(pair::s, "mod:score", "Ana 12, Ben 7");
    var round: u8[>..] = [];
    // the players of this test change rules at random: both rules are ordered to "no" first
    order_rule("goes_on", 0.0);
    order_rule("copies", 0.0);
    session::begin_round(pair::s, -1);
    assert(!session::memory_parcel(pair::s, pair::s2.me, round));           // nobody may go on without the owner, nobody may keep a copy: nobody needs it
    order_rule("goes_on", 1.0);                                             // now the game itself sends what there is
    session::keep(pair::s, "mod:rain", "since two");                         // so something new, for the round of this test
    session::keep(pair::s, "mod:score", "Ana 12, Ben 9");
    session::begin_round(pair::s, -1);
    assert(session::memory_parcel(pair::s, pair::s2.me, round));
    var taken = 0;
    for i in 0..3000 {
        var bad: u8[>..] = [];
        bad.append(round);
        for k in 0..1 + rand_int(pair::r, 3) { bad[1 + rand_int(pair::r, bad.len - 1)] = rand_int(pair::r, 256) as! u8; }
        if i % 3 == 0 { bad.resize(1 + rand_int(pair::r, bad.len)); }
        if session::take_parcel(pair::s2, pair::s2.me, bad) { taken += 1; }
        session::use_memory(pair::s2);
        for &k in pair::s2.keeps { assert(k.name.len > 0 && !session::is_own_section(k.name)); }
    }
    assert(session::take_parcel(pair::s2, pair::s2.me, round));
    session::use_memory(pair::s2);
    var rain: u8[>..] = [];
    assert(session::kept(pair::s2, "mod:rain", rain) && rain[..] == "since two" && pair::s2.keeps.len == pair::s.keeps.len);
    print("3000 damaged rounds of what mods remember: ", 3000 - taken, " refused, the others changed only what mods remember; nothing crashed");
}
