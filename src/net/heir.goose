// src/net/heir.goose (WS8): the host goes away and another device goes on; somebody comes back and keeps its world.
// Plan: docs/plans/ws8-packets-and-joining.md §6c.
import std;
import os;
import core;
import session;
import binary;
namespace net;

let HOST_AWAY = 5000.0;                 // milliseconds without a packet: the host has vanished
let REFUSED = 3;                        // so many times the host's device has said that no program listens there: its game is gone, and not this device's own line
let CALL_EACH = 4000.0;                 // so long one candidate is called, then the one after it
let GATHER = 1500.0;                    // so long a new host waits for newer lists
struct Heir {                           // somebody of this world: Net.family by place in the world
    here: bool = false, key: core::Hash = core::Hash { .. }, right: session::Right = session::Right.Builder,
    can: bool = false, address: Address = Address { .. },                   // is connected and has the whole world, so it could be the next host
}

// ── The host tells who is here ──────────────────────────────────────────────────────────

fn may_go_on(s: const session::Session&) -> bool { return session::rule(s, "goes_on") > 0.0; }
fn remember(n: Net&, s: const session::Session&) {                          // host: what is known of everybody, before it is told or used
    if n.told_ms >= 0.0 && n.now - n.told_ms < 250.0 { return; }
    n.told_ms = n.now;
    if !n.has_secret && may_go_on(s) { let fine = random_bytes(n.secret[..]);  n.has_secret = true; }
    let own = public_key(n.own);
    for &x in n.family { x.can = false; }
    n.family[session::me(s).slot & 15] = Heir { here: true, key: own, .. };
    for &p in n.peers {
        if p.who.slot > 15 || p.stage != Stage.In { continue; }
        n.family[p.who.slot].can = p.follows && n.now - p.heard < 2000.0;
        n.family[p.who.slot].address = p.address;
    }
    for &x in session::people(s) { if x.who.slot < 16 { n.family[x.who.slot].right = x.right; } }
    n.telling.clear();
    n.telling.push(11);
    if !may_go_on(s) { n.has_secret = false;  return; }                      // one byte: forget what you know
    n.telling.push((if n.nearby { 1 } else { 0 }) + (if n.ask { 2 } else { 0 }));
    n.telling.push(right_number(n.right));
    n.telling.append(n.secret[..]);
    for &x, slot in n.family {
        if !x.here { continue; }
        n.telling.push(slot as! u8);
        n.telling.push(right_number(x.right));
        n.telling.push(if x.can { 1 } else { 0 });
        put_key(n.telling, x.key);
        n.telling.append(x.address.ip[..]);
        binary::write_u16le(n.telling, x.address.port);
    }
}
fn right_number(r: session::Right) -> u8 { return match r { Owner => 0, Builder => 1, Player => 2, Watcher => 3 }; }
fn right_of(v: u8) -> session::Right { return if v == 0 { session::Right.Owner } else if v == 1 { session::Right.Builder } else if v == 2 { session::Right.Player } else { session::Right.Watcher }; }
fn family_in(n: Net&, bytes: const u8[:]) -> bool {                         // guest: 11
    if bytes.len == 1 { n.has_secret = false;  for &x in n.family { x = Heir { .. }; }  return true; }        // nobody may go on without the host
    if bytes.len < 19 || (bytes.len - 19) % 53 != 0 { return false; }
    n.nearby = bytes[1] & 1 != 0;
    n.ask = bytes[1] & 2 != 0;
    n.right = right_of(bytes[2]);
    for i in 0..16 { n.secret[i] = bytes[3 + i]; }
    n.has_secret = true;
    for &x in n.family { x = Heir { .. }; }
    var at = 19;
    while at < bytes.len {
        if bytes[at] > 15 { return false; }
        let x .= n.family[bytes[at]];
        x.here = true;
        x.right = right_of(bytes[at + 1]);
        x.can = bytes[at + 2] == 1;
        for i in 0..32 { x.key.bytes[i] = bytes[at + 3 + i]; }
        for i in 0..16 { x.address.ip[i] = bytes[at + 35 + i]; }
        let port, ok = binary::read_u16le(bytes, at + 51);
        x.address.port = port;
        at += 53;
    }
    return true;
}

// ── A guest has lost its host ───────────────────────────────────────────────────────────

