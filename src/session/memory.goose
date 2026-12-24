// src/session/memory.goose (WS8): what mods remember (State, the sections of `keep`) goes from the host to the guests, so that the next host has it.
// Only the host runs world code. docs/MULTIPLAYER.md §9, plan docs/plans/ws8-packets-and-joining.md §6e.
//
// Every one to ten seconds the host makes a round (often when it is small): the names of all sections, and the bytes of those that somebody does not have yet. The next round waits until
// everybody has read this one. If nobody may go on without the owner, and nobody may keep a copy, no round is made. A guest takes a round only when it is whole, so all sections are of the same tick.
import std;
import core;
import binary;
namespace session;

let MEMORY_EACH = 600;                  // at most so many ticks between two rounds
let MEMORY_SOON = 60;                   // at least so many
let MEMORY_FLOW = 16;                   // between them: bytes per tick for one guest, 1 KB/s. Most mods remember little, then only a second is lost
let MEMORY_PART = 65536;                // bytes in one parcel
let GOES_ON = rule_index("goes_on");    let COPIES = rule_index("copies");

fn begin_round(s: Session&, only: i64) {                                      // only: a slot, for whoever leads next; -1: everybody
    var least = s.stamp;
    for &g, slot in s.guests {
        g.reads = g.how == Coming.Follows && g.knows < s.stamp && (only < 0 || only == slot);
        g.read = 0;
        if g.reads { least = min(least, g.knows); }
    }
    s.memory_tick = s.tick;
    s.memory_stamp = s.stamp;
    s.memory_here = false;
    s.memory.clear();
    if least == s.stamp { return; }                                          // nothing is new
    put_whole(s.memory, s.keeps.len as! u64);
    for &k in s.keeps {
        put_text(s.memory, k.name);
        if k.stamp <= least { s.memory.push(0);  continue; }                 // as before
        put_whole(s.memory, k.size as! u64 + 1);
        s.memory.append(s.kept_bytes[k.from..k.from + k.size]);
    }
}
// Host: the next part for this guest. False: nothing now.
fn memory_parcel(s: Session&, to: core::PlayerId, out: u8[>..]&) -> bool {
    if s.role != Role.Host || to.slot > 15 || (s.rules[GOES_ON] <= 0.0 && s.rules[COPIES] <= 0.0) { return false; }      // nobody will ever need it
    if s.tick >= s.memory_tick + clamp(s.memory.len / MEMORY_FLOW, MEMORY_SOON, MEMORY_EACH) || s.tick < s.memory_tick {
        var busy = false;
        for &x in s.guests { if x.reads && x.how == Coming.Follows { busy = true; } }
        if !busy { begin_round(s, -1); }
    }
    let g .= s.guests[to.slot];
    if !g.reads || g.how != Coming.Follows { return false; }
    let end = min(s.memory.len, g.read + MEMORY_PART);
    out.push(9);
    put_whole(out, s.memory.len as! u64);
    put_whole(out, g.read as! u64);
    out.append(s.memory[g.read..end]);
    g.read = end;
    if end == s.memory.len { g.reads = false;  g.knows = s.memory_stamp; }
    return true;
}
// Host: this guest leads soon, so it gets the newest now. Whoever is in the middle of a round gets all of it from the next host.
fn hurry_memory(s: Session&, heir: core::PlayerId) { if s.role == Role.Host { begin_round(s, heir.slot); } }

// Guest: a part has arrived. False: damaged.
fn take_memory(s: Session&, bytes: const u8[:], r: binary::Reader&) -> bool {
    let size, a = get_whole(r);
    let at, b = get_whole(r);
    if s.role == Role.Host || !a || !b || size == 0 || size > 1073741824 || at != 0 && at != s.memory.len as! u64 { return false; }
    if at == 0 { s.memory.clear(); }
    s.memory_here = false;
    s.memory_size = size as! i64;
    s.memory.append(bytes[r.pos..]);
    if s.memory.len > s.memory_size { return false; }
    if s.memory.len == s.memory_size { s.memory_here = read_memory(s, false);  s.memory_tick = s.tick;  return s.memory_here; }
    return true;
}
// The next host, before it leads: is the newest of the old host still on its way? waited: milliseconds since that one has said goodbye.
fn memory_comes(s: const Session&, waited: f64) -> bool {
    if s.role != Role.Guest || s.keeps.len == 0 { return false; }
    let half = s.memory.len > 0 && s.memory.len < s.memory_size;
    return waited < (if half { 1000.0 } else if s.tick > s.memory_tick + 60 { 300.0 } else { 0.0 });
}
// Guest, before a tick: the round takes the place of what was there.
fn use_memory(s: Session&) {
    if !s.memory_here || s.role != Role.Guest { return; }
    s.memory_here = false;
    let good = read_memory(s, true);
    s.memory.clear();
}
fn read_memory(s: Session&, use: bool) -> bool {                              // use: no: is it right? Nothing changes
    var all: u8[>..] = [];
    all.append(s.memory);
    var r = binary::reader(all);
    let count, ok = get_whole(r);
    if !ok || count > 4096 { return false; }
    let old = s.touched;
    var names: u8[..56][>..] = [];
    for i in 0..count as! i64 {
        let name, a = get_text(r, 56);
        let size, b = get_whole(r);
        if !a || !b || name.len == 0 || is_own_section(name) || size > (all.len - r.pos) as! u64 + 1 { return false; }
        names.push(name);
        if size == 0 { continue; }
        let end = r.pos + size as! i64 - 1;
        if use { keep(s, name, all[r.pos..end]); }
        r.pos = end;
    }
    if r.pos != all.len { return false; }
    if !use { return true; }
    var i = 0;
    while i < s.keeps.len {                                                  // what the host does not have any more goes here, too
        let name = s.keeps[i].name;
        let there = names.find_index() { it == name };
        if there < 0 { keep(s, name, ""); } else { i += 1; }
    }
    s.touched = old;                                                         // only the owner of the world saves it
    return true;
}
