// src/mods/live.goose (WS2): from the disk into the running game: the start, saved files that take effect at once, and a start after a crash.
// For players: docs/MODDING.md §7, §18. Plan: docs/plans/ws2-manager-packs-and-bridge.md §2.4.
import std;
import core;
import host;
import data;
import .library;
import .order;
import .packs;
import .code;
import .together;
namespace mods;

let STARTING = "cache/starting";                                  // is there while a start with mods is not proven
let GOOD: i64 = 300;                                              // so many frames prove it
let PAUSE: f64 = 100.0;                                           // milliseconds between two looks at the files of own mods
var good_frames: i64 = -1;                                        // -1: nothing to prove
var taken: u32 = 0;                                               // the state of `changes` that data and code have
var told: u32 = 0;                                                // the state of the data whose mistakes stand in the log
var told_lines: u8[>..] = [];
let MOST_TOLD: i64 = 20;

fn start_all(d: data::Store&) {
    held = host::storage_time(STARTING) != 0;                     // the last start did not get through
    if held { host::log(2, "the last start with mods did not get through: this one is without them until the player decides"); }
    first_look();
    empty_bin();
    clean_cache();
    clean_guests();
    prove_start();
    take_over(d);
    begin_watch();
}
fn prove_start() {
    if held || running.len == 0 { return; }
    host::storage_write(STARTING, "a start with mods is under way");
    good_frames = 0;
}
fn got_through() {
    if good_frames < 0 { return; }
    host::storage_remove(STARTING);
    good_frames = -1;
}
export "mods_closed" fn closed() { got_through(); }               // the player closed the game: that is no crash, however short it was
fn left(events: const host::Event[:]) {                           // a phone often ends an app that is in the background, without a word
    if good_frames > 30 { for &e in events { match e { Focus f => { if !f.focused { got_through(); } }, _ => {}, } } }
}
enum AfterCrash { WithoutMods, WithoutLast, Again }
fn decide(d: data::Store&, what: AfterCrash) {                    // what the player chose on the page after a crash
    host::storage_remove(STARTING);
    if what == AfterCrash.WithoutMods { return; }
    held = false;
    if what == AfterCrash.WithoutLast { let e = last_changed(); if e >= 0 { active.entries[e].on = false; } }
    pack_changed();
    prove_start();
}
fn last_changed() -> i64 {                                        // the entry that is on and changed or was turned on last
    var best: i64 = -1;
    var time: i64 = 0;
    for i in active.entries.len {
        let e .= active.entries[i];
        let at = find_mod(e.id, e.hash);
        if !e.on || at < 0 { continue; }
        let t = max(used_at(e.id), if installed[at].place == Place.Own { newest_file(installed[at].dir) } else { 0 });
        if best < 0 || t > time { best = i; time = t; }
    }
    return best;
}
fn newest_file(dir: const u8[:]) -> i64 {
    var files: Path[>..] = [];
    files_of(dir, files);
    var t: i64 = 0;
    for &f in files { t = max(t, host::storage_time(str(dir, "/", f.name))); }
    return t;
}

