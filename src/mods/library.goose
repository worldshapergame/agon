// src/mods/library.goose (WS2): every mod on this device: own ones in mods/, imported ones in store/, the examples of the game. Reads their
// mod.json, gives them their automatic tags, takes in files of others, makes files to share, and keeps deleted ones for 7 days.
// For players and mod makers: docs/MODDING.md §2, §8, §10, §15, §25. Plan: docs/plans/ws2-manager-packs-and-bridge.md §2.1.
import std;
import json;
import core;
import host;
import data;
namespace mods;

enum Place { Own, Store, Example }
struct Installed {
    id: u8[..48] = "", version: u8[..16] = "0.0.0", name: u8[..48] = "", author: u8[..32] = "",
    place: Place = Place.Own, dir: u8[..160] = "",
    hash: u8[..64] = "",                                          // of its files; an own mod gets one when it is asked for
    paper: i32 = 0,                                               // its mod.json in `papers`; 0: it has none
    tags: data::Span = data::Span { .. },                         // of its author and automatic ones, with spaces between
    code: bool = false, shaders: bool = false, patches: bool = false,
    changed: i64 = 0, bytes: i64 = -1,                            // bytes: -1: nobody asked yet
    uses: u8 = 0,                                                 // what its code calls, see today.goose; 0: nobody looked yet
    guest: bool = false,                                          // it came with a visit to another player's world: only for that world, unless the player keeps it
    problem: u8[..160] = "",                                      // why it cannot be used
}
struct Content { name: u8[..16], tag: u8[..16], everyone: bool }
let CONTENT: Content[] = [                                        // docs/MODDING.md §11: what a folder brings, and for whom
    Content { name: "matter", tag: "materials", everyone: true }, Content { name: "parts", tag: "parts", everyone: true }, Content { name: "tools", tag: "tools", everyone: true },
    Content { name: "rules", tag: "rules", everyone: true }, Content { name: "terrain", tag: "terrain", everyone: true }, Content { name: "builds", tag: "pieces", everyone: true },
    Content { name: "worlds", tag: "worlds", everyone: true }, Content { name: "world.goose", tag: "code", everyone: true }, Content { name: "patch", tag: "patches", everyone: true },
    Content { name: "screen.goose", tag: "code", everyone: false }, Content { name: "shaders", tag: "shaders", everyone: false }, Content { name: "light", tag: "light", everyone: false },
    Content { name: "sounds", tag: "sounds", everyone: false }, Content { name: "ui", tag: "ui", everyone: false }, Content { name: "controls", tag: "controls", everyone: false },
    Content { name: "text", tag: "text", everyone: false }, Content { name: "profile", tag: "profile", everyone: false },
];
let MOST_BYTES: i64 = 256 * 1024 * 1024;                          // of one file from others, unpacked
let MOST_FILES: i32 = 20000;
let DAY: i64 = 86400 * 1000000000;                                // of host::clock()

var installed: Installed[>..] = [];
var papers: data::Node[>..] = [];   var ink: u8[>..] = [];        // all mod.json files; ink also holds the tags

fn paper() -> data::Doc { return data::Doc { nodes: papers, pool: ink }; }
fn paper_of(m: const Installed&, field: const u8[:]) -> i32 { return data::member(paper(), m.paper, field); }
fn text_in(m: const Installed&, field: const u8[:]) -> const u8[:] { return data::text_of(paper(), paper_of(m, field)); }      // "" when it is not there
fn tags_of(m: const Installed&) -> const u8[:] { return data::words(paper(), m.tags); }
fn tagged(m: const Installed&, tag: const u8[:]) -> bool { return has_word(tags_of(m), tag); }
fn has_word(all: const u8[:], word: const u8[:]) -> bool { var yes = false; each_word(all) { w => if w == word { yes = true; } }; return yes; }

fn valid_id(id: const u8[:]) -> bool {                            // author.name
    if id.len > 48 { return false; }
    let author, name, two = split_once(id, '.');
    return two && plain_name(author) && plain_name(name);
}
fn plain_name(t: const u8[:]) -> bool {                           // small letters, digits and -
    for c in t { if !(ascii::is_digit(c) || c == '-' || (c >= 'a' && c <= 'z')) { return false; } }
    return t.len > 0;
}
fn to_plain(t: const u8[:]) -> u8[..40] {                         // "Hot springs!" → "hot-springs"
    var out: u8[..40] = [];
    for c in t {
        let s = data::small(c);
        if ascii::is_digit(s) || (s >= 'a' && s <= 'z') { data::say(out, str_of(s)); }
        else if out.len > 0 && out[out.len - 1] != '-' { data::say(out, "-"); }
    }
    while out.len > 0 && out[out.len - 1] == '-' { out.pop(); }
    return out;
}
fn str_of(c: u8) -> u8[..1] { var t: u8[..1] = []; t.push(c); return t; }

