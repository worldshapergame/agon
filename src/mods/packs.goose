// src/mods/packs.goose (WS2): packs: which mods are on, in which order, in which exact version, with which settings and choices. One is active.
// Also mods.json, what the player wrote down about mods. For players: docs/MODDING.md §17. Plan: docs/plans/ws2-manager-packs-and-bridge.md §2.2.
import std;
import json;
import core;
import host;
import data;
import .library;
import .order;
import .code;
import .together;
namespace mods;

struct Entry { id: u8[..48] = "", version: u8[..16] = "", hash: u8[..64] = "", on: bool = true }     // hash "": the own one or the example, as it is now
struct Chosen { id: u8[..48] = "", name: u8[..32] = "", value: u8[..120] = "" }                      // a setting of a mod; value: JSON
struct Winner { field: u8[..96] = "", id: u8[..48] = "" }                                            // "matter/water.boil_start", and whose value counts
root struct Pack {
    file: u8[..64] = "",                                          // "my-mods": it lies in packs/my-mods.json
    name: u8[..48] = "", version: u8[..16] = "1.0.0", author: u8[..32] = "", about: u8[..240] = "", tags: u8[..120] = "", game: u8[..24] = "",
    entries: Entry[>..] = [], chosen: Chosen[>..] = [], winners: Winner[>..] = [],
}
let MINE = "my-mods";                                             // the pack everybody starts with
var active = Pack { .. };
var changes: u32 = 0;                                             // grows when the running set may be another one: data and code look again

fn pack_path(file: const u8[:]) -> u8[..96] { var t: u8[..96] = []; data::say(t, "packs/", file, ".json"); return t; }
fn entry_of(p: const Pack&, id: const u8[:]) -> i32 { for i in p.entries.len { if p.entries[i].id == id { return i as! i32; } } return -1; }

// ── the file ────────────────────────────────────────────────────────────────────────────

fn read_pack(p: Pack&, text: const u8[:]) -> u8[..160] {          // "", or what is wrong; then the pack is empty
    p.entries.clear(); p.chosen.clear(); p.winners.clear();
    p.name.clear(); p.version.clear(); p.author.clear(); p.about.clear(); p.tags.clear(); p.game.clear();
    var nodes: data::Node[>..] = [];
    var pool: u8[>..] = [];
    var out: u8[..160] = [];
    let root, line, wrong = data::parse(text, nodes, pool);
    let d = data::Doc { nodes: nodes, pool: pool };
    if root == 0 || nodes[root].is != data::Is.Object { data::clear(out, str("line ", max(line, 1), ": ", if root == 0 { wrong[..] } else { "a pack has to begin with {" })); return out; }
    data::say(p.name, data::text_of(d, data::member(d, root, "name")));
    data::say(p.version, data::text_of(d, data::member(d, root, "version")));
    data::say(p.author, data::text_of(d, data::member(d, root, "author")));
    data::say(p.about, data::text_of(d, data::member(d, root, "about")));
    data::say(p.game, data::text_of(d, data::member(d, root, "game")));
    if p.version.len == 0 { data::say(p.version, "1.0.0"); }
    data::each(d, data::member(d, root, "tags")) { n => data::say(p.tags, if p.tags.len > 0 { " " } else { "" }, data::text_of(d, n)); };
    data::each(d, data::member(d, root, "mods")) { n =>
        var e = Entry { .. };
        data::say(e.id, data::text_of(d, data::member(d, n, "id")));
        data::say(e.version, data::text_of(d, data::member(d, n, "version")));
        let hash = data::text_of(d, data::member(d, n, "hash"));
        if hash.starts_with("b2:") { data::say(e.hash, hash[3..]); }
        let on = data::member(d, n, "on");
        e.on = on == 0 || nodes[on].is != data::Is.No;
        if valid_id(e.id) && entry_of(p, e.id) < 0 {
            p.entries.push(e);
            data::each(d, data::member(d, n, "settings")) { s =>
                var c = Chosen { id: e.id };
                data::say(c.name, data::key_of(d, s));
                data::say(c.value, as_json(d, s));
                if c.value.len > 0 { p.chosen.push(c); }
            };
        }
    };
    data::each(d, data::member(d, root, "choices")) { n =>
        var w = Winner { .. };
        data::say(w.field, data::key_of(d, n));
        data::say(w.id, data::text_of(d, n));
        p.winners.push(w);
    };
    return out;
}
fn as_json(d: data::Doc, n: i32) -> u8[>..] {                     // a number, a word or a switch, as it is written
    var t: u8[>..] = [];
    if d.nodes[n].is == data::Is.Text { json::format_string(t, data::text_of(d, n)); }
    else if d.nodes[n].is == data::Is.Number { t.append(data::text_of(d, n)); }
    else if d.nodes[n].is == data::Is.Yes { t.append("true"); }
    else if d.nodes[n].is == data::Is.No { t.append("false"); }
    return t;
}
fn write_pack(p: const Pack&, out: u8[>..]&) {                    // also what data::open() reads for settings and choices
    out.clear();
    data::js(out, str("{\n  'name': ", quote(p.name), ", 'version': ", quote(p.version), ", 'author': ", quote(p.author), ",\n  'about': ", quote(p.about), ", 'tags': "));
    write_words(p.tags, out);
    data::js(out, str(",\n  'game': ", quote(p.game), ", 'api': ", API, ",\n  'mods': ["));
    for i in p.entries.len {
        let e .= p.entries[i];
        data::js(out, str(if i > 0 { "," } else { "" }, "\n    { 'id': ", quote(e.id), ", 'version': ", quote(e.version)));
        if e.hash.len > 0 { data::js(out, str(", 'hash': 'b2:", e.hash, "'")); }
        if !e.on { data::js(out, ", 'on': false"); }
        var n = 0;
        for &c in p.chosen {
            if c.id != e.id { continue; }
            data::js(out, if n == 0 { ", 'settings': { " } else { ", " });
            n += 1;
            format(out, quote(c.name), ": ", c.value);
        }
        out.append(if n > 0 { " } }" } else { " }" });
    }
    data::js(out, "\n  ],\n  'choices': {");
    for i in p.winners.len { format(out, if i > 0 { ", " } else { " " }, quote(p.winners[i].field), ": ", quote(p.winners[i].id)); }
    out.append(if p.winners.len > 0 { " }\n}\n" } else { "}\n}\n" });
}
fn write_words(all: const u8[:], out: u8[>..]&) {                 // "lava night" → ["lava", "night"]
    var n = 0;
    out.append("[");
    each_word(all) { w => if n > 0 { out.append(", "); } n += 1; out.append(quote(w)); };
    out.append("]");
}

