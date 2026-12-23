// src/net/sheets.goose (WS8): the page Play together, which is also the page Join, and the small card at the door. What the player sees:
// docs/MULTIPLAYER.md §14. Plan: docs/plans/ws8-sheets.md. Drawn with the widgets of `ui`, like the pages of src/app/pages.goose.
//
// The texts here are English and at the same time the keys for `ui::tr`. Each line of a list is one widget, so everything that can become many lies in the list.
import std;
import core;
import host;
import session;
import ui;
namespace net;

let ROW: f32 = 56.0;                    // a button with the space below it
let TITLE: f32 = 56.0;
let FIELD: f32 = 70.0;
let END: f32 = 8.0;                     // below the last button
let LINE: f32 = 24.0;                   // of a text to read
struct Sheet {
    typed: u8[..120] = "", person: i64 = -1, drawn: i64 = -9, closes: bool = false, waits: bool = false,       // person: whose page is open; drawn: at which `poll` it was drawn last, counted, because on a slow device a picture may take half a second; waits: this device is on its way into a world
    address: u8[..64] = "", looked: f64 = -1.0e9, copied: bool = false,         // the own address, for others to type
    here: u32 = 0, names: u8[..24][16] = [""; 16], counts: bool = false, led: bool = false,      // who was here in the frame before; counts: this has been filled once; led: this device was the host
    news: u8[..120] = "", abroad: bool = false, home: bool = false,             // abroad: the open world came from somebody else; home: it is over, the own world can be opened again
}

// ── What the root program asks ──────────────────────────────────────────────────────────

fn closed(n: Net&) -> bool { let yes = n.sheet.closes;  n.sheet.closes = false;  return yes; }             // true once: the player is done with the page
fn home(n: Net&) -> bool { let yes = n.sheet.home;  n.sheet.home = false;  return yes; }                   // true once: the world of somebody else is over, open the own one again
fn news(n: Net&, out: u8[>..]&) -> bool {                                                                  // a short line for the top of the screen
    if n.sheet.news.len == 0 { return false; }
    out.append(n.sheet.news);
    n.sheet.news = "";
    return true;
}
fn tell(n: Net&, text: const u8[:]) { n.sheet.news = text[..min(text.len, 120)]; }

// ── The own name and that of the world ──────────────────────────────────────────────────

// The name of the player from the settings; without one that of the device. What a test or a tool has set stays.
fn name_me(n: Net&, s: const session::Session&) {
    if s.profile.name.len > 0 { n.name = s.profile.name;  return; }
    if n.name.len > 0 || n.by_hand { return; }
    var t: u8[>..] = [];
    host::device_name(t);
    n.name = session::fitted_name(trim(t));
    if n.name.len == 0 { n.name = "Player"; }
}
fn name_world(n: Net&, s: const session::Session&) {                        // worlds/Dunes.agon is Dunes
    if s.file.len == 0 { return; }
    var from = 0;
    for c, i in s.file { if c == '/' || c == '\\' { from = i + 1; } }
    var name = s.file[from..];
    if name.ends_with(".agon") { name = name[..name.len - 5]; }
    n.world.clear();
    for c in name { if n.world.len < 48 { n.world.push(c); } }
    while n.world.len == 48 && n.world[47] >= 0x80 { n.world.pop(); }       // never half a letter
}
// Once per frame, also while no page is open.
fn mind_the_sheet(n: Net&, s: session::Session&) {
    name_me(n, s);
    let p .= n.sheet;
    if n.call >= 0 && !n.hosting && n.now - n.looks > 3000.0 { c_close(n.call);  n.call = -1;  n.found.clear(); }
    let shown = n.polls - p.drawn <= 1;                                     // the page was there in the picture before
    if n.state == State.In && s.worlds > 0 { p.abroad = true; }
    if n.state == State.In && !shown { p.waits = false; }                   // the player had closed it before the world was there
    if n.state == State.Lost && p.waits && !shown { p.waits = false;  tell(n, n.problem); }      // the page would have said it
    if p.abroad && s.worlds == 0 && session::role(s) != session::Role.Guest && !n.hosting { p.abroad = false; }      // another world was opened meanwhile
    if p.abroad && (n.state == State.Off || n.state == State.Lost) { p.abroad = false;  p.home = true; }
    if n.hosting && !n.gathering && session::role(s) == session::Role.Host {
        session::introduce(s, n.name);
    }
    who_came(n, s);
}
fn who_came(n: Net&, s: const session::Session&) {                          // "Ana is here now", "Ana has left"
    let p .= n.sheet;
    if n.state != State.Hosting && n.state != State.In {
        if n.state == State.Lost && p.counts && n.problem.len > 0 { tell(n, n.problem); }
        if n.state == State.Off || n.state == State.Lost { p.counts = false; }
        return;
    }
    var here: u32 = 0;
    for &x in session::people(s) {
        if x.who.slot > 15 { continue; }
        here = here | (1 as u32) << x.who.slot;
        if p.counts && (p.here >> x.who.slot) & 1 == 0 && x.who.slot != session::me(s).slot { tell(n, str(shown_name(x), " is here now")); }
    }
    for k in 0..16 { if p.counts && k != session::me(s).slot && (p.here >> k as! u32) & 1 != 0 && (here >> k as! u32) & 1 == 0 { tell(n, str(p.names[k], " has left")); } }
    if n.hosting && p.counts && !p.led { tell(n, "You lead this world now"); }
    p.led = n.hosting;
    p.here = here;
    for &x in session::people(s) { if x.who.slot < 16 { let name = shown_name(x);  p.names[x.who.slot] = name[..min(name.len, 24)]; } }
    p.counts = true;
}

