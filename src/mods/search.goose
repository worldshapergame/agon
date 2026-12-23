// src/mods/search.goose (WS2): finding mods: the words and filters of the search field, sorting, and the chips above the list.
// For players: docs/MODDING.md §15, §16. Plan: docs/plans/ws2-manager-packs-and-bridge.md §2.
import std;
import data;
import host;
import .library;
import .order;
import .packs;
namespace mods;

enum Sort { Name, Changed, Used, Author, Size, Cost, Order }
struct Cost { id: u8[..48] = "", tick: f32 = 0.0, frame: f32 = 0.0 }                         // milliseconds, measured while it runs
var costs: Cost[>..] = [];
fn cost_of(id: const u8[:]) -> f64 { for &c in costs { if c.id == id { return c.tick + c.frame; } } return 0.0; }

// What a search has to look up once, and only when a word asks for it.
struct Member { file: u8[..64] = "", name: u8[..48] = "", id: u8[..48] = "" }                // a mod in a pack
root struct Facts { members: Member[>..] = [], packs_read: bool = false, newer: i32[>..] = [], updates_read: bool = false }

fn read_packs(f: Facts&) {
    if f.packs_read { return; }
    f.packs_read = true;
    var all: Listed[>..] = [];
    list_packs(all);
    for &l in all {
        var p = Pack { .. };
        open_pack(p, l.file);
        for &e in p.entries { f.members.push(Member { file: l.file, name: l.name, id: e.id }); }
    }
}
fn read_updates(f: Facts&) {
    if f.updates_read { return; }
    f.updates_read = true;
    var all: Update[>..] = [];
    updates(all);
    for u in all { f.newer.push(u.entry); }
}

// One row for each mod: the version that the active pack uses, else the newest. words: as typed; all of them have to fit.
fn find_mods(d: const data::Store&, words: const u8[:], sort_by: Sort, out: i32[>..]&) {
    out.clear();
    var f = Facts { .. };
    for i in installed.len {
        let m .= installed[i];
        let e = entry_of(active, m.id);
        var at = find_mod(m.id, if e >= 0 { active.entries[e].hash[..] } else { "" });
        if at < 0 { at = find_mod(m.id, ""); }
        if at != i { continue; }
        var fits = true;
        each_word(words) { w => if fits && !word_fits(f, d, at, w) { fits = false; } };
        if fits { out.push(at); }
    }
    sort_mods(sort_by, out);
}
fn count_mods(d: const data::Store&, words: const u8[:]) -> i64 { var found: i32[>..] = []; find_mods(d, words, Sort.Order, found); return found.len; }

