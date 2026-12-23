// src/session/fetch.goose (WS8): files of pieces travel to whoever lacks them. docs/MULTIPLAYER.md §4, plan docs/plans/ws8-packets-and-joining.md §6d.
//
// An order names a piece by its hash. The host orders it only when it has the file, and when all guests have it, too. It waits two seconds for a guest
// that does not answer, a minute for one that is getting the file. A guest that still lacks it then waits with the tick that needs it, as for a list.
import std;
import core;
import binary;
namespace session;

let PIECE_PART: i64 = 32768;            // bytes of a file in one parcel
let NO_ANSWER = 120;                    // ticks the host waits for a guest that does not say whether it has a piece
let FOR_OTHERS = 3600;                  // and for one that is just getting it: a new piece that comes later is better than a guest that stands still
let NOTHING_CAME = 600;                 // ticks without a byte from whoever wants to place something: it is given up
let AT_ONCE = 4;                        // files the host takes at the same time: 4 of 16 MB are enough for the memory of a phone
enum ErrandKind { Part, Known }
struct Errand { to: u8 = 0, kind: ErrandKind = ErrandKind.Part, hash: u64 = 0, at: i64 = 0 }           // what this device still has to say; a guest has only one to talk to
struct Fetch { hash: u64 = 0, size: i64 = -1, at: i64 = 0, have: i64 = 0, since: i64 = 0 }              // what comes from this slot, or to a guest: always slot 0. Bytes in Session.fetched. since: the last sign of life

fn bit(slot: u8) -> u32 { return (1 as u32) << (slot & 15); }
fn known_at(s: const Session&, hash: u64) -> i64 { return s.pieces.find_index() { it.hash == hash }; }
fn piece_of(c: const Command&) -> u64 { return match c { PlacePiece x => x.file, _ => 0 }; }
fn without_piece(o: Order&) { match o.command { PlacePiece x => { o.command = Command.PlacePiece { id: x.id, file: 0, to: x.to }; }, _ => {} } }      // refused by everybody alike: nobody has number 0
fn fetch_end(s: Session&, slot: i64) { s.fetches[slot] = Fetch { since: s.tick, .. };  for &f in s.fetches { if f.hash != 0 { return; } }  s.fetched.clear(); }
fn fetches_under_way(s: const Session&) -> i64 { var n = 0;  for &f in s.fetches { if f.hash != 0 { n += 1; } }  return n; }
fn fetch_forget(s: Session&, slot: u8) {                                      // somebody else has this slot now, or it has a new connection
    fetch_end(s, slot);
    s.errands.retain() { it.to != slot };
    for &p in s.pieces { p.has = p.has & ~bit(slot);  p.told = p.told & ~bit(slot);  p.gets = p.gets & ~bit(slot); }
}
fn fetch_forget_all(s: Session&) { for i: u8 in 0..16 { fetch_forget(s, i); }  s.hinted.clear(); }

// Must this order still wait? Asked for every order when a list is made.
fn waits_for_piece(s: Session&, o: Order&, t: i64) -> bool {
    let hash = piece_of(o.command);
    if hash == 0 { return false; }
    let i = known_at(s, hash);
    if i < 0 {
        if s.role != Role.Host || o.from.slot > 15 || o.from.slot == s.me.slot || !allowed(s, o.from, o.command) { without_piece(o);  return false; }
        if o.tick == 0 { o.tick = t; }
        if s.fetches[o.from.slot].hash == 0 && fetches_under_way(s) >= AT_ONCE { o.tick = t; }      // it is not this guest's fault that it has to queue
        if t - max(o.tick, s.fetches[o.from.slot].since) > NOTHING_CAME { without_piece(o);  fetch_end(s, o.from.slot);  return false; }
        return true;
    }
    if s.role != Role.Host { return false; }
    let p .= s.pieces[i];
    var most: i64 = 0;
    for slot: u8 in 0..16 { if s.guests[slot].how == Coming.Follows && s.guests[slot].joined && p.has & bit(slot) == 0 { most = max(most, if p.gets & bit(slot) != 0 { FOR_OTHERS } else { NO_ANSWER }); } }
    if most == 0 { return false; }
    if p.since == 0 { p.since = t; }
    return t - p.since < most;
}
// Guest: does the list of this tick need a file that is not here yet?
fn lacks_piece(s: const Session&, t: i64) -> bool {
    for &o in s.ahead { if o.tick == t { let hash = piece_of(o.command);  if hash != 0 && known_at(s, hash) < 0 { return true; } } }
    return false;
}
fn wanted_piece(s: const Session&, who: core::PlayerId) -> u64 {
    if s.role == Role.Guest {
        for &o in s.ahead { let hash = piece_of(o.command);  if hash != 0 && known_at(s, hash) < 0 { return hash; } }
        for hash in s.hinted { if known_at(s, hash) < 0 { return hash; } }
        return 0;
    }
    if fetches_under_way(s) >= AT_ONCE { return 0; }
    for &o in s.inbox {
        let hash = piece_of(o.command);
        if o.from.slot == who.slot && hash != 0 && known_at(s, hash) < 0 && allowed(s, who, o.command) { return hash; }
    }
    return 0;
}

