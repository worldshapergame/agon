// src/net/blobs.goose (WS8): the same mods, or not at all: the host's list, files by their hash, "I have the same set". Plan:
// docs/plans/ws8-packets-and-joining.md §6b. `mods` knows what the bytes mean; nothing here does.
import std;
import core;
import host;
import session;
import binary;
namespace net;

let MOST_LIST = 1048576;
let MOST_FILE = 67108864;
let FILE_PART = 65536;                  // bytes of a file in one parcel
struct Blob { hash: core::Hash = core::Hash { .. }, at: i64 = 0, size: i64 = -1, have: i64 = 0, asked: bool = false, tries: i32 = 0 }     // bytes in Net.blobs; size -1: not known yet
struct Ask { connection: u64 = 0, hash: core::Hash = core::Hash { .. }, at: i64 = 0 }                 // host: this guest still gets this file, from byte `at` on
struct Question { peer: i32 = 0, name: u8[..24] = "", picture: u32 = 0 }

// ── What `mods` and the sheets call ─────────────────────────────────────────────────────

// Every device, whenever its own set of mods changes: what everyone must have who plays with it. Guests in the world get it, too.
fn set_manifest(n: Net&, bytes: const u8[:]) {
    if bytes.len > MOST_LIST || (n.own_list[..] == bytes) { return; }
    n.own_list.clear();
    n.own_list.append(bytes);
    for &p in n.peers { if n.hosting && p.stage != Stage.Free && p.stage != Stage.Greeting && p.stage != Stage.Asking { p.owes_list = true; } }
}
fn manifest(n: const Net&, out: u8[>..]&) -> bool {                         // guest: the host's list, until `ready` or `refuse`
    if n.hosting || !n.has_list || n.answered { return false; }
    out.append(n.their_list);
    return true;
}
fn fetch(n: Net&, hash: core::Hash) {                                       // guest
    if n.hosting || n.kept.len >= 64 || blob_of(n, hash) >= 0 { return; }
    n.kept.push(Blob { hash: hash, .. });
}
fn arrived(n: Net&, hash: core::Hash, out: u8[>..]&) -> bool {              // guest: whole; it is forgotten here then. `mods` checks it: the hash is that of the files inside, not of these bytes
    let i = n.kept.find_index() { it.size >= 0 && it.have == it.size && same(it.hash, hash) };
    if n.hosting || i < 0 { return false; }
    let b = n.kept[i];
    out.append(n.blobs[b.at..b.at + b.size]);
    n.kept.remove_at(i);
    if b.at + b.size == n.blobs.len { n.blobs.resize(b.at); }
    if n.kept.len == 0 { n.blobs.clear(); }
    return true;
}
fn fetched(n: const Net&) -> f64 {                                          // guest: how much of what it asked for is here, 0 to 1
    var have = 0.0;  var all = 0.0;
    for &b in n.kept { have += if b.size > 0 { b.have as f64 / b.size } else { 0.0 };  all += 1.0; }
    return if all == 0.0 { 1.0 } else { have / all };
}
fn ready(n: Net&, world_hash: u64) { if !n.hosting && n.has_list { n.answered = true;  n.owes_ready = true;  n.set = world_hash; } }       // guest: same set, go on
// Guest: the key of the host. Nobody can copy it: the connection only works with whoever has its secret half. For "always trust this host".
fn host_key(n: const Net&) -> core::Hash, bool { return n.peers[0].own_key, !n.hosting && n.peers[0].stage != Stage.Free && n.has_list; }
fn refuse(n: Net&) { n.wants_out = true; }                                  // guest: does not want these mods
fn wanted(n: Net&, out: core::Hash[>..]&) {                                 // host: guests ask for these
    for &a in n.asks {
        let twice = out.find_index() { same(it, a.hash) };
        if blob_of(n, a.hash) < 0 && twice < 0 { out.push(a.hash); }
    }
}
fn offer(n: Net&, hash: core::Hash, bytes: const u8[:]) {                   // host; no bytes: it does not have this file either
    if !n.hosting || bytes.len > MOST_FILE || blob_of(n, hash) >= 0 { return; }
    if n.blobs.len > 2 * MOST_FILE { n.blobs.clear();  n.kept.clear();  for &a in n.asks { a.at = 0; } }       // too much: who is in the middle of one begins again
    n.kept.push(Blob { hash: hash, at: n.blobs.len, size: bytes.len, have: bytes.len, .. });
    n.blobs.append(bytes);
}
fn everyone_has(n: const Net&, world_hash: u64) -> bool {                   // host: has every guest prepared the newest list?
    let list = core::hash_of(n.own_list);
    for &p in n.peers { if (p.stage == Stage.Loading || p.stage == Stage.In) && (p.owes_list || p.set != world_hash || !same(p.list, list)) { return false; } }
    return true;
}
fn questions(n: const Net&, out: Question[>..]&) {                          // host: who stands at the door (Net.ask)
    for &p, i in n.peers { if p.stage == Stage.Asking { out.push(Question { peer: i as! i32, name: p.name, picture: p.picture }); } }
}
fn answer(n: Net&, peer: i32, yes: bool) {
    let p .= n.peers[peer & 15];
    if !n.hosting || p.stage != Stage.Asking { return; }
    if yes { p.stage = Stage.Choosing;  p.owes_list = true;  return; }
    let no: u8[2] = [5, 4];
    put_entry(n.heap, p.parcels, no, 0);
}

