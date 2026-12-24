// src/app/worlds.goose (WS1): the files of the shell: list of worlds, names, trash, and device.txt. Plan: docs/plans/ws1-shell.md §3.
import std;
import core;
import host;
namespace app;

let DAY: i64 = 86400000000000;                                   // nanoseconds, the unit of host::clock
let TRASH_DAYS: i64 = 7;

struct Saved { name: u8[..120] = "", time: i64 = 0, day: i64 = 0 }        // day: when it went into the trash, days since 1970
struct Device {                                                  // device.txt: what Agon knows about this device; no settings
    tested: bool = false, exact: bool = true, checked: bool = false, world: u8[..120] = "", width: i32 = 0, height: i32 = 0,
}

// Everything in a folder that ends in ".agon", newest first.
fn saved(folder: const u8[:], out: Saved[>..]&) {
    out.clear();
    var names: u8[>..] = [];
    host::storage_list(folder, names);
    for line in split(names, '\n') {
        if line.len <= 5 || line.len > 120 || !ends_with(line, ".agon") { continue; }
        var path: u8[>..] = [];
        format(path, folder, "/", line);
        out.push(Saved { name: line[..line.len - 5], time: host::storage_time(path) });
    }
    out.sort() { x, y => x.time > y.time };
}
fn look(a: App&) {
    saved("worlds", a.worlds);
    saved("worlds/trash", a.trash);
    for &t in a.trash {                                          // "20810 Dunes": the day, then the name
        let day, name, two = split_once(t.name, ' ');
        let number, right = parse_int(day);
        if two && right && number > 0 { t.day = number; }
    }
    a.trash.sort() { x, y => x.day > y.day };
}

// ── Names ───────────────────────────────────────────────────────────────────────────────

// What a player types becomes the name of a file: letters that some system forbids turn into "-". At most 80 bytes.
fn file_name(text: const u8[:], out: u8[..120]&) {
    out.clear();
    for c in trim(text) {
        if out.len > 76 && c & 0xc0 != 0x80 || out.len >= 80 { break; }      // only where a new letter begins
        out.push(if c < 32 || c == 127 || contains("<>:\"/\\|?*", c) { '-' } else { c });
    }
    while out.len > 0 && (out[out.len - 1] == ' ' || out[out.len - 1] == '.') { out.pop(); }
    if out.len == 0 { out.append("World"); }
    var low: u8[..120] = out;
    to_lower(low);
    if low[0] == '.' { out[0] = '-'; }
    for word in ["con", "prn", "aux", "nul", "com1", "com2", "com3", "com4", "lpt1", "lpt2", "lpt3"] { if low == word { out.append("-"); } }
}
fn known(a: const App&, name: const u8[:]) -> bool {             // some systems see no difference between "dunes" and "Dunes"
    var low: u8[>..] = [];
    low.append(name);
    to_lower(low);
    for w in a.worlds {
        var other: u8[..120] = w.name;
        to_lower(other);
        if other == low { return true; }
    }
    return false;
}
fn unique(a: const App&, text: const u8[:], out: u8[..120]&) {   // "Dunes", "Dunes 2", "Dunes 3"
    var plain: u8[..120] = "";
    file_name(text, plain);
    out = plain;
    var n = 2;
    while known(a, out) {
        out = plain;
        format(out, " ", n);
        n += 1;
    }
}
fn any_seed() -> u64 { return hash(host::clock()) % 1000000; }
fn seed_of(text: const u8[:]) -> u64 {                           // a number counts as it is, a word by its hash
    let simple = trim(text);
    let number, right = parse_uint(simple);
    if right { return number; }
    let h = core::hash_of(simple);
    var seed: u64 = 0;
    for i in 0..8 { seed = (seed << 8) | h.bytes[i]; }
    return seed;
}
fn suggest(a: App&) {                                            // what stands in the fields of New world at first
    var n = a.worlds.len + 1;
    a.field = "World ";
    format(a.field, n);
    while known(a, a.field) { n += 1; a.field = "World "; format(a.field, n); }
    a.seed.clear();
    format(a.seed, any_seed());
    a.style = 0;
}

// ── Trash, opened files ─────────────────────────────────────────────────────────────────

