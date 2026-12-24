// src/net/net.goose (WS8): playing together: opening a world to others, finding and joining one, packets in, packets out.
// Contract: docs/ARCHITECTURE.md §10.11. How it works: docs/MULTIPLAYER.md §15, docs/plans/ws8-packets-and-joining.md.
//
// Files of this package: wire.goose (sockets, keys, form of a packet), flow.goose (rows of bytes that arrive whole), peer.goose (one other
// device). What travels comes from `session`; nothing here knows what an order or a world is.
import std;
import core;
import host;
import session;
import ui;
import binary;
import os;
import .wire;
import .flow;
import .peer;
import .blobs;
import .heir;
import .sheets;
namespace net;

let PORT = 41720;                       // where a host listens, if nobody else has it
let CALL = 41721;                       // where hosts call and guests listen: Nearby
let PEERS = 16;
let KEEP_MS = 60000.0;                  // a broken connection is kept so long
let JUMP: u8 = 255;                     // begins an entry of the orders that is no list; no list begins with it

enum State { Off, Hosting, Looking, Joining, AskMods, Loading, In, Lost }
struct Status {
    state: State = State.Off, players: i32 = 1, ping_ms: f32 = 0.0, loss: f32 = 0.0,
    down: f32 = 0.0, up: f32 = 0.0, problem: u8[..120] = "",
}
struct Post { to: Address = Address { .. }, from: i64 = 0, size: i64 = 0 }          // a packet on its way out, in Net.post
struct Nearby { mark: u64 = 0, address: Address = Address { .. }, name: u8[..48] = "", host: u8[..24] = "", players: u8 = 0, most: u8 = 0, heard: f64 = 0.0 }

root struct Net {
    open: bool = false,                 // a host listens, or a guest looks for one or has one
    hosting: bool = false, state: State = State.Off, problem: u8[..120] = "", socket: i32 = -1, by_hand: bool = false,     // by_hand: tests carry the packets themselves
    now: f64 = 0.0, own: core::Hash = core::Hash { .. }, run: core::Hash = core::Hash { .. }, has_own: bool = false,
    name: u8[..24] = "", world: u8[..48] = "", nearby: bool = false, ask: bool = false, right: session::Right = session::Right.Builder,
    peers: Peer[16] = [Peer { .. }; 16], heap: u8[>..] = [],
    post: u8[>..] = [], posts: Post[>..] = [], text: u8[>..] = [], plain: u8[>..] = [],

    // orders: a host's lists for all its guests, a guest's own commands
    lists: u8[>..] = [], lists_start: i64 = 0, places: i64[>..] = [], listed: i64 = 0, first_place: i64 = 0,     // places[i]: where the list of tick first_place + i begins
    given: u32 = 0, trail: session::Trail = session::Trail { .. }, hurry: bool = false,        // hurry: own commands that should not wait for the next packet

    // a guest that looks for its host
    question: i32 = 0, addresses: Address[>..] = [], hidden: core::Hash = core::Hash { .. }, wanted: core::Hash = core::Hash { .. }, has_wanted: bool = false,
    step: i32 = 0, their: core::Hash = core::Hash { .. }, cookie: u8[16] = [0; 16], asked_at: Address = Address { .. }, begun: f64 = 0.0, last_try: f64 = -1000.0,
    late_by: f64 = 0.0, uneven: f64 = 0.0, has_late: bool = false,
    next_list: i64 = 0,                 // guest: the tick of the next list in the flow; 0: the host has not said it yet
    age: u32 = 0,                       // host: how often the world went back to a save point when the newest list was made; guest: the same for the next list
    leaving: u32 = 0,                   // host: bits of the slots that were sent away; the session hears of it with the next poll
    heap_limit: i64 = 4194304,

    // the same mods: blobs.goose
    own_list: u8[>..] = [], their_list: u8[>..] = [], has_list: bool = false, answered: bool = false, owes_ready: bool = false, set: u64 = 0, wants_out: bool = false,
    blobs: u8[>..] = [], kept: Blob[>..<] = [], asks: Ask[>..<] = [],
    differed: i64 = 0, repairs: f64[5] = [0.0; 5],                          // guest: when the last five differences were found

    // the host goes away, somebody comes back: heir.goose
    family: Heir[16] = [Heir { .. }; 16], secret: u8[16] = [0; 16], has_secret: bool = false, telling: u8[>..] = [], told_ms: f64 = -1.0, host_tick: i64 = 0,       // host_tick: guest: the newest tick of the host, as it says itself four times a second
   
    host_slot: i64 = -1, seen_host: u8 = 0, said_goodbye: bool = false, lost_ms: f64 = 0.0, listens: bool = false, refused: i32 = 0, calling: i64 = -1, waits_for_call: bool = false,       // guest: whose guest; who is called. listens, refused: `is_gone`
    gathering: bool = false, gather_until: f64 = 0.0, missing: u32 = 0, missing_until: f64 = 0.0, steps_down: f64 = -1.0,                          // the next host: who has not come yet

    // Nearby
    rows: WorldRow[>..<] = [],          // what the list of worlds on the page shows: stands still while a finger is on the page
    call: i32 = -1, called: f64 = -10000.0, looks: f64 = -10000.0, mark: u64 = 0, found: Nearby[>..<] = [],      // mark: a number made up for this sharing, so that a host with two addresses is one world in the list
    sheet: Sheet = Sheet { .. },        // the page Play together, with "Open this world" and "Join this address": sheets.goose
    since: f64 = 0.0, in_before: i64 = 0, out_before: i64 = 0, down: f32 = 0.0, up: f32 = 0.0, worst_ms: f64 = 0.0, data_ms: f64 = -1.0, polls: i64 = 0,
}

// ── Opening and closing ─────────────────────────────────────────────────────────────────

