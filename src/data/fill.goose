// src/data/fill.goose (WS2): JSON into values of any type. Knows changes (times, plus, at_least, at_most, append, without), units,
// formulas, names of items and colours. Every mistake becomes a sentence with file and line; everything else still counts.
// Works on the bytes of the values with the map of their type (memory.goose), so there is one copy of this code for all kinds.
import std;
import .words;
import .fields;
import .parse;
import .units;
import .formula;
import .memory;
namespace data;

struct Item {                                                     // one entry of an "add", in load order
    kind: i32 = 0, source: i32 = 0, file: i32 = 0, node: i32 = 0,
    name: u8[..48] = "", short: i32 = 0,                          // "philipi.honey:honey"; where the short name begins
    row: i32 = -1,                                                // in the finished table; -1: taken out
    gone: i32 = -1,                                               // the source that took it out
}
struct Setting { source: i32 = 0, name: u8[..32] = "", value: f64 = 0.0, text: u8[..64] = "", number: bool = true, everyone: bool = false }
struct Kind { name: u8[..16] = "", world: bool = true, hash: u64 = 0, was: u64 = 0, version: u32 = 0, rows: i32 = 0 }      // number 0 means: none
struct Desk {                                                     // everything fill needs to know about where a value comes from
    doc: Doc, map: const Map&, items: const Item[:], settings: const Setting[:], kinds: const Kind[:],
    source: i32 = 0, kind: i32 = 0, id: const u8[:] = "", file: const u8[:] = "",
    folder: u8[..200] = "",                                       // where the file lies: a field `file` counts from there
    late: bool = false,                                           // second round: only the formulas
}

let no_map = Map { .. };
let no_items: Item[] = [];
let no_settings: Setting[] = [];
let no_kinds: Kind[] = [];
var noted: Problem[>..] = [];                                     // what is wrong, for problems(); one list, because table() may not write to the Store
var notes: Noted[>..] = [];                                       // the same places: who found it, and which field was meant
var noting: i32 = 0;                                              // the reader that is at work; 0: open() or one struct alone
var noting_item: u8[..48] = "";
struct Noted { reader: i32 = 0, path: u64 = 0, item: u8[..48] = "" }                  // path: only of a field that does not exist

// Who reads what. Several packages read one kind, each with the struct it needs: `light` has `sky` and `quality`. A field is only wrong
// when nobody who reads this item knows it. The checker (scripts/check_moddable.py) asks for this list too.
struct Reader { kind: u8[..24] = "", only: u8[..48] = "", form: u64 = 0 }
struct Known { reader: i32 = 0, path: u64 = 0 }
var readers: Reader[>..] = [];                                    // number 1 is the first
var ever: Reader[>..] = [];                                       // the same since the game began, each once. open() leaves it alone: until the packages have asked again, `readers` is empty
var known: Known[>..] = [];                                       // every field, and every case that can stand for its field

