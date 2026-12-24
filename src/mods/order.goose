// src/mods/order.goose (WS2): from the active pack to the mods that really run, in load order, with one sentence for every mod that cannot.
// For players: docs/MODDING.md §10, §16. Plan: docs/plans/ws2-manager-packs-and-bridge.md §2.3.
import std;
import core;
import data;
import .library;
import .packs;
namespace mods;

let API: i64 = 1;                                                 // of the mod API (docs/MODDING.md §14)
struct Running { at: i32 = 0, entry: i32 = 0 }                    // its places in `installed` and in `active.entries`
struct Trouble { id: u8[..48] = "", text: u8[..200] = "" }
var running: Running[>..] = [];                                   // the running set, first to last: the later one wins
var troubles: Trouble[>..] = [];                                  // of those that are on and cannot run
var held = false;                                                 // after a crash: nothing runs until the player decides
var base_dir: u8[..64] = "assets/base";                           // the data of the game; tests have their own

fn trouble(id: const u8[:], text: const u8[:]) {
    var t = Trouble { .. };
    data::say(t.id, id);
    data::say(t.text, text);
    troubles.push(t);
}
fn trouble_of(id: const u8[:]) -> const u8[:] { for &t in troubles { if t.id == id { return t.text[..]; } } return ""; }
fn name_of(id: const u8[:]) -> u8[..48] {                         // for sentences: its name, or its id when it is not here
    let at = find_mod(id, "");
    var name: u8[..48] = [];
    if at >= 0 { name = installed[at].name; } else { for &m in installed { if m.id == id && name.len == 0 { name = m.name; } } if name.len == 0 { data::say(name, id); } }
    return name;
}

// Called after every change of the pack or of the library.
fn arrange() {
    running.clear();
    troubles.clear();
    if held { return; }
    var set: Running[>..] = [];                                   // in the order of the player; nothing is wrong with these so far
    for i in active.entries.len {
        let e .= active.entries[i];
        if !e.on { continue; }
        let at = find_mod(e.id, e.hash);
        if at < 0 { trouble(e.id, if e.hash.len > 0 && find_mod(e.id, "") >= 0 { "this version of it is not on this device" } else { "it is not on this device" }); continue; }
        let why = unfit(installed[at]);
        if why.len > 0 { trouble(e.id, why); } else { set.push(Running { at: at, entry: i as! i32 }); }
    }
    leave_out_clashing(set);
    leave_out_lacking(set);
    while set.len > 0 {
        var next = -1;
        for i in set.len { if next < 0 && !waits(set, i) { next = i; } }                     // one that waited comes right after what it waited for
        if next >= 0 { running.push(set[next]); set.remove_at(next); }
        else { leave_out_circle(set); leave_out_lacking(set); }
    }
}
fn unfit(m: const Installed&) -> u8[..200] {                      // why this mod cannot run at all
    var t: u8[..200] = [];
    var game: u8[>..] = [];
    core::version(game);
    if m.problem.len > 0 { data::say(t, m.problem); }
    else if !fits_range(game, text_in(m, "game")) { data::say(t, "it needs Agon ", range_in_words(text_in(m, "game"))); }
    else if number_in(m, "api") > API { data::say(t, "it needs a newer Agon"); }
    return t;
}
fn number_in(m: const Installed&, field: const u8[:]) -> i64 {
    let n = paper_of(m, field);
    return if n > 0 && papers[n].is == data::Is.Number { papers[n].number as! i64 } else { 0 };
}
fn place_in(set: const Running[:], id: const u8[:]) -> i64 { for i in set.len { if installed[set[i].at].id == id { return i; } } return -1; }

fn leave_out_clashing(set: Running[>..]&) {                       // of two that must not be on together the later one stays off
    var i = 1;
    while i < set.len {
        var with = -1;
        for k in i { if with < 0 && (names(set[i].at, "clashes", set[k].at) || names(set[k].at, "clashes", set[i].at)) { with = k; } }
        if with < 0 { i += 1; continue; }
        trouble(installed[set[i].at].id, str("it cannot be on together with ", installed[set[with].at].name));
        set.remove_at(i);
    }
}
fn names(at: i32, field: const u8[:], other: i32) -> bool {       // does the list `field` of one mod name the other one?
    var yes = false;
    data::each(paper(), paper_of(installed[at], field)) { n => if data::text_of(paper(), n) == installed[other].id { yes = true; } };
    return yes;
}