// ── the player's packs ──────────────────────────────────────────────────────────────────

struct Listed { file: u8[..64] = "", name: u8[..48] = "", version: u8[..16] = "", author: u8[..32] = "", mods: i32 = 0, problem: u8[..160] = "" }
fn list_packs(out: Listed[>..]&) {                                // My mods first, then by name
    out.clear();
    each_entry("packs") { name, folder =>
        if !folder && name.ends_with(".json") {
            var l = Listed { .. };
            data::say(l.file, name[..name.len - 5]);
            var p = Pack { .. };
            l.problem = open_pack(p, l.file);
            l.name = p.name; l.version = p.version; l.author = p.author;
            if l.name.len == 0 { data::say(l.name, l.file); }
            l.mods = p.entries.len as! i32;
            out.push(l);
        }
    };
    sort(out[..]) { a, b => (a.file == MINE && b.file != MINE) || (b.file != MINE && compare(a.name, b.name) < 0) };
}
fn open_pack(p: Pack&, file: const u8[:]) -> u8[..160] {
    var text: u8[>..] = [];
    p.file.clear();
    data::say(p.file, file);
    if !host::storage_read(pack_path(file), text) { let none = read_pack(p, "{}"); return "it is not there"; }
    return read_pack(p, text);
}
fn keep_pack(p: const Pack&) -> bool { var text: u8[>..] = []; write_pack(p, text); return host::storage_write(pack_path(p.file), text); }
fn keep_active() { if visiting { return; } var text: u8[>..] = []; write_pack(active, text); host::storage_write_later(pack_path(active.file), text); }      // writing takes longer than a frame
fn pack_changed() { keep_active(); arrange(); changes += 1; }