fn me_first(n: Net&) {                                                      // the own key: made once, kept on this device
    if n.has_own { return; }
    var kept: u8[>..] = [];
    if !n.by_hand && host::storage_read("net/own.key", kept) && kept.len == 32 { for i in 0..32 { n.own.bytes[i] = kept[i]; } }
    else { let ok = random_bytes(n.own.bytes[..]);  if !n.by_hand { let stored = host::storage_write("net/own.key", n.own.bytes[..]); } }
    let fine = random_bytes(n.run.bytes[..]);
    n.has_own = true;
}
fn clean(n: Net&) {
    for &p in n.peers { if p.stage != Stage.Free { p = Peer { .. }; } }
    if !n.by_hand { n.post.clear();  n.posts.clear(); }                      // a test still has to carry the last words
    n.heap.clear();  n.lists.clear();  n.places.clear();  n.lists_start = 0;  n.listed = 0;  n.first_place = 0;
    n.given = 0;  n.trail = session::Trail { .. };  n.has_late = false;  n.uneven = 0.0;  n.step = 0;  n.has_wanted = false;
    n.their_list.clear();  n.has_list = false;  n.answered = false;  n.owes_ready = false;  n.wants_out = false;  n.blobs.clear();  n.kept.clear();  n.asks.clear();
    n.differed = 0;  for &x in n.repairs { x = 0.0; }
    for &x in n.family { x = Heir { .. }; }
    n.has_secret = false;  n.telling.clear();  n.told_ms = -1.0;  n.host_tick = 0;  n.host_slot = -1;  n.said_goodbye = false;  n.calling = -1;  n.waits_for_call = false;
    n.gathering = false;  n.missing = 0;  n.steps_down = -1.0;
    n.next_list = 0;  n.age = 0;  n.leaving = 0;  n.heap_limit = 4194304;  n.addresses.clear();  n.question = 0;
    listen(n, false);
    if n.socket >= 0 { c_close(n.socket);  n.socket = -1; }
    if n.call >= 0 { c_close(n.call);  n.call = -1; }
    n.open = false;  n.hosting = false;
}
fn say(n: Net&, text: const u8[:]) { n.problem = text[..min(text.len, 120)]; }
fn host_open(n: Net&, s: session::Session&, nearby: bool) -> bool {
    if n.hosting { n.nearby = nearby;  return true; }
    if session::role(s) == session::Role.Guest || !s.ready { return false; }
    clean(n);
    me_first(n);
    name_me(n, s);
    name_world(n, s);
    n.problem = "";
    if !n.by_hand {
        n.socket = c_open(PORT, false);
        if n.socket < 0 { n.socket = c_open(0, false); }                      // another Agon on this device has the usual one
        if n.socket < 0 { say(n, "This device does not let Agon use the network.");  return false; }
    }
    n.open = true;  n.hosting = true;  n.mark = 0;  n.nearby = nearby;  n.state = State.Hosting;
    session::set_role(s, session::Role.Host);
    begin_lists(n, s);
    return true;
}
fn port(n: const Net&) -> i32 { return if n.socket >= 0 { c_port(n.socket) } else { 0 }; }
fn join(n: Net&, where: const u8[:]) -> bool {                              // an address or a name; there are no codes (docs/MULTIPLAYER.md §15)
    clean(n);
    me_first(n);
    n.problem = "";
    var text = trim(where);
    if text.len > 12 && text[..6] == "agon:/" && text[6..12] == "/join/" { text = text[12..]; }      // in two parts: the contract check takes two strokes in a text for a comment
    let name, port = split_address(text, PORT);
    if name.len == 0 { say(n, "Type an address, for example 192.168.1.20");  n.state = State.Lost;  return false; }
    if !n.by_hand {
        n.socket = c_open(0, false);
        if n.socket < 0 { say(n, "This device does not let Agon use the network.");  n.state = State.Lost;  return false; }
        n.question = c_look_up(name, port);
    }
    let fine = random_bytes(n.hidden.bytes[..]);
    n.open = true;  n.state = State.Looking;  n.step = 1;  n.begun = -1.0;  n.last_try = -1000000.0;
    return fine;
}
fn leave(n: Net&, s: session::Session&) {                                   // a host hands over first, if the others may go on without it
    if n.hosting && !n.by_hand && say_goodbye(n, s) {
        let from = clock();
        let now = n.now;
        while !everybody_knows(n) && clock() - from < 0.6 { flush(n, s, now + (clock() - from) * 1000.0);  sleep_ms(4);  poll(n, s, now + (clock() - from) * 1000.0); }
    }
    end(n, s);
}
fn end(n: Net&, s: session::Session&) {
    for i in 0..PEERS { if n.peers[i].stage != Stage.Free { close_peer(n, i, 1); } }
    send_posts(n);
    if n.hosting { for i: u8 in 0..16 { if i != session::me(s).slot { session::gone(s, core::PlayerId { slot: i }); } } }
    if n.hosting || session::role(s) == session::Role.Guest { session::set_role(s, session::Role.Alone); }
    clean(n);
    n.state = State.Off;
}
fn remove(n: Net&, who: core::PlayerId, for_good: bool) {                   // owner only
    n.has_secret = false;  n.told_ms = -1.0;                                // the others get a new secret, which this one does not know
    for i in 0..PEERS { if n.hosting && n.peers[i].stage != Stage.Free && n.peers[i].who.slot == who.slot { close_peer(n, i, 2);  n.leaving = n.leaving | (1 as u32) << who.slot;
        n.family[who.slot & 15] = Heir { .. }; } }                          // comes back only as somebody new: the host is asked
}
// Whoever is blocked stays so with the world: the keys lie in a section of it, which goes into the file and to the next host.
fn shut_out(n: Net&, s: session::Session&, who: core::PlayerId) {
    let i = n.peers.find_index() { it.stage != Stage.Free && it.who.slot == who.slot };
    if !n.hosting || i < 0 || who.slot > 15 { return; }
    var all: u8[>..] = [];
    let some = session::kept(s, "net:blocked", all);
    if !is_blocked(s, n.peers[i].own_key) && all.len < 32 * 256 { put_key(all, n.peers[i].own_key); }
    session::keep(s, "net:blocked", all);
    remove(n, who, true);
}
fn blocked(s: const session::Session&) -> i64 { var all: u8[>..] = [];  let some = session::kept(s, "net:blocked", all);  return all.len / 32; }
fn is_blocked(s: const session::Session&, key: const core::Hash&) -> bool {
    var all: u8[>..] = [];
    if !session::kept(s, "net:blocked", all) { return false; }
    for i in 0..all.len / 32 { if all[i * 32..i * 32 + 32] == key.bytes[..] { return true; } }
    return false;
}
fn status(n: const Net&) -> Status {
    var t = Status { state: n.state, down: n.down, up: n.up, problem: n.problem, .. };
    var sent: i64 = 0;  var lost: i64 = 0;
    for &p in n.peers {
        if p.stage == Stage.Free { continue; }
        t.players += 1;
        t.ping_ms = max(t.ping_ms, p.rtt as f32);
        sent += p.packets_out;  lost += p.packets_lost;
    }
    if sent > 0 { t.loss = lost as f32 / sent; }
    return t;
}

