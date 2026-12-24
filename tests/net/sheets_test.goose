// tests/net/sheets (WS8): the page Play together and Join, tapped like a finger does it, on two devices in one program. Plan: docs/plans/ws8-sheets.md.
// The widgets are the real ones of `ui`; what they write down for tools (text and place) shows this test where to tap. Nothing is drawn on a chip.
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

struct Shown { all: u8[..4000] = "", closed: bool = false, page: bool = true, news: u8[..400] = "", home: i32 = 0 }
var uh = ui::Ui { .. };   var ug = ui::Ui { .. };                       // the screens of the host and the guest
var lh = Shown { .. };    var lg = Shown { .. };                        // what stood there in the last frame
var eh: host::Event[>..] = [];   var eg: host::Event[>..] = [];         // the fingers of the next frame

fn screen(n: net::Net&, s: session::Session&, u: ui::Ui&, l: Shown&, events: host::Event[>..]&) {
    ui::begin(u, events, host::screen(), host::safe_insets(), 2.0);
    events.clear();
    u.saying.clear();
    if l.page { net::frame(n, s, u); }
    net::door(n, s, u);
    if net::closed(n) { l.closed = true;  l.page = false; }
    l.all.clear();
    for x in u.saying { if l.all.len < 4000 { l.all.push(x); } }
    var line: u8[>..] = [];
    if net::news(n, line) && l.news.len + line.len < 399 { l.news.append(line);  l.news.push('|'); }
    if net::home(n) { l.home += 1; }
    let all = host::screen();                                           // nothing may stand outside the screen
    for c in u.cards { assert(c.x >= 0.0 && c.y >= 0.0 && c.x + c.w <= all.w + 0.1 && c.y + c.h <= all.h + 0.1); }
}
fn frames(k: i64) { for i in 0..k { pair::frame();  screen(pair::h, pair::s, uh, lh, eh);  screen(pair::g, pair::s2, ug, lg, eg); } }

