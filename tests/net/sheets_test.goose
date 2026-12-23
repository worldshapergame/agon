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
    tap(lh, eh, if yes { "Let in" } else { "Not now" });
}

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
    must(pair::g.state == net::State.Off && lg.home == 4, "Ana has stopped");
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
    must(sees(lg, "Dunes"), "the world stands in the list");
    pair::g.found.clear();
    net::leave(pair::h, pair::s);
    frames(5);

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
    must(pair::g.state == net::State.Lost && has(pair::g.problem, "Codes over the internet"), "a code is not possible yet");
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
fn net_in() -> i64 { for i in 0..1200 { if pair::g.state == net::State.In { frames(3);  return i; }  frames(1); }  fail("the guest did not get in");  return -1; }
