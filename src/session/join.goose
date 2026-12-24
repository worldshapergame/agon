// src/session/join.goose (WS8): what goes between the sessions of a host and its guests: own commands, the state for somebody who joins, check values.
// Plan: docs/plans/ws8-packets-and-joining.md §6. `net` carries it and does not know what it is.
//
// A guest gets a snapshot, which is a world file with one state, and then follows the lists from the next tick on. A guest that finds
// another check value than the host asks for a new snapshot: the same way once more.
import std;
import core;
import world;
import matter;
import logic;
import binary;
namespace session;

let IMAGE_PART: i64 = 65536;                  // bytes of a snapshot in one parcel
enum Coming { No, Waits, Gets, Follows }        // waits for a snapshot; is getting it; has it and runs along
struct Guest {
    how: Coming = Coming.No, name: u8[..24] = "", right: Right = Right.Player, joined: bool = false,
    first: i64 = 0,                     // the tick after its snapshot
    size: i64 = 0, posted: i64 = 0,     // bytes of the snapshot; how many parcels have arrived
    at: i64 = 0, trail: Trail = Trail { .. },      // where its snapshot lies in Session.image; how the first list after it is packed
    knows: i64 = 0, reads: bool = false, read: i64 = 0,       // what mods remember, memory.goose: all up to this stamp; is reading a round, so far
    round: u32 = 0,                     // counts the snapshots it was promised: parcels of an older one do not count
}
// Host: the snapshots that somebody still reads, one behind the other in Session.image. Whoever comes while a friend on a slow line is still reading gets one of
// its own, or the same one if it is fresh. (Until 24 December everybody waited until the slowest had read to the end.)
struct Image { at: i64 = 0, size: i64 = 0, tick: i64 = 0, stamp: i64 = 0, age: u32 = 0, trail: Trail = Trail { .. }, only: u8 = 255 }      // only: with holes, for this guest alone (repair.goose)
let IMAGES = 6;                         // at most so many at once
let FRESH: i64 = 120;                   // ticks: up to this age one is handed to the next guest, too, who runs the lists since then by itself
struct Parcel { id: u32 = 0, urgent: bool = false }

// ── Own commands ────────────────────────────────────────────────────────────────────────

// Guest: all commands after number `after`, as one packed list. Returns the newest number; the same as `after`: there is nothing new.
fn pack_commands(s: const Session&, after: u32, trail: Trail&, out: u8[>..]&) -> u32 {
    var new: Order[>..] = [];
    for &o in s.waiting { if o.seq > after { new.push(copy(o)); } }
    if new.len == 0 { return after; }
    put_list(out, new, trail);
    return new[new.len - 1].seq;
}
// Guest: is there something new that should not wait for the next packet? Walking, drawing and carrying go on; everything else is one deed.
fn has_deed(s: const Session&, after: u32) -> bool {
    for &o in s.waiting {
        let deed = match o.command { Pose => false, StrokePoint => false, Hold h => !h.on, _ => true };
        if deed && o.seq > after { return true; }
    }
    return false;
}
// Host: such a list. False: damaged, or no guest of this game writes such a thing.
fn take_commands(s: Session&, from: core::PlayerId, bytes: const u8[:], trail: Trail&) -> bool {
    var list: Order[>..] = [];
    var r = binary::reader(bytes);
    if !get_list(r, 0, list, trail, 65536) || r.pos != bytes.len { return false; }
    for &o in list {
        if o.from.slot != from.slot || !fits(o.command) || for_host_only(o.command) { return false; }
        let taken = receive(s, o);                                             // no: it is not in the world yet, or sends far too much
    }
    return true;
}

// ── Host: who comes ─────────────────────────────────────────────────────────────────────