// ── Packets out ─────────────────────────────────────────────────────────────────────────

fn post_packet(n: Net&, to: const Address&, from: i64) { n.posts.push(Post { to: to, from: from, size: n.post.len - from }); }      // what was added to n.post since `from`
fn send_posts(n: Net&) {
    if n.by_hand { return; }
    for &x in n.posts { let ok = c_send(n.socket, x.to, n.post[x.from..x.from + x.size]); }
    n.posts.clear();
    n.post.clear();
}
// The frames in n.text become one packet to this peer.
fn send_text(n: Net&, i: i64, kind: Kind) {
    let p .= n.peers[i];
    p.number += 1;
    let from = n.post.len;
    put_head(n.post, kind, p.connection, p.number);
    var head: u8[>..] = [];
    head.append(n.post[from..]);
    c_lock(p.key_out, if n.hosting { 1 } else { 0 }, p.number, head, n.text, n.post);
    p.bytes_out += n.post.len - from + 28;                                  // with the heads of UDP and IP
    p.packets_out += 1;
    p.said = n.now;
    post_packet(n, p.address, from);
    n.text.clear();
}
fn send_parcel(n: Net&, i: i64, bytes: const u8[:], id: u32) { put_entry(n.heap, n.peers[i].parcels, bytes, id); }
fn close_peer(n: Net&, i: i64, why: u8) {                                   // 1: left, 2: sent away, 3: the other side sent nonsense, 4: the host cannot save its world, so it cannot send it either
    if n.peers[i].stage != Stage.Free && n.peers[i].connection != 0 { for k in 0..3 { n.text.clear();  n.text.push(why);  send_text(n, i, Kind.Close); } }
    n.peers[i] = Peer { .. };
}

fn flush(n: Net&, s: session::Session&, now_ms: f64) {
    if !n.open { return; }
    let start = if n.by_hand { 0.0 } else { host::now_ms() };
    n.now = now_ms;
    if n.step > 0 { look(n); }
    if n.hosting { list_orders(n, s);  remember(n, s); } else if n.peers[0].stage == Stage.In { pack_own(n, s); }
    for i in 0..PEERS { if n.peers[i].stage != Stage.Free && n.peers[i].connection != 0 { flush_peer(n, s, i); } }
    if n.hosting && n.nearby { call_out(n, s); }
    send_posts(n);
    if n.heap.len > n.heap_limit { tidy_heap(n);  n.heap_limit = max(n.heap.len * 2, 4194304); }
    count(n);
    if !n.by_hand { n.worst_ms = max(n.worst_ms, host::now_ms() - start); }
}
fn list_orders(n: Net&, s: session::Session&) {                             // host: the lists that are closed since the last frame
    if s.age != n.age {                                                     // went back to a save point: an entry that is no list says how they go on
        n.age = s.age;
        n.places.clear();
        n.listed = min(s.tick, n.listed);
        n.first_place = n.listed + 1;
        n.lists.push(13);
        n.lists.push(JUMP);
        binary::write_i64le(n.lists, n.first_place);
        binary::write_u32le(n.lists, n.age);
    }
    for t in n.listed + 1..s.tick + 1 {
        let bytes, there = session::packed(s, t);
        if !there { break; }
        n.places.push(n.lists_start + n.lists.len);
        session::put_whole(n.lists, bytes.len as! u64);
        n.lists.append(bytes);
        n.listed = t;
    }
    if n.places.len > 10800 {                                               // the last two minutes stay: nobody needs older ones
        let cut = n.places[3600];
        cut_front(n.lists, cut - n.lists_start);
        n.lists_start = cut;
        for k in 3600..n.places.len { n.places[k - 3600] = n.places[k]; }
        n.places.resize(n.places.len - 3600);
        n.first_place += 3600;
    }
}
fn pack_own(n: Net&, s: session::Session&) {                                // guest: own commands since the last frame
    var one: u8[>..] = [];
    n.hurry = n.hurry || session::has_deed(s, n.given);
    n.given = session::pack_commands(s, n.given, n.trail, one);
    if one.len == 0 { return; }
    session::put_whole(n.lists, one.len as! u64);
    n.lists.append(one);
    let used = n.peers[0].orders.arrived - n.lists_start;
    if used > 65536 { cut_front(n.lists, used);  n.lists_start += used; }
}
fn cut_front(list: u8[>..]&, count: i64) { let rest = list.len - count;  list[..rest].move_from(list[count..]);  list.resize(rest); }
fn flush_peer(n: Net&, s: session::Session&, i: i64) {
    let p .= n.peers[i];
    let now = n.now;
    look_for_lost(p, now);
    steer(p, now);
    while p.parcels.parcel_count > 0 && p.parcels.parcels[0].end <= p.parcels.start {        // has arrived whole
        let id = p.parcels.parcels[0].id;
        for k in 1..p.parcels.parcel_count { p.parcels.parcels[k - 1] = p.parcels.parcels[k]; }
        p.parcels.parcel_count -= 1;
        if id != 0 { session::posted(s, id); }
    }
    // More for this peer from the session.
    if p.who.slot < 16 && (p.stage == Stage.Loading || p.stage == Stage.In) && n.hosting == (session::role(s) == session::Role.Host) {
        for k in 0..8 {
            var asked: i32 = 0;
            for j in 0..p.parcels.parcel_count { let id = p.parcels.parcels[j].id;  if id != 0 && session::is_wanted(s, id) { asked += 1; } }
            if p.parcels.row.len > max(p.window * 2.0, 262144.0) as! i64 || p.parcels.parcel_count > 20 || asked >= 16 { break; }
            var one: u8[>..] = [4];
            let what, there = session::parcel(s, p.who, asked, one);
            if !there { break; }
            put_entry(n.heap, p.parcels, one, what.id);
        }
        while has_room(p) {                                                  // files of pieces
            var one: u8[>..] = [4];
            if !session::piece_parcel(s, p.who, one) { break; }
            put_entry(n.heap, p.parcels, one, 0);
        }
        memory_out(n, s, p);
    }
    flush_blobs(n, s, i);
    if n.hosting && p.stage == Stage.In && has_room(p) {                        // who is here, when that has changed
        let news = hash(n.telling[..]);
        if n.telling.len > 0 && p.told != news { p.told = news;  put_entry(n.heap, p.parcels, n.telling, 0); }
    }
    if n.hosting && !p.follows && p.stage == Stage.Loading {
        let first = session::first_list(s, p.who);
        if first >= n.first_place && first <= n.listed + 1 {
            p.orders = Orders { base: if first <= n.listed { n.places[first - n.first_place] } else { n.lists_start + n.lists.len }, .. };
            p.follows = true;
            p.stage = Stage.In;
            var begins: u8[>..] = [6];
            binary::write_i64le(begins, first);
            binary::write_u32le(begins, n.age);
            put_entry(n.heap, p.parcels, begins, 0);
        }
    }
    if !n.hosting && p.stage == Stage.In { p.follows = true; }
    if p.follows {
        if p.orders.base + p.orders.arrived < n.lists_start { peer_left(n, s, i, 0);  return; }        // two minutes behind: it has to join again
        cut_chunks(p.orders, n.lists_start + n.lists.len - p.orders.base);
    }

    let quiet = is_quiet(p, now);
    let since = now - p.said;
    let late = late_after(p);
    let pace = if quiet { 250.0 } else if shortest(p) < 12.0 { 12.0 } else { 28.0 };
    let in_a_row: i64 = if n.hosting && p.losing > 0.05 { 3 } else { 2 };            // a guest stands still while a list is missing
    let due = since >= pace || (n.hurry && !quiet);
    n.hurry = false;
    for k in 0..64 {
        let room_for_parcels = has_more(p.parcels) && (!quiet || due) && p.on_way < p.window as! i64;
        if has_more(p.parcels) && p.on_way >= p.window as! i64 { p.was_full = true; }
        let room_for_lists = k > 0 && due && !quiet && p.follows && has_new_chunk(p.orders) && p.on_way < p.window as! i64;       // somebody is behind: the lists take what the line has
        if !(k == 0 && (due || p.unanswered >= 4)) && !room_for_parcels && !room_for_lists { break; }
        n.text.clear();
        let number = p.number + 1;
        if k == 0 { put_answer(n.text, p, now);  p.unanswered = 0; }
        if k == 0 && n.hosting && p.follows && now - p.tick_said >= 250.0 {      // so that a guest knows how far it is behind, also while the lists are still on their way
            n.text.push(4);
            session::put_whole(n.text, max(s.tick, 0) as! u64);
            p.tick_said = now;
        }
        if k == 0 && due && p.follows || room_for_lists {
            var parts: Part[..32] = [];
            var used = n.text.len;
            for j in 0..CHUNKS {
                let c, there = next_chunk(p.orders, number, now, late, LARGEST - used - 14, if k == 0 { in_a_row } else { 1 });
                if !there { break; }
                used += c.to - c.from;
                if parts.len > 0 && parts[parts.len - 1].to == c.from { parts[parts.len - 1].to = c.to;  continue; }       // most often: the list of last time and the new one
                used += 14;
                parts.push(c);
                if parts.len == 32 { break; }
            }
            for c in parts {
                n.text.push(1);
                session::put_whole(n.text, c.from as! u64);
                session::put_whole(n.text, (c.to - c.from) as! u64);
                let at = p.orders.base + c.from - n.lists_start;
                n.text.append(n.lists[at..at + c.to - c.from]);
            }
        }
        var x = Sent { number: number, ms: now, open: true, .. };
        if room_for_parcels {
            for j in 0..2 {
                let room = LARGEST - n.text.len - 14;
                if room < 64 || !has_more(p.parcels) { break; }
                let part = next_part(p.parcels, room);
                if j == 0 { x.a = part; } else { x.b = part; }
                n.text.push(2);
                session::put_whole(n.text, part.from as! u64);
                session::put_whole(n.text, (part.to - part.from) as! u64);
                let at = p.parcels.row.at + part.from - p.parcels.start;
                n.text.append(n.heap[at..at + part.to - part.from]);
            }
        }
        x.size = n.text.len;
        p.on_way += x.size;
        p.turn_sent += 1;
        if number - p.oldest >= SENT { is_lost(p, p.oldest); }                // nobody answers: the ring is full
        p.sent[number % SENT] = x;
        send_text(n, i, Kind.Data);
        if quiet { break; }
    }
}