// ── With each packet ────────────────────────────────────────────────────────────────────

fn has_room(p: const Peer&) -> bool { return p.parcels.parcel_count < 20 && p.parcels.row.len < max(p.window * 2.0, 262144.0) as! i64; }
fn flush_blobs(n: Net&, s: const session::Session&, i: i64) {
    let p .= n.peers[i];
    if n.hosting {
        if p.owes_list && has_room(p) {
            p.owes_list = false;
            var t: u8[>..] = [7];
            t.append(n.own_list);
            put_entry(n.heap, p.parcels, t, 0);
        }
        while has_room(p) {
            let k = n.asks.find_index() { it.connection == p.connection && blob_of(n, it.hash) >= 0 };
            if k < 0 { break; }
            let a .= n.asks[k];
            let b = n.kept[blob_of(n, a.hash)];
            let end = min(b.size, a.at + FILE_PART);
            var t: u8[>..] = [8];
            put_key(t, a.hash);
            session::put_whole(t, b.size as! u64);
            session::put_whole(t, a.at as! u64);
            t.append(n.blobs[b.at + a.at..b.at + end]);
            put_entry(n.heap, p.parcels, t, 0);
            a.at = end;
            if end == b.size { n.asks.remove_at(k); }                       // one file after the other: the parts of two never mix
        }
        return;
    }
    for &b in n.kept {
        if b.asked || !has_room(p) { continue; }
        b.asked = true;
        var t: u8[>..] = [10];
        put_key(t, b.hash);
        put_entry(n.heap, p.parcels, t, 0);
    }
    if n.owes_ready && has_room(p) {
        n.owes_ready = false;
        var t: u8[>..] = [9];
        let list = core::hash_of(n.their_list);
        put_key(t, list);
        binary::write_u64le(t, n.set);
        t.push(if n.their_list[..] == n.own_list[..] { 1 } else { 0 });
        let x = session::standing(s);
        binary::write_i64le(t, x.tick);  binary::write_u64le(t, x.mix);  binary::write_i64le(t, x.upto);  binary::write_u64le(t, x.ahead);  binary::write_u32le(t, x.age);
        put_entry(n.heap, p.parcels, t, 0);
    }
}
fn blob_of(n: const Net&, hash: const core::Hash&) -> i64 { return n.kept.find_index() { same(it.hash, hash) }; }

