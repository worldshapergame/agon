// src/mods/memory.goose (WS2): what mods remember. State goes into the world with every tick, and comes back when the world is another one.
// State, Shared and Local also cross from one unit to the next, when a mod was changed. For mod makers: docs/MODDING.md §5.
// Plan: docs/plans/ws2-manager-packs-and-bridge.md §2.6. The other side: agon_keep, agon_news, agon_fresh, agon_restore in native/mod/loader.goose.
import std;
import data;
import host;
import session;
namespace mods;

let STATE: i32 = 0;   let SHARED: i32 = 1;   let LOCAL: i32 = 2;  // what: which memory of a mod
let LARGE: i64 = 4096;                                            // bytes; a State larger than this is looked at every 64 ticks
struct Memory { id: u8[..48] = "", what: i32 = 0, at: i64 = 0, len: i64 = 0 }
var memories: Memory[>..] = [];   var memory: u8[>..] = [];       // from the unit that stopped last, in the form of data::save_state
var restored: u8[>..] = [];                                       // for the unit that asks; lives until the next answer
var marked: i64 = -1;                                             // the tick in the section mods:at, as this device wrote it

fn section_of(id: const u8[:]) -> u8[..64] { var t: u8[..64] = []; data::say(t, "mod:", id); return t; }
fn forget_memories() { memories.clear(); memory.clear(); }
fn memory_of(id: const u8[:], what: i32) -> i64 { for i in memories.len { if memories[i].id == id && memories[i].what == what { return i; } } return -1; }

// The unit gave the memory of one mod. last: it stops now. Returns the bytes it takes when saved, 0: it cannot be saved.
fn take_memory(s: session::Session&, id: const u8[:], what: i32, bytes: const u8[:], last: bool) -> i64 {
    var saved: u8[>..] = [];
    if !data::save_state(bytes, saved) { host::log(3, str("the memory of ", id, " cannot be saved")); return 0; }
    if what == STATE { session::keep(s, section_of(id), saved); }
    if last {
        memories.push(Memory { id: id, what: what, at: memory.len, len: saved.len });
        memory.append(saved);
    }
    return saved.len;
}
// What the unit gets for one mod. empty: how this memory looks in the unit that runs now, with its start values. from_world: only what the
// world knows counts, because it is another world now. Nothing: the mod begins with its start values.
fn give_memory(s: const session::Session&, id: const u8[:], what: i32, empty: const u8[:], from_world: bool) -> const u8[:] {
    restored.clear();
    var saved: u8[>..] = [];
    let i = if from_world { -1 } else { memory_of(id, what) };
    if i >= 0 { saved.append(memory[memories[i].at..memories[i].at + memories[i].len]); }
    else if what != STATE || !session::kept(s, section_of(id), saved) { return restored[..]; }
    if !data::load_state(saved, empty, restored) {
        restored.clear();
        host::log(2, str("what ", id, " remembered is damaged: it begins anew"));
    }
    return restored[..];
}

// The section mods:at holds the tick after which State was handed over. In another world, or after going back in time, it is another one.
fn is_another_world(s: const session::Session&) -> bool {
    var bytes: u8[>..] = [];
    var at: i64[>..] = [];
    return !session::kept(s, "mods:at", bytes) || !data::unraw(bytes, at) || at.len != 1 || at[0] != marked;
}
fn mark_world(s: session::Session&, tick: i64) {
    var bytes: u8[>..] = [];
    data::raw(tick, bytes);
    session::keep(s, "mods:at", bytes);
    marked = tick;
}