// Where a widget stands whose text begins like this. The second line of a button is part of its text.
fn find(l: const Shown&, text: const u8[:]) -> f32, f32, bool {
    var from = 0;
    while from + text.len <= l.all.len {
        if l.all[from..from + text.len] == text && (from == 0 || l.all[from - 1] == '\n') {
            var i = from;
            while i < l.all.len && l.all[i] != '\t' { i += 1; }
            var number: i32[2] = [0; 2];  var k = 0;
            i += 1;
            while i < l.all.len && l.all[i] != '\n' { if l.all[i] == ' ' { k = 1; } else { number[k] = number[k] * 10 + (l.all[i] - '0'); }  i += 1; }
            return number[0], number[1], true;
        }
        from += 1;
    }
    return 0.0, 0.0, false;
}
fn low(l: const Shown&, text: const u8[:]) -> f32 { let x, y, there = find(l, text);  must(there, str("\"", text, "\" can be seen"));  return y; }
// The page shows this person, with this below the name. `ui` writes down only the first line of a button, so the second one is asked for.
fn person_row(l: const Shown&, n: const net::Net&, u: const ui::Ui&, s: const session::Session&, name: const u8[:], below: const u8[:]) -> bool {
    for &x in session::people(s) {
        var t: u8[>..] = [];
        net::describe(n, s, u, x, t);
        let first, second, two = split_once(t, '\n');
        if first == name { return sees(l, name) && two && second.starts_with(below); }
    }
    return false;
}
fn sees(l: const Shown&, text: const u8[:]) -> bool { let x, y, there = find(l, text);  return there; }
fn has(all: const u8[:], text: const u8[:]) -> bool { for i in 0..all.len - text.len + 1 { if all[i..i + text.len] == text { return true; } }  return false; }
fn fail(what: const u8[:]) { print("FAILED: ", what, "\nthe host sees:\n", lh.all, "\nthe guest sees:\n", lg.all, "\nstates ", pair::h.state, " and ", pair::g.state, " \"", pair::g.problem, "\", news \"", lh.news, "\" and \"", lg.news, "\"");  exit(1); }
fn must(yes: bool, what: const u8[:]) { if !yes { fail(what); } }
fn tap(l: Shown&, events: host::Event[>..]&, text: const u8[:]) {
    let x, y, there = find(l, text);
    if !there { fail(str("no button \"", text, "\"")); }
    events.push(host::Event.PointerDown { p: host::Pointer { id: 1, x: x, y: y, .. } });
    frames(1);
    events.push(host::Event.PointerUp { p: host::Pointer { id: 1, x: x, y: y, .. }, cancelled: false });
    frames(1);
    frames(2);
}
fn wait_for(l: const Shown&, text: const u8[:], most: i64) -> i64 { for i in 0..most { if sees(l, text) { return i; }  frames(1); }  fail(str("\"", text, "\" did not come"));  return -1; }
fn knocks() {                                                           // the guest types an address and taps
    lg.page = true;  lg.closed = false;
    frames(3);
    pair::g.sheet.typed = " 192.168.1.20 ";
    frames(2);
    tap(lg, eg, "Join this address");
    pair::g.addresses.push(pair::HOST);
}
fn comes(yes: bool) {                                                   // the host is asked and answers, in the page or at the card at the door
    knocks();
    wait_for(lh, if lh.page { "Let in Ana" } else { "Let in" }, 200);
    frames(20);
    must(sees(lg, "Cancel"), "the guest can still go back");
    if !lh.page {                                                       // no panel of a mod may stand over the question, but beside it there is room
        let free = net::beside_door(pair::h, host::screen());
        for c in uh.cards { must(free.y >= c.y + c.h, "the panels of mods begin below the question"); }
        must(free.w == 390.0 && free.h > 500.0, "and have the rest of the screen");
        host::window.width = 1280.0;  host::window.height = 720.0;
        let side = net::beside_door(pair::h, host::screen());
        host::window.width = 390.0;  host::window.height = 844.0;
        must(side.x == 0.0 && side.w > 268.0 && side.w <= 460.0 && side.h == 720.0, "in a wide window they stay at the left of it");
    }
    tap(lh, eh, if yes { "Let in" } else { "Not now" });
}