fn can_go_on(n: const Net&, s: const session::Session&) -> bool { return n.has_secret && session::role(s) == session::Role.Guest && s.ready && s.worlds > 0; }
fn farewell(n: Net&) { if !n.said_goodbye { n.said_goodbye = true;  n.lost_ms = n.now; } }      // the host has said that it goes: nobody waits
// The candidate number `k`: who the host has named, then the others by their places. -1: there is none.
fn candidate(n: const Net&, s: const session::Session&, k: i64) -> i64 {
    var many = 0;
    let named = s.host.slot as i64;
    if named != n.host_slot && n.family[named & 15].can { if k == 0 { return named; }  many = 1; }
    for &x, slot in n.family {
        if !x.can || slot == n.host_slot || (slot == named && many == 1 && named != n.host_slot) { continue; }
        if many == k { return slot; }
        many += 1;
    }
    return -1;
}
fn listen(n: Net&, on: bool) { if on != n.listens { n.listens = on;  n.refused = 0;  c_hear_refusals(n.socket, on); } }      // a host never does: one guest that is gone would disturb sending to the others
// Guest: is it certain that the game of the host does not run any more? Only its device can say so, and only while it is on and reachable.
fn is_gone(n: Net&, silence: f64) -> bool {
    listen(n, silence > 1500.0 && n.peers[0].stage != Stage.Free);
    if n.listens { n.refused += c_refusals(n.socket, n.peers[0].address); }
    return n.refused >= REFUSED;
}
fn mind_the_host(n: Net&, s: session::Session&) {                           // guest, once per frame
    if !can_go_on(n, s) || n.host_slot < 0 { return; }
    if s.host.slot != n.seen_host { n.seen_host = s.host.slot;  if s.host.slot != n.host_slot { farewell(n); } }        // that tick has run
    let p .= n.peers[0];
    let silence = if n.said_goodbye { HOST_AWAY + n.now - n.lost_ms } else if p.stage == Stage.Free { KEEP_MS } else { n.now - p.heard };
    let gone = is_gone(n, silence);
    if silence < HOST_AWAY {
        if n.calling >= 0 || n.waits_for_call { stop_calling(n);  n.state = if p.stage == Stage.In { State.In } else { State.Loading }; }
        return;
    }
    var many = 0;
    while candidate(n, s, many) >= 0 { many += 1; }
    if n.said_goodbye && (many == 0 || n.now - n.lost_ms > KEEP_MS) || many == 0 && p.stage == Stage.Free {
        n.peers[0] = Peer { .. };
        say(n, "The host has stopped sharing this world.");
        it_is_over(n);
        return;
    }
    if many == 0 { return; }
    if p.stage == Stage.Greeting || p.stage == Stage.Choosing || p.stage == Stage.Asking { return; }         // somebody has answered
    let k = ((silence - HOST_AWAY) / CALL_EACH) as! i64 % many;
    let slot = candidate(n, s, k);
    if slot == session::me(s).slot {
        if n.calling >= 0 { stop_calling(n); }
        n.waits_for_call = !s.again;                                        // a world that is not right does not lead
        if n.said_goodbye && session::memory_comes(s, n.now - n.lost_ms) { return; }
        if n.waits_for_call && (n.said_goodbye || many == 1 && (gone || silence > KEEP_MS - 2000.0)) { take_over(n, s); }
        return;
    }
    if n.calling != slot { call(n, slot); }
}
fn stop_calling(n: Net&) { n.calling = -1;  n.step = 0;  n.has_wanted = false;  n.addresses.clear();  n.waits_for_call = false; }
fn it_is_over(n: Net&) { stop_calling(n);  n.host_slot = -1;  n.said_goodbye = false;  n.has_secret = false;  n.state = State.Lost; }      // sent away or refused: this device does not go on, not even as a host
fn family_proof(n: const Net&, key: const core::Hash&) -> Mix { var t: u8[>..] = [];  t.append("agon family");  put_key(t, key);  return mix(n.secret[..], t); }      // the secret itself never travels in the open
fn call(n: Net&, slot: i64) {
    n.addresses.clear();
    n.addresses.push(n.family[slot].address);
    let fine = random_bytes(n.hidden.bytes[..]);
    n.wanted = n.family[slot].key;
    n.has_wanted = true;
    n.calling = slot;
    n.step = 1;
    n.begun = -1.0;
    n.last_try = -1000000.0;
    n.state = State.Joining;
}