// ── looking what is there ───────────────────────────────────────────────────────────────

fn scan() {
    installed.clear();
    papers.clear();
    ink.clear();
    papers.push(data::Node { .. });
    each_entry("mods") { name, folder => if folder { look_at(Place.Own, name, str("mods/", name), ""); } };
    each_entry("store") { name, folder => if !folder && name.ends_with(".agonmod") { open_store(name[..name.len - 8]); } };
    each_entry("cache/guest") { hash, folder =>
        var id: u8[..48] = "";
        if folder && hash.len == 64 && host::storage_time(str("store/", hash, ".agonmod")) == 0 { id = only_folder(str("cache/guest/", hash)); }
        if id.len > 0 { look_at(Place.Store, id, str("cache/guest/", hash, "/", id), hash); installed[installed.len - 1].guest = true; }
    };
    each_entry("assets/examples") { name, folder => if folder { look_at(Place.Example, name, str("assets/examples/", name), ""); } };
}
fn each_entry<F>(dir: const u8[:]) {                              // F(name, is it a folder); hidden ones are left out
    var list: u8[>..] = [];
    host::storage_list(dir, list);
    let names = split(list, '\n');
    for n in names {
        if n.len == 0 || n[0] == '.' { continue; }
        let folder = n[n.len - 1] == '/';
        F(if folder { n[..n.len - 1] } else { n }, folder);
    }
}
fn open_store(hash: const u8[:]) {                                // store/<hash>.agonmod lies unpacked in cache/mods/<hash>/<id>/
    if hash.len != 64 { return; }
    let dir = str("cache/mods/", hash);
    var id = only_folder(dir);
    if id.len == 0 { host::storage_remove(dir); if host::zip_open(str("store/", hash, ".agonmod"), dir, MOST_BYTES, MOST_FILES) { id = only_folder(dir); } }
    if id.len > 0 { look_at(Place.Store, id, str(dir, "/", id), hash); }
}
fn only_folder(dir: const u8[:]) -> u8[..48] {                    // its name, when nothing else is there and it is the id of a mod
    var id: u8[..48] = [];
    var others = 0;
    each_entry(dir) { name, folder => if folder && valid_id(name) && id.len == 0 { data::say(id, name); } else { others += 1; } };
    if others > 0 { id.clear(); }
    return id;
}

fn look_at(place: Place, id: const u8[:], dir: const u8[:], hash: const u8[:]) {
    var m = Installed { place: place };
    data::say(m.id, id);
    data::say(m.dir, dir);
    data::say(m.hash, hash);
    let author, short, _ = split_once(id, '.');
    if !valid_id(id) { data::say(m.problem, "its folder has to be named author.name, with small letters, digits and -"); }
    let file = str(dir, "/mod.json");
    var text: u8[>..] = [];
    if host::storage_read(file, text) {
        m.changed = host::storage_time(file);
        let root, line, wrong = data::parse(text, papers, ink);
        if root > 0 && papers[root].is == data::Is.Object { m.paper = root; }
        else { m.problem.clear(); data::clear(m.problem, str("mod.json line ", max(line, 1), ": ", if root > 0 { "it has to begin with {" } else { wrong[..] })); }
    }
    data::say(m.name, if text_in(m, "name").len > 0 { text_in(m, "name") } else { short });
    data::say(m.author, if text_in(m, "author").len > 0 { text_in(m, "author") } else { author });
    if text_in(m, "version").len > 0 { m.version.clear(); data::say(m.version, text_in(m, "version")); }
    give_tags(m);
    installed.push(m);
}