// ── Helpers ─────────────────────────────────────────────────────────────────────────────

fn shown_name(x: const session::Person&) -> const u8[:] { return if x.name.len > 0 { x.name[..] } else if x.hosting { "Host" } else { "Player" }; }
fn role_word(r: session::Right) -> const u8[:] { return match r { Owner => "owner", Builder => "builds", Player => "plays", Watcher => "watches" }; }
fn next_right(r: session::Right) -> session::Right { return match r { Builder => session::Right.Player, Player => session::Right.Watcher, _ => session::Right.Builder }; }
fn number_of(picture: u32) -> u8[..12] {                                    // 719979 → "719 979"
    var t: u8[..12] = [];
    format_uint(t, picture % 1000000, 10, 6, '0');
    var out: u8[..12] = [];
    for c, i in t { if i == 3 { out.push(' '); }  out.push(c); }
    return out;
}
// Where the page stands, as in src/app/pages.goose: at the right edge of a wide window, else at the bottom.
fn stand(tall: f32) -> core::Rect {
    let all = inner();
    let screen = host::screen();
    let wide = screen.w > screen.h;
    let w = min(if wide { 420.0 } else { 560.0 }, all.w);
    let h = min(tall, if wide { all.h } else { max(all.h * 0.78, 300.0) });
    return core::Rect { x: if wide { all.x + all.w - w } else { all.x + (all.w - w) * 0.5 }, y: all.y + all.h - h, w: w, h: h };
}
fn inner() -> core::Rect {                                                  // the screen without its edges: 12 points, and what the phone needs itself
    let all = host::screen();
    let edges = host::safe_insets();
    return core::Rect { x: edges.x + 12.0, y: edges.y + 12.0, w: all.w - edges.x - edges.z - 24.0, h: all.h - edges.y - edges.w - 24.0 };
}
fn lines_of(text: const u8[:]) -> f32 { return (text.len / 44 + 1) * LINE; }        // how high a text to read becomes, about
// A code of the meeting server: six capital letters or digits, maybe with a space in the middle.
fn is_code(text: const u8[:]) -> bool {
    var many = 0;
    for c in text {
        if c == ' ' && many == 3 { continue; }
        if !(c >= 'A' && c <= 'Z') && !(c >= '0' && c <= '9') { return false; }
        many += 1;
    }
    return many == 6;
}
fn write_address(a: const Address&, out: u8[>..]&) {                        // 192.168.1.20:41720 → "192.168.1.20"; another port is written behind it
    put_address(out, a);
    var usual: u8[>..] = [];
    format(usual, ":", PORT);
    if out.len > usual.len && out[out.len - usual.len..] == usual[..] { out.resize(out.len - usual.len); }
}
fn find_address(n: Net&) {                                                  // the one that somebody in the same network can type: a private one first
    let p .= n.sheet;
    if n.now - p.looked < 3000.0 { return; }
    p.looked = n.now;
    var all: Address[>..] = [];
    c_own_addresses(all);
    var best = -1;  var good = 0;
    for &a, i in all {
        if a.ip[10] != 255 || a.ip[11] != 255 || a.ip[12] == 127 || (a.ip[12] == 169 && a.ip[13] == 254) { continue; }
        let near = if a.ip[12] == 192 && a.ip[13] == 168 { 3 } else if a.ip[12] == 10 || (a.ip[12] == 172 && a.ip[13] >> 4 == 1) { 2 } else { 1 };
        if near > good { good = near;  best = i; }
    }
    p.address.clear();
    if best < 0 { return; }
    var a = all[best];
    a.port = port(n) as! u16;
    var t: u8[>..] = [];
    write_address(a, t);
    p.address = t[..min(t.len, 64)];
}