fn word_hash(a: const u8[:], b: const u8[:]) -> u64 {             // of "layers.size"; b: the last word
    var h: u64 = 14695981039346656037;
    for c in a { h = (h ^ c) * 1099511628211; }
    if a.len > 0 { h = (h ^ '.') * 1099511628211; }
    for c in b { h = (h ^ c) * 1099511628211; }
    return max(h, 1);
}
// The number of this reader. A new one takes back what others did not know and it does.
fn reader_of(kind: const u8[:], only: const u8[:], map: const Map&) -> i32 {
    let form = word_hash("", map.names);
    for &r, i in readers { if r.form == form && r.kind == kind && r.only == only { return i as! i32 + 1; } }
    var new = Reader { form: form };
    say(new.kind, kind);
    say(new.only, only);
    readers.push(new);
    var is_new = true;
    for &r in ever { if r.kind == new.kind && r.only == new.only { is_new = false; } }
    if is_new { ever.push(new); }
    let me = readers.len as! i32;
    // scripts/check_moddable.py puts a line here in its own copy, to look at every struct
    for i in 2..map.forms.len {
        let f = i as! i32;
        let path = path_of_form(map, map.forms[f].parent);
        if is_field(map, f) { known.push(Known { reader: me, path: word_hash(path, name_of(map, f)) }); }
        if map.forms[f].tag == CASE { let own = path_of_form(map, map.forms[map.forms[f].parent].parent); known.push(Known { reader: me, path: word_hash(own, snake(name_of(map, f))) }); }
        if is_field(map, f) && takes_entries(map, f) { known.push(Known { reader: me, path: word_hash(path, "*") }); }        // every name may stand here
    }
    drop_notes() { n => n.path != 0 && n.reader > 0 && same_kind(readers[n.reader - 1].kind, kind) && matches(n.item, only) && knows(me, n.path) };
    return me;
}
fn same_kind(a: const u8[:], b: const u8[:]) -> bool { let x, _, _ = split_once(a, '/'); let y, _, _ = split_once(b, '/'); return x == y; }
fn knows(reader: i32, path: u64) -> bool { for &k in known { if k.reader == reader && k.path == path { return true; } } return false; }
fn anybody_knows(path: u64, any: u64) -> bool {                   // about the item that is read now
    if noting == 0 { return false; }
    for &r, i in readers {
        let n = i as! i32 + 1;
        if n != noting && same_kind(r.kind, readers[noting - 1].kind) && matches(noting_item, r.only) && (knows(n, path) || knows(n, any)) { return true; }
    }
    return false;
}
fn drop_notes<F>() {                                              // F(note) says which ones go
    var keep: Problem[>..] = [];
    var by: Noted[>..] = [];
    for i in noted.len { if !F(notes[i]) { keep.push(noted[i]); by.push(notes[i]); } }
    if keep.len == noted.len { return; }
    noted.clear();
    notes.clear();
    noted.append(keep);
    notes.append(by);
}

fn note<P, Q, R, S, T>(k: const Desk&, line: i32, a: P, b: Q, c: R, d: S, e: T) { note_field(k, line, 0, a, b, c, d, e); }
fn note_field<P, Q, R, S, T>(k: const Desk&, line: i32, path: u64, a: P, b: Q, c: R, d: S, e: T) {
    var p = Problem { source: k.source, line: line };
    say(p.file, k.file);
    var t: u8[..160] = [];
    say(t, a, b, c, d, e);
    clear(p.text, t);
    for &old, i in noted {                                        // two readers, one mistake
        if old.line != p.line || old.source != p.source || old.file != p.file { continue; }
        if old.text == p.text { return; }
        if path != 0 && notes[i].path == path { if p.text.len > old.text.len { old = p; } return; }              // the one that knows a similar word
    }
    noted.push(p);
    notes.push(Noted { reader: noting, path: path, item: noting_item });
}

// What a package may say about its fields besides describe(): the kind whose items a text names, "" for none.
// Without an answer of its own ("?") a text is completed when it is exactly the short name of an item of the same mod.
fn describe<T>(row: const T&, field: const u8[:]) -> Field { return Field { .. }; }
fn refers<T>(row: const T&, field: const u8[:]) -> const u8[:] { return "?"; }

// ── colours, items and settings by name ───────────────────────────────────────────────

fn color_of(t: const u8[:]) -> u32, bool {                        // "#E8A317", "#E8A317CC", "#fa3" → 0xAARRGGBB
    if t.len < 4 || t[0] != '#' || (t.len != 4 && t.len != 7 && t.len != 9) { return 0, false; }
    var v: u32 = 0;
    for i in 1..t.len {
        let h = ascii::hex_value(t[i]);
        if h < 0 { return 0, false; }
        v = v * 16 + h as! u32;
        if t.len == 4 { v = v * 16 + h as! u32; }
    }
    if t.len == 9 { return (v >> 8) | (v << 24), true; }
    return v | 0xff000000, true;
}

// ── names ───────────────────────────────────────────────────────────────────────────────

fn short_name(i: const Item&) -> const u8[:] { return i.name[i.short..]; }