// ── Packets in ──────────────────────────────────────────────────────────────────────────

fn poll(n: Net&, s: session::Session&, now_ms: f64) {
    n.polls += 1;
    if n.call >= 0 { listen(n); }
    if n.open && !n.gathering && s.worlds == 0 && (if n.hosting { session::role(s) == session::Role.Alone } else { n.state == State.In }) { end(n, s); }      // another world was opened: this one is not shared any more
    if !n.open { n.now = now_ms;  mind_the_sheet(n, s);  return; }
    let start = if n.by_hand { 0.0 } else { host::now_ms() };
    n.now = now_ms;
    if !n.by_hand {
        var from = Address { .. };
        var one: u8[>..] = [];
        for k in 0..4096 {
            one.clear();
            if c_receive(n.socket, from, one) < 0 { break; }
            packet_in(n, s, from, one);
        }
    }
    for i in 0..PEERS { if n.peers[i].stage != Stage.Free { read_peer(n, s, i); } }
    if n.hosting && session::cannot_show(s) {
        for i in 0..PEERS { if n.peers[i].stage == Stage.Loading && !n.peers[i].follows { n.leaving = n.leaving | (1 as u32) << n.peers[i].who.slot;  close_peer(n, i, 4); } }
    }
    for slot in 0..16 { if (n.leaving >> slot as! u32) & 1 != 0 { session::gone(s, core::PlayerId { slot: slot as! u8 }); } }
    n.leaving = 0;
    if n.asks.len > 0 { n.asks.retain() { peer_of(n, it.connection) >= 0 }; }
    if n.state == State.In { count_repairs(n, s);  mind_the_data(n, s); }
    if n.wants_out && !n.hosting { end(n, s); }
    if n.hosting {
        if session::role(s) == session::Role.Guest && !n.gathering && s.host.slot != session::me(s).slot { step_down(n, s); } else { after_host(n, s); }
    } else { mind_the_host(n, s); }
    mind_the_sheet(n, s);
    if !n.by_hand { n.worst_ms = max(n.worst_ms, host::now_ms() - start); }
}
fn packet_in(n: Net&, s: session::Session&, from: const Address&, bytes: const u8[:]) {
    let kind, connection, low, version = get_head(bytes);
    if version != VERSION { if n.hosting && bytes.len >= 300 && bytes[0] & 7 == 1 { refuse_hello(n, from, connection, 1); }  return; }
    match kind {
        Hello => { if n.hosting || n.waits_for_call { hello(n, s, from, connection, bytes); } },
        Retry => { if n.step == 1 { retry(n, from, connection, bytes); } },
        Welcome => { if n.step == 2 { welcomed(n, s, from, connection, bytes); } },
        Close => { if n.step > 0 && peer_of(n, connection) < 0 { turned_away(n, from, connection, bytes); } else { data_in(n, s, from, connection, low, bytes, true); } },
        Data => { data_in(n, s, from, connection, low, bytes, false); },
        None => {},
    }
}
fn peer_of(n: const Net&, connection: u64) -> i64 { return n.peers.find_index() { it.stage != Stage.Free && it.connection == connection && connection != 0 }; }
fn data_in(n: Net&, s: session::Session&, from: const Address&, connection: u64, low: u32, bytes: const u8[:], closes: bool) {
    let i = peer_of(n, connection);
    if i < 0 { return; }
    let p .= n.peers[i];
    let q = whole_number(p, low);
    if q <= 0 || has_seen(p, q) { return; }
    let is_newest = q > p.newest;
    n.plain.clear();
    if !c_unlock(p.key_in, if n.hosting { 0 } else { 1 }, q, bytes[..HEAD], bytes[HEAD..], n.plain) { return; }       // not from the other side
    p.bytes_in += bytes.len + 28;
    p.heard = n.now;
    if q > p.newest { p.address = from;  p.came = n.now; }                     // the other side may have moved to another network
    if closes { peer_left(n, s, i, if n.plain.len > 0 { n.plain[0] } else { 1 });  return; }
    var r = binary::reader(n.plain);
    var keep = true;
    loop {
        let what, more = binary::read_u8(r);
        if !more { break; }
        if what == 3 { if !get_answer(n.heap, p, r, n.now) { nonsense(n, s, i);  return; }  continue; }
        if what == 4 {
            let tick, fine = session::get_whole(r);
            if !fine || n.hosting || tick > 1 << 60 { nonsense(n, s, i);  return; }
            if is_newest { n.host_tick = tick as! i64; }
            continue;
        }
        let place, a = session::get_whole(r);
        let size, b = session::get_whole(r);
        if (what != 1 && what != 2) || !a || !b || size > (n.plain.len - r.pos) as! u64 || place > 1 << 60 { nonsense(n, s, i);  return; }
        let part = n.plain[r.pos..r.pos + size as! i64];
        r.pos += size as! i64;
        if !arrive(n.heap, if what == 1 { p.orders_in } else { p.parcels_in }, place as! i64, part) { keep = false; }
    }
    if keep { note_seen(p, q);  p.unanswered += 1; }
}
fn nonsense(n: Net&, s: session::Session&, i: i64) { let who = n.peers[i].who;  close_peer(n, i, 3);  after_leaving(n, s, who, 3); }
fn peer_left(n: Net&, s: session::Session&, i: i64, why: u8) { let who = n.peers[i].who;  n.peers[i] = Peer { .. };  after_leaving(n, s, who, why); }
fn after_leaving(n: Net&, s: session::Session&, who: core::PlayerId, why: u8) {
    if n.hosting { if who.slot < 16 { session::gone(s, who); }  return; }
    if (why == 1 || n.calling >= 0 || n.said_goodbye) && n.host_slot >= 0 && can_go_on(n, s) { farewell(n);  n.state = State.Joining;  return; }
    say(n, if why == 0 { "The host does not answer any more." } else if why == 2 { "The host has sent you away." } else if why == 3 { "The two devices do not understand each other." } else if why == 4 { "The host cannot save its world right now, so nobody can come in." } else { "The host has stopped sharing this world." });
    it_is_over(n);
}