fn list_in(n: Net&, bytes: const u8[:]) -> bool {                           // guest: 7
    if bytes.len - 1 > MOST_LIST { return false; }
    n.their_list.clear();
    n.their_list.append(bytes[1..]);
    n.has_list = true;
    n.answered = n.their_list[..] == n.own_list[..];
    n.owes_ready = n.answered;                                              // the same list: nothing to ask, nothing to fetch
    if n.peers[0].stage == Stage.Greeting { n.peers[0].stage = Stage.Choosing; }
    if n.peers[0].stage == Stage.Choosing && !n.answered { n.state = State.AskMods; }
    return true;
}
fn file_in(n: Net&, s: session::Session&, bytes: const u8[:]) -> bool {     // guest: 8
    var r = binary::reader(bytes);
    let kind, k = binary::read_u8(r);
    var hash = core::Hash { .. };
    if !get_key(r, hash) { return false; }
    let size, a = session::get_whole(r);
    let place, b = session::get_whole(r);
    if !a || !b || size > MOST_FILE { return false; }
    let i = n.kept.find_index() { same(it.hash, hash) && it.asked && it.have != it.size };
    if i < 0 { return true; }                                               // not wanted any more
    let f .= n.kept[i];
    if size == 0 { give_up(n, s, "The host does not have a file that its mods need.");  return true; }
    if place == 0 { f.at = n.blobs.len;  f.size = size as! i64;  f.have = 0; }
    let part = bytes[r.pos..];
    if place != f.have as! u64 || size != f.size as! u64 || part.len == 0 || part.len > f.size - f.have || f.at + f.have != n.blobs.len { return false; }
    n.blobs.append(part);
    f.have += part.len;
    return true;
}
fn give_up(n: Net&, s: session::Session&, why: const u8[:]) {               // guest: leaves, and says why
    close_peer(n, 0, 1);
    say(n, why);
    it_is_over(n);
}
fn ready_in(n: Net&, s: session::Session&, i: i64, bytes: const u8[:]) -> bool {        // host: 9
    let p .= n.peers[i];
    if bytes.len != 78 { return false; }
    var r = binary::reader(bytes);
    let kind, k = binary::read_u8(r);
    var list = core::Hash { .. };
    let fine = get_key(r, list);
    let set, a = binary::read_u64le(r);
    let same_list = bytes[41] == 1;
    let mine = core::hash_of(n.own_list);
    if !same(list, mine) { return true; }                                   // my list has changed since: the new one is on its way
    p.list = list;
    p.set = if same_list { s.mods } else { set };
    if p.stage != Stage.Choosing { return true; }
    if p.set != s.mods { let no: u8[2] = [5, 5];  put_entry(n.heap, p.parcels, no, 0);  p.stage = Stage.Greeting;  p.since = n.now;  return true; }
    let tick, b = binary::read_i64le(bytes, 42);  let mix, c = binary::read_u64le(bytes, 50);  let upto, d = binary::read_i64le(bytes, 58);
    let ahead, e = binary::read_u64le(bytes, 66);  let age, f = binary::read_u32le(bytes, 74);
    p.stand = session::Stand { tick: tick, mix: mix, upto: upto, ahead: ahead, age: age };
    p.waits = true;
    if !n.gathering { admit(n, s, i); }
    return true;
}
fn asked_in(n: Net&, i: i64, bytes: const u8[:]) -> bool {                  // host: 10
    let p .= n.peers[i];
    if bytes.len != 33 || p.stage == Stage.Greeting || p.stage == Stage.Asking { return false; }
    var r = binary::reader(bytes);
    let kind, k = binary::read_u8(r);
    var a = Ask { connection: p.connection, .. };
    if !get_key(r, a.hash) { return false; }
    var many = 0;
    for &x in n.asks { if x.connection == p.connection { many += 1; } }
    if many >= 64 { return false; }
    n.asks.push(a);
    return true;
}
// A guest that needs the state again and again calculates something differently. It must not play on in another world than the others.
// The new data of the host does not come, for example because the host has changed its mods twice meanwhile and this device has only the newest ones.
// The missing ticks cannot run then. After twenty seconds the whole world comes once more: it already runs with the newest ones.
fn mind_the_data(n: Net&, s: session::Session&) {
    if !session::waits_for_data(s) || s.again { n.data_ms = -1.0;  return; }
    if n.data_ms < 0.0 { n.data_ms = n.now; }
    if n.now - n.data_ms < 20000.0 { return; }
    n.data_ms = -1.0;
    host::log(2, "the changed mods of the host are still not here after 20 s: the world comes once more");
    session::ask_again(s);
}
fn count_repairs(n: Net&, s: session::Session&) {
    if s.differed.len <= n.differed { n.differed = s.differed.len;  return; }
    n.differed = s.differed.len;
    let last = s.differed[s.differed.len - 1];
    host::log(2, str("tick ", last.tick, " was another one here than at the host, in part ", last.part, ": the world comes once more"));
    for k in 1..5 { n.repairs[k - 1] = n.repairs[k]; }
    n.repairs[4] = n.now;
    if n.repairs[0] > 0.0 && n.now - n.repairs[0] < 120000.0 { give_up(n, s, "This device calculates the world differently than the host. Please report this."); }
}