// The item a mod means with a name: its own, else the base game's, else the full name of any. kind 0: of any kind.
fn find_item(k: const Desk&, kind: i32, name: const u8[:]) -> i32 {
    var base: i32 = -1;
    for i in k.items.len {
        let item .= k.items[i];
        if kind != 0 && item.kind != kind { continue; }
        if item.name == name { base = i as! i32; }
        if k.source > 0 && item.source == k.source && short_name(item) == name { return i as! i32; }
    }
    return base;
}
// "honey" → "philipi.honey:honey", "setting:rate" → "setting:philipi.honey:rate". f: the form of the text.
fn complete(text: const u8[:], f: i32, line: i32, k: const Desk&, out: u8[>..]&) {
    if starts_with(text, "setting:") && !contains(text, '.') { format(out, "setting:", k.id, ":", text[8..]); return; }
    if called(k.map, f) == "sends" && k.source > 0 && text.len > 0 && !contains(text, ':') { format(out, k.id, ":", text); return; }      // a message to this mod's own world code
    let kind .= k.map.about[f].kind;
    if kind.len == 0 { out.append(text); return; }
    if kind == "?" {
        for word in ["name", "title", "text", "help", "about", "icon", "file", "key", "unit"] { if called(k.map, f) == word { out.append(text); return; } }
        let i = find_item(k, 0, text);
        if i >= 0 && k.items[i].source == k.source { out.append(k.items[i].name); } else { out.append(text); }
        return;
    }
    let number = kind_number(k, kind);
    let i = find_item(k, number, text);
    if i >= 0 { out.append(k.items[i].name); return; }
    out.append(text);
    if text.len == 0 { return; }
    var g = Guess { .. };
    for &item in k.items { if item.kind == number { consider(g, text, short_name(item)); } }
    note(k, line, "'", text, "' does not exist in ", kind, hint(g));
}
fn kind_number(k: const Desk&, name: const u8[:]) -> i32 {
    for i in 1..max(k.kinds.len, 1) { if k.kinds[i].name == name { return i as! i32; } }
    return -1;                                                    // so that nothing is found, and not everything
}
fn setting_of(k: const Desk&, name: const u8[:]) -> i32 {
    for i in k.settings.len { if k.settings[i].source == k.source && k.settings[i].name == name { return i as! i32; } }
    return -1;
}

// ── fill ────────────────────────────────────────────────────────────────────────────────

fn is_formula(d: Doc, n: i32) -> bool { return d.nodes[n].is == Is.Text && d.nodes[n].text.len > 0 && d.pool[d.nodes[n].text.at] == '='; }
fn is_change(word: const u8[:]) -> bool { return word == "times" || word == "plus" || word == "at_least" || word == "at_most"; }
fn has_change(d: Doc, n: i32) -> bool {                           // { "times": 2 }
    if d.nodes[n].is != Is.Object { return false; }
    var c = d.nodes[n].first;
    while c != 0 { if is_change(key_of(d, c)) { return true; } c = d.nodes[c].next; }
    return false;
}