// What has arrived whole is used; lists wait until the session can follow.
fn read_peer(n: Net&, s: session::Session&, i: i64) {
    for k in 0..100000 {
        var one: u8[>..] = [];
        let there, fine = take_entry(n.heap, n.peers[i].parcels_in, one);
        if !fine { nonsense(n, s, i);  return; }
        if !there { break; }
        if one.len == 0 || !parcel_in(n, s, i, one) { nonsense(n, s, i);  return; }
        if n.peers[i].stage == Stage.Free { return; }
    }
    let silent = n.now - (if n.hosting && n.peers[i].stage == Stage.Greeting { n.peers[i].since } else { n.peers[i].heard });
    if silent > (if n.peers[i].stage == Stage.Greeting { 10000.0 } else { KEEP_MS }) { peer_left(n, s, i, 0);  return; }
    if !n.hosting {
        if n.peers[i].stage == Stage.Loading && n.next_list > 0 && session::role(s) == session::Role.Guest && s.ready && s.worlds > 0 { n.peers[i].stage = Stage.In;  n.state = State.In;  n.seen_host = s.host.slot; }
        if n.peers[i].stage != Stage.In { return; }
    }
    for k in 0..100000 {
        if !n.hosting && n.age > s.age { return; }                            // these lists belong to a world that is still on its way
        var one: u8[>..] = [];
        let there, fine = take_entry(n.heap, n.peers[i].orders_in, one);
        if !fine { nonsense(n, s, i);  return; }
        if !there { break; }
        if n.hosting { if !session::take_commands(s, n.peers[i].who, one, n.peers[i].trail) { nonsense(n, s, i);  return; }  continue; }
        if one.len > 0 && one[0] == JUMP {
            if one.len != 13 || !lists_begin(n, one[1..]) { nonsense(n, s, i);  return; }
            continue;
        }
        let t = n.next_list;
        n.next_list += 1;
        if n.age < s.age || t <= s.ahead_to { continue; }                     // older than the state that this device has got
        if !session::take_packed(s, t, one) { nonsense(n, s, i);  return; }
        punctual(n, s, t);
    }
}
fn lists_begin(n: Net&, bytes: const u8[:]) -> bool {                       // the next list is that of this tick, after so many steps back to a save point
    let tick, a = binary::read_i64le(bytes, 0);
    let age, b = binary::read_u32le(bytes, 8);
    if !a || !b || tick < 1 { return false; }
    n.next_list = tick;
    n.age = age;
    return true;
}
// Guest: how many seconds of the world this device is behind the host: what has arrived and has not run yet, or what the host says itself. Less than half a second is the way of the packets.
fn behind(n: const Net&, s: const session::Session&) -> f64 {
    if n.hosting || n.state != State.In { return 0.0; }
    let told = (n.host_tick - s.tick) / 60.0;
    return max(session::behind(s), if told > 0.5 { told } else { 0.0 });
}
// How late the newest list is, compared with the others: from that the session makes its reserve.
fn punctual(n: Net&, s: session::Session&, t: i64) {
    let late = n.now - t * 1000.0 / 60.0;
    if !n.has_late || abs(late - n.late_by) > 1000.0 { n.late_by = late;  n.has_late = true; }
    n.uneven += (abs(late - n.late_by) - n.uneven) * 0.05;
    n.late_by += (late - n.late_by) * 0.05;
    session::travel(s, (n.peers[0].rtt * 0.5) as f32, n.uneven as f32);
}

