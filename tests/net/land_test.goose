// tests/net/land (WS8): two devices play together in the real world of WS3, not in the small stand-in of the other tests. Both build there at random. With the
// data layer of WS2 it is the hilly land of the base game, without it endless flat ground.
// The guest comes in the middle, follows over a bad line, gets a wrong world repaired, leaves and comes back. After every tick both worlds have the same number,
// and at the end the same matter at thousands of places.
import std;
import vec;
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import ui from "../../src/ui";
import data from "../../src/data";
import world from "../../src/world";
import solid from "../../src/solid";
import matter from "../../src/matter";
import logic from "../../src/logic";
import session from "../../src/session";
import net from "../../src/net";
import play from "./land/play";
import pair from "./pair";

fn same_matter() -> i64 {                                                     // at how many places is there something else? Also how much is not the bare land
    var other = 0;
    var x = rng { 5 };
    for i in 0..20000 { let at = play::place(pair::s, x);  if world::distance(pair::w, at) != world::distance(pair::w2, at) { other += 1; } }
    return other;
}
fn compare(what: const u8[:]) {
    pair::acts = false;
    for i in 0..240 { pair::frame(); }                                        // until both are at the same tick
    pair::acts = true;
    let other = same_matter();
    var regions: world::RegionState[>..] = [];
    world::regions(pair::w2, regions);
    print(what, ": 20000 places compared, ", other, " different; ", pair::s2.next_id - 64, " edits so far, ", regions.len, " regions changed");
    assert(other == 0 && regions.len > 0 && world::hash(pair::w) == world::hash(pair::w2));
}
// Where do people begin? The first one on the ground, a guest two metres beside, neither inside a hill nor high in the air.
fn starts() {
    var buried = 0;  var stuck = 0;  var lifted = 0.0;  var worst = 0.0;  var deepest = 0.0;  var highest = 0.0;  var low = 1.0e9;  var high = -1.0e9;
    for seed in 1..41 {
        session::begin_world(pair::s, pair::w, pair::m, pair::c, pair::d, seed as! u64, 0);
        let off = world::distance(pair::w, pair::s.start) / 65536.0 * 0.0625;
        worst = max(worst, abs(off));
        if !session::has_room(pair::w, pair::s.start) { stuck += 1; }
        low = min(low, pair::s.start.cell.y * 0.0625);  high = max(high, pair::s.start.cell.y * 0.0625);
        for slot: u8 in 1..9 {
            let at = session::beside(pair::s, slot);
            let free = world::distance(pair::w, at) / 65536.0 * 0.0625;
            deepest = min(deepest, free);  highest = max(highest, free);
            let there = session::room_near(pair::s, pair::w, at);
            if !session::has_room(pair::w, there) { buried += 1; }
            lifted = max(lifted, (there.cell.y - at.cell.y) * 0.0625);
        }
    }
    print("40 worlds: they start at heights from ", low, " to ", high, " m, at most ", worst, " m from the ground. Without room for whoever begins: ", stuck, " of 40");
    print("two metres beside the host a guest would be from ", -deepest, " m inside to ", highest, " m above the ground; lifted by up to ", lifted, " m. Without room: ", buried, " of 320");
    assert(buried == 0 && stuck == 0);
}
fn ::main() {
    assert(gfx::init(true));                                                  // matter lives on the chip
    let base = [data::Source { id: "agon.base", version: "0.0.3", dir: "assets/base" }];
    let hills = data::open(pair::d, base, "") && data::version(pair::d, "terrain") > 0;
    if hills { world::reload(pair::w, pair::d);  world::reload(pair::w2, pair::d); }
    starts();
    pair::start();
    print(if hills { "hills" } else { "flat ground" }, "; they start at the height ", pair::s.start.cell.y * 0.0625, " m; to the ground: ", world::distance(pair::w, pair::s.start) / 65536.0 * 0.0625, " m");
    for i in 0..300 { pair::frame(); }                                        // the host has built something before anybody comes
    pair::come("a good line");
    pair::play_on("a good line", 900);
    compare("a good line");

    // The world of the guest is changed by hand: noticed, and the whole world comes once more.
    let worlds = pair::s2.worlds;
    let ball = world::Edit { at: pair::s2.start, shape: world::EditShape.Ball { r: 900000 }, .. };
    world::add(pair::w2, core::EditId { id: 0x7ffffff0 }, ball);
    var frames = 0;
    while pair::s2.worlds == worlds && frames < 1200 { pair::frame();  frames += 1; }
    assert(pair::s2.worlds == worlds + 1 && pair::wrong != 0);
    print("changed by hand: noticed, and right again after ", frames, " frames");
    pair::expected = pair::s2.differed.len;
    pair::wrong = 0;
    compare("after that");

    pair::loses = 0.1;  pair::doubles = 0.05;  pair::takes = 60.0;  pair::differs = 60.0;
    pair::play_on("one packet in ten is lost", 900);
    net::leave(pair::g, pair::s2);
    for i in 0..120 { pair::frame(); }
    pair::come("comes back");
    pair::play_on("comes back", 600);
    compare("at the end");
}
