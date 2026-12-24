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
let SILENT = 3000.0;                    // milliseconds without a packet until the player hears of it: usually 30 to 60 come in a second
let LINE: f32 = 24.0;                   // of a text to read
struct Before { where: u8[..64] = "", world: u8[..48] = "", host: u8[..24] = "" }      // a world of somebody else that this device was in
struct WorldRow { text: u8[..160] = "", where: u8[..64] = "", world: u8[..48] = "", near: bool = false }       // of the list of worlds; near: open in the same network now
struct Sheet {
    before: Before[..8] = [], read: bool = false, went: u8[..64] = "", noted: bool = false,       // newest first, in net/before.txt; went: the address of the world on its way
    top: WorldRow = WorldRow { .. }, touched: bool = false,                     // what stands above the field for an address (no text: no world), and whether a finger was on the page since it opened
    sure: bool = false,                                                         // one more tap undoes everything of this person
    late_since: f64 = -1.0, late_next: f64 = 0.0, late_last: f64 = 0.0, late: bool = false,          // this device is behind the others: since when, when it is said again, how far it was the last time, whether it was said
    silent: i32 = 0,                                                            // how often the player was told that the host is not heard
    typed: u8[..120] = "", begins: u8[..24] = "", person: i64 = -1, drawn: i64 = -9, closes: bool = false, goes: bool = false, waits: bool = false,       // person: whose page is open; drawn: at which `poll` it was drawn last, counted, because on a slow device a picture may take half a second; waits: this device is on its way into a world
    address: u8[..64] = "", looked: f64 = -1.0e9, copied: bool = false,         // the own address, for others to type
    here: u32 = 0, names: u8[..24][16] = [""; 16], counts: bool = false, led: bool = false,      // who was here in the frame before; counts: this has been filled once; led: this device was the host
    copy: u8[..80] = "",                                                        // the name of the copy that is being written
    news: u8[..120] = "", abroad: bool = false, home: bool = false,             // abroad: the open world came from somebody else; home: it is over, the own world can be opened again
}

// ── What the root program asks ──────────────────────────────────────────────────────────