// ── Parcels of net itself ───────────────────────────────────────────────────────────────
// First byte: 1 who I am, 2 wait, the host is asked, 3 come in: slot, 4 for the session, 5 no: why, 6 where the lists begin; 7 to 10: blobs.goose.

fn parcel_in(n: Net&, s: session::Session&, i: i64, bytes: const u8[:]) -> bool {
    let p .= n.peers[i];
    match bytes[0] {
        1 => { return n.hosting && (p.stage != Stage.Greeting || who_is_it(n, s, i, bytes)); },
        2 => { return !n.hosting; },
        7 => { return !n.hosting && list_in(n, bytes); },
        8 => { return !n.hosting && file_in(n, s, bytes); },
        9 => { return n.hosting && ready_in(n, s, i, bytes); },
        10 => { return n.hosting && asked_in(n, i, bytes); },
        11 => { return !n.hosting && family_in(n, bytes); },
        12 => { return !n.hosting && lists_asked(n, s, bytes); },
        13 => { return n.hosting && lists_given(n, s, bytes); },
        3 => {
            if n.hosting || bytes.len < 2 || bytes[1] > 15 { return false; }
            if p.stage == Stage.Loading || p.stage == Stage.In { return true; }
            p.stage = Stage.Loading;
            n.state = State.Loading;
            p.who = core::PlayerId { slot: bytes[1] };                        // whom this device speaks for
            if bytes.len != 4 || bytes[3] > 15 { return false; }
            n.host_slot = bytes[3];
            n.seen_host = s.host.slot;
            n.said_goodbye = false;                                           // this one is here
            session::going_on(s, p.who, bytes[2] == 1);
            return true;
        },
        4 => {
            if p.who.slot > 15 { return false; }
            return session::take_parcel(s, p.who, bytes[1..]);
        },
        5 => { return !n.hosting && refused(n, s, bytes); },
        6 => { return !n.hosting && bytes.len == 13 && lists_begin(n, bytes[1..]); },
        _ => { return false; },
    }
}
fn who_is_it(n: Net&, s: session::Session&, i: i64, bytes: const u8[:]) -> bool {
    let p .= n.peers[i];
    var r = binary::reader(bytes);
    let kind, ok = binary::read_u8(r);
    var key = core::Hash { .. };
    if !get_key(r, key) || bytes.len < r.pos + 16 { return false; }
    let proof = proof_of(shared_key(p.temporary, key), p.guest_key);
    if bytes[r.pos..r.pos + 16] != proof.bytes[..16] { return false; }         // says a key that is not its own
    p.own_key = key;
    p.name = session::fitted_name(bytes[r.pos + 16..]);
    p.temporary = core::Hash { .. };
    if is_blocked(s, p.own_key) {
        let no: u8[2] = [5, 6];
        put_entry(n.heap, p.parcels, no, 0);
        p.stage = Stage.Greeting;
        p.since = n.now;
        return true;
    }
    let known = n.family.find_index() { it.here && same(it.key, p.own_key) };
    if n.ask && known < 0 {                                                 // who was let in already comes back without a question, unless it was sent away
        p.stage = Stage.Asking;                                              // the sheet calls `answer`
        let wait: u8[1] = [2];
        put_entry(n.heap, p.parcels, wait, 0);
        return true;
    }
    p.stage = Stage.Choosing;
    p.owes_list = true;
    return true;
}
fn refused(n: Net&, s: session::Session&, bytes: const u8[:]) -> bool { close_peer(n, 0, 1);  say(n, reason(if bytes.len > 1 { bytes[1] } else { 0 }));  it_is_over(n);  return true; }
fn reason(why: u8) -> const u8[:] {
    return match why {
        1 => "The host has another version of Agon. Update both to play together.",
        2 => "The two versions of Agon calculate differently. Update both to play together.",
        3 => "This world is full.",
        4 => "The host said not now.",
        6 => "The owner of this world does not let you in any more.",
        5 => "The mods are the same, but together they calculate something else here. Update Agon on both devices.",
        _ => "The host does not let you in.",
    };
}

// ── The handshake ───────────────────────────────────────────────────────────────────────