// Automatic tags come from what is there, so they are always true (docs/MODDING.md §15).
fn give_tags(m: Installed&) {
    var t: u8[>..] = [];
    data::each(paper(), paper_of(m, "tags")) { n => let w = data::text_of(paper(), n); if w.len > 0 { for c in w { t.push(if c == ' ' { '-' } else { data::small(c) }); } t.push(' '); } };
    var everyone = false;
    var me = false;
    each_entry(m.dir) { name, folder =>
        if folder || name == "world.goose" || name == "screen.goose" {
            var tag: u8[..48] = name;
            var all = true;                                       // a folder that another mod opened belongs to the world
            for &c in CONTENT { if c.name == name { tag.clear(); data::say(tag, c.tag); all = c.everyone; } }
            if name == "shaders" { all = host::storage_time(str(m.dir, "/shaders/matter.glsl")) != 0; m.shaders = true; }
            if tag == "code" { m.code = true; }
            if name == "patch" { m.patches = true; }
            if all { everyone = true; } else { me = true; }
            if !has_word(t, str("has:", tag)) { format(t, "has:", tag, " "); }
        }
    };
    if everyone { t.append("for:everyone "); } else if me { t.append("for:me "); }
    data::each(paper(), paper_of(m, "needs")) { n => format(t, "needs:", data::key_of(paper(), n), " "); };
    data::each(paper(), paper_of(m, "permissions")) { n => format(t, "permission:", data::text_of(paper(), n), " "); };
    let author, _, _ = split_once(m.id, '.');
    format(t, "author:", author, " version:", m.version, " ");
    if paper_of(m, "api") > 0 { format(t, "api:", data::text_of(paper(), paper_of(m, "api")), " "); }
    m.tags = data::Span { at: ink.len as! i32, len: t.len as! i32 };
    ink.append(t);
}
fn permitted(m: const Installed&, what: const u8[:]) -> bool { return tagged(m, str("permission:", what)); }

// The mod with this id. With a hash: exactly this one from the store, never an own one that looks the same today and may change tomorrow.
// Without: the own one, the example, or the newest from the store.
fn find_mod(id: const u8[:], hash: const u8[:]) -> i32 {
    var found: i32 = -1;
    for i in installed.len {
        let m .= installed[i];
        if m.id != id { continue; }
        if hash.len > 0 { if m.place == Place.Store && m.hash == hash { return i as! i32; } continue; }
        if m.place == Place.Own { return i as! i32; }
        if m.guest { continue; }
        if found < 0 || m.place == Place.Example || (installed[found].place == Place.Store && newer(m.version, installed[found].version)) { found = i as! i32; }
    }
    return found;
}

// ── files of a mod ──────────────────────────────────────────────────────────────────────

struct Path { name: u8[..160] }
fn files_of(dir: const u8[:], out: Path[>..]&) {                  // below dir, sorted, without hidden ones
    out.clear();
    var open: Path[>..] = [];
    open.push(Path { name: "" });
    var i = 0;
    while i < open.len && out.len < MOST_FILES {
        let here = open[i];                                       // "" or "matter/"
        i += 1;
        each_entry(str(dir, "/", here.name)) { name, folder =>
            var p = Path { name: "" };
            data::say(p.name, here.name, name, if folder { "/" } else { "" });
            if folder { open.push(p); } else { out.push(p); }
        };
    }
    sort(out[..]) { a, b => compare(a.name, b.name) < 0 };
}
fn hash_files(dir: const u8[:]) -> u8[..64], i64 {                // over the sorted list of files and what is in them; and their size
    var files: Path[>..] = [];
    files_of(dir, files);
    var all: u8[>..] = [];
    var size: i64 = 0;
    for f in files {
        var b: u8[>..] = [];
        host::storage_read(str(dir, "/", f.name), b);
        size += b.len;
        all.append(f.name);
        all.push(0);
        let h = core::hash_of(b);
        all.append(h.bytes[..]);
    }
    return hex(core::hash_of(all)), size;
}
fn hash_of_mod(i: i32) -> u8[..64] {
    if installed[i].hash.len == 0 || installed[i].bytes < 0 { let h, size = hash_files(installed[i].dir); installed[i].hash = h; installed[i].bytes = size; }
    return installed[i].hash;
}
fn size_of_mod(i: i32) -> i64 { hash_of_mod(i); return installed[i].bytes; }
fn hex(h: core::Hash) -> u8[..64] {
    var t: u8[..64] = [];
    let digits: const u8[:] = "0123456789abcdef";
    for b in h.bytes { t.push(digits[b >> 4]); t.push(digits[b & 15]); }
    return t;
}
fn unhex(t: const u8[:]) -> core::Hash, bool {
    var h = core::Hash { .. };
    if t.len != 64 { return h, false; }
    for i in 32 {
        let a = ascii::hex_value(t[i * 2]);
        let b = ascii::hex_value(t[i * 2 + 1]);
        if a < 0 || b < 0 { return h, false; }
        h.bytes[i] = (a * 16 + b) as! u8;
    }
    return h, true;
}
fn copy_files(from: const u8[:], to: const u8[:]) -> bool {
    var files: Path[>..] = [];
    files_of(from, files);
    var fine = files.len > 0;
    for f in files {
        var b: u8[>..] = [];
        fine = host::storage_read(str(from, "/", f.name), b) && host::storage_write(str(to, "/", f.name), b) && fine;
    }
    return fine;
}