// Puts the JSON value n into the form f at m[at..]. row: where the whole item begins, because a formula can use all its fields.
recursive fn fill(m: u8[:], row: i64, f: i32, at: i64, n: i32, k: const Desk&) {
    let g .= k.map.forms[f];
    let node = k.doc.nodes[n];
    if g.tag < TEXT { fill_number(m, row, f, at, n, k); }
    else if g.tag == TEXT { fill_text(m, row, f, at, n, k); }
    else if g.tag == ENUM { fill_enum(m, row, f, at, n, k); }
    else if g.tag == LIST || g.tag == ARRAY { fill_list(m, row, f, at, n, k); }
    else if node.is == Is.Object { fill_fields(m, row, f, at, n, k); }
    else if node.is == Is.List {                                  // the fields in their order: a direction as [0, 1, 0]
        var c = node.first;
        var to = g.first;
        while c != 0 && to != 0 { fill(m, row, to, at + k.map.forms[to].at, c, k); c = k.doc.nodes[c].next; to = k.map.forms[to].next; }
        if c != 0 && !k.late { note(k, node.line, "this list has more values than '", called(k.map, f), "' has fields", "", ""); }
    } else if node.is != Is.Null { fill_first(m, row, f, at, n, k); }
}
fn fill_first(m: u8[:], row: i64, f: i32, at: i64, n: i32, k: const Desk&) {        // a single value goes into the first field that is not the name
    var to = k.map.forms[f].first;
    if to != 0 && name_of(k.map, to) == "name" && k.map.forms[to].next != 0 { to = k.map.forms[to].next; }
    if to != 0 { fill(m, row, to, at + k.map.forms[to].at, n, k); }
}
fn fill_fields(m: u8[:], row: i64, f: i32, at: i64, n: i32, k: const Desk&) {       // of a struct or a case, from an object
    var c = k.doc.nodes[n].first;
    while c != 0 { fill_field(m, row, f, at, c, k); c = k.doc.nodes[c].next; }
}
fn fill_field(m: u8[:], row: i64, f: i32, at: i64, c: i32, k: const Desk&) {
    let key = key_of(k.doc, c);
    let own = child(k.map, f, key);
    if own > 0 { fill(m, row, own, at + k.map.forms[own].at, c, k); return; }
    if f == TOP && key == "like" { return; }
    var i = k.map.forms[f].first;                                 // { "tube": { ... } }, where a field is an enum with such a case
    var list: i32 = 0;
    var lists = 0;
    while i != 0 {
        let to = find_case(k.map, i, key);
        if to > 0 { fill_case(m, row, i, at + k.map.forms[i].at, to, c, k); return; }
        if takes_entries(k.map, i) { list = i; lists += 1; }
        i = k.map.forms[i].next;
    }
    if lists == 1 { fill_entry(m, row, list, at + k.map.forms[list].at, c, k); return; }      // its only list with names: "on_pour": { "water": "splash" }
    if k.late { return; }
    let path = path_of_form(k.map, f);
    let meant = word_hash(path, key);
    if anybody_knows(meant, word_hash(path, "*")) { return; }
    var g = Guess { .. };
    i = k.map.forms[f].first;
    while i != 0 { consider(g, key, name_of(k.map, i)); i = k.map.forms[i].next; }
    note_field(k, k.doc.nodes[c].line, meant, "there is no field '", key, "' here", hint(g), "");
}