fn front(k: const core::Hash&) -> u64 { let v, ok = binary::read_u64le(k.bytes[..], 0);  return v; }
fn put_simulation(out: u8[>..]&) { let id = core::simulation_id();  out.append(id.bytes[..16]); }
fn proof_of(shared: core::Hash, guest_key: const core::Hash&) -> Mix { var t: u8[>..] = [];  t.append("agon guest");  put_key(t, guest_key);  return mix(shared.bytes[..], t); }
fn picture_of(guest: const core::Hash&, hosts: const core::Hash&) -> u32 {    // both screens show it while the host is asked
    var t: u8[>..] = [];
    put_key(t, guest);  put_key(t, hosts);
    let m = mix("agon picture", t);
    let v, ok = binary::read_u32le(m.bytes[..], 0);
    return v & 0xfffff;
}
fn welcome_key(first: const core::Hash&, guest: const core::Hash&, hosts: const core::Hash&) -> core::Hash {
    var t: u8[>..] = [];
    put_key(t, first);  put_key(t, guest);  put_key(t, hosts);
    let m = mix("agon welcome", t);
    return first_half(m);
}
fn both_keys(first: const core::Hash&, second: const core::Hash&, guest: const core::Hash&, hosts: const core::Hash&, own: const core::Hash&) -> Mix {
    var t: u8[>..] = [];
    put_key(t, first);  put_key(t, second);  put_key(t, guest);  put_key(t, hosts);  put_key(t, own);
    return mix("agon keys", t);
}
fn cookie_of(n: const Net&, from: const Address&, fixed: const core::Hash&, minute: i64) -> Mix {       // bytes 0 to 15: the cookie; 32 to 63: the host's temporary secret
    var t: u8[>..] = [];
    t.append(from.ip[..]);
    binary::write_u16le(t, from.port);
    put_key(t, fixed);
    binary::write_i64le(t, minute);
    return mix(n.run.bytes[..], t);
}
fn refuse_hello(n: Net&, to: const Address&, connection: u64, why: u8) {
    let from = n.post.len;
    put_head(n.post, Kind.Close, connection, 0);
    n.post.push(why);
    post_packet(n, to, from);
}
fn hello(n: Net&, s: session::Session&, from: const Address&, connection: u64, bytes: const u8[:]) {
    if bytes.len < 300 { return; }
    let id = core::simulation_id();
    if bytes[HEAD + 1..HEAD + 17] != id.bytes[..16] { refuse_hello(n, from, connection, 2);  return; }
    var key = core::Hash { .. };
    for i in 0..32 { key.bytes[i] = bytes[HEAD + 17 + i]; }
    let minute = (n.now / 60000.0) as! i64;
    if bytes[HEAD] == 1 {                                                    // `key` is only its hash for now
        let c = cookie_of(n, from, key, minute);
        let at = n.post.len;
        put_head(n.post, Kind.Retry, connection, 0);
        let secret = second_half(c);
        let hosts = public_key(secret);
        put_key(n.post, hosts);
        n.post.append(c.bytes[..16]);
        post_packet(n, from, at);
        return;
    }
    let fixed = core::hash_of(key.bytes[..]);
    var secret = core::Hash { .. };
    var good = false;
    for back in 0..2 { let c = cookie_of(n, from, fixed, minute - back);  if bytes[HEAD + 49..HEAD + 65] == c.bytes[..16] { good = true;  secret = second_half(c); } }
    if !good { return; }
    if !n.hosting {                                                          // somebody else has lost the host, too, and calls this device
        let proof = family_proof(n, key);
        if bytes[HEAD + 65..HEAD + 81] != proof.bytes[..16] { return; }
        take_over(n, s);
    }
    var i = n.peers.find_index() { it.stage != Stage.Free && same(it.guest_key, key) };
    if i < 0 {
        i = n.peers.find_index() { it.stage == Stage.Free };
        if i < 0 { refuse_hello(n, from, connection, 3);  return; }
        let hosts = public_key(secret);
        let own = public_key(n.own);
        let first = shared_key(secret, key);
        let second = shared_key(n.own, key);
        let keys = both_keys(first, second, key, hosts, own);
        var p = Peer { stage: Stage.Greeting, address: from, picture: picture_of(key, hosts), since: n.now, guest_key: key, temporary: secret, .. };
        p.key_in = first_half(keys);
        p.key_out = second_half(keys);
        var id_bytes: u8[8] = [0; 8];
        let fine = random_bytes(id_bytes[..]);
        let number, ok = binary::read_u64le(id_bytes[..], 0);
        p.connection = number | 1;
        p.orders_in.most = 1048576;                                         // a guest does not say much
        p.parcels_in.most = 4194304;
        p.heard = n.now;
        p.came = n.now;
        p.turn = n.now;
        p.least_since = n.now;
        // The welcome.
        var head: u8[>..] = [];
        put_head(head, Kind.Welcome, connection, 0);
        var text: u8[>..] = [];
        binary::write_u64le(text, p.connection);
        put_key(text, own);
        text.append(n.world[..]);
        var packet: u8[>..] = [];
        packet.append(head);
        let lock = welcome_key(first, key, hosts);
        c_lock(lock, 1, 0, head, text, packet);
        p.welcome = packet[..min(packet.len, 200)];
        n.peers[i] = p;
    }
    if n.peers[i].stage != Stage.Greeting { return; }
    let at = n.post.len;
    n.post.append(n.peers[i].welcome[..]);                                  // again, if the first one was lost
    post_packet(n, from, at);
}