// Sets one value at the top of a JSON text and leaves everything else, also comments, as it was. value is JSON too.
fn put_top(text: const u8[:], key: const u8[:], value: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    var s = data::Scan { text: text };
    var names: u8[>..] = [];
    data::blank(s);
    if data::peek(s) != 123 { data::js(out, str("{\n  '", key, "': ", value, "\n}\n")); return out; }
    s.at += 1;
    let first = s.at;
    var empty = true;
    loop {
        data::blank(s);
        if data::peek(s) == ',' { s.at += 1; continue; }
        if data::peek(s) != data::QUOTE { break; }                // the end, or something that parse() will complain about
        empty = false;
        var name = data::Span { .. };
        if data::quoted(s, names, name).len > 0 { break; }
        data::blank(s);
        s.at += 1;                                                // the :
        data::blank(s);
        let from = s.at;
        skip_value(s, names);
        if names[name.at..name.at + name.len] == key { out.append(text[..from]); out.append(value); out.append(text[s.at..]); return out; }
    }
    out.append(text[..first]);
    data::js(out, str("\n  '", key, "': "));
    out.append(value);
    if !empty { out.push(','); }
    out.append(text[first..]);
    return out;
}
fn skip_value(s: data::Scan&, room: u8[>..]&) {
    var depth = 0;
    while s.at < s.text.len {
        let c = data::peek(s);
        if c == data::QUOTE { var t = data::Span { .. }; if data::quoted(s, room, t).len > 0 { s.at = s.text.len; } }
        else if opens(c) { depth += 1; s.at += 1; }
        else if closes(c) { if depth == 0 { return; } depth -= 1; s.at += 1; }
        else if c == ',' && depth == 0 { return; }
        else { s.at += 1; }
        if depth == 0 && (closes(c) || c == data::QUOTE) { return; }
        let plain = !opens(c) && c != ',' && c != data::QUOTE;
        if !plain || depth > 0 { data::blank(s); }
        else if data::peek(s) == ' ' || data::peek(s) == '\n' || data::peek(s) == '\r' || data::peek(s) == '\t' || data::peek(s) == '/' { return; }
    }
}
fn opens(c: u8) -> bool { return c == 123 || c == 91; }           // the brackets of objects and lists
fn closes(c: u8) -> bool { return c == 125 || c == 93; }
fn quote(text: const u8[:]) -> u8[>..] { var out: u8[>..] = []; json::format_string(out, text); return out; }
fn set_paper(dir: const u8[:], key: const u8[:], value: const u8[:]) -> bool {      // into the mod.json of an own mod
    let file = str(dir, "/mod.json");
    var text: u8[>..] = [];
    host::storage_read(file, text);
    return host::storage_write(file, put_top(text, key, value));
}

// ── making and copying ──────────────────────────────────────────────────────────────────

fn free_id(author: const u8[:], name: const u8[:]) -> u8[..48] {  // honey, honey-2, honey-3 …
    var id: u8[..48] = [];
    let who = if to_plain(author).len > 0 { to_plain(author) } else { to_plain("me") };
    let what = if to_plain(name).len > 0 { to_plain(name) } else { to_plain("mod") };
    data::say(id, who[..min(who.len, 20)], ".", what[..min(what.len, 22)]);
    let plain = id;
    var n = 2;
    while host::storage_time(str("mods/", id, "/mod.json")) != 0 || find_own(id) >= 0 { id = plain; data::say(id, "-", str(n)); n += 1; }
    return id;
}
fn find_own(id: const u8[:]) -> i32 { for i in installed.len { if installed[i].place == Place.Own && installed[i].id == id { return i as! i32; } } return -1; }