// A slot for a guest, who gets the world from now on and appears in it when it can act. False: the world is full.
fn expect(s: Session&, name: const u8[:], right: Right) -> core::PlayerId, bool {
    let most = s.rules[PLAYERS];
    for slot: u8 in 0..16 {
        if slot >= most { break; }
        let who = core::PlayerId { slot: slot };
        if person(s, who) != null || is_coming(s, who) || s.guests[slot].how != Coming.No { continue; }
        s.heard[slot] = 0;
        fetch_forget(s, slot);
        forget_named(s, slot);
        s.guests[slot] = Guest { how: Coming.Waits, name: fitted_name(name), right: right, .. };
        s.wish_image = true;
        return who, true;
    }
    return core::PlayerId { slot: 255 }, false;
}
fn send_again(s: Session&, who: core::PlayerId) {                                      // the whole state once more
    let g .= s.guests[who.slot & 15];
    if g.how == Coming.No { return; }
    g.how = Coming.Waits;
    g.posted = 0;
    g.first = 0;
    g.round += 1;
    forget_named(s, who.slot & 15);
    s.wish_image = true;
}
fn first_list(s: const Session&, who: core::PlayerId) -> i64 { return if who.slot > 15 { 0 } else { s.guests[who.slot].first }; }     // the first tick whose list this guest needs; 0: not known yet

fn let_images_go(s: Session&) {                                                        // those that nobody reads any more
    var i = s.images.len;
    while i > 0 {
        i -= 1;
        let x = s.images[i];
        let reader = s.guests.find_index() { it.how == Coming.Gets && it.at == x.at };
        if reader >= 0 { continue; }
        for k in x.at..s.image.len - x.size { s.image[k] = s.image[k + x.size]; }
        s.image.resize(s.image.len - x.size);
        s.images.remove_at(i);
        for &y in s.images { if y.at > x.at { y.at -= x.size; } }
        for &g in s.guests { if g.how == Coming.Gets && g.at > x.at { g.at -= x.size; } }
    }
}
fn waits(s: const Session&) -> bool { for &g in s.guests { if g.how == Coming.Waits { return true; } }  return false; }
fn hand_out(s: Session&, x: const Image&) {                                            // to all who wait for such a one
    for &g, slot in s.guests {
        if g.how != Coming.Waits || (if x.only > 15 { named(s, slot) } else { x.only != slot }) { continue; }
        g.how = Coming.Gets;
        g.first = x.tick + 1;
        g.size = x.size;
        g.at = x.at;
        g.trail = x.trail;
        g.posted = 0;
        g.reads = false;
        g.knows = x.stamp;                                                             // memory.goose
    }
}
// Called by autosave: a snapshot for those who wait. True: it has the save machinery for itself now.
fn make_image(s: Session&, w: const world::World&, m: matter::Matter&, c: const logic::Circuit&) -> bool {
    if s.images.len > 0 { let_images_go(s); }
    if s.wish_image && !s.saving && !s.image_comes {
        for k in 0..s.images.len {
            let x = s.images[k];
            if x.only > 15 && x.age == s.age && s.tick >= x.tick && s.tick - x.tick <= FRESH { hand_out(s, x); }
        }
        if !waits(s) { s.wish_image = false;  return false; }
        if s.images.len >= IMAGES { return false; }                                    // somebody has to finish first
        s.wish_image = false;
        s.image_comes = true;
        let old = s.touched;
        capture(s, w, m, c, "");
        s.touched = old;
        s.image_stamp = s.stamp;
        let trail, there = trail_before(s, s.tick + 1);
        s.image_trail = trail;
    }
    if !s.image_comes { return false; }
    for k in 0..64 { if save_some(s, m) { break; } }                                   // somebody waits for it: 4 MB per frame
    if s.saving { return true; }
    s.image_comes = false;
    for k: u8 in 0..17 {                                                               // first those who lack only a part, each its own; then one for all the others
        let own = k < 16;
        if own && (s.guests[k].how != Coming.Waits || !named(s, k)) || !own && !waits(s) { continue; }
        var whole: u8[>..] = [];
        var pieces: u64[>..] = [];
        if s.newest < 0 || !one_state_for(s, s.newest, if own { k } else { 255 }, whole, pieces) {        // the file could not be written: once more in the next frame, if somebody still waits
            s.no_image += 1;
            s.wish_image = waits(s);
            return true;
        }
        s.no_image = 0;
        let x = Image { at: s.image.len, size: whole.len, tick: s.save_tick, stamp: s.image_stamp, age: s.age, trail: s.image_trail, only: if own { k } else { 255 } };
        s.image.append(whole);
        s.images.push(x);
        hand_out(s, x);
        if own { forget_named(s, k); }
    }
    return true;
}