// ── The next host ───────────────────────────────────────────────────────────────────────

fn begin_lists(n: Net&, s: const session::Session&) {                       // the flow of orders begins a little in the past, for those who have missed some
    n.lists.clear();
    n.places.clear();
    n.lists_start = 0;
    n.first_place = max(max(session::oldest_list(s), s.tick - 1900), 1);
    n.listed = n.first_place - 1;
    n.age = s.age;
}
fn take_over(n: Net&, s: session::Session&) {
    listen(n, false);
    let before = n.host_slot;
    stop_calling(n);
    for &p in n.peers { p = Peer { .. }; }
    n.blobs.clear();  n.kept.clear();  n.asks.clear();
    begin_lists(n, s);
    n.hosting = true;
    n.said_goodbye = false;
    n.gathering = true;
    n.gather_until = n.now + GATHER;
    n.missing = 0;
    for &x, slot in n.family { if x.can && slot != before && slot != session::me(s).slot { n.missing = n.missing | (1 as u32) << slot as! u32; } }
    n.missing_until = n.now + KEEP_MS;
    n.host_slot = -1;
    n.told_ms = -1.0;
    n.problem = "";
    n.state = State.Hosting;
}
fn after_host(n: Net&, s: session::Session&) {                              // host, once per frame: newer lists, and who has not come
    if n.gathering {
        var all = true;
        for slot in 0..16 {
            if (n.missing >> slot as! u32) & 1 == 0 { continue; }
            let i = n.peers.find_index() { it.waits && same(it.own_key, n.family[slot].key) };
            if i < 0 || n.peers[i].stand.upto > s.ahead_to && n.peers[i].stand.age == s.age { all = false; }
        }
        for &p in n.peers {
            if !p.waits || p.gave || p.stand.age != s.age || p.stand.upto <= s.ahead_to { continue; }
            p.gave = true;
            var t: u8[>..] = [12];
            binary::write_i64le(t, s.ahead_to);
            put_entry(n.heap, p.parcels, t, 0);
        }
        if (!all && n.now < n.gather_until) || s.tick < s.ahead_to || s.open { return; }
        session::lead(s);
        n.gathering = false;
        for i in 0..PEERS { if n.peers[i].waits { admit(n, s, i); } }
    }
    if n.missing == 0 { return; }
    for &p in n.peers { if p.who.slot < 16 { n.missing = n.missing & ~((1 as u32) << p.who.slot); } }
    if n.now < n.missing_until { return; }
    for slot in 0..16 { if (n.missing >> slot as! u32) & 1 != 0 { session::gone(s, core::PlayerId { slot: slot as! u8 }); } }
    n.missing = 0;
}
fn lists_asked(n: Net&, s: const session::Session&, bytes: const u8[:]) -> bool {       // guest: 12
    let tick, ok = binary::read_i64le(bytes, 1);
    if !ok || bytes.len != 9 { return false; }
    var t: u8[>..] = [13];
    binary::write_i64le(t, tick);
    session::lists_after(s, tick, t);
    put_entry(n.heap, n.peers[0].parcels, t, 0);
    return true;
}
fn lists_given(n: Net&, s: session::Session&, bytes: const u8[:]) -> bool {             // the next host: 13
    if !n.gathering { return true; }
    let tick, ok = binary::read_i64le(bytes, 1);
    if !ok { return false; }
    var r = binary::reader(bytes);
    r.pos = 9;
    var t = tick + 1;
    while r.pos < bytes.len {
        let size, a = session::get_whole(r);
        if !a || size > (bytes.len - r.pos) as! u64 { return false; }
        let one = bytes[r.pos..r.pos + size as! i64];
        r.pos += size as! i64;
        if !session::take_packed(s, t, one) { return false; }
        t += 1;
    }
    return true;
}
// Somebody has shown who it is and has the same mods: a place in the world, its old one if it was here before.
fn admit(n: Net&, s: session::Session&, i: i64) {
    let p .= n.peers[i];
    p.waits = false;
    let name = if p.name.len > 0 { p.name[..] } else { "Guest" };
    let before = n.family.find_index() { it.here && same(it.key, p.own_key) };
    var who = core::PlayerId { slot: if before < 0 { 255 } else { before as! u8 } };
    for j in 0..PEERS { if j != i && n.peers[j].stage != Stage.Free && same(n.peers[j].own_key, p.own_key) { n.peers[j] = Peer { .. }; } }      // its connection of before
    if before < 0 || !session::welcome_back(s, who, name, n.family[before].right, p.stand) {
        let new, room = session::expect(s, name, n.right);
        if !room { let no: u8[2] = [5, 3];  put_entry(n.heap, p.parcels, no, 0);  p.stage = Stage.Greeting;  p.since = n.now;  return; }
        who = new;
        n.family[who.slot] = Heir { here: true, key: p.own_key, right: n.right, .. };
    }
    n.family[who.slot].can = false;
    p.who = who;
    p.stage = Stage.Loading;
    let yes: u8[4] = [3, who.slot, if session::goes_on(s, who) { 1 } else { 0 }, session::me(s).slot];
    put_entry(n.heap, p.parcels, yes, 0);
}