// A new own mod from a folder: a template of the SDK, or another mod (then its author keeps the credit). Returns its id, "" when it did not work.
fn make_mod(from: const u8[:], name: const u8[:], author: const u8[:], based_on: const u8[:]) -> u8[..48] {
    let id = free_id(author, name);
    let dir = str("mods/", id);
    if from.len > 0 && !copy_files(from, dir) { host::storage_remove(dir); return ""; }
    var fine = set_paper(dir, "author", quote(author)) && set_paper(dir, "version", quote("1.0.0")) && set_paper(dir, "name", quote(name));
    if based_on.len > 0 { fine = set_paper(dir, "based_on", quote(based_on)) && fine; }
    scan();
    return if fine && find_own(id) >= 0 { id } else { "" };
}

// ── sharing ─────────────────────────────────────────────────────────────────────────────

// What a mod still needs before others can get it, in the words of the page. "": nothing.
fn lacks(m: const Installed&) -> u8[..64] {
    var t: u8[..64] = [];
    let fields: u8[..12][] = ["name", "version", "author", "tags"];
    for f in fields {
        let n = paper_of(m, f);
        if n == 0 || (papers[n].is == data::Is.List && papers[n].count == 0) || (papers[n].is == data::Is.Text && data::text_of(paper(), n).len == 0) { data::say(t, if t.len > 0 { ", " } else { "" }, f); }
    }
    return t;
}
// Makes the file for others: shared/philipi.honey-1.0.0.agonmod. Returns its name, or "".
fn share_mod(i: i32, folder: const u8[:] = "shared") -> u8[..160] {
    let m = installed[i];
    var file: u8[..160] = [];
    data::say(file, folder, "/", str(m.id, "-", m.version, ".agonmod"));
    host::storage_remove("cache/share-mod");
    if !copy_files(m.dir, str("cache/share-mod/", m.id)) || !host::zip_make("cache/share-mod", file) { file.clear(); }
    host::storage_remove("cache/share-mod");
    return file;
}

// ── files from others ───────────────────────────────────────────────────────────────────

// Nothing of a file is stored before the player said yes. Until then it lies unpacked in cache/import/ and `offered` tells what is in it.
struct Offered { id: u8[..48] = "", dir: u8[..160] = "", hash: u8[..64] = "", bytes: i64 = 0, have: bool = false, at: Installed = Installed { .. } }
var offered: Offered[>..] = [];
var offered_pack: u8[>..] = [];                                   // the text of its pack.json
var offered_wrong: u8[..160] = "";

fn look_into(file: const u8[:]) -> bool {                         // .agonmod or .agonpack, also a whole path or an address from another app
    drop_offer();
    let leaf = file[data::last_slash(file)..];
    if !host::zip_open(file, "cache/import/a", MOST_BYTES, MOST_FILES) { data::say(offered_wrong, "this file is damaged, or it is no mod and no pack"); return false; }
    if host::storage_read("cache/import/a/pack.json", offered_pack) {
        var n = 0;
        each_entry("cache/import/a") { name, folder =>
            if !folder && name.ends_with(".agonmod") {
                n += 1;
                let to = str("cache/import/m", n);
                if host::zip_open(str("cache/import/a/", name), to, MOST_BYTES, MOST_FILES) { offer(to, name); }
                else { data::say(offered_wrong, name, " is damaged"); }
            }
        };
    } else { offer("cache/import/a", leaf); }
    return offered_wrong.len == 0;
}
fn offer(dir: const u8[:], file: const u8[:]) {
    var o = Offered { .. };
    data::say(o.id, only_folder(dir));
    data::say(o.dir, dir);
    if o.id.len > 0 { data::say(o.dir, "/", o.id); }              // the folder itself is in the file
    else {                                                        // or only what is in it: then the file has to carry the name
        var end = 0;
        while end < file.len && !(file[end] == '-' && end + 1 < file.len && ascii::is_digit(file[end + 1])) { end += 1; }
        let id = if end == file.len && file.ends_with(".agonmod") { file[..file.len - 8] } else { file[..end] };
        if !valid_id(id) { data::clear(offered_wrong, str("the file has to be named like philipi.honey-1.0.0.agonmod, and this one is '", file, "'")); return; }
        data::say(o.id, id);
    }
    let h, size = hash_files(o.dir);
    o.hash = h;
    o.bytes = size;
    o.have = find_mod(o.id, h) >= 0;
    look_at(Place.Store, o.id, o.dir, h);                         // the same reading as for installed ones, only to show it
    o.at = installed[installed.len - 1];
    installed.pop();
    if o.at.problem.len > 0 { data::say(offered_wrong, o.id, ": ", o.at.problem); return; }
    offered.push(o);
}
fn take_offer() -> bool {                                         // the player said yes
    var fine = true;
    for o in offered { if !o.have { fine = keep_in_store(o.dir, o.id, o.hash) && fine; } }
    host::storage_remove("cache/import");
    scan();
    return fine;
}
fn keep_in_store(dir: const u8[:], id: const u8[:], hash: const u8[:]) -> bool {
    let to = str("cache/mods/", hash);
    host::storage_remove(to);
    return copy_files(dir, str(to, "/", id)) && host::zip_make(to, str("store/", hash, ".agonmod"));
}
fn drop_offer() {
    offered.clear();
    offered_pack.clear();
    offered_wrong.clear();
    host::storage_remove("cache/import");
}