// Host: the world could not be written ten times in a row (a full disk), so nobody can get it. Then `net` tells those who wait.
fn cannot_show(s: Session&) -> bool { if s.no_image < 10 { return false; }  s.no_image = 0;  return true; }

// ── Parcels ─────────────────────────────────────────────────────────────────────────────
// Host → guest: 1 a part of a snapshot, 2 a check value. Guest → host: 3 I can follow now, 4 I have another check value, send it again. Both: 5 to 8, files of pieces: fetch.goose.
// Host → guest: 9 what mods remember: memory.goose.
fn parcel_id(slot: u8, round: u32, number: i64) -> u32 { return (slot as u32 << 24) | (round & 15) << 20 | (number & 0xfffff) as! u32; }
fn is_wanted(s: const Session&, id: u32) -> bool {                                     // does this parcel on its way still count?
    return if s.role == Role.Guest { s.says == id } else { (id >> 20) & 15 == s.guests[(id >> 24) & 15].round & 15 };
}

// The parcel for `to` after `index` others that are on their way. False: there is none now.
fn parcel(s: const Session&, to: core::PlayerId, index: i32, out: u8[>..]&) -> Parcel, bool {
    if s.role == Role.Guest {
        if index > 0 || s.says == 0 { return Parcel { .. }, false; }
        out.push(s.says);
        put(out, s.tick);
        if s.says == 4 { put_mine(out, s); }
        return Parcel { id: s.says, urgent: true }, true;
    }
    if to.slot > 15 || (s.guests[to.slot].how != Coming.Gets && s.guests[to.slot].how != Coming.Follows) { return Parcel { .. }, false; }
    let g .= s.guests[to.slot];
    let number = g.posted + index;
    let parts = (g.size + IMAGE_PART - 1) / IMAGE_PART;
    let id = parcel_id(to.slot, g.round, number);
    if number < parts {
        out.push(1);
        put(out, g.first - 1);
        put_whole(out, g.size as! u64);
        put_whole(out, (number * IMAGE_PART) as! u64);
        if number == 0 { out.push(to.slot);  put(out, g.trail); }
        out.append(s.image[g.at + number * IMAGE_PART..g.at + min(g.size, (number + 1) * IMAGE_PART)]);
        return Parcel { id: id }, true;
    }
    let k, there = check(s, (g.first / 30 + 1 + number - parts) * 30);
    if !there { return Parcel { .. }, false; }
    out.push(2);
    put(out, k.tick);
    out.push(k.have);
    for x in k.part { binary::write_u64le(out, x); }
    return Parcel { id: id }, true;
}
fn posted(s: Session&, id: u32) {                                                      // that parcel has arrived
    if s.role == Role.Guest { if s.says == id { s.says = 0; }  return; }
    let g .= s.guests[(id >> 24) & 15];
    if id != parcel_id(((id >> 24) & 15) as! u8, g.round, g.posted) { return; }        // of a snapshot that is not wanted any more
    g.posted += 1;
    if g.how == Coming.Gets && g.posted * IMAGE_PART >= g.size { g.how = Coming.Follows; }
}
fn take_parcel(s: Session&, from: core::PlayerId, bytes: const u8[:]) -> bool {        // used by the next tick; false: damaged
    var r = binary::reader(bytes);
    let kind, ok = binary::read_u8(r);
    if !ok { return false; }
    match kind {
        1 => { return take_part(s, bytes, r); },
        2 => {
            var k = Check { .. };
            let good = get(r, k.tick);
            let have, there = binary::read_u8(r);
            if !good || !there { return false; }
            k.have = have;
            for &x in k.part { let v, fine = binary::read_u64le(r);  if !fine { return false; }  x = v; }
            if s.host_checks.len < 256 && !s.again { s.host_checks.push(k); }
            return true;
        },
        3 => {
            if s.role == Role.Guest || from.slot > 15 { return false; }
            let g .= s.guests[from.slot];
            if g.joined || g.how == Coming.No { return true; }
            g.joined = true;
            s.inbox.push(Order { from: core::PlayerId { slot: 255 }, command: Command.Join { person: Person { who: from, name: g.name, right: g.right, at: beside(s, from.slot), .. } }, .. });
            return true;
        },
        4 => {
            if s.role == Role.Guest || from.slot > 15 { return false; }
            send_again(s, from);
            var tick: i64 = 0;
            return get(r, tick) && take_mine(s, from.slot, r, bytes.len);
        },
        5, 6, 7, 8 => { return take_piece_parcel(s, from, kind, r); },
        9 => { return take_memory(s, bytes, r); },
        _ => { return false; },
    }
}
fn take_part(s: Session&, bytes: const u8[:], r: binary::Reader&) -> bool {
    var tick: i64 = 0;
    let a = get(r, tick);
    let size, b = get_whole(r);
    let at, c = get_whole(r);
    if !a || !b || !c || size > 2147483648 || at != s.arriving.len as! u64 && at != 0 { return false; }
    if at == 0 {
        s.arriving.clear();
        s.memory.clear();  s.memory_here = false;                                      // this state is newer
        let slot, d = binary::read_u8(r);
        if !d || slot > 15 || !get(r, s.image_trail) { return false; }
        s.image_me = core::PlayerId { slot: slot };
    }
    s.arriving.append(bytes[r.pos..]);
    s.arriving_size = size as! i64;
    s.arriving_tick = tick;
    if s.arriving.len > s.arriving_size { return false; }
    s.arrived = s.arriving.len == s.arriving_size;
    return true;
}
fn arriving(s: const Session&) -> f64 { return if s.arriving_size == 0 { 0.0 } else { s.arriving.len * 1.0 / s.arriving_size }; }       // 0 to 1, for the page "Loading"