// One without what it needs is left out, then those that need it, and so on.
fn leave_out_lacking(set: Running[>..]&) {
    var again = true;
    while again {
        again = false;
        var i = 0;
        while i < set.len {
            let why = lacking(set, i);
            if why.len == 0 { i += 1; continue; }
            trouble(installed[set[i].at].id, why);
            set.remove_at(i);
            again = true;
        }
    }
}
fn lacking(set: const Running[:], i: i64) -> u8[..200] {
    var t: u8[..200] = [];
    data::each(paper(), paper_of(installed[set[i].at], "needs")) { n =>
        let id = data::key_of(paper(), n);
        let range = data::text_of(paper(), n);
        var at = place_in(set, id);
        for &r in running { if installed[r.at].id == id { at = r.at; } }
        if t.len > 0 { }
        else if at < 0 {
            data::say(t, "it needs ", name_of(id));
            if range_in_words(range).len > 0 { data::say(t, " ", range_in_words(range)); }
            data::say(t, if trouble_of(id).len > 0 { ", which cannot run" } else if find_mod(id, "") >= 0 { ", which is off" } else { ", which is not on this device" });
        } else {
            let there .= installed[if place_in(set, id) >= 0 { set[at].at } else { at as! i32 }];
            if !fits_range(there.version, range) { data::say(t, "it needs ", there.name, " ", range_in_words(range)); data::say(t, ", and ", there.version, " is on"); }
        }
    };
    return t;
}
fn waits(set: const Running[:], i: i64) -> bool {                 // something it needs is not placed yet
    var yes = false;
    data::each(paper(), paper_of(installed[set[i].at], "needs")) { n => if place_in(set, data::key_of(paper(), n)) >= 0 { yes = true; } };
    return yes;
}
fn leave_out_circle(set: Running[>..]&) {                         // everybody waits for somebody: follow it until one comes again
    var way: i64[>..] = [];
    var here = 0;
    while !contains(way[..], here) {
        way.push(here);
        var next = here;
        data::each(paper(), paper_of(installed[set[here].at], "needs")) { n => let p = place_in(set, data::key_of(paper(), n)); if p >= 0 { next = p; } };
        here = next;
    }
    while way[0] != here { way.remove_at(0); }                    // those that only lead into the circle
    var t: u8[..200] = [];
    for i in way.len {
        if i > 0 { data::say(t, ", "); }
        data::say(t, installed[set[way[i]].at].name, " needs ", installed[set[way[(i + 1) % way.len]].at].name);
    }
    if way.len == 1 { t.clear(); data::say(t, "it needs itself"); }
    for w in way { trouble(installed[set[w].at].id, t); }
    sort(way[..]) { a, b => a > b };
    for w in way { set.remove_at(w); }
}

// What data::open() gets: the base game, the running set, and the player's own values last. So a source is the place in `running` + 1.
fn sources(out: data::Source[>..]&) {
    out.clear();
    var game: u8[>..] = [];
    core::version(game);
    var base = data::Source { id: "agon.base" };
    data::say(base.dir, base_dir);
    data::say(base.version, game);
    out.push(base);
    for &r in running {
        let m .= installed[r.at];
        out.push(data::Source { id: m.id, version: m.version, dir: m.dir });
    }
    out.push(data::Source { id: "me", dir: "me" });
}

// ── what the player asks before a change ────────────────────────────────────────────────

struct Want { id: u8[..48] = "", at: i32 = -1 }                   // at: in `installed`, -1: not on this device