fn world_path(name: const u8[:], out: u8[>..]&) { out.clear(); format(out, "worlds/", name, ".agon"); }
fn rename(a: App&, from: const u8[:], text: const u8[:]) -> bool {
    var name: u8[..120] = "";
    file_name(text, name);
    if name == from { return true; }
    unique(a, text, name);
    var old: u8[>..] = [];
    var new: u8[>..] = [];
    world_path(from, old);
    world_path(name, new);
    if !host::storage_move(old, new) { return false; }
    if a.device.world == from { a.device.world = name; keep_device(a); }
    a.chosen.name = name;
    look(a);
    return true;
}
fn copy_world(a: App&, name: const u8[:]) {
    var fresh: u8[..120] = "";
    var text: u8[>..] = [];
    format(text, name, " copy");
    unique(a, text, fresh);
    var old: u8[>..] = [];
    var new: u8[>..] = [];
    world_path(name, old);
    world_path(fresh, new);
    var bytes: u8[>..] = [];
    let worked = host::storage_read(old, bytes) && host::storage_write(new, bytes);
    look(a);
    text.clear();
    if worked { format(text, fresh, "\nThe copy is in the list of worlds."); } else { format(text, "The file cannot be copied."); }
    tell(a, text);
}
fn throw_away(a: App&, name: const u8[:]) -> bool {              // stays in the trash for a week
    var old: u8[>..] = [];
    world_path(name, old);
    var new: u8[>..] = [];
    var n = 1;
    while n == 1 || (host::storage_time(new) != 0 && n < 100) {
        new.clear();
        format(new, "worlds/trash/", host::clock() / DAY, " ", name);
        if n > 1 { format(new, " ", n); }
        format(new, ".agon");
        n += 1;
    }
    let worked = host::storage_move(old, new);
    look(a);
    return worked;
}
fn bring_back(a: App&, thrown: const u8[:]) -> bool {
    let day, name, two = split_once(thrown, ' ');
    var fresh: u8[..120] = "";
    unique(a, if two { name } else { thrown }, fresh);
    var old: u8[>..] = [];
    format(old, "worlds/trash/", thrown, ".agon");
    var new: u8[>..] = [];
    world_path(fresh, new);
    let worked = host::storage_move(old, new);
    look(a);
    return worked;
}
fn empty_trash(a: App&) {                                        // what lay there for longer than a week
    let now = host::clock() / DAY;
    for t in a.trash {
        if t.day == 0 || now - t.day <= TRASH_DAYS { continue; }
        var path: u8[>..] = [];
        format(path, "worlds/trash/", t.name, ".agon");
        host::storage_remove(path);
    }
    saved("worlds/trash", a.trash);
}
fn take_world(a: App&, path: const u8[:]) -> bool {              // a world file that was opened with Agon or dropped on it becomes a world
    if !ends_with(path, ".agon") { return false; }               // other kinds: mods (WS2)
    var bytes: u8[>..] = [];
    if !host::storage_read(path, bytes) { tell(a, "This file cannot be read."); return false; }
    var from = 0;
    for i in 0..path.len { if path[i] == '/' || path[i] == '\\' { from = i + 1; } }
    look(a);
    unique(a, path[from..path.len - 5], a.name);
    var new: u8[>..] = [];
    world_path(a.name, new);
    if !host::storage_write(new, bytes) { tell(a, "This file cannot be read."); return false; }
    look(a);
    a.pages.clear();
    return true;
}

// ── device.txt ──────────────────────────────────────────────────────────────────────────

fn read_device(a: App&) {
    a.device = Device { .. };
    var text: u8[>..] = [];
    host::storage_read("device.txt", text);
    a.kept = hash(text[..]);
    var same = false;                                            // the same graphics driver as last time
    var version: u8[>..] = []; core::version(version);
    for line in split(text, '\n') {
        let key, value, two = split_once(line, ' ');
        if key == "driver" { same = value == a.chip; }
        if key == "exact" { a.device.exact = value == "yes"; a.device.tested = true; }
        if key == "checked" { a.device.checked = value == version[..]; }    // by another version: the start page offers it again
        if key == "world" && value.len <= 120 { a.device.world = value; }
        if key == "window" {
            let w, h, both = split_once(value, ' ');
            let width, fine = parse_int(w);
            let height, good = parse_int(h);
            if both && fine && good && width > 0 && height > 0 && width < 20000 && height < 20000 { a.device.width = width as! i32; a.device.height = height as! i32; }
        }
    }
    if !same { a.device.tested = false; a.device.checked = false; a.device.exact = true; }
}
fn keep_device(a: App&) {
    var text: u8[>..] = [];
    format(text, "driver ", a.chip, "\n");
    if a.device.tested { format(text, "exact ", if a.device.exact { "yes" } else { "no" }, "\n"); }
    if a.device.checked { format(text, "checked "); core::version(text); format(text, "\n"); }
    if a.device.world.len > 0 { format(text, "world ", a.device.world, "\n"); }
    if a.device.width > 0 { format(text, "window ", a.device.width, " ", a.device.height, "\n"); }
    if hash(text[..]) == a.kept { return; }
    a.kept = hash(text[..]);
    host::storage_write("device.txt", text);
}

// ── Dates as people say them ────────────────────────────────────────────────────────────

fn today(a: App&) {
    var text: u8[>..] = [];
    host::date(host::clock(), text);
    if text.len < 10 || a.day == text[..10] { return; }
    a.day = text[..10];
    text.clear();
    host::date(host::clock() - DAY, text);
    a.yesterday = text[..10];
}
fn when(a: const App&, time: i64, out: u8[>..]&) {               // "today 14:05", "yesterday 9:30", "2026-12-20"
    var text: u8[>..] = [];
    host::date(time, text);
    if text.len < 16 { return; }
    if text[..10] == a.day { format(out, "today ", text[11..16]); }
    else if text[..10] == a.yesterday { format(out, "yesterday ", text[11..16]); }
    else { out.append(text[..10]); }
}