fn first_look() {                                                 // at the start of the game: everything from the disk
    scan();
    read_book();
    if host::storage_time(pack_path(MINE)) == 0 { host::storage_write(pack_path(MINE), start_text()); }
    let wrong = open_pack(active, book.pack);
    if wrong.len > 0 && book.pack != MINE { book.pack.clear(); data::say(book.pack, MINE); open_pack(active, MINE); }
    arrange();
    changes += 1;
}
fn start_text() -> u8[>..] { var t: u8[>..] = []; data::js(t, "{ 'name': 'My mods', 'version': '1.0.0', 'mods': [] }"); return t; }
fn switch_to(file: const u8[:]) -> u8[..160] {                    // "", or why it stays as it is
    var p = Pack { .. };
    let wrong = open_pack(p, file);
    if wrong.len > 0 { return wrong; }
    open_pack(active, file);
    book.pack = active.file;
    write_book();
    arrange();
    changes += 1;
    return wrong;
}
fn free_file(name: const u8[:]) -> u8[..64] {                     // volcano-night, volcano-night-2 …
    var out: u8[..64] = [];
    let plain = if to_plain(name).len > 0 { to_plain(name) } else { to_plain("pack") };
    data::say(out, plain);
    var n = 2;
    while host::storage_time(pack_path(out)) != 0 { out.clear(); data::say(out, plain, "-", str(n)); n += 1; }
    return out;
}
fn new_pack(name: const u8[:], author: const u8[:], from_active: bool) -> u8[..64] {         // from what is on now, or empty
    var p = Pack { .. };
    p.file = free_file(name);
    data::say(p.name, name);
    data::say(p.author, author);
    if from_active {
        for &e in active.entries { if e.on { p.entries.push(e); } }
        for &c in active.chosen { if entry_of(p, c.id) >= 0 { p.chosen.push(c); } }
        p.winners.append(active.winners[..]);
    }
    keep_pack(p);
    return p.file;
}
fn delete_pack(file: const u8[:]) -> bool {                       // the mods stay
    if file == MINE { return false; }
    if active.file == file { switch_to(MINE); }
    return host::storage_remove(pack_path(file));
}
fn packs_with(m: const Installed&, out: Listed[>..]&) {           // which packs use this mod: asked before it is deleted
    var all: Listed[>..] = [];
    list_packs(all);
    out.clear();
    for &l in all {
        var p = Pack { .. };
        open_pack(p, l.file);
        let e = entry_of(p, m.id);
        if e >= 0 && (p.entries[e].hash == m.hash || (p.entries[e].hash.len == 0 && m.place != Place.Store)) { out.push(l); }
    }
}

// ── changes of the active pack ──────────────────────────────────────────────────────────

fn entry_for(m: const Installed&) -> Entry { return Entry { id: m.id, version: m.version, hash: if m.place == Place.Store { m.hash } else { "" }, on: true }; }
fn put_entry(p: Pack&, at: i32) {                                 // turned on, in this version; a new one comes last
    let e = entry_of(p, installed[at].id);
    if e >= 0 { p.entries[e] = entry_for(installed[at]); } else { p.entries.push(entry_for(installed[at])); }
}
fn turn_on(at: i32) {                                             // with everything it needs; the page asked with wants() before
    var more: Want[>..] = [];
    let away = begin_own();
    wants(at, more);
    for &w in more { if w.at >= 0 { put_entry(active, w.at); used_now(w.id); } }
    put_entry(active, at);
    used_now(installed[at].id);
    forgive(installed[at].id);
    pack_changed();
    end_own(away);
}
fn turn_off(id: const u8[:]) {                                    // its settings stay
    let away = begin_own();
    let e = entry_of(active, id);
    if e >= 0 { active.entries[e].on = false; pack_changed(); }
    end_own(away);
}
fn take_out(id: const u8[:]) {
    let e = entry_of(active, id);
    if e < 0 { return; }
    active.entries.remove_at(e);
    forget(active, id);
    pack_changed();
}
fn forget(p: Pack&, id: const u8[:]) { var i = 0; while i < p.chosen.len { if p.chosen[i].id == id { p.chosen.remove_at(i); } else { i += 1; } } }
fn is_on(id: const u8[:]) -> bool { let e = entry_of(active, id); return e >= 0 && active.entries[e].on; }

fn chosen_value(id: const u8[:], name: const u8[:]) -> const u8[:] { for &c in active.chosen { if c.id == id && c.name == name { return c.value[..]; } } return ""; }
fn set_value(id: const u8[:], name: const u8[:], value: const u8[:]) {      // value: JSON; "": what the mod starts with
    let away = begin_own();
    if away { for_visit(id, name, value); }
    var i = 0;
    while i < active.chosen.len && !(active.chosen[i].id == id && active.chosen[i].name == name) { i += 1; }
    if i < active.chosen.len { active.chosen.remove_at(i); }
    if value.len > 0 {
        var c = Chosen { .. };
        data::say(c.id, id);
        data::say(c.name, name);
        data::say(c.value, as_json(value));
        active.chosen.insert_at(i, c);
    }
    pack_changed();
    end_own(away);
}
fn as_json(value: const u8[:]) -> u8[>..] {                       // a value that is no JSON would make the whole pack unreadable: then it is a text
    var nodes: data::Node[>..] = [];
    var pool: u8[>..] = [];
    let root, line, wrong = data::parse(value, nodes, pool);
    return if root > 0 { str(value) } else { quote(value) };
}
fn choose_winner(field: const u8[:], id: const u8[:], original: bool = false) {               // id "" and original: nobody changes this value; id "": the later one again
    var i = 0;
    while i < active.winners.len && active.winners[i].field != field { i += 1; }
    if i < active.winners.len { active.winners.remove_at(i); }
    if id.len > 0 || original {
        var w = Winner { .. };
        data::say(w.field, field);
        data::say(w.id, id);
        active.winners.push(w);
    }
    pack_changed();
}

