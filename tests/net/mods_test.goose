// tests/net/mods (WS8): the same mods, or not at all; the host is asked; a device that calculates differently does not play on.
// Plan: docs/plans/ws8-packets-and-joining.md §6b. What the lists and files mean is invented here: `net` does not know it either.
import std;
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

var files: u8[>..] = [];                                                // of the host's store, one after the other
struct File { from: i64 = 0, size: i64 = 0, hash: core::Hash = core::Hash { .. }, lies: bool = false, gone: bool = false }
var store: File[>..] = [];
fn new_file(size: i64) {
    let from = files.len;
    for i in 0..size { files.push(rand_int(pair::r, 256) as! u8); }
    store.push(File { from: from, size: size, hash: core::hash_of(files[from..]), .. });
}
// What the host's `mods` does in every frame.
fn serve() {
    var asked: core::Hash[>..] = [];
    net::wanted(pair::h, asked);
    for &x in asked {
        for &f in store {
            if !net::same(f.hash, x) { continue; }
            if f.gone { net::offer(pair::h, x, []);  continue; }
            var bytes: u8[>..] = [];
            bytes.append(files[f.from..f.from + f.size]);
            if f.lies { bytes[f.size / 2] = bytes[f.size / 2] ^ 1; }
            net::offer(pair::h, x, bytes);
        }
    }
}
fn frames(n: i64) { for i in 0..n { serve();  pair::frame(); } }
fn wait(state: net::State, most: i64) -> i64 { for i in 0..most { if pair::g.state == state { return i; }  frames(1); }  return if pair::g.state == state { most } else { -1 }; }
fn come(what: const u8[:], state: net::State) -> i64 {
    pair::join();
    let took = wait(state, 700);
    if took < 0 { print(what, ": FAILED: state ", pair::g.state, " \"", pair::g.problem, "\", host's peer ", pair::h.peers[0].stage);  exit(1); }
    return took;
}
fn go() { net::leave(pair::g, pair::s2);  pair::put_on_the_way(pair::g, true);  frames(30);  assert(session::people(pair::s).len == 1 && pair::h.peers[0].stage == net::Stage.Free); }
fn gives_up(what: const u8[:], sentence: const u8[:], most: i64) {
    let took = wait(net::State.Lost, most);
    print(what, ": after ", took, " frames \"", pair::g.problem, "\"");
    assert(took >= 0 && pair::g.problem[..] == sentence);
    frames(30);
    assert(session::people(pair::s).len == 1 && pair::h.peers[0].stage == net::Stage.Free);
    net::leave(pair::g, pair::s2);
}

