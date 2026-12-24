// src/net/peer.goose (WS8): one other device: packets with numbers, what was confirmed, what was lost, how fast the line is.
// Plan: docs/plans/ws8-packets-and-joining.md §3 and §5.
import std;
import core;
import session;
import binary;
namespace net;

let SENT = 1024;
let LARGEST = 1171;                     // bytes of frames in a packet: MOST_PACKET - HEAD - TAG
enum Stage { Free, Greeting, Asking, Choosing, Loading, In }       // said hello; the host is asked; compares the mods; gets the world; plays
struct Sent { number: i64 = 0, ms: f64 = 0.0, size: i64 = 0, a: Part = Part { .. }, b: Part = Part { .. }, open: bool = false, came: bool = false }     // open: on its way; came: the other side has it
struct Peer {
    stage: Stage = Stage.Free, connection: u64 = 0, address: Address = Address { .. }, who: core::PlayerId = core::PlayerId { slot: 255 },
    name: u8[..24] = "", own_key: core::Hash = core::Hash { .. }, picture: u32 = 0, since: f64 = 0.0,
    // the handshake: the guest's temporary key, the host's temporary secret, the welcome in case it gets lost
    guest_key: core::Hash = core::Hash { .. }, temporary: core::Hash = core::Hash { .. }, welcome: u8[..200] = [],
    key_out: core::Hash = core::Hash { .. }, key_in: core::Hash = core::Hash { .. },
    // packets
    number: i64 = 0, newest: i64 = 0, seen: u64[16] = [0; 16], unanswered: i32 = 0, came: f64 = 0.0, heard: f64 = 0.0, said: f64 = -1000.0,
    sent: Sent[1024] = [Sent { .. }; 1024], oldest: i64 = 1, answered: i64 = 0,
    // flows
    orders_in: Inflow = Inflow { .. }, parcels_in: Inflow = Inflow { .. }, orders: Orders = Orders { .. }, parcels: Outflow = Outflow { .. },
    owes_list: bool = false, list: core::Hash = core::Hash { .. }, set: u64 = 0,         // host: must still tell its list of mods; which list this guest has prepared, and its world hash
    stand: session::Stand = session::Stand { .. }, waits: bool = false, gave: bool = false, told: u64 = 0,       // host: how far this guest is; it waits for its place; was asked for its lists; which family it knows
    follows: bool = false, tick_said: f64 = -1.0e9,                               // tick_said: host: when it said last which tick is its newest
    trail: session::Trail = session::Trail { .. },         // host: gets the lists now
    // the line
    rtt: f64 = 100.0, patience: f64 = 8.0, least: f64 = 10000.0, least_before: f64 = 10000.0, least_since: f64 = 0.0,        // patience: so much later than usual a packet may come, before it counts as lost; the shortest round trip of the last 10 to 20 seconds
    window: f64 = 32768.0, on_way: i64 = 0, doubling: bool = true, was_full: bool = false,
    turn: f64 = 0.0, turn_least: f64 = 10000.0, turn_sent: i32 = 0, turn_lost: i32 = 0,                  // since the window was looked at
    losing: f64 = 0.0,                  // the part of the packets that gets lost, of the last few hundred
    bytes_in: i64 = 0, bytes_out: i64 = 0, packets_out: i64 = 0, packets_lost: i64 = 0,
}
fn shortest(p: const Peer&) -> f64 { return min(p.least, p.least_before); }
fn late_after(p: const Peer&) -> f64 { return max(p.rtt + max(p.rtt * 0.25 + 20.0, p.patience), 45.0); }
fn is_quiet(p: const Peer&, now: f64) -> bool { return now - p.heard > 1000.0; }

// ── Numbers that came ───────────────────────────────────────────────────────────────────

fn whole_number(p: const Peer&, low: u32) -> i64 { let next = p.newest + 1;  return next + (low - next as! u32) as! i32; }     // the one nearest to the next
fn has_seen(p: const Peer&, q: i64) -> bool { return q <= p.newest && (q <= p.newest - SENT || (p.seen[(q >> 6) & 15] >> (q & 63) as! u64) & 1 != 0); }
fn note_seen(p: Peer&, q: i64) {
    if q > p.newest {
        for k in max(p.newest + 1, q - SENT + 1)..q + 1 { p.seen[(k >> 6) & 15] = p.seen[(k >> 6) & 15] & ~((1 as u64) << (k & 63) as! u64); }
        p.newest = q;
    }
    p.seen[(q >> 6) & 15] = p.seen[(q >> 6) & 15] | (1 as u64) << (q & 63) as! u64;
}
fn put_answer(out: u8[>..]&, p: const Peer&, now: f64) {                    // the frame ACK
    out.push(3);
    session::put_whole(out, p.newest as! u64);
    out.push(clamp(now - p.came, 0.0, 255.0) as! u8);
    session::put_whole(out, (p.orders_in.start + p.orders_in.row.len) as! u64);        // everything before this place of the orders is here
    let bytes = if p.unanswered > 32 { 64 } else if p.unanswered > 8 { 8 } else { 2 };
    out.push(bytes as! u8);
    for i in 0..bytes {
        var b: u8 = 0;
        for k in 0..8 { let q = p.newest - 1 - i * 8 - k;  if q > 0 && has_seen(p, q) { b = b | (1 as u8) << k as! u8; } }
        out.push(b);
    }
}