// ── newer versions ──────────────────────────────────────────────────────────────────────

struct Update { entry: i32 = 0, at: i32 = 0 }                     // the entry, and the newer one in `installed`
fn updates(out: Update[>..]&) {                                   // a pack never changes by itself, it only says what is there
    out.clear();
    for i in active.entries.len {
        let e .= active.entries[i];
        if e.hash.len == 0 { continue; }                          // an own one is always the newest
        var best: i32 = -1;
        for k in installed.len { let m .= installed[k]; if m.place == Place.Store && !m.guest && m.id == e.id && newer(m.version, if best >= 0 { installed[best].version[..] } else { e.version[..] }) { best = k as! i32; } }
        if best >= 0 { out.push(Update { entry: i as! i32, at: best }); }
    }
}
fn update_all() -> i32 {
    var list: Update[>..] = [];
    updates(list);
    if list.len == 0 { return 0; }
    var text: u8[>..] = [];
    write_pack(active, text);
    host::storage_write(before_path(), text);
    for u in list { let on = active.entries[u.entry].on; active.entries[u.entry] = entry_for(installed[u.at]); active.entries[u.entry].on = on; }
    pack_changed();
    return list.len as! i32;
}
fn before_path() -> u8[..96] { var t: u8[..96] = []; data::say(t, "packs/.before/", active.file, ".json"); return t; }
fn can_undo() -> bool { return host::storage_time(before_path()) != 0; }
fn undo_update() -> bool {
    var text: u8[>..] = [];
    let file = active.file;
    if !host::storage_read(before_path(), text) || read_pack(active, text).len > 0 { open_pack(active, file); return false; }
    host::storage_remove(before_path());
    pack_changed();
    return true;
}

// ── sharing and taking ──────────────────────────────────────────────────────────────────

// A pack as one file with everything in it: shared/volcano-night-1.1.0.agonpack. Returns its name; "": `lost` cannot go with it.
fn share_pack(file: const u8[:], lost: u8[..200]&) -> u8[..160] {
    var p = Pack { .. };
    var out: u8[..160] = [];
    lost.clear();
    data::say(lost, open_pack(p, file));
    host::storage_remove("cache/share-pack");
    for i in p.entries.len {
        let at = find_mod(p.entries[i].id, p.entries[i].hash);
        if at < 0 { data::say(lost, if lost.len > 0 { ", " } else { "" }, p.entries[i].id); continue; }
        let hash = hash_of_mod(at);
        p.entries[i].hash = hash;
        p.entries[i].version = installed[at].version;
        let one = str("cache/share-pack/", installed[at].id, "-", installed[at].version, ".agonmod");
        let fine = if installed[at].place == Place.Store { copy_file(str("store/", hash, ".agonmod"), one) } else { share_mod(at, "cache/share-pack").len > 0 };
        if !fine { data::say(lost, if lost.len > 0 { ", " } else { "" }, p.entries[i].id); }
    }
    var text: u8[>..] = [];
    write_pack(p, text);
    if lost.len == 0 && host::storage_write("cache/share-pack/pack.json", text) {
        data::say(out, "shared/", str(p.file, "-", p.version, ".agonpack"));
        if !host::zip_make("cache/share-pack", out) { out.clear(); }
    }
    host::storage_remove("cache/share-pack");
    return out;
}
// The player said yes to a pack that look_into() opened, or pasted its text. Returns the file of the new pack, "" when it is none.
fn take_pack(text: const u8[:]) -> u8[..64] {
    var p = Pack { .. };
    if read_pack(p, text).len > 0 { return ""; }
    if offered.len > 0 && !take_offer() { return ""; }
    p.file = free_file(p.name);
    return if keep_pack(p) { p.file } else { "" };
}

// ── mods.json: what the player wrote down ───────────────────────────────────────────────