// ── The page ────────────────────────────────────────────────────────────────────────────

fn frame(n: Net&, s: session::Session&, u: ui::Ui&) {                       // while the root program shows the page Together
    let p .= n.sheet;
    let new = n.polls - p.drawn > 1;                                       // it was not there in the picture before
    p.drawn = n.polls;
    if new { p.person = -1;  p.copied = false;  return; }                   // opened just now: the tap that did it must not also press what stands at the same place here
    if n.state == State.In && p.waits { p.waits = false;  p.closes = true;  return; }     // the world is there: nothing should lie in front of it
    match n.state {
        Off => { outside(n, s, u); },
        Lost => { outside(n, s, u); },
        Hosting => { if p.person >= 0 { one_person(n, s, u); } else { as_host(n, s, u); } },
        In => { as_guest(n, s, u); },
        AskMods => {},                                                      // `mods` has a page of its own for this, with its own yes and no at the same place
        _ => { on_the_way(n, s, u); },
    }
}
// Nobody is here yet: open this world, or go into another one.
fn outside(n: Net&, s: session::Session&, u: ui::Ui&) {
    let p .= n.sheet;
    p.waits = false;
    look_around(n);
    let wrong = n.state == State.Lost && n.problem.len > 0;
    let can = s.ready && session::role(s) != session::Role.Guest;
    let tall = TITLE + (if wrong { lines_of(n.problem) + 4.0 } else { 0.0 }) + max(n.found.len, 1) * ROW + FIELD + (if p.typed.len > 0 { ROW } else { 0.0 }) + (if can { ROW } else { 0.0 }) + END;
    if !ui::card(u, stand(tall), ui::tr(u, "Play together")) { p.closes = true;  return; }
    if wrong { ui::label(u, ui::tr(u, n.problem)); }
    var go = -1;
    let first, last = ui::list(u, "nearby", max(n.found.len, 1) as! i32, ROW);
    for i in first..last + 1 {
        if i >= n.found.len { ui::label(u, ui::tr(u, "No world nearby is open yet."));  continue; }
        let x .= n.found[i];
        var t: u8[>..] = [];
        format(t, if x.name.len > 0 { x.name[..] } else { ui::tr(u, "A world") }, "\n");
        if x.host.len > 0 { format(t, x.host, ", "); }
        format(t, x.players, " ", ui::tr(u, "of"), " ", x.most, " ", ui::tr(u, "players"));
        if ui::button(u, t) { go = i; }
    }
    ui::field(u, ui::tr(u, "Address"), p.typed);
    var where: u8[>..] = [];
    if p.typed.len > 0 && ui::button(u, ui::tr(u, "Join this address")) { where.append(trim(p.typed)); }
    let opens = can && ui::button(u, ui::tr(u, "Open this world"));
    ui::card_end(u);
    var called: u8[..48] = "";
    if go >= 0 && go < n.found.len { put_address(where, n.found[go].address);  called = n.found[go].name; }
    if where.len > 0 {
        if is_code(where) { say(n, "Codes over the internet are not available yet. Use the same Wi-Fi, a hotspot or an address.");  n.state = State.Lost;  return; }
        n.world = called;                                                   // the title while it is on its way; the host says it again
        p.waits = join(n, where);
        return;
    }
    if opens { share(n, s); }
}
fn share(n: Net&, s: session::Session&) -> bool {                           // the button Open this world, with what the settings say
    n.ask = s.profile.ask;
    n.right = session::Right.Builder;
    if host_open(n, s, true) { return true; }
    n.state = State.Lost;
    return false;
}
// This device looks for a world, waits for the host's yes, or gets the world.
fn on_the_way(n: Net&, s: session::Session&, u: ui::Ui&) {
    let p .= n.sheet;
    var t: u8[>..] = [];
    match n.state {
        Looking => { format(t, ui::tr(u, "Looking for the world")); },
        Joining => {
            if n.host_slot >= 0 && s.worlds > 0 { format(t, ui::tr(u, "The host is away. Looking for who goes on.")); }
            else { format(t, ui::tr(u, "Waiting for the host to say yes. Both screens show"), " ", number_of(n.peers[0].picture)); }
        },
        _ => { format(t, ui::tr(u, "Loading the world"), ", ", (session::arriving(s) * 100.0) as! i32, " %"); },
    }
    let open = ui::card(u, stand(TITLE + lines_of(t) + 4.0 + ROW + END), if n.world.len > 0 { n.world[..] } else { ui::tr(u, "Join") });
    ui::label(u, t);
    let stop = ui::button(u, ui::tr(u, "Cancel"));
    ui::card_end(u);
    if !open { p.closes = true; }
    if stop { p.waits = false;  leave(n, s); }
}
fn as_host(n: Net&, s: session::Session&, u: ui::Ui&) {
    let p .= n.sheet;
    find_address(n);
    var asks: Question[>..] = [];
    questions(n, asks);
    let people = session::people(s);
    let before = asks.len * 2;
    let me = session::person(s, session::me(s));
    var owner = false;
    if me != null { owner = me.right == session::Right.Owner; }
    let fixed = if owner { 5 } else { 4 };                                  // only the owner decides whether the world goes on without it
    let rows = before + fixed + people.len;
    if !ui::card(u, stand(TITLE + rows * ROW + ROW + END), ui::tr(u, "Playing together")) { p.closes = true; }
    var yes: i32 = -1;  var no: i32 = -1;
    let first, last = ui::list(u, "together", rows as! i32, ROW);
    for i in first..last + 1 {
        var t: u8[>..] = [];
        if i < before {
            let x .= asks[i / 2];
            if i % 2 == 0 {
                format(t, ui::tr(u, "Let in"), " ", if x.name.len > 0 { x.name[..] } else { ui::tr(u, "Somebody") }, "\n", ui::tr(u, "Both screens show"), " ", number_of(x.picture));
                if ui::button(u, t) { yes = x.peer; }
            } else if ui::button(u, ui::tr(u, "Not now")) { no = x.peer; }
            continue;
        }
        let k = i - before;
        if k == 0 {
            if p.address.len == 0 { ui::label(u, ui::tr(u, "This device is in no network."));  continue; }
            format(t, ui::tr(u, "Address"), " ", p.address, "\n", ui::tr(u, if p.copied { "Copied" } else { "Tap to copy" }));
            if ui::button(u, t) { host::clipboard_set(p.address);  p.copied = true; }
        } else if k == 1 { ui::toggle(u, ui::tr(u, "People nearby can see this world"), n.nearby); }
        else if k == 2 { ui::toggle(u, ui::tr(u, "Ask me before someone joins"), n.ask); }
        else if k == 3 {
            format(t, ui::tr(u, match n.right { Player => "New people may play", Watcher => "New people may watch", _ => "New people may build" }), "\n", ui::tr(u, "Tap to change"));
            if ui::button(u, t) { n.right = next_right(n.right); }
        } else if k == 4 && owner {
            let goes, there = session::rule_number(s, "goes_on");
            var on = session::rule(s, "goes_on") > 0.0;
            if ui::toggle(u, ui::tr(u, "Others may continue without me"), on) && there { session::submit(s, session::Command.Rule { rule: goes, value: if on { 1.0 } else { 0.0 } }); }
        } else if k - fixed < people.len {
            let x .= people[k - fixed];
            describe(n, s, u, x, t);
            if ui::button(u, t) && x.who.slot != session::me(s).slot { p.person = x.who.slot; }
        }
    }
    let stop = ui::button(u, ui::tr(u, "Stop sharing"));
    ui::card_end(u);
    if yes >= 0 { answer(n, yes, true); }
    if no >= 0 { answer(n, no, false); }
    if stop { leave(n, s); }
}
fn describe(n: const Net&, s: const session::Session&, u: const ui::Ui&, x: const session::Person&, out: u8[>..]&) {      // "Ana", and below it "builds, 12 ms"
    format(out, shown_name(x), "\n", if x.hosting { ui::tr(u, "host") } else { ui::tr(u, role_word(x.right)) });
    if x.hosting && x.right != session::Right.Owner { format(out, ", ", ui::tr(u, role_word(x.right))); }
    if x.who.slot == session::me(s).slot { format(out, ", ", ui::tr(u, "you")); }
    for &p in n.peers { if n.hosting && p.stage != Stage.Free && p.who.slot == x.who.slot { format(out, ", ", p.rtt as! i32, " ms"); } }
    if !n.hosting && x.hosting { format(out, ", ", n.peers[0].rtt as! i32, " ms"); }
}
fn one_person(n: Net&, s: session::Session&, u: ui::Ui&) {                  // the host has tapped a name
    let p .= n.sheet;
    let who = core::PlayerId { slot: p.person as! u8 };
    let x = session::person(s, who);
    if !x { p.person = -1;  return; }                                       // left meanwhile
    let owner = x.right == session::Right.Owner;
    let gives = session::rule(s, "goes_on") > 0.0 && n.family[who.slot & 15].can;
    var t: u8[>..] = [];
    if !ui::card(u, stand(TITLE + (if owner { 40.0 } else { 2.0 * ROW }) + (if gives { ROW } else { 0.0 }) + ROW + END + 8.0), shown_name(x)) { p.person = -1; }
    var step = 0;
    if owner { ui::label(u, ui::tr(u, "This is the owner of the world.")); }
    else {
        format(t, ui::tr(u, match x.right { Player => "May play", Watcher => "May watch", _ => "May build" }), "\n", ui::tr(u, "Tap to change"));
        if ui::button(u, t) { step = 1; }
    }
    if gives {
        t.clear();
        format(t, ui::tr(u, "Let lead"), " ", shown_name(x), "\n", ui::tr(u, "The world goes on there. You stay in it."));
        if ui::button(u, t) { step = 2; }
    }
    if !owner && ui::button(u, ui::tr(u, "Send away")) { step = 3; }
    if ui::button(u, ui::tr(u, "Back")) { p.person = -1; }
    ui::card_end(u);
    if step == 1 { session::submit(s, session::Command.SetRight { who: who, right: next_right(x.right) }); }
    if step == 2 { p.person = -1;  give(n, s, who); }
    if step == 3 { p.person = -1;  remove(n, who, false); }
}
fn as_guest(n: Net&, s: session::Session&, u: ui::Ui&) {
    let p .= n.sheet;
    let people = session::people(s);
    if !ui::card(u, stand(TITLE + people.len * ROW + ROW + END), if n.world.len > 0 { n.world[..] } else { ui::tr(u, "Playing together") }) { p.closes = true; }
    let first, last = ui::list(u, "with", people.len as! i32, ROW);
    for i in first..last + 1 {
        if i >= people.len { continue; }
        var t: u8[>..] = [];
        describe(n, s, u, people[i], t);
        ui::button(u, t);
    }
    let stop = ui::button(u, ui::tr(u, "Leave"));
    ui::card_end(u);
    if stop { leave(n, s); }
}