fn to_world(n: Net&) -> bool { let yes = n.sheet.goes;  n.sheet.goes = false;  return yes; }               // ask when `closed` is true: arrived, or gone to somebody. No page should lie in front of the world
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
// A file in worlds/ for a copy of the host's world. Its name comes from somebody else, so only harmless letters stay, and no world of one's own is replaced.
fn copy_here(n: Net&, s: session::Session&) {
    var name: u8[..80] = [];
    for c in trim(n.world) { name.push(if c < 32 || c == 127 || contains("<>:\"/\\|?*", c) { '-' } else { c }); }
    while name.len > 0 && (name[name.len - 1] == '.' || name[name.len - 1] == ' ') { name.pop(); }
    if name.len == 0 { name = "World"; }
    if name[0] == '.' { name[0] = '-'; }
    for word in ["con", "prn", "aux", "nul", "com1", "com2", "com3", "com4", "lpt1", "lpt2", "lpt3"] { var low = name;  to_lower(low);  if low == word { name.push('-'); } }
    var there: u8[>..] = [];
    let many = host::storage_list("worlds", there);
    to_lower(there);                                                        // some systems see no difference between "dunes" and "Dunes"
    var file: u8[>..] = [];
    for k in 1..1000 {
        n.sheet.copy = name;
        if k > 1 { format(n.sheet.copy, " ", k); }
        file.clear();
        format(file, n.sheet.copy, ".agon");
        var low: u8[>..] = [];
        low.append(file);
        to_lower(low);
        var taken = false;
        for line in split(there, '\n') { if line == low[..] { taken = true; } }
        if !taken { break; }
    }
    var path: u8[>..] = [];
    if !host::storage_path(str("worlds/", file), path) || !session::keep_copy(s, path) { n.sheet.copy = ""; }
}
fn mind_the_copy(n: Net&, s: session::Session&) {
    if n.sheet.copy.len == 0 || s.copied == 0 && s.copy_to.len > 0 { return; }
    if s.copied > 0 { tell(n, str("Kept as ", n.sheet.copy, ", under Worlds")); } else { tell(n, "The copy could not be written. Is the disk full?"); }
    n.sheet.copy = "";
    s.copied = 0;
}
// Once per frame, also while no page is open.
fn mind_the_sheet(n: Net&, s: session::Session&) {
    name_me(n, s);
    mind_the_copy(n, s);
    let p .= n.sheet;
    if n.call >= 0 && !n.hosting && n.now - n.looks > 3000.0 { c_close(n.call);  n.call = -1;  n.found.clear(); }
    let shown = n.polls - p.drawn <= 1;                                     // the page was there in the picture before
    if n.state == State.In && s.worlds > 0 { p.abroad = true;  note_before(n, s); }
    if n.state == State.In && !shown { p.waits = false; }                   // the player had closed it before the world was there
    if n.state == State.Lost && p.waits && !shown { p.waits = false;  tell(n, n.problem); }      // the page would have said it
    if p.abroad && s.worlds == 0 && session::role(s) != session::Role.Guest && !n.hosting { p.abroad = false; }      // another world was opened meanwhile
    if p.abroad && (n.state == State.Off || n.state == State.Lost) { p.abroad = false;  p.home = true; }
    if n.hosting && !n.gathering && session::role(s) == session::Role.Host {
        session::introduce(s, n.name);
    }
    who_came(n, s);
    silent_line(n, s);
    late_line(n, s);
}
// Guest: the host is not heard any more. The world stands still then and waits for up to a minute, so the player has to know why. Said after 3 s, and
// again every 15 s with the time that is left.
fn silence_of(n: const Net&, p: const Peer&) -> f64 { return if p.stage == Stage.In { max(n.now - p.heard, 0.0) } else { 0.0 }; }
fn silent_line(n: Net&, s: const session::Session&) {
    let p .= n.sheet;
    if n.hosting || n.state != State.In || s.worlds == 0 { p.silent = 0;  return; }
    let silence = silence_of(n, n.peers[0]);
    if silence < SILENT { if p.silent > 0 { tell(n, "The connection is back"); }  p.silent = 0;  return; }
    let step = 1 + ((silence - SILENT) / 15000.0) as! i32;
    if step <= p.silent { return; }
    p.silent = step;
    p.looked = -1.0e9;
    find_address(n);
    let left = max((KEEP_MS - silence) / 1000.0 + 0.5, 1.0) as! i32;
    tell(n, str(if p.address.len == 0 { "This device is in no network. " } else { "No answer from the host. " }, "Waiting for ", left, " s more"));
}
// Guest: this device needs longer for the world than the others, so what it shows is old. Said when it is more than two seconds, again every five seconds for as long as it lasts, and at the end.
// The first line has to fit into that of a phone (30 letters): a mod's panel may lie over the second one. The note of `app` stays longer than five seconds, so it is there all the time, with a new number each time.
fn late_line(n: Net&, s: const session::Session&) {
    let p .= n.sheet;
    if n.hosting || n.state != State.In || s.worlds == 0 || p.silent > 0 { p.late = false;  p.late_since = -1.0;  return; }
    let far = session::behind(s);
    if far < (if p.late { 1.0 } else { 2.0 }) {
        if p.late { p.late = false;  tell(n, "You have caught up again"); }
        p.late_since = -1.0;
        return;
    }
    if p.late_since < 0.0 { p.late_since = n.now;  p.late_next = n.now + 500.0;  p.late_last = far; }
    if n.now < p.late_next || p.news.len > 0 { return; }
    let slower = n.now - p.late_since > 5000.0 && far > p.late_last - 0.5;       // no better than five seconds ago
    p.late = true;  p.late_next = n.now + 5000.0;  p.late_last = far;
    tell(n, str("You are ", (far + 0.5) as! i32, " s behind the others\n", if slower { "What you see is old. This device is too slow for this world." } else { "What you see is old. This device is catching up." }));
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
// The page with the field for an address. On a phone the keyboard comes up from below and takes up to half of the screen, and nobody tells how high it is or when it is
// there. So there this page stands at the top, always: it does not jump when a finger touches the field. In a phone held upright what the game has to say (`app::tell`) stands above it.
fn flat() -> bool { let screen = host::screen();  return !host::is_pc() && screen.w > screen.h; }       // a phone that lies: above its keyboard is room for a title and a field, no more
fn stand_high(tall: f32, footed: bool) -> core::Rect {
    if host::is_pc() { return if footed { above_foot(tall) } else { stand(tall) }; }
    let all = inner();
    let from: f32 = if flat() { 0.0 } else { 52.0 };
    var r = stand(tall);
    r.y = all.y + from;
    r.h = min(tall, all.h - from - (if footed { ROW } else { 0.0 }));
    return r;
}
// One button below the page, always at the same place under the thumb. Blue is only the next step; the way back and the end of something are quiet. `ui` paints the
// last button of a page blue, or the first one of a card without a title, but never one in a list.
fn above_foot(tall: f32) -> core::Rect { let r = stand(tall + ROW);  return core::Rect { x: r.x, y: r.y, w: r.w, h: r.h - ROW }; }
fn foot(u: ui::Ui&, text: const u8[:], next: bool) -> bool {
    ui::card(u, stand(48.0), "");
    if !next { ui::list(u, "foot", 1, ROW); }
    let tapped = ui::button(u, text);
    ui::card_end(u);
    return tapped;
}
fn inner() -> core::Rect {                                                  // the screen without its edges: 12 points, and what the phone needs itself
    let all = host::screen();
    let edges = host::safe_insets();
    return core::Rect { x: edges.x + 12.0, y: edges.y + 12.0, w: all.w - edges.x - edges.z - 24.0, h: all.h - edges.y - edges.w - 24.0 };
}
fn lines_of(text: const u8[:]) -> f32 { return (text.len / 44 + 1) * LINE; }        // how high a text to read becomes, about
// Something like the codes of other games: six capital letters or digits, maybe with a space in the middle. There is no server that knows any (docs/MULTIPLAYER.md §15).
fn is_code(text: const u8[:]) -> bool {
    var many = 0;
    for c in text {
        if c == ' ' && many == 3 { continue; }
        if !(c >= 'A' && c <= 'Z') && !(c >= '0' && c <= '9') { return false; }
        many += 1;
    }
    return many == 6;
}
// What was typed. The field begins with the first three numbers of the own network ("192.168.1."): alone they mean nothing yet, and a whole address
// or a code that was typed behind them counts alone.
fn whole_address(p: const Sheet&) -> const u8[:] {
    let all = trim(p.typed);
    if p.begins.len == 0 || all.len < p.begins.len || all[..p.begins.len] != p.begins[..] { return all; }
    let rest = trim(all[p.begins.len..]);
    var dots = 0;  var colons = 0;  var letters = 0;
    for c in rest { if c == '.' { dots += 1; }  if c == ':' { colons += 1; }  if c >= 'A' { letters += 1; } }
    return if rest.len == 0 { all[..0] } else if dots > 0 || colons > 1 || letters > 0 { rest } else { all };
}
fn begin_address(n: Net&) {
    let p .= n.sheet;
    find_address(n);
    let old = p.typed.len == 0 || p.typed[..] == p.begins[..];
    p.begins.clear();
    var end = p.address.len;
    while end > 0 && p.address[end - 1] != '.' { end -= 1; }
    if end <= 20 { p.begins = p.address[..end]; }
    if old { empty_address(p); }
}
fn empty_address(p: Sheet&) { p.typed.clear();  for c in p.begins { p.typed.push(c); } }       // only the own network stands there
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
    if new { p.person = -1;  p.copied = false;  p.touched = false;  begin_address(n);  return; }                   // opened just now: the tap that did it must not also press what stands at the same place here
    let sits = session::person(s, session::me(s)) != null;                  // before that the world still waits for something (a piece that was placed meanwhile), and nothing this player does counts
    if n.state == State.In && sits && p.waits { p.waits = false;  p.closes = true;  p.goes = true;  empty_address(p);  return; }     // the world is there: nothing should lie in front of it. Next time it stands under "played before"
    if n.state != State.Off && n.state != State.Lost { p.touched = false; }      // another page: this one begins anew
    match n.state {
        Off => { outside(n, s, u); },
        Lost => { outside(n, s, u); },
        Hosting => { if p.person >= 0 { one_person(n, s, u); } else { as_host(n, s, u); } },
        In => { if p.waits { on_the_way(n, s, u); } else if p.person >= 0 { one_person(n, s, u); } else { as_guest(n, s, u); } },
        AskMods => {},                                                      // `mods` has a page of its own for this, with its own yes and no at the same place
        _ => { on_the_way(n, s, u); },
    }
}
// The rows of that page: the worlds nearby, then what was played before and is not open nearby now.
fn list_worlds(n: Net&, u: ui::Ui&) {
    read_before(n);
    n.rows.clear();
    for &x in n.found {
        var t: u8[>..] = [];                                                    // the verb first: else nobody sees that a tap does something
        format(t, ui::tr(u, "Join"), " ", if x.name.len > 0 { x.name[..] } else { ui::tr(u, "a world") }, "\n");
        if x.host.len > 0 { format(t, x.host, ", "); }
        format(t, x.players, " ", ui::tr(u, "of"), " ", x.most, " ", ui::tr(u, "players"));
        var where: u8[>..] = [];
        put_address(where, x.address);
        n.rows.push(WorldRow { text: t[..min(t.len, 160)], where: where[..min(where.len, 64)], world: x.name, near: true });
    }
    var old = 0;
    for &x in n.sheet.before {
        if is_found(n, x) || old >= 4 { continue; }
        old += 1;
        var t: u8[>..] = [];
        format(t, ui::tr(u, "Join"), " ", if x.world.len > 0 { x.world[..] } else { x.where[..] }, "\n");
        if x.host.len > 0 { format(t, x.host, ", "); }
        format(t, ui::tr(u, "played before"));
        n.rows.push(WorldRow { text: t[..min(t.len, 160)], where: x.where, world: x.world });
    }
}
// `ui` knows a field by how many widgets stand above it. A world that came or went there while somebody typed an address took the keyboard away, and what was typed
// went nowhere. So from the first touch on, what stands above the field stays, and a world that comes nearby later stands below it.
fn keep_top(n: Net&) {
    let top = n.sheet.top;
    if top.text.len == 0 { return; }
    var rest: WorldRow[>..] = [];
    var now = top;                                                              // it may have gone meanwhile: then a tap on it says that nobody answers
    for i in 0..n.rows.len {
        let x = n.rows[i];
        if x.near == top.near && x.where[..] == top.where[..] && x.world[..] == top.world[..] { now = x; } else { rest.push(x); }
    }
    n.rows.clear();
    n.rows.push(now);
    n.rows.append(rest);
}
// Nobody is here yet: open this world, or go into another one.
fn outside(n: Net&, s: session::Session&, u: ui::Ui&) {
    let p .= n.sheet;
    p.waits = false;
    look_around(n);
    let wrong = n.state == State.Lost && n.problem.len > 0;
    let can = s.ready && session::role(s) != session::Role.Guest;
    var held = false;
    for i: i32 in 0..16 { if ui::taken(u, i) { held = true; } }
    if !held || n.rows.len == 0 { list_worlds(n, u); }                       // under a finger nothing moves: else a world that comes nearby takes the place of the one somebody taps
    // The first world nearby stands alone above the others, in the colour of the next step. What is typed comes before it, and without both it is the own world.
    if held { p.touched = true; }
    if p.touched { keep_top(n); } else { p.top = if n.rows.len > 0 && n.rows[0].near { n.rows[0] } else { WorldRow { .. } }; }
    let one: i64 = if p.top.text.len > 0 { 1 } else { 0 };
    let more = n.rows.len - one;
    let typed = whole_address(p);
    let none = ui::tr(u, "Looking for open worlds in the same Wi-Fi. They show up here by themselves.");
    let tall = TITLE + (if wrong { lines_of(n.problem) + 4.0 } else { 0.0 }) + (if one > 0 { ROW } else { lines_of(none) + 4.0 }) + FIELD + (if typed.len > 0 && !flat() { ROW } else { 0.0 }) + more * ROW + END;
    let page = stand_high(tall, can);
    let stays = ui::card(u, page, ui::tr(u, "Play together"));
    if wrong { ui::label(u, ui::tr(u, n.problem)); }
    var go: i64 = -1;
    if one == 0 { ui::label(u, none); } else if ui::button(u, n.rows[0].text) { go = 0; }
    ui::field(u, ui::tr(u, "Address of another world"), p.typed);
    var where: u8[>..] = [];
    if typed.len > 0 && !flat() && ui::button(u, ui::tr(u, "Join this address")) { where.append(typed); }
    if more > 0 {
        let first, last = ui::list(u, "nearby", more as! i32, ROW);
        for i in first..last + 1 { if i < more && ui::button(u, n.rows[one + i].text) { go = one + i; } }
    }
    ui::card_end(u);
    if typed.len > 0 && flat() {                                                // below the field the keyboard would cover it
        let wide = min(page.x - 8.0 - inner().x, 200.0);
        ui::card(u, core::Rect { x: page.x - 8.0 - wide, y: page.y, w: wide, h: 48.0 }, "");
        if ui::button(u, ui::tr(u, "Join this address")) { where.append(typed); }
        ui::card_end(u);
    }
    let opens = can && foot(u, ui::tr(u, "Open this world to others"), one == 0 && typed.len == 0);
    if !stays { p.closes = true;  return; }
    var called: u8[..48] = "";
    if go >= 0 { where.clear();  where.append(n.rows[go].where);  called = n.rows[go].world; }
    if where.len > 0 {
        if is_code(where) { say(n, "Agon has no codes. Type the address that the host reads on its own page.");  n.state = State.Lost;  return; }
        n.world = called;                                                   // the title while it is on its way; the host says it again
        p.went = where[..min(where.len, 64)];
        p.noted = false;
        p.waits = join(n, where);
        return;
    }
    if opens { share(n, s); }
}
// Worlds of others that this device was in. The newest first, one line each: address, world, host.
fn read_before(n: Net&) {
    let p .= n.sheet;
    if p.read { return; }
    p.read = true;
    var bytes: u8[>..] = [];
    if !host::storage_read("net/before.txt", bytes) { return; }
    for line in split(bytes, '\n') {
        let where, rest, a = split_once(line, '\t');
        let world, host, b = split_once(rest, '\t');
        if a && b && where.len > 0 && where.len <= 64 && p.before.len < 8 { p.before.push(Before { where: where, world: world[..min(world.len, 48)], host: session::fitted_name(host) }); }
    }
}
fn note_before(n: Net&, s: const session::Session&) {                      // the world is there: it goes to the front
    let p .= n.sheet;
    if p.noted || p.went.len == 0 { return; }
    p.noted = true;
    read_before(n);
    var x = Before { where: p.went, world: n.world, .. };
    let leads = session::person(s, s.host);
    if leads != null { x.host = leads.name; }
    for &c in x.world { if c < 32 { c = '-'; } }                            // no line and no tab may come from outside
    for &c in x.host { if c < 32 { c = '-'; } }
    var all: Before[..8] = [x];
    for &y in p.before { if all.len < 8 && y.where[..] != x.where[..] && !(y.world[..] == x.world[..] && y.host[..] == x.host[..]) { all.push(y); } }
    p.before = all;
    var out: u8[>..] = [];
    for &y in all { format(out, y.where, "\t", y.world, "\t", y.host, "\n"); }
    host::storage_write_later("net/before.txt", out);
}
fn is_found(n: const Net&, x: const Before&) -> bool {
    for &f in n.found { var t: u8[>..] = [];  put_address(t, f.address);  if t[..] == x.where[..] || f.name[..] == x.world[..] && f.host[..] == x.host[..] { return true; } }
    return false;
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
        In => { format(t, ui::tr(u, "Almost there. The newest pieces are still coming.")); },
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
    let before = max(asks.len * 2 - 1, 0);                                  // the first question has its yes above the list
    let me = session::person(s, session::me(s));
    var owner = false;
    if me != null { owner = me.right == session::Right.Owner; }
    let fixed = if owner { 6 } else { 4 };                                  // only the owner decides whether the world goes on without it, and who may keep it
    let out = blocked(s);
    let rows = before + fixed + people.len + (if out > 0 { 1 } else { 0 });
    if !ui::card(u, above_foot(TITLE + (rows + (if asks.len > 0 { 1 } else { 0 })) * ROW + END), ui::tr(u, "Playing together")) { p.closes = true; }
    var yes: i32 = -1;  var no: i32 = -1;
    if asks.len > 0 { var t: u8[>..] = [];  let_in(u, asks[0], t);  if ui::button(u, t) { yes = asks[0].peer; } }
    let first, last = ui::list(u, "together", rows as! i32, ROW);
    for i in first..last + 1 {
        var t: u8[>..] = [];
        if i < before {
            let x .= asks[(i + 1) / 2];
            if i % 2 == 1 { let_in(u, x, t);  if ui::button(u, t) { yes = x.peer; } } else if ui::button(u, ui::tr(u, "Not now")) { no = x.peer; }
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
        } else if k == 5 && owner {
            let copies, there = session::rule_number(s, "copies");
            var on = session::rule(s, "copies") > 0.0;
            if ui::toggle(u, ui::tr(u, "Others may keep a copy"), on) && there { session::submit(s, session::Command.Rule { rule: copies, value: if on { 1.0 } else { 0.0 } }); }
        } else if k - fixed < people.len {
            let x .= people[k - fixed];
            describe(n, s, u, x, t);
            if ui::button(u, t) && x.who.slot != session::me(s).slot { p.person = x.who.slot;  p.sure = false; }
        } else if out > 0 {
            format(t, ui::tr(u, "Blocked devices:"), " ", out, "\n", ui::tr(u, "Tap to let them ask again"));
            if ui::button(u, t) { session::keep(s, "net:blocked", ""); }
        }
    }
    ui::card_end(u);
    let stop = foot(u, ui::tr(u, "Stop sharing"), false);
    if yes >= 0 { answer(n, yes, true); }
    if no >= 0 { answer(n, no, false); }
    if stop { leave(n, s); }
}
fn how_far(n: const Net&, u: const ui::Ui&, p: const Peer&, out: u8[>..]&) {
    let silence = silence_of(n, p);
    if silence < SILENT { format(out, p.rtt as! i32, " ms"); } else { format(out, ui::tr(u, "no answer for"), " ", (silence / 1000.0) as! i32, " s"); }
}
fn let_in(u: const ui::Ui&, x: const Question&, out: u8[>..]&) {
    format(out, ui::tr(u, "Let in"), " ", if x.name.len > 0 { x.name[..] } else { ui::tr(u, "Somebody") }, "\n", ui::tr(u, "Both screens show"), " ", number_of(x.picture));
}
fn describe(n: const Net&, s: const session::Session&, u: const ui::Ui&, x: const session::Person&, out: u8[>..]&) {      // "Ana", and below it "builds, 12 ms"
    format(out, shown_name(x), "\n", if x.hosting { ui::tr(u, "host") } else { ui::tr(u, role_word(x.right)) });
    if x.hosting && x.right != session::Right.Owner { format(out, ", ", ui::tr(u, role_word(x.right))); }
    if x.who.slot == session::me(s).slot { format(out, ", ", ui::tr(u, "you"));  let far = session::behind(s);  if far >= 1.0 { format(out, ", ", (far + 0.5) as! i32, " ", ui::tr(u, "s behind")); } }
    for &p in n.peers { if n.hosting && p.stage != Stage.Free && p.who.slot == x.who.slot { format(out, ", ");  how_far(n, u, p, out); } }
    if !n.hosting && x.hosting { format(out, ", ");  how_far(n, u, n.peers[0], out); }
}
fn one_person(n: Net&, s: session::Session&, u: ui::Ui&) {                  // a name was tapped, by the host or by a guest
    let p .= n.sheet;
    let who = core::PlayerId { slot: p.person as! u8 };
    let x = session::person(s, who);
    if !x { p.person = -1;  return; }                                       // left meanwhile
    let owner = x.right == session::Right.Owner;
    let gives = n.hosting && session::rule(s, "goes_on") > 0.0 && n.family[who.slot & 15].can;
    let sets = session::has(s, session::me(s), session::PEOPLE) && !owner;  // also the owner of the world while somebody else leads it
    let i_am = session::person(s, session::me(s));
    var mine = false;                                                       // only the owner of the world does the two hard things
    if i_am != null { mine = i_am.right == session::Right.Owner && !owner; }
    var deeds = 0;
    for &e in session::history(s, who) { if !e.undone { deeds += 1; } }
    let undoes = mine && deeds > 0;
    var rows: i32[..8] = [];                                                // 1 the right, 2 let lead, 4 undo everything, 3 send away, 5 block
    let visits = session::may_visit(s, who);
    if sets { rows.push(1); }
    if gives { rows.push(2); }
    if undoes { rows.push(4); }
    if n.hosting && !owner { rows.push(3); }
    if n.hosting && mine { rows.push(5); }
    if !ui::card(u, above_foot(TITLE + (if owner { 40.0 } else { 0.0 }) + (if visits { ROW } else { 0.0 }) + rows.len * ROW + END), shown_name(x)) { p.person = -1; }
    if owner { ui::label(u, ui::tr(u, "This is the owner of the world.")); }
    var step = 0;
    if visits && ui::button(u, str(ui::tr(u, "Go to"), " ", shown_name(x))) { step = 6; }
    let first, last = ui::list(u, "person", rows.len as! i32, ROW);
    for i in first..last + 1 {
        if i >= rows.len { continue; }
        var t: u8[>..] = [];
        match rows[i] {
            1 => { format(t, ui::tr(u, match x.right { Player => "May play", Watcher => "May watch", _ => "May build" }), "\n", ui::tr(u, "Tap to change")); },
            2 => { format(t, ui::tr(u, "Let lead"), " ", shown_name(x), "\n", ui::tr(u, "The world goes on there. You stay in it.")); },
            3 => { format(t, ui::tr(u, "Send away")); },
            4 => {
                if p.sure { format(t, ui::tr(u, "Really undo everything?"), "\n", ui::tr(u, "Tap again to do it")); }
                else { format(t, ui::tr(u, "Undo everything by"), " ", shown_name(x), "\n", ui::tr(u, "Actions:"), " ", deeds); }
            },
            _ => { format(t, ui::tr(u, "Block for this world"), "\n", ui::tr(u, "Sent away, and may not come back")); },
        }
        if ui::button(u, t) { step = rows[i]; }
    }
    ui::card_end(u);
    if foot(u, ui::tr(u, "Back"), false) { p.person = -1; }
    if step == 1 { session::submit(s, session::Command.SetRight { who: who, right: next_right(x.right) }); }
    if step == 2 { p.person = -1;  give(n, s, who); }
    if step == 3 { p.person = -1;  remove(n, who, false); }
    if step == 4 && !p.sure { p.sure = true; }
    else if step == 4 { p.sure = false;  session::submit(s, session::Command.Undo { whose: who, entry: 0 }); }
    if step == 5 { p.person = -1;  shut_out(n, s, who); }
    if step == 6 && session::visit(s, who) { p.person = -1;  p.closes = true;  p.goes = true; }
}
fn as_guest(n: Net&, s: session::Session&, u: ui::Ui&) {
    let p .= n.sheet;
    let people = session::people(s);
    let keeps = session::rule(s, "copies") > 0.0;
    if !ui::card(u, above_foot(TITLE + (people.len + (if keeps { 1 } else { 0 })) * ROW + END), if n.world.len > 0 { n.world[..] } else { ui::tr(u, "Playing together") }) { p.closes = true; }
    var keep = false;
    let first, last = ui::list(u, "with", (people.len + (if keeps { 1 } else { 0 })) as! i32, ROW);
    for i in first..last + 1 {
        if i >= people.len {
            if keeps && i == people.len && ui::button(u, str(ui::tr(u, "Keep a copy"), "\n", ui::tr(u, "It is a world of your own then"))) { keep = true; }
            continue;
        }
        var t: u8[>..] = [];
        describe(n, s, u, people[i], t);
        if ui::button(u, t) && people[i].who.slot != session::me(s).slot { p.person = people[i].who.slot;  p.sure = false; }
    }
    ui::card_end(u);
    let stop = foot(u, ui::tr(u, "Leave"), false);
    if keep { copy_here(n, s); }
    if stop { leave(n, s); }
}