// ── What became of our packets ──────────────────────────────────────────────────────────

fn get_answer(heap: u8[>..]&, p: Peer&, r: binary::Reader&, now: f64) -> bool {
    let newest, a = session::get_whole(r);
    let ago, b = binary::read_u8(r);
    let whole, d = session::get_whole(r);
    let bytes, c = binary::read_u8(r);
    if !a || !b || !c || !d || newest > p.number as! u64 || whole > p.orders.given as! u64 || bytes > 64 { return false; }
    let q = newest as! i64;
    if q > p.answered {
        let x .= p.sent[q % SENT];
        if x.number == q { measure(p, now - x.ms - ago, now); }              // also if it was given up already: then the line has become slower
        p.answered = q;
    }
    chunks_whole(p.orders, whole as! i64);
    has_arrived(p, q, now);
    for i in 0..bytes as i64 {
        let bits, ok = binary::read_u8(r);
        if !ok { return false; }
        for k in 0..8 { if (bits >> k as! u8) & 1 != 0 { has_arrived(p, q - 1 - i * 8 - k, now); } }
    }
    return true;
}
fn has_arrived(p: Peer&, q: i64, now: f64) {
    if q <= 0 { return; }
    let x .= p.sent[q % SENT];
    if x.came || x.number != q { return; }
    if x.open { p.on_way -= x.size; }
    else {                                                                  // it was only late: wait longer from now on
        p.turn_lost -= 1;
        p.packets_lost -= 1;
        let more = now - x.ms - p.rtt + 2.0;
        if more < 250.0 { p.patience = max(p.patience, more); }              // longer than that: the line was broken, nothing overtook anything
    }
    x.open = false;
    x.came = true;
    confirmed(p.parcels, x.a);
    confirmed(p.parcels, x.b);
    chunks_arrived(p.orders, q);
}
fn is_lost(p: Peer&, q: i64) {
    let x .= p.sent[q % SENT];
    if x.open && x.number == q {
        x.open = false;
        p.on_way -= x.size;
        p.turn_lost += 1;
        p.packets_lost += 1;
        lost(p.parcels, x.a);
        lost(p.parcels, x.b);
        chunks_lost(p.orders, q);
    }
    if q == p.oldest { p.oldest += 1; }
}
fn look_for_lost(p: Peer&, now: f64) {
    // Too old; or three later ones have arrived, and it is not just that they overtook it.
    let late = late_after(p);
    while p.oldest <= p.number {
        let x .= p.sent[p.oldest % SENT];
        let age = now - x.ms;
        if x.open && age < late && (p.oldest > p.answered - 3 || age < p.rtt + p.patience) { break; }
        is_lost(p, p.oldest);
    }
}
fn measure(p: Peer&, took: f64, now: f64) {
    let ms = max(took, 0.0);
    p.rtt = if p.rtt == 100.0 && p.least == 10000.0 { ms } else { p.rtt + (ms - p.rtt) * 0.125 };
    if now - p.least_since > 10000.0 { p.least_before = p.least;  p.least = 10000.0;  p.least_since = now; }
    p.least = min(p.least, ms);
    p.turn_least = min(p.turn_least, ms);
}
// How many bytes may be on their way. Orders do not wait for it, but they count.
fn steer(p: Peer&, now: f64) {
    if now - p.turn < max(p.rtt, 50.0) { return; }
    let waits = p.turn_least - shortest(p);                                 // in the routers between us
    let loses = p.turn_lost > 2 + p.turn_sent / 20;                         // more than one in twenty, and not just by chance
    p.patience = max(p.patience * 0.99, 8.0);
    if p.turn_sent > 0 { p.losing += (p.turn_lost as f64 / p.turn_sent - p.losing) * min(p.turn_sent / 200.0, 1.0); }
    if loses || (p.turn_least < 10000.0 && waits > 40.0) { p.window *= 0.7;  p.doubling = false; }
    else if p.was_full && p.turn_least < 10000.0 && waits < 15.0 { p.window *= if p.doubling { 2.0 } else { 1.1 }; }
    p.window = clamp(p.window, 8192.0, 6291456.0);
    p.turn = now;
    p.turn_least = 10000.0;
    p.turn_sent = 0;
    p.turn_lost = 0;
    p.was_full = false;
}