// Guest: the snapshot is whole. Called by run_tick, which has everything that is needed.
fn follow(s: Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&) {
    s.arrived = false;
    if s.mine.len > 0 {
        let good = fill_in(s);
        s.mine.clear();  s.mine_bytes.clear();
        if !good { s.all_please = true;  s.says = 4;  s.again = true;  return; }         // everything, please
        s.repaired = s.arriving_tick;
    }
    let again = s.role == Role.Guest && s.ready && s.worlds > 0;
    if !again { save(s, w, m, c); }                                                     // the own world that was open
    let own = s.own;
    // It went on while the snapshot was on its way: the lists after the snapshot are needed once more.
    var later: Order[>..] = [];
    var upto = if again { s.ahead_to } else { 0 };
    let age = s.age;
    let trail = s.ahead_trail;
    if again {
        for t in s.arriving_tick + 1..s.tick + 1 {
            let some, there = list(s, t);
            if !there { upto = 0;  break; }
            for &o in some { later.push(copy(o)); }
        }
        for &o in s.ahead { later.push(copy(o)); }
    }
    var differed: Verdict[>..] = [];
    if again { differed.append(s.differed); }
    var files: Known[>..] = [];  var bytes: u8[>..] = [];  var errands: Errand[>..] = [];  // own pieces that the host does not have yet
    if again { for &p in s.pieces { files.push(copy(p)); }  bytes.append(s.contents);  for &e in s.errands { errands.push(e); } }
    let worlds = if again { s.worlds } else { 0 };
    forget(s);
    s.held.append(s.arriving);
    s.arriving.clear();
    let place = if is_world_file("", s.held) { index_before("", s.held, s.held.len) } else { -1 };
    if place < 0 || !load_state(s, w, m, c, place) || s.tick != s.arriving_tick {
        forget(s);
        say_trouble(s, "The world did not arrive whole.");
        s.role = Role.Guest;
        s.says = 4;
        s.again = true;
        s.all_please = true;
        return;
    }
    s.end = s.held.len;
    set_role(s, Role.Guest);
    s.me = s.image_me;
    s.own = max(own, s.seats[s.me.slot].last);
    s.ahead_trail = s.image_trail;
    s.trail = s.image_trail;
    if s.age == age && upto > s.tick {                                                  // not if the host went back to a save point: those lists are of another history
        for &o in later { if o.tick > s.tick { s.ahead.push(copy(o)); } }
        s.ahead_to = upto;
        s.ahead_trail = trail;
    }
    s.differed.append(differed);
    for &p in files { if known_at(s, p.hash) < 0 { let known = learn(s, bytes[p.at..p.at + p.size]); } }
    for &e in errands { s.errands.push(e); }
    s.worlds = worlds + 1;
    s.says = 3;
}
fn ask_again(s: Session&) { s.says = 4;  s.again = true;  s.host_checks.clear(); }        // guest: the whole world once more, please
// Guest, after each tick: are my check values the host's?
fn compare_host(s: Session&) {
    while s.host_checks.len > 0 {
        let x = s.host_checks[0];
        let k, there = check(s, x.tick);
        if !there { if x.tick > s.tick - 60 { return; }  s.host_checks.remove_at(0);  continue; }        // later; or from before my snapshot
        s.host_checks.remove_at(0);
        s.compared += 1;
        let part = differs(k, x);
        if part < 0 { continue; }
        s.differed.push(Verdict { tick: x.tick, part: part });
        s.says = 4;
        s.again = true;
        s.host_checks.clear();
        return;
    }
}