// ── At the door ─────────────────────────────────────────────────────────────────────────

// In every frame, also while no page is open: somebody wants to come in, and the host wants to be asked. The page itself shows it, too.
fn door(n: Net&, s: session::Session&, u: ui::Ui&) {
    if !n.hosting || (n.sheet.drawn == n.polls && n.sheet.person < 0) { return; }
    var asks: Question[>..] = [];
    questions(n, asks);
    if asks.len == 0 { return; }
    let x .= asks[0];
    let all = inner();
    let w = min(360.0, all.w);
    var title: u8[>..] = [];
    format(title, if x.name.len > 0 { x.name[..] } else { ui::tr(u, "Somebody") }, " ", ui::tr(u, "wants to join"));
    let open = ui::card(u, core::Rect { x: all.x + (all.w - w) * 0.5, y: all.y, w: w, h: TITLE + LINE + 4.0 + 2.0 * ROW + END }, title);
    var t: u8[>..] = [];
    format(t, ui::tr(u, "Both screens show"), " ", number_of(x.picture));
    ui::label(u, t);
    let no = ui::button(u, ui::tr(u, "Not now"));
    let yes = ui::button(u, ui::tr(u, "Let in"));
    ui::card_end(u);
    if yes { answer(n, x.peer, true); } else if no || !open { answer(n, x.peer, false); }
}