// Guest: looks for the host, once every quarter of a second, for ten seconds.
fn look(n: Net&) {
    if n.begun < 0.0 { n.begun = n.now; }                                   // the first frame since `join`
    if n.now - n.begun > 10000.0 && n.calling >= 0 { n.begun = n.now;  n.step = 1; }
    if n.now - n.begun > 10000.0 {
        say(n, if n.addresses.len == 0 { "There is no device with this name." } else if n.step == 1 { "Nobody answers there. Is the world open to others, and are both in the same network?" } else { "The host does not answer any more." });
        clean(n);
        n.state = State.Lost;
        return;
    }
    if n.addresses.len == 0 && !n.by_hand {
        let many = c_found(n.question, n.addresses);
        if many < 0 { say(n, "There is no device with this name.");  clean(n);  n.state = State.Lost;  return; }
    }
    if n.now - n.last_try < 250.0 || n.addresses.len == 0 { return; }
    n.last_try = n.now;
    let key = public_key(n.hidden);
    let fixed = core::hash_of(key.bytes[..]);
    for k in 0..n.addresses.len {
        if n.step == 2 && k > 0 { break; }
        let at = n.post.len;
        put_head(n.post, Kind.Hello, front(fixed), 0);
        n.post.push(n.step as! u8);
        put_simulation(n.post);
        put_key(n.post, if n.step == 1 { fixed } else { key });
        n.post.append(n.cookie[..]);
        if n.calling >= 0 { let proof = family_proof(n, key);  n.post.append(proof.bytes[..16]); }
        n.post.resize(at + 300, 0);
        post_packet(n, if n.step == 2 { n.asked_at } else { n.addresses[k] }, at);
    }
}
fn is_for_me(n: const Net&, connection: u64) -> bool { let key = public_key(n.hidden);  let fixed = core::hash_of(key.bytes[..]);  return front(fixed) == connection; }
fn retry(n: Net&, from: const Address&, connection: u64, bytes: const u8[:]) {
    if bytes.len != HEAD + 48 || !is_for_me(n, connection) { return; }
    for i in 0..32 { n.their.bytes[i] = bytes[HEAD + i]; }
    for i in 0..16 { n.cookie[i] = bytes[HEAD + 32 + i]; }
    n.asked_at = from;
    n.step = 2;
    n.last_try = -1000000.0;
}
fn turned_away(n: Net&, from: const Address&, connection: u64, bytes: const u8[:]) {
    if bytes.len != HEAD + 1 || !is_for_me(n, connection) { return; }
    if n.calling >= 0 { n.step = 1;  n.last_try = n.now + 750.0;  return; }         // a second later once more
    say(n, reason(bytes[HEAD]));
    clean(n);
    n.state = State.Lost;
}
fn welcomed(n: Net&, s: session::Session&, from: const Address&, connection: u64, bytes: const u8[:]) {
    if !same(from, n.asked_at) || !is_for_me(n, connection) { return; }
    let key = public_key(n.hidden);
    let first = shared_key(n.hidden, n.their);
    var text: u8[>..] = [];
    let lock = welcome_key(first, key, n.their);
    if !c_unlock(lock, 1, 0, bytes[..HEAD], bytes[HEAD..], text) || text.len < 40 { return; }
    var own = core::Hash { .. };
    for i in 0..32 { own.bytes[i] = text[8 + i]; }
    if n.has_wanted && !same(own, n.wanted) && n.calling >= 0 { return; }
    if n.has_wanted && !same(own, n.wanted) { say(n, "This is not the device that the link is for.");  clean(n);  n.state = State.Lost;  return; }
    let id, ok = binary::read_u64le(text, 0);
    let second = shared_key(n.hidden, own);
    let keys = both_keys(first, second, key, n.their, own);
    n.peers[0] = Peer { stage: Stage.Greeting, connection: id, address: from, own_key: own, picture: picture_of(key, n.their), since: n.now, came: n.now, heard: n.now, least_since: n.now, turn: n.now, .. };
    n.peers[0].key_out = first_half(keys);
    n.peers[0].key_in = second_half(keys);
    n.world = text[40..min(text.len, 88)];
    n.lists.clear();  n.lists_start = 0;  n.given = 0;  n.trail = session::Trail { .. };  n.next_list = 0;  n.has_late = false;       // another connection: everything counts from the beginning
    n.their_list.clear();  n.has_list = false;  n.answered = false;  n.owes_ready = false;
    var who: u8[>..] = [1];
    let mine = public_key(n.own);
    put_key(who, mine);
    let proof = proof_of(shared_key(n.own, n.their), key);
    who.append(proof.bytes[..16]);
    who.append(n.name[..]);
    put_entry(n.heap, n.peers[0].parcels, who, 0);
    n.step = 0;
    n.calling = -1;
    n.state = State.Joining;
}

// ── Nearby ──────────────────────────────────────────────────────────────────────────────

let CALLS = "AGONCALL";
fn call_out(n: Net&, s: session::Session&) {                                // host: once a second, to everybody in the same network
    if n.by_hand || n.now - n.called < 1000.0 { return; }
    if n.call < 0 { n.call = c_open(CALL, true); }
    n.called = n.now;
    if n.mark == 0 { n.mark = random_seed(); }
    var t: u8[>..] = [];
    call_text(n, s, t);
    let ok = c_shout(n.call, CALL, t);
}
fn call_text(n: const Net&, s: const session::Session&, t: u8[>..]&) {
    t.append(CALLS);
    t.push(VERSION);
    binary::write_u16le(t, port(n) as! u16);
    t.push(session::people(s).len as! u8);
    t.push(clamp(session::rule(s, "players"), 1.0, 16.0) as! u8);
    binary::write_u64le(t, n.mark);
    t.push(n.name.len as! u8);
    t.append(n.name[..]);
    t.append(n.world[..]);
}
fn look_around(n: Net&) {                                                  // in every frame while the page Join is open; three seconds later it stops by itself
    if n.call < 0 && !n.by_hand { n.found.clear();  n.call = c_open(CALL, true); }
    n.looks = n.now;
}
// A world says that it is open. A host with two addresses is heard twice: the first one stays, as long as it is heard.
fn heard_call(n: Net&, from: Address, one: const u8[:]) {
    if one.len < 22 || one[..8] != CALLS || one[8] != VERSION || one[21] > 24 || one.len < 22 + one[21] { return; }
    let named = 22 + one[21] as i64;
    let port, ok = binary::read_u16le(one, 9);
    let mark, ok2 = binary::read_u64le(one, 13);
    var at = from;
    at.port = port;
    let new = Nearby { mark: mark, address: at, name: one[named..min(one.len, named + 48)], host: one[22..named], players: one[11], most: one[12], heard: n.now };
    let i = n.found.find_index() { it.mark == new.mark };
    if i < 0 { if n.found.len < 64 { n.found.push(new); } }
    else if same(n.found[i].address, new.address) || n.now - n.found[i].heard > 2500.0 { n.found[i] = new; }
}
fn listen(n: Net&) {
    var from = Address { .. };
    var one: u8[>..] = [];
    for k in 0..64 {
        one.clear();
        if c_receive(n.call, from, one) < 0 { break; }
        heard_call(n, from, one);
    }
    n.found.retain() { n.now - it.heard < 4000.0 };
}

// ── Housekeeping ────────────────────────────────────────────────────────────────────────

var other: u8[>..] = [];
fn tidy_heap(n: Net&) {                                                     // only what is in use stays, packed closely
    other.clear();
    fn move(heap: const u8[:], r: Row&) {
        let at = other.len;
        other.append(heap[r.at..r.at + r.room]);
        r.at = at;
    }
    for &p in n.peers {
        if p.stage == Stage.Free { continue; }
        move(n.heap, p.orders_in.row);
        move(n.heap, p.parcels_in.row);
        move(n.heap, p.parcels.row);
    }
    n.heap.clear();
    n.heap.append(other);
}
fn count(n: Net&) {                                                         // bytes per second
    if n.now - n.since < 1000.0 { return; }
    var i: i64 = 0;  var o: i64 = 0;
    for &p in n.peers { i += p.bytes_in;  o += p.bytes_out; }
    let seconds = max((n.now - n.since) / 1000.0, 0.001);
    n.down = (max(i - n.in_before, 0) / seconds) as f32;
    n.up = (max(o - n.out_before, 0) / seconds) as f32;
    n.in_before = i;
    n.out_before = o;
    n.since = n.now;
}