fn fill_number(m: u8[:], row: i64, f: i32, at: i64, n: i32, k: const Desk&) {
    let g .= k.map.forms[f];
    let node = k.doc.nodes[n];
    let what .= k.map.about[f].field;
    if node.is == Is.Object {
        var c = node.first;
        while c != 0 {
            let how = key_of(k.doc, c);
            if !is_change(how) { if !k.late { note(k, k.doc.nodes[c].line, "'", how, "' is no change; there are times, plus, at_least and at_most", "", ""); } }
            else if is_formula(k.doc, c) == k.late {
                let x, ok = amount(c, if how == "times" { Unit.None } else { what.unit }, how == "plus", m, row, f, k);
                let was = number_at(g, m, at);
                if ok { put_checked(m, f, at, if how == "times" { was * x } else if how == "plus" { was + x } else if how == "at_least" { max(was, x) } else { min(was, x) }, k.doc.nodes[c].line, k); }
            }
            c = k.doc.nodes[c].next;
        }
        return;
    }
    if is_formula(k.doc, n) != k.late { return; }
    if g.tag == BOOL && (node.is == Is.Yes || node.is == Is.No) { m[at] = if node.is == Is.Yes { 1 } else { 0 }; return; }
    if g.tag == U32 && node.is == Is.Text { let c, ok = color_of(text_of(k.doc, n)); if ok { put_bits(m, at, 4, c); return; } }
    if g.tag <= U64 && node.is == Is.Text && !k.late && number_length(trim(text_of(k.doc, n))) == 0 {      // the name of an item: its row
        let name = text_of(k.doc, n);
        let of .= k.map.about[f].kind;
        let kind = if of == "?" || of == "" { k.kind } else { kind_number(k, of) };
        let i = find_item(k, kind, name);
        if i >= 0 && k.items[i].row >= 0 { put_number(g, m, at, k.items[i].row); return; }
        var guess = Guess { .. };
        for &item in k.items { if item.kind == kind { consider(guess, name, short_name(item)); } }
        note(k, node.line, "'", name, "' does not exist", hint(guess), "");
        return;
    }
    let x, ok = amount(n, what.unit, false, m, row, f, k);
    if ok { put_checked(m, f, at, x, node.line, k); }
}
fn put_checked(m: u8[:], f: i32, at: i64, x: f64, line: i32, k: const Desk&) {
    let what .= k.map.about[f].field;
    if x < what.lo || x > what.hi {
        var edge: u8[>..] = [];
        format(edge, if x < what.lo { what.lo } else { what.hi });
        note(k, line, "'", called(k.map, f), if x < what.lo { "' is too small; the smallest value is " } else { "' is too large; the largest value is " }, edge, "");
    }
    put_number(k.map.forms[f], m, at, if x < what.lo { what.lo } else if x > what.hi { what.hi } else { x });
}
// A number, a text with a unit, or a formula.
fn amount(n: i32, unit: Unit, step: bool, m: const u8[:], row: i64, f: i32, k: const Desk&) -> f64, bool {
    let node = k.doc.nodes[n];
    let field = called(k.map, f);
    if node.is == Is.Number { return node.number, true; }
    if node.is != Is.Text { note(k, node.line, "'", field, "' needs ", unit_name(unit), ""); return 0.0, false; }
    let text = text_of(k.doc, n);
    if is_formula(k.doc, n) {
        var code = Formula { .. };
        let wrong = translate(text, code) { name =>
            var what: Meaning = Meaning.Unknown;
            let i = setting_of(k, name);
            if i >= 0 { what = Meaning.Known { value: k.settings[i].value }; }
            else {
                let place = place_of(k.map, name);
                if place >= 0 { what = Meaning.Known { value: value_at(k.map, m[row..], place) }; }
            }
            what
        };
        if wrong.len > 0 { note(k, node.line, "the formula of '", field, "' does not work: ", wrong, ""); return 0.0, false; }
        return value(code, []), true;
    }
    let x, wrong = measure(text, unit, step);
    if wrong == Wrong.Nothing { return x, true; }
    if wrong == Wrong.UnknownUnit { note(k, node.line, "'", text, "' has a unit that is not known", "", ""); }
    else { note(k, node.line, "'", field, "' needs ", unit_name(unit), ""); }
    return 0.0, false;
}

// Enums: "smooth", or { "tube": { "radius": "20 cm" } }.
fn find_case(map: const Map&, f: i32, word: const u8[:]) -> i32 {                  // 0: f is no enum or has no such case
    if map.forms[f].tag != ENUM { return 0; }
    var c = map.forms[f].first;
    while c != 0 { if same_word(name_of(map, c), word) { return c; } c = map.forms[c].next; }
    return 0;
}
fn fill_enum(m: u8[:], row: i64, f: i32, at: i64, n: i32, k: const Desk&) {
    let node = k.doc.nodes[n];
    let object = node.is == Is.Object && node.count == 1;
    if !object && node.is != Is.Text { if !k.late { note(k, node.line, "'", called(k.map, f), "' needs a word", "", ""); } return; }
    let word = if object { key_of(k.doc, node.first) } else { text_of(k.doc, n) };
    let to = find_case(k.map, f, word);
    if to > 0 { if object { fill_case(m, row, f, at, to, node.first, k); } else if !k.late { put_case(k.map, f, m, at, to); } return; }
    if k.late { return; }
    var all: u8[..100] = [];
    var c = k.map.forms[f].first;
    while c != 0 { if all.len > 0 { say(all, ", "); } say(all, snake(name_of(k.map, c))); c = k.map.forms[c].next; }
    note(k, node.line, "'", word, "' is not possible here; there are ", all, "");
}
recursive fn fill_case(m: u8[:], row: i64, f: i32, at: i64, to: i32, n: i32, k: const Desk&) {
    if case_at(k.map, f, m, at) != to { put_case(k.map, f, m, at, to); }            // the same case again keeps its other values
    let node = k.doc.nodes[n];
    let inside = at + k.map.forms[to].at;
    let first = k.map.forms[to].first;
    if node.is == Is.Object { fill_fields(m, row, to, inside, n, k); }
    else if node.is != Is.Null && node.is != Is.Yes && first != 0 { fill(m, row, first, inside + k.map.forms[first].at, n, k); }
}