fn ::main() {
    pair::start();
    let list = "honey 1.2, geyser 0.9, ice brush 2.0";
    session::submit_world(pair::s, session::Command.UseMods { world_hash: 77 }, 0);
    net::set_manifest(pair::h, list);
    frames(60);

    // The same list on both: nobody is asked anything.
    net::set_manifest(pair::g, list);
    let took = come("the same mods", net::State.In);
    print("the same mods: in after ", took, " frames");
    frames(120);
    assert(pair::wrong == 0 && pair::s2.mods == 77 && net::everyone_has(pair::h, 77));
    go();

    // Another list: the guest stands at the question and never gets in by itself.
    net::set_manifest(pair::g, "my own ones");
    var theirs: u8[>..] = [];
    come("other mods", net::State.AskMods);
    frames(1200);
    assert(pair::g.state == net::State.AskMods && net::manifest(pair::g, theirs) && theirs[..] == list && session::people(pair::s).len == 1 && !pair::s2.ready || session::role(pair::s2) == session::Role.Alone);
    print("other mods: twenty seconds at the question, not in the world; the host's list is there, ", theirs.len, " bytes");

    // It fetches what it misses, over a line that loses one packet in fifty.
    new_file(10);  new_file(300000);  new_file(3000000);
    pair::loses = 0.02;  pair::takes = 20.0;  pair::differs = 15.0;
    let from = pair::h.peers[0].bytes_out;  let begun = pair::now;  let packets = pair::h.peers[0].packets_out;  let gave_up = pair::h.peers[0].packets_lost;  let gone = pair::gone;
    for &f in store { net::fetch(pair::g, f.hash); }
    var have = 0;  var half = 0.0;
    for i in 0..6000 {
        frames(1);
        if half == 0.0 && net::fetched(pair::g) >= 0.7 { half = pair::now - begun; }
        for &f in store { var got: u8[>..] = [];  if net::arrived(pair::g, f.hash, got) { assert(got[..] == files[f.from..f.from + f.size]);  have += 1; } }
        if have == 3 { break; }
    }
    let ms = pair::now - begun;
    print("3 files, 3,300,010 bytes, one packet in fifty lost, 20 to 35 ms each way: whole after ", ms as! i64, " ms with ", pair::h.peers[0].bytes_out - from, " bytes sent, ", pair::h.peers[0].parcels.repeated, " of them once more, ", (3300.0 / ms * 10.0) as! i64 / 10.0, " MB/s; window ", pair::h.peers[0].window as! i64, ", ", pair::h.peers[0].packets_out - packets, " packets, ", pair::h.peers[0].packets_lost - gave_up, " given up, ", pair::gone - gone, " really lost both ways");
    assert(have == 3 && pair::g.kept.len == 0 && pair::g.blobs.len == 0);
    assert(pair::h.peers[0].parcels.repeated < 250000);                     // what is only late does not go twice

    // Its set calculates something else: no. The right one: in.
    net::ready(pair::g, 78);
    gives_up("another world hash", "The mods are the same, but together they calculate something else here. Update Agon on both devices.", 200);
    come("other mods", net::State.AskMods);
    net::ready(pair::g, 77);
    let more = wait(net::State.In, 200);
    print("the right world hash: in after ", more, " frames");
    frames(120);
    assert(more >= 0 && pair::wrong == 0 && pair::s2.mods == 77);

    // The host changes its mods while both play: the list comes, the guest prepares it, then the host may switch.
    net::set_manifest(pair::h, "honey 1.3");
    assert(!net::everyone_has(pair::h, 99));
    theirs.clear();
    for i in 0..60 { frames(1);  if net::manifest(pair::g, theirs) { break; } }
    assert(theirs[..] == "honey 1.3" && !net::everyone_has(pair::h, 99) && pair::g.state == net::State.In);
    net::ready(pair::g, 99);
    var waited = 0;
    while !net::everyone_has(pair::h, 99) && waited < 100 { frames(1);  waited += 1; }
    session::submit_world(pair::s, session::Command.UseMods { world_hash: 99 }, 0);
    frames(60);
    print("new mods while playing: everyone has them after ", waited, " frames; both worlds switched in the same tick");
    assert(waited < 100 && pair::wrong == 0 && pair::s2.mods == 99 && pair::s.mods == 99);

    // The new data of the guest comes later than the change: no tick runs with the old one. Both devices had the hash 99 so far.
    pair::d.world = 99;  session::reload(pair::s, pair::d);  session::reload(pair::s2, pair::d);
    pair::d.world = 100;  session::reload(pair::s, pair::d);
    session::submit_world(pair::s, session::Command.UseMods { world_hash: 100 }, 0);
    for i in 0..120 { frames(1);  if session::waits_for_data(pair::s2) { break; } }
    let stood = pair::s2.tick;
    frames(120);
    assert(session::waits_for_data(pair::s2) && pair::s2.tick == stood && pair::s2.mods == 100 && pair::s.tick >= stood + 100);
    session::reload(pair::s2, pair::d);
    frames(300);
    print("the data of the guest comes two seconds late: it stood still at tick ", stood, " and is ", pair::s.tick - pair::s2.tick, " ticks behind afterwards; the world came ", pair::s2.worlds, " time");
    assert(pair::wrong == 0 && pair::s.tick - pair::s2.tick < 30 && pair::s2.worlds == 1);
    // Two changes, and the guest has only the second one: it cannot run what lies between. After twenty seconds the world comes once more.
    session::submit_world(pair::s, session::Command.UseMods { world_hash: 101 }, 0);
    frames(30);
    pair::d.world = 102;  session::reload(pair::s, pair::d);  session::reload(pair::s2, pair::d);
    session::submit_world(pair::s, session::Command.UseMods { world_hash: 102 }, 0);
    frames(600);
    assert(session::waits_for_data(pair::s2) && pair::s2.mods == 101 && pair::s.mods == 102);
    var long = 600;
    while pair::s2.worlds == 1 && long < 1500 { frames(1);  long += 1; }
    frames(120);
    print("only the newest of two changes: the world comes once more after ", long / 60, " s, then ", pair::s.tick - pair::s2.tick, " ticks behind");
    assert(long < 1500 && pair::wrong == 0 && pair::s2.mods == 102 && pair::g.state == net::State.In && pair::s.tick - pair::s2.tick < 30);
    let key, known = net::host_key(pair::g);
    let theirs_too, knows = net::host_key(pair::h);
    let real = net::public_key(pair::h.own);
    assert(known && net::same(key, real) && !knows);
    pair::d.world = 0;  session::reload(pair::s, pair::d);  session::reload(pair::s2, pair::d);
    go();

    // The host changes its list while the guest still reads the old one: the old answer does not count.
    come("other mods", net::State.AskMods);
    net::set_manifest(pair::h, "honey 1.4");
    net::ready(pair::g, 99);
    frames(60);
    theirs.clear();
    assert(pair::g.state == net::State.AskMods && net::manifest(pair::g, theirs) && theirs[..] == "honey 1.4");
    net::refuse(pair::g);
    frames(60);
    print("a list that changed while the guest read it: the guest is asked again; it does not want: gone");
    assert(pair::g.state == net::State.Off && pair::h.peers[0].stage == net::Stage.Free && session::people(pair::s).len == 1);

    // A file that is not what the list says, and one that the host does not have.
    new_file(200000);  store[store.len - 1].lies = true;
    come("other mods", net::State.AskMods);
    net::fetch(pair::g, store[store.len - 1].hash);
    var lie: u8[>..] = [];
    for i in 0..600 { frames(1);  if net::arrived(pair::g, store[store.len - 1].hash, lie) { break; } }
    assert(lie.len == 200000 && pair::g.state == net::State.AskMods);       // `mods` compares, because only it knows what the hash is made of
    net::refuse(pair::g);
    frames(60);
    print("a file with other bytes: it arrives, and mods says no");
    assert(pair::g.state == net::State.Off && pair::h.peers[0].stage == net::Stage.Free);
    new_file(50);  store[store.len - 1].gone = true;
    come("other mods", net::State.AskMods);
    net::fetch(pair::g, store[store.len - 1].hash);
    gives_up("a file that is not there", "The host does not have a file that its mods need.", 600);

    // The host is asked, if it is somebody new: this Ana has a key that the host has never seen.
    net::set_manifest(pair::g, "honey 1.4");
    pair::g.has_own = false;
    pair::h.ask = true;
    var who: net::Question[>..] = [];
    pair::join();
    for i in 0..60 { frames(1);  who.clear();  net::questions(pair::h, who);  if who.len > 0 { break; } }
    assert(who.len == 1 && who[0].name[..] == "Ana" && who[0].picture == pair::g.peers[0].picture);
    frames(300);
    assert(pair::g.state == net::State.Joining && session::people(pair::s).len == 1);
    net::answer(pair::h, who[0].peer, false);
    gives_up("the host says no", "The host said not now.", 60);
    pair::join();
    for i in 0..60 { frames(1);  who.clear();  net::questions(pair::h, who);  if who.len > 0 { break; } }
    net::answer(pair::h, who[0].peer, true);
    assert(wait(net::State.In, 200) >= 0);
    let name = who[0].name;
    go();
    pair::join();                                                       // was let in before: comes back without a question
    for i in 0..200 { frames(1);  who.clear();  net::questions(pair::h, who);  assert(who.len == 0);  if pair::g.state == net::State.In { break; } }
    assert(pair::g.state == net::State.In);
    pair::h.ask = false;
    print("the host is asked: \"", name, "\", the same picture on both; no: gone; yes: in; once in, back again without a question");

    // A device that calculates differently, every time: it leaves and says why.
    frames(60);
    assert(pair::wrong == 0);
    var spoiled = 0;
    var worlds = 0;
    for i in 0..3000 {
        if pair::g.state != net::State.In { break; }
        if pair::s2.worlds > worlds && !pair::s2.again { worlds = pair::s2.worlds;  pair::s2.mix = pair::s2.mix ^ 1;  spoiled += 1; }
        frames(1);
    }
    print("a device that calculates differently: ", spoiled, " times the state once more, then");
    gives_up("it leaves", "This device calculates the world differently than the host. Please report this.", 10);
}