struct Note { id: u8[..48] = "", labels: u8[..120] = "", used: i64 = 0 }                      // labels with spaces between; used: when it was turned on last
struct Chip { name: u8[..32] = "", words: u8[..120] = "" }                                    // a saved search
struct Trusted { key: u8[..64] = "", name: u8[..32] = "" }                                    // a host whose mods need no question. The key tells who it is, the name is only for the player
root struct Book { pack: u8[..64] = "", notes: Note[>..] = [], chips: Chip[>..] = [], trusted: Trusted[>..] = [] }
var book = Book { .. };

fn read_book() {
    book.pack.clear(); book.notes.clear(); book.chips.clear(); book.trusted.clear();
    var text: u8[>..] = [];
    var nodes: data::Node[>..] = [];
    var pool: u8[>..] = [];
    nodes.push(data::Node { .. });
    host::storage_read("mods.json", text);
    let root, _, _ = data::parse(text, nodes, pool);
    let d = data::Doc { nodes: nodes, pool: pool };
    data::say(book.pack, data::text_of(d, data::member(d, root, "pack")));
    if book.pack.len == 0 { data::say(book.pack, MINE); }
    data::each(d, data::member(d, root, "mods")) { m =>
        var n = Note { .. };
        data::say(n.id, data::key_of(d, m));
        data::each(d, data::member(d, m, "labels")) { w => data::say(n.labels, if n.labels.len > 0 { " " } else { "" }, data::text_of(d, w)); };
        let used = data::member(d, m, "used");
        if used > 0 { let t, ok = parse_int(data::text_of(d, used)); if ok { n.used = t; } }
        book.notes.push(n);
    };
    data::each(d, data::member(d, root, "filters")) { m =>
        var c = Chip { .. };
        data::say(c.name, data::text_of(d, data::member(d, m, "name")));
        data::say(c.words, data::text_of(d, data::member(d, m, "search")));
        book.chips.push(c);
    };
    data::each(d, data::member(d, root, "trusted")) { m =>
        var h = Trusted { .. };
        data::say(h.key, data::text_of(d, data::member(d, m, "key")));
        data::say(h.name, data::text_of(d, data::member(d, m, "name")));
        let _, whole = unhex(h.key);
        if whole { book.trusted.push(h); }
    };
}
fn write_book() {
    var t: u8[>..] = [];
    data::js(t, str("{\n  'pack': ", quote(book.pack), ",\n  'mods': {"));
    for i in book.notes.len {
        let n .= book.notes[i];
        data::js(t, str(if i > 0 { "," } else { "" }, "\n    ", quote(n.id), ": { 'labels': "));
        write_words(n.labels, t);
        data::js(t, str(", 'used': ", n.used, " }"));
    }
    data::js(t, "\n  },\n  'filters': [");
    for i in book.chips.len { data::js(t, str(if i > 0 { "," } else { "" }, "\n    { 'name': ", quote(book.chips[i].name), ", 'search': ")); format(t, quote(book.chips[i].words), " }"); }
    data::js(t, "\n  ],\n  'trusted': [");
    for i in book.trusted.len { data::js(t, str(if i > 0 { "," } else { "" }, "\n    { 'key': '", book.trusted[i].key, "', 'name': ", quote(book.trusted[i].name), " }")); }
    data::js(t, "\n  ]\n}\n");
    host::storage_write_later("mods.json", t);
}
fn note_of(id: const u8[:]) -> i64 {                              // makes one when there is none
    for i in book.notes.len { if book.notes[i].id == id { return i; } }
    var n = Note { .. };
    data::say(n.id, id);
    book.notes.push(n);
    return book.notes.len - 1;
}
fn labels_of(id: const u8[:]) -> const u8[:] { for &n in book.notes { if n.id == id { return n.labels[..]; } } return ""; }
fn used_at(id: const u8[:]) -> i64 { for &n in book.notes { if n.id == id { return n.used; } } return 0; }
fn used_now(id: const u8[:]) { let n = note_of(id); book.notes[n].used = host::clock(); write_book(); }
fn label(id: const u8[:], word: const u8[:], on: bool) {
    let n = note_of(id);
    let was = book.notes[n].labels;
    let one = to_plain(word);
    book.notes[n].labels.clear();
    each_word(was) { w => if w != one { data::say(book.notes[n].labels, if book.notes[n].labels.len > 0 { " " } else { "" }, w); } };
    if on && one.len > 0 { data::say(book.notes[n].labels, if book.notes[n].labels.len > 0 { " " } else { "" }, one); }
    write_book();
}