// The next thing to say to `who`: 5 send me this piece, 6 a part of one, 7 do you have this piece?, 8 I have it. False: nothing now.
fn piece_parcel(s: Session&, who: core::PlayerId, out: u8[>..]&) -> bool {
    if who.slot > 15 { return false; }
    let guest = s.role == Role.Guest;
    let slot: u8 = if guest { 0 } else { who.slot };
    if s.fetches[slot].hash == 0 {
        let hash = wanted_piece(s, who);
        if hash != 0 {
            s.fetches[slot] = Fetch { hash: hash, since: s.tick, .. };
            out.push(5);
            binary::write_u64le(out, hash);
            return true;
        }
    }
    if !guest && s.guests[slot].how == Coming.Follows {
        for &o in s.inbox {
            let i = known_at(s, piece_of(o.command));
            if i < 0 || (s.pieces[i].told | s.pieces[i].has) & bit(slot) != 0 { continue; }
            s.pieces[i].told = s.pieces[i].told | bit(slot);
            out.push(7);
            binary::write_u64le(out, s.pieces[i].hash);
            return true;
        }
    }
    let k = s.errands.find_index() { it.to == slot };
    if k < 0 { return false; }
    let e .= s.errands[k];
    match e.kind {
        Known => { out.push(8);  binary::write_u64le(out, e.hash);  s.errands.remove_at(k);  return true; },
        Part => {},
    }
    let file, there = known_piece(s, e.hash);                               // not there: size 0 says so
    let end = min(file.len, e.at + PIECE_PART);
    out.push(6);
    binary::write_u64le(out, e.hash);
    put_whole(out, file.len as! u64);
    put_whole(out, e.at as! u64);
    out.append(file[e.at..end]);
    e.at = end;
    if end == file.len { s.errands.remove_at(k); }
    return true;
}
// Such a parcel has arrived. False: damaged, or nobody of this game writes such a thing.
fn take_piece_parcel(s: Session&, from: core::PlayerId, kind: u8, r: binary::Reader&) -> bool {
    let guest = s.role == Role.Guest;
    let slot: u8 = if guest { 0 } else { from.slot & 15 };
    let hash, ok = binary::read_u64le(r);
    if !ok || hash == 0 { return false; }
    if kind == 5 {
        var many = 0;
        for &e in s.errands { if e.to == slot { many += 1;  if e.kind == ErrandKind.Part && e.hash == hash { return true; } } }
        if many >= 64 { return false; }
        s.errands.push(Errand { to: slot, hash: hash, .. });
        let i = known_at(s, hash);
        if i >= 0 { s.pieces[i].gets = s.pieces[i].gets | bit(slot); }
        return true;
    }
    if kind == 7 {
        if !guest { return false; }
        if known_at(s, hash) >= 0 { s.errands.push(Errand { kind: ErrandKind.Known, hash: hash, .. });  return true; }
        if s.hinted.len < 256 && !contains(s.hinted, hash) { s.hinted.push(hash); }
        return true;
    }
    if kind == 8 {
        let i = known_at(s, hash);
        if guest { return false; }
        if i >= 0 { s.pieces[i].has = s.pieces[i].has | bit(slot); }
        return true;
    }
    let size, a = get_whole(r);
    let at, b = get_whole(r);
    if !a || !b { return false; }
    let f .= s.fetches[slot];
    if f.hash != hash { return true; }                                       // not wanted any more
    if size == 0 || size > MOST_PIECE { no_piece(s, from, slot, hash);  return true; }
    if f.size < 0 { f.size = size as! i64;  f.at = s.fetched.len;  s.fetched.resize(f.at + f.size, 0); }
    let part = r.data[r.pos..];
    if size != f.size as! u64 || at != f.have as! u64 || part.len == 0 || part.len > f.size - f.have { return false; }
    s.fetched[f.at + f.have..f.at + f.have + part.len].copy_from(part);
    f.have += part.len;
    f.since = s.tick;
    if f.have < f.size { return true; }
    if learn(s, s.fetched[f.at..f.at + f.size]) != hash { no_piece(s, from, slot, hash);  return true; }
    let i = known_at(s, hash);
    if guest { s.errands.push(Errand { kind: ErrandKind.Known, hash: hash, .. });  s.hinted.retain() { it != hash }; } else { s.pieces[i].has = s.pieces[i].has | bit(slot); }
    fetch_end(s, slot);
    return true;
}
// The other side does not have it, or it is no piece: the host lets everybody refuse the order; a guest asks for the whole state, which has all files.
fn no_piece(s: Session&, from: core::PlayerId, slot: u8, hash: u64) {
    fetch_end(s, slot);
    if s.role == Role.Guest { s.hinted.retain() { it != hash };  if lacks_piece(s, s.tick + 1) { s.says = 4;  s.again = true; }  return; }
    for &o in s.inbox { if o.from.slot == from.slot && piece_of(o.command) == hash { without_piece(o); } }
}