fn word_fits(f: Facts&, d: const data::Store&, at: i32, word: const u8[:]) -> bool {
    if word.len > 1 && word[0] == '-' { return !word_fits_plain(f, d, at, word[1..]); }      // -has:code: without code
    return word_fits_plain(f, d, at, word);
}
fn word_fits_plain(f: Facts&, d: const data::Store&, at: i32, word: const u8[:]) -> bool {
    let m .= installed[at];
    var small: u8[..48] = [];
    for c in word { if small.len < small.cap { small.push(data::small(c)); } }
    let kind, value, filter = split_once(small, ':');
    if !filter { return anywhere(m, small); }
    if value.len == 0 { return true; }                            // still typing
    if kind == "is" { return is_so(f, d, at, value); }
    if kind == "tag" { return some_word(author_tags(m), value) || some_word(labels_of(m.id), value); }
    if kind == "label" { return some_word(labels_of(m.id), value); }
    if kind == "game" { return fits_range(value, text_in(m, "game")); }                       // works with this version of the game
    if kind == "size" { let b = size_of_mod(at); return if value == "small" { b < 1000000 } else if value == "large" { b >= 10000000 } else { compares(b, value) }; }
    if kind == "cost" { return compares(cost_of(m.id), value); }
    if kind == "pack" { read_packs(f); for &p in f.members { if p.id == m.id && (p.file.starts_with(value) || lowered(p.name).starts_with(value)) { return true; } } return false; }
    if kind == "api" { return tagged(m, small); }
    if kind == "needs" { return some_word(tags_of(m), small) || some_word_with(tags_of(m), "needs:", str(".", value)); }         // needs:someone.jars and needs:jars
    if kind == "has" || kind == "for" || kind == "permission" || kind == "author" || kind == "version" { return some_word(tags_of(m), small) || (kind == "author" && lowered(m.author).starts_with(value)); }
    return anywhere(m, small);
}
fn is_so(f: Facts&, d: const data::Store&, at: i32, what: const u8[:]) -> bool {
    let m .= installed[at];
    if what == "on" { return is_on(m.id); }
    if what == "off" { return !is_on(m.id); }
    if what == "mine" { return m.place == Place.Own; }
    if what == "error" { return m.problem.len > 0 || trouble_of(m.id).len > 0; }
    if what == "new" { return used_at(m.id) == 0 && m.place != Place.Example && host::clock() - m.changed < 7 * DAY; }      // came in the last week and was never on
    if what == "update" { read_updates(f); for e in f.newer { if active.entries[e].id == m.id { return true; } } return false; }
    if what == "unused" { read_packs(f); for &p in f.members { if p.id == m.id { return false; } } return true; }            // in no pack
    if what == "conflict" { for &c in data::conflicts(d) { if data::source(d, c.first).id == m.id || data::source(d, c.second).id == m.id { return true; } } return false; }
    return false;
}
fn anywhere(m: const Installed&, word: const u8[:]) -> bool {     // in its name, author, id, text, tags and labels
    return holds(m.name, word) || holds(m.author, word) || holds(m.id, word) || holds(text_in(m, "about"), word) || some_word(author_tags(m), word) || some_word(labels_of(m.id), word);
}
fn holds(text: const u8[:], small: const u8[:]) -> bool { return small.len == 0 || find(lowered(text), small) >= 0; }
fn lowered(text: const u8[:]) -> u8[>..] { var t: u8[>..] = []; for c in text { t.push(data::small(c)); } return t; }
fn some_word(all: const u8[:], start: const u8[:]) -> bool { var yes = false; each_word(all) { w => if w.starts_with(start) { yes = true; } }; return yes; }
fn some_word_with(all: const u8[:], start: const u8[:], part: const u8[:]) -> bool { var yes = false; each_word(all) { w => if w.starts_with(start) && find(w, part) >= 0 { yes = true; } }; return yes; }
fn author_tags(m: const Installed&) -> const u8[:] {              // they come first; the first automatic one is has:, for:, needs: or author:
    let all = tags_of(m);
    var end = all.len;
    for start in ["has:", "for:", "needs:", "permission:", "author:"] { let p = first_word_with(all, start); if p < end { end = p; } }
    return all[..end];
}
fn first_word_with(all: const u8[:], start: const u8[:]) -> i64 {
    var i = 0;
    while i < all.len {
        if all[i..].starts_with(start) { return i; }
        while i < all.len && all[i] != ' ' { i += 1; }
        i += 1;
    }
    return all.len;
}
fn compares(have: f64, wanted: const u8[:]) -> bool {             // <1mb, >0.5ms, 300kb
    if wanted.len == 0 { return true; }
    let less = wanted[0] == '<';
    let more = wanted[0] == '>';
    let rest = if less || more { wanted[1..] } else { wanted };
    var end = 0;
    while end < rest.len && (ascii::is_digit(rest[end]) || rest[end] == '.') { end += 1; }
    let n, ok = parse_flt(rest[..end]);
    if !ok { return true; }                                       // still typing
    let unit = rest[end..];
    let limit = n * (if unit == "kb" || unit == "s" { 1.0e3 } else if unit == "mb" { 1.0e6 } else if unit == "gb" { 1.0e9 } else { 1.0 });
    return if less { have < limit } else { have >= limit };
}

struct Sorting { at: i32, number: f64, text: u8[..48] }
fn sort_mods(by: Sort, out: i32[>..]&) {
    var all: Sorting[>..] = [];
    for at in out {
        let m .= installed[at];
        var s = Sorting { at: at, number: 0.0, text: "" };
        data::say(s.text, lowered(m.name));
        if by == Sort.Changed { s.number = -(m.changed as f64); }
        else if by == Sort.Used { s.number = -(used_at(m.id) as f64); }
        else if by == Sort.Author { s.text.clear(); data::say(s.text, lowered(m.author), " ", lowered(m.name)); }
        else if by == Sort.Size { s.number = -(size_of_mod(at) as f64); }
        else if by == Sort.Cost { s.number = -cost_of(m.id); }
        else if by == Sort.Order { s.number = 1.0e9; for i in running.len { if running[i].at == at { s.number = i; } } }                   // what does not run comes last
        all.push(s);
    }
    sort(all[..]) { a, b => a.number < b.number || (a.number == b.number && compare(a.text, b.text) < 0) };
    out.clear();
    for &s in all { out.push(s.at); }
}

// ── the chips above the list ────────────────────────────────────────────────────────────

struct TagCount { tag: u8[..32] = "", mods: i32 = 0 }
fn top_tags(out: TagCount[>..]&, most: i64) {                     // the tags that the mods here have most often
    out.clear();
    var ids: i32[>..] = [];
    for i in installed.len { if find_mod(installed[i].id, "") == i { ids.push(i as! i32); } }
    for at in ids {
        each_word(author_tags(installed[at])) { w =>
            var known = false;
            for &t in out { if t.tag == w { t.mods += 1; known = true; } }
            if !known { var t = TagCount { mods: 1 }; data::say(t.tag, w); out.push(t); }
        };
    }
    sort(out[..]) { a, b => a.mods > b.mods || (a.mods == b.mods && compare(a.tag, b.tag) < 0) };
    while out.len > most { out.pop(); }
}
fn save_search(name: const u8[:], words: const u8[:]) {           // a chip of the player; without words it goes
    var i = 0;
    while i < book.chips.len && book.chips[i].name != name { i += 1; }
    if i < book.chips.len { book.chips.remove_at(i); }
    if words.len > 0 { var c = Chip { .. }; data::say(c.name, name); data::say(c.words, words); book.chips.insert_at(i, c); }
    write_book();
}