// ── lists and arrays ────────────────────────────────────────────────────────────────────

fn fill_list(m: u8[:], row: i64, f: i32, at: i64, n: i32, k: const Desk&) {
    let g .= k.map.forms[f];
    let node = k.doc.nodes[n];
    let grows = g.tag == LIST;
    if node.is == Is.Text && k.map.forms[g.first].tag == U8 {     // four bytes of a colour
        let c, ok = color_of(text_of(k.doc, n));
        if !ok { if !k.late { note(k, node.line, "'", called(k.map, f), "' needs a colour like '#E8A317'", "", ""); } return; }
        if grows && !k.late { set_count(k.map, f, m, at, 4); }
        for i in min(count_at(g, m, at), 4) { m[element_at(k.map, f, at, i)] = (if i == 3 { c >> 24 } else { c >> (16 - i * 8) }) as! u8; }
        return;
    }
    if node.is == Is.List {
        if !k.late && node.count > g.room { too_many(f, node.line, k); }
        if !k.late && grows { set_count(k.map, f, m, at, 0); set_count(k.map, f, m, at, node.count); }
        fill_from(m, row, f, at, 0, n, k);
        return;
    }
    if node.is == Is.Object {
        if has_change(k.doc, n) { for i in count_at(g, m, at) { fill(m, row, g.first, element_at(k.map, f, at, i), n, k); } return; }     // every number of the list
        let more = member(k.doc, n, "append");
        let less = member(k.doc, n, "without");
        if less > 0 && !k.late { var c = k.doc.nodes[less].first; while c != 0 { drop(m, f, at, c, k); c = k.doc.nodes[c].next; } }
        if more > 0 {
            let many = k.doc.nodes[more].is == Is.List;
            let count: i64 = if many { k.doc.nodes[more].count } else { 1 };
            var from = max(count_at(g, m, at) - count, 0);        // in the second round the new ones are the last ones
            if !k.late {
                from = count_at(g, m, at);
                if from + count > g.room { too_many(f, node.line, k); }
                set_count(k.map, f, m, at, from + count);
            }
            if many { fill_from(m, row, f, at, from, more, k); } else if from < count_at(g, m, at) { fill(m, row, g.first, element_at(k.map, f, at, from), more, k); }
        }
        if more > 0 || less > 0 { return; }
        if !takes_entries(k.map, f) { if !k.late { note(k, node.line, "'", called(k.map, f), "' needs a list", "", ""); } return; }
        var c = node.first;
        while c != 0 { fill_entry(m, row, f, at, c, k); c = k.doc.nodes[c].next; }
        return;
    }
    if node.is == Is.Null { return; }
    if grows { if !k.late { set_count(k.map, f, m, at, 0); set_count(k.map, f, m, at, 1); } if count_at(g, m, at) > 0 { fill(m, row, g.first, element_at(k.map, f, at, 0), n, k); } }
    else { for i in g.room { fill(m, row, g.first, element_at(k.map, f, at, i), n, k); } }             // one number for a whole array
}
fn fill_from(m: u8[:], row: i64, f: i32, at: i64, start: i64, list: i32, k: const Desk&) {              // the values of a JSON list, as far as there are elements
    var c = k.doc.nodes[list].first;
    var i = start;
    while c != 0 && i < count_at(k.map.forms[f], m, at) { fill(m, row, k.map.forms[f].first, element_at(k.map, f, at, i), c, k); c = k.doc.nodes[c].next; i += 1; }
}
fn too_many(f: i32, line: i32, k: const Desk&) {
    var t: u8[>..] = [];
    format(t, k.map.forms[f].room);
    note(k, line, "'", called(k.map, f), "' has room for ", t, "; the rest is left out");
}