// Gives the running set to the data layer and orders its code. True: some data is another one now.
fn take_over(d: data::Store&) -> bool {
    taken = changes;
    let before = data::changes(d);
    var s: data::Source[>..] = [];
    var text: u8[>..] = [];
    sources(s);
    write_pack(active, text);
    data::open(d, s, text);
    want_code();
    want_hooks();
    return data::changes(d) != before;
}
// All mistakes in data, also those of the game itself: a player cannot repair those, so the page does not list them. The packages read their
// data after take_over(), so this is the first moment when all of them have.
fn log_problems(d: const data::Store&) {
    if told == data::changes(d) { return; }
    told = data::changes(d);
    let all .= data::problems(d);
    var lines: u8[>..] = [];
    var told_now: i64 = 0;
    var more: i64 = 0;
    for &p, i in all {
        if p.source == 0 && data::is_unread(d, i) { continue; }   // a field of the game itself: who reads it may not be there yet, and scripts/check_moddable.py looks at all of them
        if told_now == MOST_TOLD { more += 1; continue; }
        told_now += 1;
        let who = if p.source > 0 { str(name_of(data::source(d, p.source).id)) } else { str("Agon itself") };
        format(lines, who, ": ", place_of(p), p.text, "\n");
    }
    if more > 0 { format(lines, "and ", more, " more mistakes in data\n"); }
    if lines == told_lines { return; }                            // another file changed, and these mistakes are still the same
    for line in split(lines, '\n') { if line.len > 0 { host::log(2, line); } }
    told_lines.clear();
    told_lines.append(lines);
}
fn place_of(p: const data::Problem&) -> u8[>..] { return if p.line > 0 { str(p.file, " line ", p.line, ": ") } else { str(p.file, ": ") }; }
fn each_frame(d: data::Store&) -> bool {                          // true: packages read their data again
    log_problems(d);
    if good_frames >= 0 { good_frames += 1; if good_frames >= GOOD { got_through(); } }
    watch();
    let news = (taken != changes && may_take() && take_over(d)) || news_waiting;           // with guests here all change in the same tick
    news_waiting = false;
    code_poll();
    return news;
}

// ── saved files ─────────────────────────────────────────────────────────────────────────

// Looks at one own mod per frame: at all files of those that are on, and at the folder and the mod.json of every other one, so that a mod somebody
// puts there while the game runs is in the list too. When a whole round found other files than before, and the next round the same ones again, so
// that nobody is still writing, everything is read again.
var watch_at: i64 = 0;            var watch_next: f64 = 0.0;
var watch_sum: u64 = 0;           var watch_seen: u64 = 0;        var watch_known: u64 = 0;

var watch_list: u8[>..] = [];     var watch_line: i64 = -1;                                         // the folders in mods/, and where the next one begins; -1: a new round

fn begin_watch() { watch_line = -1; while !look_on() {} watch_known = watch_sum; watch_seen = watch_known; watch_line = -1; watch_next = host::now_ms() + PAUSE; }
fn look_on() -> bool {                                            // one mod more. True: the round is over, and watch_sum tells what it found
    if watch_line < 0 {
        watch_sum = 0;
        watch_at = 0;
        watch_line = 0;
        watch_list.clear();
        host::storage_list("mods", watch_list);
    }
    if watch_at < active.entries.len { watch_sum = mix(watch_sum, files_sum(watch_at)); watch_at += 1; return false; }
    while watch_line < watch_list.len {
        let name, _, _ = split_once(watch_list[watch_line..], '\n');
        watch_line += name.len + 1;
        if !name.ends_with("/") { continue; }
        for c in name { watch_sum = mix(watch_sum, c); }
        watch_sum = mix(watch_sum, host::storage_time(str("mods/", name, "mod.json")) as u64);
        return false;
    }
    return true;
}
fn files_sum(entry: i64) -> u64 {                                 // of the names and times of its files
    let e .= active.entries[entry];
    if !e.on || e.hash.len > 0 { return 0; }                      // those from the store never change
    var files: Path[>..] = [];
    let dir = str("mods/", e.id);
    files_of(dir, files);
    var sum: u64 = files.len as! u64;
    for &f in files { for c in f.name { sum = mix(sum, c); } sum = mix(sum, host::storage_time(str(dir, "/", f.name)) as u64); }
    return sum;
}
fn mix(a: u64, b: u64) -> u64 { let x = (a ^ b) * 0x9e3779b97f4a7c15; return x ^ (x >> 29); }
fn watch() {
    if !look_on() || host::now_ms() < watch_next { return; }
    let sum = watch_sum;
    let quiet = sum == watch_seen;
    watch_seen = sum;
    watch_line = -1;
    watch_next = host::now_ms() + PAUSE;
    if !quiet || sum == watch_known { return; }
    watch_known = sum;
    scan();
    arrange();
    changes += 1;
}