// ── At the door ─────────────────────────────────────────────────────────────────────────

// In every frame, also while no page is open: somebody wants to come in, and the host wants to be asked. The page itself shows it, too.
fn asked(n: Net&, asks: Question[>..]&) -> bool {                               // the question has to stand there now
    if !n.hosting || (n.sheet.drawn == n.polls && n.sheet.person < 0) { return false; }
    questions(n, asks);
    return asks.len > 0;
}
fn door_place() -> core::Rect {
    let all = inner();
    let w = min(360.0, all.w);
    return core::Rect { x: all.x + (all.w - w) * 0.5, y: all.y, w: w, h: TITLE + LINE + 4.0 + 2.0 * ROW + END };
}
// What is left of a part of the screen beside the question: the root program gives it to the panels of mods. They came over it, and a tap on Let in pressed the button of a mod.
fn beside_door(n: Net&, free: core::Rect) -> core::Rect {
    var asks: Question[>..] = [];
    if !asked(n, asks) { return free; }
    let d = door_place();
    let low = free.y + free.h;
    let below = max(free.y, d.y + d.h + 8.0);
    let left = min(free.x + free.w, d.x - 8.0);
    if left - free.x >= 280.0 { return core::Rect { x: free.x, y: free.y, w: left - free.x, h: free.h }; }       // a panel is 260 points wide and begins at the left: it can stay where it is
    return core::Rect { x: free.x, y: below, w: free.w, h: max(low - below, 0.0) };
}
fn door(n: Net&, s: session::Session&, u: ui::Ui&) {
    var asks: Question[>..] = [];
    if !asked(n, asks) { return; }
    let x .= asks[0];
    var title: u8[>..] = [];
    format(title, if x.name.len > 0 { x.name[..] } else { ui::tr(u, "Somebody") }, " ", ui::tr(u, "wants to join"));
    let open = ui::card(u, door_place(), title);
    var t: u8[>..] = [];
    format(t, ui::tr(u, "Both screens show"), " ", number_of(x.picture));
    ui::label(u, t);
    ui::list(u, "door", 1, ROW);
    let no = ui::button(u, ui::tr(u, "Not now"));
    let yes = ui::button(u, ui::tr(u, "Let in"));
    ui::card_end(u);
    if yes { answer(n, x.peer, true); } else if no || !open { answer(n, x.peer, false); }
}