var kept = session::Session { .. };  var kw = world::World { .. };  var km = matter::Matter { .. };  var kc = logic::Circuit { .. };      // whoever opens the copy
fn ::main() {
    host::window.width = 390.0;  host::window.height = 844.0;           // a phone, upright
    pair::acts = false;
    pair::s2.file.append("C:\\games/worlds\\Big lake.agon");             // only its name counts here
    net::name_world(pair::g, pair::s2);
    must(pair::g.world[..] == "Big lake", "the name comes from the file");
    pair::s2.file.clear();  pair::g.world = "";
    must(session::open(pair::s, pair::w, pair::m, pair::c, pair::d, "Dunes.agon", true), "a new world in a file");
    pair::h.by_hand = true;  pair::g.by_hand = true;
    pair::d.player = "Philomena";  pair::d.versions += 1;    // typed on the settings page: no reload comes for that
    session::settings(pair::s, pair::d);
    assert(pair::s.profile.name[..] == "Philomena");
    pair::g.name = "Ana";
    frames(30);

    // The host has built something before it opens its world. Its name and the name of the world come from the settings and the file.
    let empty = play::look(pair::w, pair::c);
    session::submit(pair::s, session::Command.AddShape { id: core::EditId { .. }, edit: play::shape(pair::r, core::PieceId { .. }) });
    frames(20);
    must(session::history(pair::s, pair::s.me).len == 1 && play::look(pair::w, pair::c) != empty, "the host has built a shape");
    must(sees(lh, "Open this world") && !sees(lh, "Join this address") && sees(lg, "Address"), "the first page");
    // On a phone the keyboard takes the lower half: what somebody needs to type an address stands above it. On a computer the page stands at the bottom, as all others.
    pair::g.sheet.typed = "192.168.1.20";
    frames(2);
    let field, join = low(lg, "Address"), low(lg, "Join this address");
    must(field > 60.0 && join > field && join < 0.45 * 844.0 && low(lh, "Open this world") > 750.0, str("on a phone the field stands at ", field, " and the button at ", join));
    host::window.width = 844.0;  host::window.height = 390.0;
    frames(2);
    let flat, beside = low(lg, "Address"), low(lg, "Join this address");
    must(flat < 170.0 && beside < flat, str("on a phone that lies the field stands at ", flat, " and the button beside it at ", beside));
    host::window.width = 390.0;  host::window.height = 844.0;
    host::window.pc = true;
    frames(2);
    must(low(lg, "Address") > 0.6 * 844.0 && low(lg, "Join this address") > low(lg, "Address"), "on a computer it stands at the bottom");
    host::window.pc = false;
    pair::g.sheet.typed = "";
    frames(2);
    must(net::beside_door(pair::h, host::screen()) == host::screen(), "nobody asks: the panels of mods have the whole screen");
    // The field for an address begins with the own network; alone that is nothing to join. A whole address behind it counts alone.
    let f .= pair::g.sheet;
    for x in [["", "", ""], ["192.168.1.", "192.168.1.", ""], ["192.168.1.", " 192.168.1.20 ", "192.168.1.20"], ["192.168.1.", "192.168.1.20:41721", "192.168.1.20:41721"],
              ["192.168.1.", "192.168.1.10.0.0.7", "10.0.0.7"], ["192.168.1.", "192.168.1.K7P 4QX", "K7P 4QX"], ["192.168.1.", "192.168.1.fe80::1", "fe80::1"], ["192.168.1.", "10.0.0.7", "10.0.0.7"], ["192.168.1.", "192.1", "192.1"]] {
        f.begins = x[0];  f.typed = x[1];
        must(net::whole_address(f) == x[2], str("typed \"", x[1], "\" means \"", net::whole_address(f), "\""));
    }
    f.begins = "";  f.typed = "";
    lg.page = false;
    tap(lh, eh, "Open this world");
    frames(10);
    must(pair::h.state == net::State.Hosting && pair::h.world[..] == "Dunes" && pair::h.name[..] == "Philomena", "the world is open");
    let me = session::person(pair::s, session::me(pair::s));
    must(me != null && me.name[..] == "Philomena", "everybody knows the host's name");
    must(session::history(pair::s, pair::s.me).len == 1, "the list of own actions is still there after the new name");
    session::submit(pair::s, session::Command.Undo { whose: pair::s.me, entry: 0 });
    frames(20);
    must(play::look(pair::w, pair::c) == empty, "the shape could be taken back after the new name");
    must(session::rule(pair::s, "goes_on") == 0.0, "nobody goes on without the owner, unless it says so");
    must(person_row(lh, pair::h, uh, pair::s, "Philomena", "host, you") && sees(lh, "Stop sharing"), "the host's page");
    print("open: \"", pair::h.world, "\" of ", pair::h.name, ", one action could still be taken back after the new name");

    // Not now; then let in, once at the card at the door, once in the page.
    comes(false);
    frames(60);
    must(pair::g.state == net::State.Lost && pair::g.problem.len > 0 && session::people(pair::s).len == 1, "nobody came in");
    print("not now: the guest reads \"", pair::g.problem, "\"");
    lh.page = false;
    frames(40);
    comes(true);
    let took = net_in();
    must(lg.closed && !lg.page, "the guest's page has closed by itself");
    must(has(lh.news, "Ana is here now"), "the host is told");
    must(pair::g.world[..] == "Dunes", "the guest knows the world's name");
    lh.page = true;  lg.page = true;
    frames(30);
    must(person_row(lg, pair::g, ug, pair::s2, "Philomena", "host, ") && person_row(lg, pair::g, ug, pair::s2, "Ana", "builds, you") && sees(lg, "Leave") && person_row(lh, pair::h, uh, pair::s, "Ana", "builds, "), "both see both");
    print("let in: in after ", took, " frames; the guest sees Philomena and itself");

    // "Go to": both can fly here. The page closes, and the wish lies in the session, where `player` finds it (tests/player/play).
    tap(lg, eg, "Philomena");
    frames(5);
    must(sees(lg, "Go to Philomena") && !sees(lg, "Send away") && !sees(lg, "Block") && !sees(lg, "May "), "a guest may only go there");
    tap(lg, eg, "Go to Philomena");
    must(pair::s2.visits == 0 && lg.closed && !lg.page && net::to_world(pair::g), "Ana goes to Philomena, and no page lies in front of the world");
    tap(lh, eh, "Ana");
    frames(5);
    tap(lh, eh, "Go to Ana");
    must(pair::s.visits == pair::s2.me.slot && !lh.page && net::to_world(pair::h), "Philomena goes to Ana");
    pair::s.visits = 255;  pair::s2.visits = 255;
    lh.page = true;  lg.page = true;
    frames(30);
    must(sees(lh, "Stop sharing") && sees(lg, "Leave"), "both are at the list again");
    print("go to: one tap on the name, one on \"Go to Ana\"");

    // The line is cut for 20 seconds. Both can read it: the guest at the top of the screen, twice, and both beside the name. Then it goes on.
    lg.news = "";
    pair::cut = true;
    frames(170);
    must(lg.news.len == 0, "a short silence is nobody's business");
    frames(1030);
    must(has(lg.news, "Waiting for 57 s more|") && has(lg.news, "Waiting for 42 s more|") && !has(lg.news, "back"), str("the guest is told: ", lg.news));
    must(person_row(lg, pair::g, ug, pair::s2, "Philomena", "host, owner, no answer for 1") || person_row(lg, pair::g, ug, pair::s2, "Philomena", "host, no answer for 1"), "beside the name of the host");
    must(person_row(lh, pair::h, uh, pair::s, "Ana", "builds, no answer for 1"), "beside the name of the guest");
    pair::cut = false;
    for i in 0..600 { if has(lg.news, "The connection is back|") { break; }  frames(1); }
    must(has(lg.news, "The connection is back|"), "the guest is told that it goes on");
    frames(15);                                                             // the lists come one after the other, but the host has said its tick: the guest knows at once how far behind it is
    let knows = net::behind(pair::g, pair::s2);  let really = (pair::s.tick - pair::s2.tick) / 60.0;
    must(really > 5.0 && abs(knows - really) < 0.6, str("the guest knows that it is ", really, " s behind: ", knows));
    frames(60);
    must(pair::s2.worlds == 1 && pair::wrong == 0 && person_row(lh, pair::h, uh, pair::s, "Ana", "builds, "), "the same world goes on");
    print("cut for 20 s: \"", lg.news, "\"");
    lg.news = "";

    // The guest's device is too slow for the world: no tick gets done for 13 seconds, while everything arrives. It is told so with the seconds, again and again, and sees it beside its own name.
    for i in 0..600 { if net::behind(pair::g, pair::s2) <= 0.0 { break; }  frames(1); }                // what has come in after the cut is done first
    frames(5);  lg.news = "";
    pair::stuck = true;
    frames(110);
    must(lg.news.len == 0, str("less than two seconds behind is nobody's business: ", lg.news));
    frames(70);
    must(has(lg.news, "You are 2 s behind the others") || has(lg.news, "You are 3 s behind the others"), str("the guest is told: ", lg.news));
    must(has(lg.news, "This device is catching up."), "at first there is hope");
    frames(600);
    must(has(lg.news, "This device is too slow for this world."), str("then not any more: ", lg.news));
    must(person_row(lg, pair::g, ug, pair::s2, "Ana", "builds, you, 1"), "beside the own name");
    print("too slow: \"", lg.news, "\"");
    lg.news = "";
    pair::stuck = false;
    var frames_back = 0;
    while net::behind(pair::g, pair::s2) >= 1.0 && frames_back < 600 { frames(1);  frames_back += 1; }
    frames(3);
    must(has(lg.news, "You have caught up again|"), str("the guest is told that it is over: ", lg.news));
    frames(120);
    must(pair::wrong == 0 && person_row(lg, pair::g, ug, pair::s2, "Ana", "builds, you"), "the same world goes on");
    print("caught up after ", frames_back, " pictures: \"", lg.news, "\"");
    lg.news = "";

    // The disk of the host is full: whoever waits is told so, and does not wait for ever. (A folder that is not there does the same to the file.)
    lg.page = true;
    tap(lg, eg, "Leave");
    frames(60);
    must(lg.home == 1 && has(lh.news, "Ana has left"), "Ana has left");
    pair::s.file.clear();  pair::s.file.append("no such folder/Dunes.agon");
    knocks();                                                           // Ana was let in before: nobody is asked again
    for i in 0..600 { must(!sees(lh, "Let in") && !sees(lh, "Let in Ana"), "no second question");  if pair::g.state == net::State.Lost { break; }  frames(1); }
    must(pair::g.state == net::State.Lost && has(pair::g.problem, "cannot save"), "the guest is told that the host cannot save");
    pair::s.file.clear();  pair::s.file.append("Dunes.agon");
    print("no room on the disk: the guest reads \"", pair::g.problem, "\"");
    frames(60);
    knocks();
    net_in();
    lh.page = true;  lg.page = true;
    frames(30);

    // The guest closes its page while it waits. If the host says no, a short line tells it; if the host says yes, the page can be opened later as usual.
    lg.page = true;
    frames(3);
    tap(lg, eg, "Leave");
    pair::g.has_own = false;                                            // somebody new, so the host is asked
    for says in [false, true] {
        lg.news = "";
        frames(60);
        lh.page = true;
        knocks();
        wait_for(lh, "Let in Ana", 200);
        frames(5);
        tap(lg, eg, "x");
        must(lg.closed && !lg.page, "the guest has closed the page");
        tap(lh, eh, if says { "Let in" } else { "Not now" });
        if says { net_in(); }
        frames(30);
        must(says || has(lg.news, "The host said not now."), "a no is told without the page, too");
    }
    lg.closed = false;  lg.page = true;
    frames(10);
    must(!lg.closed && sees(lg, "Leave"), "the page opens and stays open");

    // A copy of the world: only when the owner allows it. It opens as the guest's own world, and is the same. A second one replaces nothing.
    must(!sees(lg, "Keep a copy"), "no copies, unless the owner allows them");
    tap(lh, eh, "Others may keep a copy");
    frames(60);
    for k in 1..3 {
        lg.news = "";
        tap(lg, eg, "Keep a copy");
        for i in 0..200 { if lg.news.len > 0 { break; }  frames(1); }
        must(has(lg.news, if k == 1 { "Kept as Dunes," } else { "Kept as Dunes 2," }), "the guest is told how its copy is called");
        must(pair::g.state == net::State.In && pair::s2.file.len == 0, "the guest plays on in the world of the host");
    }
    let theirs = play::look(pair::w, pair::c);
    must(session::open(kept, kw, km, kc, pair::d, "../files/worlds/Dunes.agon", false), "the copy opens");
    must(play::look(kw, kc) == theirs, "the copy is the same world");
    session::clock(kept, 1000.0, 60.0);
    for i in 0..30 { session::clock(kept, 1000.0 + i * 17.0, 60.0);  while session::open_tick(kept, kw, km) { session::run_tick(kept, kw, km, kc, play::out);  play::out.clear(); } }
    let own = session::person(kept, session::me(kept));
    must(session::role(kept) != session::Role.Guest && own != null && own.right == session::Right.Owner, "the copy belongs to whoever kept it");
    print("a copy: \"", lg.news, "\"; it opens with ", session::people(kept).len, " person, owner, the same world");
    tap(lh, eh, "Others may keep a copy");
    frames(60);
    must(!sees(lg, "Keep a copy"), "not allowed any more");

    // Everything that Ana has done is undone at once. The first tap only asks.
    let clean = play::look(pair::w, pair::c);
    for i in 0..3 { session::submit(pair::s2, session::Command.AddShape { id: core::EditId { .. }, edit: play::shape(pair::r, core::PieceId { .. }) });  frames(20); }
    must(play::look(pair::w, pair::c) != clean, "Ana has built three shapes");
    tap(lh, eh, "Ana");
    tap(lh, eh, "Undo everything by Ana");
    frames(20);
    must(sees(lh, "Really undo everything?") && play::look(pair::w, pair::c) != clean, "the first tap undoes nothing");
    tap(lh, eh, "Really undo everything?");
    frames(40);
    must(play::look(pair::w, pair::c) == clean && play::look(pair::w2, pair::c2) == clean && !sees(lh, "Undo everything by Ana"), "all three are gone, on both devices");
    print("undo everything: three shapes of Ana are gone on both devices, after two taps");
    tap(lh, eh, "Back");

    // The person page: another right, then away.
    tap(lh, eh, "Ana");
    must(sees(lh, "May build") && !sees(lh, "Let lead Ana") && sees(lh, "Send away"), "the page of a person");
    pair::now += 900.0;                                                 // a picture that takes almost a second: the page of this person stays
    frames(1);
    must(sees(lh, "May build"), "a slow picture closes no page");
    tap(lh, eh, "May build");
    frames(20);
    let ana = session::person(pair::s2, pair::s2.me);
    must(sees(lh, "May play") && ana != null && ana.right == session::Right.Player, "Ana may only play now, on both devices");
    tap(lh, eh, "May play");
    frames(20);
    tap(lh, eh, "May watch");
    frames(20);
    must(sees(lh, "May build"), "once around");
    tap(lh, eh, "Send away");
    frames(60);
    must(pair::g.state == net::State.Lost && session::people(pair::s).len == 1 && lg.home == 3, "sent away, and back to the own world");
    print("sent away: the guest reads \"", pair::g.problem, "\"");

    // The guest finds the world among those it has played before. Not when it is open nearby: then it stands there.
    lg.page = true;
    frames(3);
    must(pair::g.sheet.before.len == 1 && sees(lg, "Join Dunes") && pair::g.sheet.before[0].host[..] == "Philomena" && pair::g.sheet.before[0].where[..] == "192.168.1.20", "played before");
    pair::g.sheet.read = false;  pair::g.sheet.before = [];                // as after a new start: from the file
    frames(3);
    must(pair::g.sheet.before.len == 1 && pair::g.sheet.before[0].world[..] == "Dunes", "the file knows it, too");
    // Three other worlds come nearby while the finger is down: the rows under it stay where they are, so it is still Dunes that opens.
    let fx, fy, fits = find(lg, "Join Dunes");
    must(fits, "the row is there");
    eg.push(host::Event.PointerDown { p: host::Pointer { id: 1, x: fx, y: fy, .. } });
    frames(1);
    for k: u8 in 0..3 { pair::g.found.push(net::Nearby { mark: 100 + k as u64, address: net::Address { port: 7 }, name: "Meadow", host: "Kim", players: 1, most: 8, heard: pair::g.now }); }
    frames(3);
    must(sees(lg, "Join Dunes") && !sees(lg, "Join Meadow"), "nothing moves under a finger");
    eg.push(host::Event.PointerUp { p: host::Pointer { id: 1, x: fx, y: fy, .. }, cancelled: false });
    frames(3);
    must(pair::g.sheet.went[..] == "192.168.1.20", "the tap opened the world that was tapped");
    pair::g.found.clear();
    pair::g.addresses.push(pair::HOST);
    lh.page = true;
    wait_for(lh, "Let in Ana", 200);
    tap(lh, eh, "Let in");
    net_in();
    print("played before: one tap on \"Join Dunes\", and Ana was at the door again");

    // Blocked: the host is not asked any more. Until the owner takes it back.
    lh.page = true;  lg.page = true;
    frames(30);
    tap(lh, eh, "Ana");
    tap(lh, eh, "Block for this world");
    frames(60);
    must(pair::g.state == net::State.Lost && sees(lh, "Blocked devices: 1"), "blocked");
    knocks();
    for i in 0..300 { must(!sees(lh, "Let in Ana") && !sees(lh, "Let in"), "nobody asks the host");  if pair::g.state == net::State.Lost { break; }  frames(1); }
    must(pair::g.state == net::State.Lost && has(pair::g.problem, "does not let you in"), "the guest is told");
    print("blocked: the guest reads \"", pair::g.problem, "\"");
    tap(lh, eh, "Blocked devices: 1");
    frames(5);
    must(!sees(lh, "Blocked devices: 1"), "not blocked any more");

    // Ana comes again and gets the world. Philomena stays in it as a guest; then Ana stops.
    comes(true);
    net_in();
    lh.page = true;  lg.page = true;
    frames(60);
    tap(lh, eh, "Others may continue without me");
    frames(60);
    must(session::rule(pair::s2, "goes_on") == 1.0, "the owner has allowed it");
    tap(lh, eh, "Ana");
    tap(lh, eh, "Let lead Ana");
    for i in 0..900 { if pair::g.hosting && pair::h.state == net::State.In { break; }  frames(1); }
    must(pair::g.hosting && pair::h.state == net::State.In, "Ana leads");
    frames(60);
    must(has(lg.news, "You lead this world now") && sees(lg, "Stop sharing") && sees(lh, "Leave") && person_row(lh, pair::h, uh, pair::s, "Ana", "host, builds"), "the pages have changed places");
    tap(lh, eh, "Leave");
    frames(60);
    must(pair::h.state == net::State.Off && lh.home == 1 && sees(lh, "Address"), "Philomena has left and opens the own world again");
    tap(lg, eg, "Stop sharing");
    frames(30);
    must(pair::g.state == net::State.Off && lg.home == 5, "Ana has stopped");
    print("given away: Ana led, Philomena left, both are back in their own worlds");

    // One world with two addresses is one line. Two worlds with the same name are two.
    assert(net::host_open(pair::h, pair::s, true));
    pair::h.mark = 7;
    var call: u8[>..] = [];
    net::call_text(pair::h, pair::s, call);
    lg.page = true;
    net::heard_call(pair::g, net::Address { port: 1 }, call);
    var second = net::Address { port: 1 };  second.ip[15] = 9;
    net::heard_call(pair::g, second, call);
    must(pair::g.found.len == 1 && pair::g.found[0].name[..] == "Dunes" && pair::g.found[0].host[..] == "Philomena" && pair::g.found[0].players == session::people(pair::s).len, "one world, one line");
    pair::h.mark = 8;
    call.clear();
    net::call_text(pair::h, pair::s, call);
    net::heard_call(pair::g, second, call);
    for i in 0..call.len { net::heard_call(pair::g, second, call[..i]); }                     // cut off anywhere: no crash, no other world
    net::heard_call(pair::g, second, call);
    must(pair::g.found.len == 2, "two worlds, two lines");
    frames(2);
    must(sees(lg, "Join Dunes"), "the world stands in the list");
    pair::g.found.clear();
    net::leave(pair::h, pair::s);
    frames(5);

    // Somebody types an address. A world that comes nearby meanwhile, or goes, must not take the keyboard away: the field stays the same one.
    for there in 0..2 {
        lg.page = false;  frames(3);
        pair::g.found.clear();
        let meadow = net::Nearby { mark: 100, address: net::Address { port: 7 }, name: "Meadow", host: "Kim", players: 1, most: 8, heard: pair::g.now };
        if there == 1 { pair::g.found.push(meadow); }
        lg.page = true;  frames(4);
        must(sees(lg, "Join Meadow") == (there == 1), "opened anew");
        tap(lg, eg, "Address of another world");
        let field = ug.focus;
        must(field != 0, "the field has the keyboard");
        if there == 1 { pair::g.found.clear(); } else { pair::g.found.push(meadow); }
        frames(4);
        must(ug.focus == field, if there == 1 { "a world went away, and the keyboard is still there" } else { "a world came nearby, and the keyboard is still there" });
        must(sees(lg, "Join Meadow"), "the new world can be seen, and one that was above the field stays");
        pair::g.sheet.typed = "192.168.1.21";
        frames(4);
        must(ug.focus == field && sees(lg, "Join this address"), "what was typed can be joined");
        pair::g.sheet.typed = "";
    }
    pair::g.found.clear();
    lg.page = false;  frames(3);  lg.page = true;  frames(3);
    must(!sees(lg, "Join Meadow"), "opened anew: only what is there now");
    print("typing an address: a world comes and one goes, the field keeps the keyboard");

    // A slow picture: press and release in the same frame that opens the page. The tap must not press what lies at the same place.
    assert(net::host_open(pair::h, pair::s, false));
    lh.page = true;
    frames(40);
    let x, y, there = find(lh, "Ask me before someone joins");
    must(there && pair::h.ask, "the switch is on");
    lh.page = false;
    frames(60);
    lh.page = true;
    eh.push(host::Event.PointerDown { p: host::Pointer { id: 1, x: x, y: y, .. } });
    eh.push(host::Event.PointerUp { p: host::Pointer { id: 1, x: x, y: y, .. }, cancelled: false });
    frames(5);
    must(pair::h.ask && sees(lh, "Ask me before someone joins"), "the tap that opened the page pressed nothing on it");
    tap(lh, eh, "Ask me before someone joins");
    must(!pair::h.ask, "a tap of its own does");
    net::leave(pair::h, pair::s);
    frames(5);

    // A code of the meeting server, and an address that is none.
    pair::g.sheet.typed = "K7P 4QX";
    frames(2);
    tap(lg, eg, "Join this address");
    must(pair::g.state == net::State.Lost && has(pair::g.problem, "Agon has no codes"), "there are no codes");
    lg.page = true;
    // Cancel while looking.
    pair::g.sheet.typed = "192.168.1.21";
    frames(2);
    tap(lg, eg, "Join this address");
    must(sees(lg, "Cancel"), "it is looking");
    tap(lg, eg, "Cancel");
    must(pair::g.state == net::State.Off && sees(lg, "Address"), "cancelled");

    // A wide window, a very small one, and a phone with a notch: everything stays inside (screen asserts it), and the last button can be reached.
    let sizes: float2[4] = [float2 { 1280.0, 720.0 }, float2 { 640.0, 360.0 }, float2 { 320.0, 480.0 }, float2 { 844.0, 390.0 }];
    for size, i in sizes {
        host::window.width = size.x;  host::window.height = size.y;
        host::window.insets = if i == 3 { [44.0, 0.0, 44.0, 21.0] } else { [0.0; 4] };
        frames(3);
        must(sees(lg, "Address") && sees(lg, "x"), "on another screen");
    }
    print("news: ", lh.news, " and ", lg.news);
    print("ok");
}
// In, and with a place there: before that nothing the guest does counts, so its page must still lie there.
fn net_in() -> i64 {
    let was = lg.closed;                                                    // from before, or by the guest itself
    for i in 0..1200 {
        if pair::g.state == net::State.In && session::person(pair::s2, pair::s2.me) != null { frames(3);  return i; }
        if pair::g.sheet.waits { must(lg.closed == was, "the page stays until the guest has a place in the world"); }
        frames(1);
    }
    fail("the guest did not get in");
    return -1;
}