// A list whose elements have a field `name` can be written as an object: "pins": { "power": "in" }.
fn takes_entries(map: const Map&, f: i32) -> bool { return map.forms[f].tag == LIST && map.forms[map.forms[f].first].tag == STRUCT && child(map, map.forms[f].first, "name") > 0; }
fn find_entry(map: const Map&, f: i32, m: const u8[:], at: i64, name: const u8[:]) -> i64 {             // the number of the element with this name, or how many there are
    let n = count_at(map.forms[f], m, at);
    for i in n { if name_at(map, map.forms[f].first, m, element_at(map, f, at, i)) == name { return i; } }
    return n;
}
fn new_entry(m: u8[:], f: i32, at: i64, c: i32, k: const Desk&) -> i64 {                                 // its number, or -1
    let e = k.map.forms[f].first;
    let named = child(k.map, e, "name");
    var name: u8[>..] = [];
    complete(key_of(k.doc, c), named, k.doc.nodes[c].line, k, name);
    let i = find_entry(k.map, f, m, at, name);
    if i < count_at(k.map.forms[f], m, at) { return i; }
    if k.late { return -1; }
    if i >= k.map.forms[f].room { too_many(f, k.doc.nodes[c].line, k); return -1; }
    set_count(k.map, f, m, at, i + 1);
    if !put_text(k.map.forms[named], m, element_at(k.map, f, at, i) + k.map.forms[named].at, name) { note(k, k.doc.nodes[c].line, "the name '", name, "' is too long", "", ""); }
    return i;
}
fn fill_entry(m: u8[:], row: i64, f: i32, at: i64, c: i32, k: const Desk&) {
    let i = new_entry(m, f, at, c, k);
    if i >= 0 { fill(m, row, k.map.forms[f].first, element_at(k.map, f, at, i), c, k); }
}
fn drop(m: u8[:], f: i32, at: i64, c: i32, k: const Desk&) {      // "without": ["wood"]
    if k.doc.nodes[c].is != Is.Text { note(k, k.doc.nodes[c].line, "'without' needs names", "", "", "", ""); return; }
    let e = k.map.forms[f].first;
    let named = if k.map.forms[e].tag == STRUCT { child(k.map, e, "name") } else { e };
    if k.map.forms[named].tag != TEXT { note(k, k.doc.nodes[c].line, "'", called(k.map, f), "' has no names", "", ""); return; }
    var name: u8[>..] = [];
    complete(text_of(k.doc, c), named, k.doc.nodes[c].line, k, name);
    let n = count_at(k.map.forms[f], m, at);
    let size = k.map.forms[e].size;
    var to = 0;
    for i in n {
        let from = element_at(k.map, f, at, i);
        let has = name_at(k.map, e, m, from);
        if has == name || has == text_of(k.doc, c) { continue; }
        let place = element_at(k.map, f, at, to);
        if to < i { for j in size { m[place + j] = m[from + j]; } }
        to += 1;
    }
    set_count(k.map, f, m, at, to);
}

// ── texts ───────────────────────────────────────────────────────────────────────────────