// What has to be turned on too when this mod is turned on, also what those need.
fn wants(at: i32, out: Want[>..]&) {
    out.clear();
    var open: i32[>..] = [];
    open.push(at);
    var i = 0;
    while i < open.len {
        let m .= installed[open[i]];
        i += 1;
        data::each(paper(), paper_of(m, "needs")) { n =>
            var w = Want { .. };
            data::say(w.id, data::key_of(paper(), n));
            var known = w.id == installed[at].id;
            for &o in out { if o.id == w.id { known = true; } }
            let e = entry_of(active, w.id);
            if !known && (e < 0 || !active.entries[e].on) {
                w.at = find_mod(w.id, if e >= 0 { active.entries[e].hash[..] } else { "" });
                out.push(w);
                if w.at >= 0 { open.push(w.at); }
            }
        };
    }
}
// Which mods that run now would stop when this one is turned off.
fn needed_by(id: const u8[:], out: Want[>..]&) {
    out.clear();
    var off: u8[..48][>..] = [];
    var first: u8[..48] = [];
    data::say(first, id);
    off.push(first);
    var i = 0;
    while i < off.len {
        let gone = off[i];
        i += 1;
        for &r in running {
            let m .= installed[r.at];
            var hit = false;
            data::each(paper(), paper_of(m, "needs")) { n => if data::key_of(paper(), n) == gone { hit = true; } };
            for &o in off { if o == m.id { hit = false; } }
            if hit { off.push(m.id); out.push(Want { id: m.id, at: r.at }); }
        }
    }
}

// Moves an entry of the pack. Returns why it cannot be there; "": done.
fn move_entry(from: i64, to: i64) -> u8[..200] {
    var t: u8[..200] = [];
    if from < 0 || to < 0 || from >= active.entries.len || to >= active.entries.len { return t; }
    let me = active.entries[from];
    let step = if to > from { 1 } else { -1 };
    var i = from;
    while i != to && t.len == 0 {                                 // the ones it passes
        i += step;
        let other = active.entries[i];
        if !me.on || !other.on { continue; }
        let first = if step > 0 { me } else { other };            // before the move
        let second = if step > 0 { other } else { me };
        if needs(second, first) { data::say(t, name_of(first.id), " has to stay before ", name_of(second.id), ", which needs it"); }
    }
    if t.len > 0 { return t; }
    active.entries.remove_at(from);
    active.entries.insert_at(to, me);
    pack_changed();
    return t;
}
fn needs(a: const Entry&, b: const Entry&) -> bool {
    let at = find_mod(a.id, a.hash);
    var yes = false;
    if at >= 0 { data::each(paper(), paper_of(installed[at], "needs")) { n => if data::key_of(paper(), n) == b.id { yes = true; } }; }
    return yes;
}

// Sort for me: `needs` first, then `after`, then what a mod brings; what is equal stays as the player had it.
fn sort_for_me() {
    var left: Entry[>..] = copy(active.entries);
    active.entries.clear();
    while left.len > 0 {
        var best = -1;
        for hints in [true, false] {
            for i in left.len { if (best < 0 || rank(left[i]) < rank(left[best])) && !behind(left, i, hints) { best = i; } }
            if best >= 0 { break; }
        }
        if best < 0 { best = 0; }                                 // a circle; arrange() tells about it
        active.entries.push(left[best]);
        left.remove_at(best);
    }
    pack_changed();
}
fn behind(left: const Entry[:], i: i64, hints: bool) -> bool {    // somebody who has to come before it is still left
    let at = find_mod(left[i].id, left[i].hash);
    if at < 0 { return false; }
    var yes = false;
    for k in left.len {
        if k == i { continue; }
        data::each(paper(), paper_of(installed[at], "needs")) { n => if data::key_of(paper(), n) == left[k].id { yes = true; } };
        if hints { data::each(paper(), paper_of(installed[at], "after")) { n => if data::text_of(paper(), n) == left[k].id { yes = true; } }; }
    }
    return yes;
}
fn rank(e: const Entry&) -> i64 {                                 // libraries, materials, parts, tools, rules, code, screen, language
    let at = find_mod(e.id, e.hash);
    if at < 0 { return 99; }
    let order: u8[..12][] = ["materials", "parts", "tools", "rules", "terrain", "pieces", "worlds", "code", "patches", "shaders", "light", "sounds", "ui", "controls", "text"];
    if tagged(installed[at], "library") { return 0; }
    for i in order.len { if tagged(installed[at], str("has:", order[i])) { return i + 1; } }
    return 0;
}