// ── The host goes away; somebody comes back: plan §6c ───────────────────────────────────

let CATCH_UP: i64 = 1800;                     // ticks that somebody may have missed and still goes on in its own world
struct Stand { tick: i64 = 0, mix: u64 = 0, upto: i64 = 0, ahead: u64 = 0, age: u32 = 0 }     // the tick that ran last, the mixture of all orders up to it; the newest list, the mixture of those that have not run

fn pack_ahead(s: const Session&, t: i64, trail: Trail&, out: u8[>..]&) {                  // the list of a tick that has not run yet, as the host packed it
    var some: Order[>..] = [];
    for &o in s.ahead { if o.tick == t { some.push(copy(o)); } }
    put_list(out, some, trail);
}
fn standing(s: const Session&) -> Stand {                                              // guest: how far am I? tick 0: I have no world of a host
    if s.role != Role.Guest || !s.ready || s.worlds == 0 || s.again || s.arrived { return Stand { .. }; }
    var x = Stand { tick: s.tick, mix: s.mix, upto: s.ahead_to, age: s.age, .. };
    var trail = s.trail;
    for t in s.tick + 1..s.ahead_to + 1 {
        var bytes: u8[>..] = [];
        pack_ahead(s, t, trail, bytes);
        x.ahead = hash_combine(x.ahead, ::hash(bytes[..]));
    }
    return x;
}
fn same_past(s: const Session&, x: const Stand&) -> bool {                              // host: is that my world, only a little earlier?
    if x.tick <= 0 || x.age != s.age || x.upto < x.tick || x.upto > s.tick || s.tick - x.upto > CATCH_UP { return false; }
    let mix, there = mix_at(s, x.tick);
    if !there || mix != x.mix { return false; }
    var ahead: u64 = 0;
    for t in x.tick + 1..x.upto + 1 {
        let bytes, ok = packed(s, t);
        if !ok { return false; }
        ahead = hash_combine(ahead, ::hash(bytes));
    }
    let next, ok = packed(s, x.upto + 1);
    return ahead == x.ahead && (ok || x.upto == s.tick);
}
// Host: somebody who was player `who` before is here again. False: the place belongs to somebody else now, or there is none.
fn welcome_back(s: Session&, who: core::PlayerId, name: const u8[:], right: Right, x: const Stand&) -> bool {
    if s.role != Role.Host || who.slot > 15 || who.slot == s.me.slot { return false; }
    let there = person(s, who) != null;
    if !there && (who.slot >= s.rules[PLAYERS] || is_coming(s, who) || s.guests[who.slot].how != Coming.No) { return false; }
    s.inbox.retain() { match it.command { Leave y => y.who.slot != who.slot, _ => true } };      // not gone after all
    let round = s.guests[who.slot].round + 1;
    fetch_forget(s, who.slot);
    s.guests[who.slot] = Guest { how: Coming.Waits, name: fitted_name(name), right: right, joined: there, round: round, .. };
    if same_past(s, x) { s.guests[who.slot].how = Coming.Follows;  s.guests[who.slot].first = x.upto + 1; } else { s.wish_image = true; }
    s.heard[who.slot] = if there { s.seats[who.slot].last } else { 0 };
    return true;
}
fn goes_on(s: const Session&, who: core::PlayerId) -> bool { return who.slot < 16 && s.guests[who.slot].how == Coming.Follows; }        // needs no new state
fn going_on(s: Session&, who: core::PlayerId, same_world: bool) {                       // guest: a host has let this device in; its own world goes on, or is not wanted any more
    if s.role != Role.Guest || s.worlds == 0 { return; }
    if !same_world { s.worlds = 0;  s.says = 0;  s.host_checks.clear();  return; }        // the next state is taken as if this were the first one
    s.me = who;
    fetch_forget_all(s);
    s.says = 3;
    s.host_checks.clear();
}
// Guest: all lists after a tick that this device has, for the next host. Size and bytes of each.
fn lists_after(s: const Session&, tick: i64, out: u8[>..]&) {
    if s.role != Role.Guest || tick >= s.ahead_to || tick + 1 < oldest_list(s) { return; }
    for t in tick + 1..s.tick + 1 {
        let bytes, ok = packed(s, t);
        put_whole(out, bytes.len as! u64);
        out.append(bytes);
    }
    var trail = s.trail;
    for t in s.tick + 1..s.ahead_to + 1 {
        var bytes: u8[>..] = [];
        pack_ahead(s, t, trail, bytes);
        if t <= tick { continue; }
        put_whole(out, bytes.len as! u64);
        out.append(bytes);
    }
}
// This device orders from the next tick on. All lists of the old host must have run.
fn lead(s: Session&) {
    let old = s.host;
    use_memory(s);
    s.memory.clear();  s.memory_tick = s.tick;
    set_role(s, Role.Host);
    s.says = 0;  s.again = false;  s.host_checks.clear();
    for &g in s.guests { g = Guest { .. }; }
    fetch_forget_all(s);
    if old.slot == s.me.slot { return; }                                                // the old host has ordered it itself
    s.inbox.push(Order { from: core::PlayerId { slot: 255 }, command: Command.NewHost { who: s.me }, .. });
    if person(s, old) != null { s.inbox.push(Order { from: core::PlayerId { slot: 255 }, command: Command.Leave { who: old }, .. }); }
}
// Host that goes: the list of one more tick, which it does not run itself. Returns that tick; 0: not possible now.
fn last_list(s: Session&, heir: core::PlayerId, out: u8[>..]&) -> i64 {
    if s.role != Role.Host || s.open || !s.ready || person(s, heir) == null { return 0; }
    let t = s.tick + 1;
    s.inbox.push(Order { from: core::PlayerId { slot: 255 }, command: Command.NewHost { who: heir }, .. });
    s.inbox.push(Order { from: core::PlayerId { slot: 255 }, command: Command.Leave { who: s.me }, .. });
    s.now.clear();
    take_inbox(s, t);
    var trail = s.trail;
    put_list(out, s.now, trail);
    s.now.clear();
    set_role(s, Role.Guest);                                                            // without a list it runs no tick any more
    return t;
}