fn fill_text(m: u8[:], row: i64, f: i32, at: i64, n: i32, k: const Desk&) {
    let node = k.doc.nodes[n];
    let old = text_at(k.map.forms[f], m, at);
    var t: u8[>..] = [];
    if node.is == Is.Text {
        let text = text_of(k.doc, n);
        if is_formula(k.doc, n) {
            if !k.late { return; }
            fill_settings(text, m, row, node.line, k, t);
        } else {
            if k.late { return; }
            if called(k.map, f) == "file" && k.folder.len > 0 && text.len > 0 { format(t, k.folder, "/", text); }
            else { complete(text, f, node.line, k, t); }
        }
    } else {
        if k.late { return; }
        if node.is == Is.Number { t.append(text_of(k.doc, n)); }
        else if node.is == Is.List { put_words(t, k.doc, n); }    // words of one text: "tags": ["metal", "hard"]
        else if node.is == Is.Object {
            let more = member(k.doc, n, "append");
            let less = member(k.doc, n, "without");
            each_word(old) { w => if !listed(k.doc, less, w) { if t.len > 0 { t.push(' '); } t.append(w); } };
            put_words(t, k.doc, more);
        } else { note(k, node.line, "'", called(k.map, f), "' needs a text", "", ""); return; }
    }
    if !put_text(k.map.forms[f], m, at, t) { note(k, node.line, "the text of '", called(k.map, f), "' is too long and was cut", "", ""); }
}
fn put_words(t: u8[>..]&, d: Doc, n: i32) {                       // of a text or a list of texts
    if n == 0 { return; }
    if d.nodes[n].is == Is.Text { if t.len > 0 { t.push(' '); } t.append(text_of(d, n)); }
    var c = d.nodes[n].first;
    while c != 0 { if d.nodes[c].is == Is.Text { if t.len > 0 { t.push(' '); } t.append(text_of(d, c)); } c = d.nodes[c].next; }
}
fn listed(d: Doc, list: i32, word: const u8[:]) -> bool {
    if list == 0 { return false; }
    if d.nodes[list].is == Is.Text { return text_of(d, list) == word; }
    var c = d.nodes[list].first;
    while c != 0 { if d.nodes[c].is == Is.Text && text_of(d, c) == word { return true; } c = d.nodes[c].next; }
    return false;
}

// A formula in a text is calculated by the owner of the kind, again and again. Here the settings of the mod become numbers, so the owner
// only meets names it knows. A pin or knob with the same name as a setting is meant first.
fn fill_settings(text: const u8[:], m: const u8[:], row: i64, line: i32, k: const Desk&, out: u8[>..]&) {
    let only = setting_of(k, trim(text[1..]));
    if only >= 0 && !k.settings[only].number { out.append(k.settings[only].text); return; }
    var f = Formula { .. };
    let wrong = translate(text, f) { name => let any: Meaning = Meaning.Input { number: 0 }; any };
    if wrong.len > 0 { note(k, line, "this formula does not work: ", wrong, "", "", ""); }
    var i = 0;
    while i < text.len {
        if !ascii::is_alpha(text[i]) && text[i] != '_' { out.push(text[i]); i += 1; continue; }
        let from = i;
        while i < text.len && word_letter(text[i]) { i += 1; }
        let word = text[from..i];
        let at = setting_of(k, word);
        if at >= 0 && !names_element(k.map, m, row, word) { format(out, if k.settings[at].value < 0.0 { "(" } else { "" }, k.settings[at].value, if k.settings[at].value < 0.0 { ")" } else { "" }); }
        else { out.append(word); }
    }
}
fn names_element(map: const Map&, m: const u8[:], row: i64, word: const u8[:]) -> bool {                 // is there a pin, knob, … called so?
    var f = map.forms[TOP].first;
    while f != 0 {
        let at = row + map.forms[f].at;
        if takes_entries(map, f) && find_entry(map, f, m, at, word) < count_at(map.forms[f], m, at) { return true; }
        f = map.forms[f].next;
    }
    return false;
}

// The word list of a field `tags`, for "tag:metal".
fn has_tag(map: const Map&, m: const u8[:], row: i64, tag: const u8[:]) -> bool {
    let f = child(map, TOP, "tags");
    if f == 0 { return false; }
    let at = row + map.forms[f].at;
    if map.forms[f].tag == LIST { return find_entry(map, f, m, at, tag) < count_at(map.forms[f], m, at); }
    var yes = false;
    each_word(text_at(map.forms[f], m, at)) { w => if w == tag { yes = true; } };
    return yes;
}