// ── The host goes on purpose ────────────────────────────────────────────────────────────

fn next_host(n: Net&, s: const session::Session&) -> i64 {                  // the lowest place that has the whole world
    n.told_ms = -1.0;
    remember(n, s);
    for &x, slot in n.family { if x.can && slot != session::me(s).slot { return slot; } }
    return -1;
}
// Writes the last list. False: nobody can go on, or nobody may.
fn say_goodbye(n: Net&, s: session::Session&) -> bool {
    if !n.hosting || n.gathering || session::role(s) != session::Role.Host || !may_go_on(s) { return false; }
    let heir = next_host(n, s);
    if heir < 0 { return false; }
    hand_memory(n, s, heir);
    list_orders(n, s);
    var one: u8[>..] = [];
    let tick = session::last_list(s, core::PlayerId { slot: heir as! u8 }, one);
    if tick != n.listed + 1 { return false; }
    n.places.push(n.lists_start + n.lists.len);
    session::put_whole(n.lists, one.len as! u64);
    n.lists.append(one);
    n.listed = tick;
    return true;
}
fn memory_out(n: Net&, s: session::Session&, p: Peer&) {                    // what mods remember, for the guests
    while has_room(p) {
        var one: u8[>..] = [4];
        if !session::memory_parcel(s, p.who, one) { return; }
        put_entry(n.heap, p.parcels, one, 0);
    }
}
fn hand_memory(n: Net&, s: session::Session&, heir: i64) {                   // now, because with the next tick this device may be the host no more
    session::hurry_memory(s, core::PlayerId { slot: heir as! u8 });
    for &p in n.peers { if p.stage == Stage.In && p.who.slot as i64 == heir { memory_out(n, s, p); } }
}
fn everybody_knows(n: const Net&) -> bool {                                 // has every guest confirmed all lists, and what mods remember?
    for &p in n.peers { if p.stage == Stage.In && n.now - p.heard < 2000.0 && (p.parcels.parcel_count > 0 || p.orders.base + p.orders.arrived < n.lists_start + n.lists.len) { return false; } }
    return true;
}
// The owner takes the world back, or the host gives it to somebody and stays. Called on the host.
fn give(n: Net&, s: session::Session&, who: core::PlayerId) -> bool {
    n.told_ms = -1.0;
    remember(n, s);
    if !n.hosting || n.gathering || who.slot > 15 || who.slot == session::me(s).slot || !n.family[who.slot].can || !may_go_on(s) { return false; }
    hand_memory(n, s, who.slot);
    session::submit_world(s, session::Command.NewHost { who: who }, 0);
    return true;
}
fn step_down(n: Net&, s: session::Session&) {                               // that tick has run: this device is a guest now
    if n.steps_down < 0.0 { n.steps_down = n.now; }
    if !everybody_knows(n) && n.now - n.steps_down < 600.0 { return; }
    n.steps_down = -1.0;
    for &p in n.peers { p = Peer { .. }; }
    n.hosting = false;
    n.host_slot = session::me(s).slot;
    n.seen_host = s.host.slot;
    n.lost_ms = n.now;
    n.said_goodbye = true;
    n.state = State.Joining;
}