// ── the bin ─────────────────────────────────────────────────────────────────────────────

// Seven days in bin/<time>/, with the place it came from as its path there.
fn throw_away(i: i32) -> bool {
    let m = installed[i];
    if m.place == Place.Example { return false; }                 // comes with the game
    let to = str("bin/", host::clock());
    let file = str("store/", m.hash, ".agonmod");
    let fine = if m.place == Place.Own { copy_files(m.dir, str(to, "/", m.dir)) } else { copy_file(file, str(to, "/", file)) };
    if !fine { host::storage_remove(to); return false; }
    host::storage_write(str(to, "/name"), str(m.name, " ", m.version));                      // for the page of the bin
    if m.place == Place.Own { host::storage_remove(m.dir); } else { host::storage_remove(file); host::storage_remove(str("cache/mods/", m.hash)); }
    scan();
    return true;
}
fn copy_file(from: const u8[:], to: const u8[:]) -> bool { var b: u8[>..] = []; return host::storage_read(from, b) && host::storage_write(to, b); }
fn bring_back(time: const u8[:]) -> bool {                        // an entry of bin/; false: something is there again in its place
    var fine = true;
    each_entry(str("bin/", time, "/mods")) { id, folder => if host::storage_time(str("mods/", id)) != 0 || !copy_files(str("bin/", time, "/mods/", id), str("mods/", id)) { fine = false; } };
    each_entry(str("bin/", time, "/store")) { file, folder => if !copy_file(str("bin/", time, "/store/", file), str("store/", file)) { fine = false; } };
    if fine { host::storage_remove(str("bin/", time)); scan(); }
    return fine;
}
fn empty_bin() {                                                  // what is older than seven days
    each_entry("bin") { name, folder => let then, ok = parse_int(name); if !ok || host::clock() - then > 7 * DAY { host::storage_remove(str("bin/", name)); } };
}

// ── versions ────────────────────────────────────────────────────────────────────────────

fn numbers_of(version: const u8[:]) -> i64[3], i64 {              // "1.2" → 1, 2, 0 and how many of them were written
    var n: i64[3] = [0; 3];
    var given = 0;
    for part in split(version, '.') {
        let v, ok = parse_int(part);
        if !ok || given == 3 { break; }
        n[given] = v;
        given += 1;
    }
    return n, given;
}
fn order_of(a: const u8[:], b: const u8[:]) -> i64 {              // below 0: a is older
    let x, _ = numbers_of(a);
    let y, _ = numbers_of(b);
    for i in 3 { if x[i] != y[i] { return x[i] - y[i]; } }
    return 0;
}
fn newer(a: const u8[:], b: const u8[:]) -> bool { return order_of(a, b) > 0; }
fn fits_range(version: const u8[:], range: const u8[:]) -> bool { // ">=1.2", "^1.2", "1.2.x", "1.2", "*"
    let r = trim(range);
    if r.len == 0 || r == "*" { return true; }
    let v, _ = numbers_of(version);
    if r.starts_with(">=") { return order_of(version, trim(r[2..])) >= 0; }
    if r.starts_with("^") { let w, _ = numbers_of(r[1..]); return order_of(version, r[1..]) >= 0 && v[0] == w[0]; }
    let w, given = numbers_of(r);
    for i in given { if v[i] != w[i] { return false; } }
    return given > 0;
}
fn range_in_words(range: const u8[:]) -> u8[..40] {               // for sentences: "1.2 or newer"
    var t: u8[..40] = [];
    let r = trim(range);
    if r.starts_with(">=") { data::say(t, trim(r[2..]), " or newer"); }
    else if r.starts_with("^") { let w, _ = numbers_of(r[1..]); data::say(t, r[1..], " or newer, below ", str(w[0] + 1)); }
    else if r.len > 0 && r != "*" { data::say(t, "version ", r); }
    return t;
}
