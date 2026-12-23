// src/data/merge.goose (WS2): the untyped half: reads the files, says which mod adds, changes and takes out what, finds conflicts, makes
// the hashes. What the values mean is decided later, in table().
import std;
import core;
import host;
import .fields;
import .parse;
import .memory;
import .fill;
import .table;
namespace data;

struct File {
    source: i32 = 0, kind: i32 = 0, name: u8[..80] = "",          // "matter/water.json"
    root: i32 = 0, formulas: bool = false, hash: u64 = 0, time: i64 = 0,
    raw: Span = Span { .. },
}
struct Choice { kind: i32 = 0, item: u8[..48] = "", field: u8[..32] = "", source: i32 = -1 }       // -1: keep the original
struct Touch { item: i32, source: i32, line: i32, field: Span }                                    // a mod sets this field

let SCREEN: u8[..16][6] = ["light", "sounds", "ui", "controls", "text", "profile"];                // kinds that may differ between players
let FILES: u8[..16][2] = ["builds", "worlds"];                                                      // kinds whose items are whole files

fn is_me(d: const Store&, source: i32) -> bool { return source > 0 && d.sources[source].id == "me"; }
fn find_kind(d: const Store&, name: const u8[:]) -> i32 {         // 0: no source has such a folder
    for i in 1..max(d.kinds.len, 1) { if d.kinds[i].name == name { return i as! i32; } }
    return 0;
}
fn stem_of(f: const File&) -> const u8[:] {                       // "matter/water.json" → "water"
    let from = position(f.name, '/') + 1;
    let dot = rfind(f.name, ".");
    return f.name[from..if dot > from { dot } else { f.name.len }];
}
fn matches(name: const u8[:], only: const u8[:]) -> bool {        // "on_*", "-on_* -theme"
    if only.len == 0 { return true; }
    var found = false;
    var takes = false;
    var refused = false;
    each_word(only) { w =>
        let less = w[0] == '-';
        let p = if less { w[1..] } else { w };
        if !less { takes = true; }
        let hit = if p.len > 0 && p[p.len - 1] == '*' { starts_with(name, p[..p.len - 1]) } else { name == p };
        if hit { if less { refused = true; } else { found = true; } }
    };
    return !refused && (found || !takes);
}
fn doc_of(d: const Store&) -> Doc { return Doc { nodes: d.nodes, pool: d.pool }; }
fn desk(d: const Store&, map: const Map&, file: i32, late: bool) -> Desk {
    let f .= d.files[file];
    var k = Desk { doc: doc_of(d), map: map, items: d.items, settings: d.settings, kinds: d.kinds, source: f.source, kind: f.kind, id: d.sources[f.source].id, file: f.name, late: late };
    say(k.folder, d.sources[f.source].dir, "/", d.kinds[f.kind].name);
    return k;
}
fn item_at(d: const Store&, node: i32) -> i32 { for i in d.items.len { if d.items[i].node == node { return i as! i32; } } return -1; }
fn is_operation(k: Doc, n: i32) -> bool { return has_change(k, n) || member(k, n, "append") > 0 || member(k, n, "without") > 0; }
fn choice(d: const Store&, item: i32, field: const u8[:]) -> i32 {                                // -2: nothing was chosen
    for &c in d.choices { if c.kind == d.items[item].kind && c.item == d.items[item].name && c.field == field { return c.source; } }
    return -2;
}
fn is_choice(d: const Store&, item: i32) -> bool {
    for &c in d.choices { if c.kind == d.items[item].kind && c.item == d.items[item].name { return true; } }
    return false;
}

fn forget(kind: i32) {                                            // what table() noted about this kind the last time
    var keep: Problem[>..] = [];
    var by: i32[>..] = [];
    for i in noted.len { if noted_kind[i] != kind { keep.push(noted[i]); by.push(noted_kind[i]); } }
    if keep.len == noted.len { return; }
    noted.clear();
    noted_kind.clear();
    noted.append(keep);
    noted_kind.append(by);
}

// Reads all files again. choices: the active pack as JSON ("mods" with their "settings", "choices"); "" if there is none.
// A file with a mistake keeps the version that worked last.
fn open(d: Store&, sources: const Source[:], choices: const u8[:]) -> bool {
    noted.clear();
    noted_kind.clear();
    noting = 0;
    d.old_raw.clear();
    d.old_raw.append(d.raw);
    var before: Source[>..] = [];
    before.append(d.sources);
    d.old_files.clear();
    d.old_files.append(d.files);
    d.raw.clear(); d.files.clear(); d.items.clear(); d.settings.clear(); d.choices.clear(); d.conflicts.clear(); d.nodes.clear(); d.pool.clear();
    d.sources.clear();
    d.sources.append(sources);
    d.count = sources.len as! i32;
    if d.kinds.len == 0 { d.kinds.push(Kind { .. }); }            // number 0 means: none
    d.nodes.push(Node { .. });
    d.pack = 0;
    if choices.len > 0 {
        let root, line, wrong = parse(choices, d.nodes, d.pool);
        d.pack = root;
        let f = File { name: "pack.json" };
        if root == 0 { complain(d, f, line, wrong); }
    }
    for i in sources.len { read_source(d, i as! i32, before); }
    read_choices(d);
    for i in d.files.len { list_items(d, i as! i32); }
    for i in d.files.len { take_out(d, i as! i32); }
    number_rows(d);
    find_conflicts(d);
    make_hashes(d);
    return d.count > 0;
}

fn path_of(d: const Store&, source: i32, name: const u8[:]) -> u8[..260] {
    var p: u8[..260] = [];
    say(p, d.sources[source].dir, "/", name);
    return p;
}
fn read_source(d: Store&, source: i32, before: const Source[:]) {
    var list: u8[>..] = [];
    host::storage_list(d.sources[source].dir, list);
    read_settings(d, source, before);
    each_split(list, '\n') { entry =>
        if entry.len > 1 && entry[entry.len - 1] == '/' && entry[0] != '.' {
            let folder = entry[..entry.len - 1];
            if folder != "shaders" && folder != "patch" && folder.len <= 16 { read_kind(d, source, folder, before); }
        }
    };
}
fn read_kind(d: Store&, source: i32, folder: const u8[:], before: const Source[:]) {
    var kind = find_kind(d, folder);
    if kind == 0 {
        kind = d.kinds.len as! i32;
        var k = Kind { world: !contains_text(SCREEN, folder) };
        say(k.name, folder);
        d.kinds.push(k);
    }
    var list: u8[>..] = [];
    let where = path_of(d, source, folder);
    host::storage_list(where, list);
    let whole_files = contains_text(FILES, folder);
    each_split(list, '\n') { entry =>
        if entry.len > 0 && entry[0] != '.' && entry[entry.len - 1] != '/' && folder.len + 1 + entry.len <= 80 {
            var f = File { source: source, kind: kind };
            say(f.name, folder, "/", entry);
            if ends_with(entry, ".json") { if is_me(d, source) && d.kinds[kind].world { complain(d, f, 0, "your own settings cannot change the world"); } else { read_file(d, f, before); } }
            else if whole_files { file_item(d, f); }
        }
    };
}
fn contains_text(list: const u8[..16][:], word: const u8[:]) -> bool { for &t in list { if t == word { return true; } } return false; }
fn complain(d: const Store&, f: const File&, line: i32, text: const u8[:]) {
    var p = Problem { source: f.source, file: f.name, line: line };
    clear(p.text, text);
    noted.push(p);
    noted_kind.push(0);
}

fn read_file(d: Store&, new: File, before: const Source[:]) {
    var f = new;
    f.raw.at = d.raw.len as! i32;
    let path = path_of(d, f.source, f.name);
    if !host::storage_read(path, d.raw) { return; }
    f.raw.len = d.raw.len as! i32 - f.raw.at;
    let nodes = d.nodes.len;
    let root, line, wrong = parse(d.raw[f.raw.at..], d.nodes, d.pool);
    f.root = root;
    if root == 0 {
        complain(d, f, line, wrong);
        let old = old_version(d, f, before);                      // what worked last stays in use
        if old >= 0 {
            let at = d.raw.len as! i32;
            let was = d.old_files[old].raw;
            d.raw.append(d.old_raw[was.at..was.at + was.len]);
            f.raw = Span { at: at, len: was.len };
            let again, _, _ = parse(d.raw[at..], d.nodes, d.pool);
            f.root = again;
        }
    } else if d.nodes[root].is != Is.Object { complain(d, f, 1, "the file has to begin with {"); f.root = 0; }
    for i in nodes..d.nodes.len { if is_formula(doc_of(d), i as! i32) { f.formulas = true; } }
    if f.root > 0 {
        each(doc_of(d), f.root) { c =>
            let key = key_of(doc_of(d), c);
            if key != "add" && key != "change" && key != "remove" && key != "$schema" { complain(d, f, d.nodes[c].line, "there are only the sections 'add', 'change' and 'remove'"); }
        };
    }
    f.hash = short_hash(d.raw[f.raw.at..f.raw.at + f.raw.len]);
    d.files.push(f);
}
fn old_version(d: const Store&, f: const File&, before: const Source[:]) -> i32 {
    for i in d.old_files.len {
        let o .= d.old_files[i];
        if o.root > 0 && o.name == f.name && o.source < before.len && before[o.source].id == d.sources[f.source].id && before[o.source].dir == d.sources[f.source].dir { return i as! i32; }
    }
    return -1;
}
// A saved piece or world: the file itself is the item.
fn file_item(d: Store&, new: File) {
    var f = new;
    let path = path_of(d, f.source, f.name);
    f.time = host::storage_time(path);
    for &o in d.old_files { if o.name == f.name && o.time == f.time && o.source < d.sources.len && o.source == f.source { f.hash = o.hash; } }     // unchanged since the last look
    if f.hash == 0 {
        var bytes: u8[>..] = [];
        host::storage_read(path, bytes);
        f.hash = short_hash(bytes);
    }
    let me = d.nodes.len as! i32;                                 // as if { "file": "castle.agonpiece" } stood in a file
    let at = d.pool.len as! i32;
    let short = f.name[position(f.name, '/') + 1..];
    d.pool.append("file");
    d.pool.append(short);
    d.nodes.push(Node { is: Is.Object, first: me + 1, count: 1 });
    d.nodes.push(Node { is: Is.Text, key: Span { at: at, len: 4 }, text: Span { at: at + 4, len: short.len as! i32 } });
    d.files.push(f);
    var item = Item { kind: f.kind, source: f.source, file: d.files.len as! i32 - 1, node: me };
    name_item(d, item, stem_of(f));
    d.items.push(item);
}
fn short_hash(bytes: const u8[:]) -> u64 {                        // first 8 bytes of BLAKE2b, with the line ends of Unix
    var plain: u8[>..] = [];
    if contains(bytes, '\r') { for c in bytes { if c != '\r' { plain.push(c); } } }
    let h = core::hash_of(if plain.len > 0 { plain } else { bytes });
    return first_bytes(h);
}
fn first_bytes(h: core::Hash) -> u64 { var x: u64 = 0; for i in 8 { x |= (h.bytes[i] as u64) << (i * 8); } return x; }

fn name_item(d: const Store&, item: Item&, short: const u8[:]) -> bool {
    if item.source > 0 { say(item.name, d.sources[item.source].id, ":"); }
    item.short = item.name.len as! i32;
    say(item.name, short);
    return item.name.len == item.short + short.len;
}
fn list_items(d: Store&, file: i32) {
    let f = d.files[file];
    if f.root == 0 { return; }
    let add = member(doc_of(d), f.root, "add");
    if add > 0 && d.nodes[add].is != Is.Object { complain(d, f, d.nodes[add].line, "'add' needs { name: { ... } }"); return; }
    each(doc_of(d), add) { c =>
        var item = Item { kind: f.kind, source: f.source, file: file, node: c };
        let name = key_of(doc_of(d), c);
        if name.len == 0 || contains(name, '/') || contains(name, ' ') { complain(d, f, d.nodes[c].line, "a name has no blanks and no /"); }
        else if !name_item(d, item, name) { complain(d, f, d.nodes[c].line, "the name of the mod and of the item together are longer than 48 letters"); }
        else { add_item(d, item, f); }
    };
    // Files of texts have no list of names that must exist: a translation may name everything.
    if d.kinds[f.kind].name == "text" {
        each(doc_of(d), member(doc_of(d), f.root, "change")) { c =>
            var item = Item { kind: f.kind, source: 0, file: file, node: -1 };
            text_name(d, f.source, key_of(doc_of(d), c), item.name);
            var known = false;
            for &other in d.items { if other.kind == f.kind && other.name == item.name && stem_of(d.files[other.file]) == stem_of(f) { known = true; } }
            if !known && item.name.len < 48 { d.items.push(item); }
        };
    }
}
fn add_item(d: Store&, item: Item, f: const File&) {
    for i in d.items.len {
        if d.items[i].kind == item.kind && d.items[i].name == item.name && stem_twin(d, i as! i32, f) {
            complain(d, f, d.nodes[item.node].line, "this name is added twice; the later one counts");
            d.items[i].row = -2;
        }
    }
    d.items.push(item);
}
fn stem_twin(d: const Store&, i: i32, f: const File&) -> bool { return d.kinds[f.kind].name != "text" || stem_of(d.files[d.items[i].file]) == stem_of(f); }
// "matter.honey.name" of a mod that adds honey → "matter.philipi.honey:honey.name"
fn text_name(d: const Store&, source: i32, key: const u8[:], out: u8[..48]&) {
    let kind, rest, two = split_once(key, '.');
    let dot = rfind(rest, ".");
    if two && dot > 0 && source > 0 {
        let number = find_kind(d, kind);
        for &item in d.items { if item.kind == number && item.source == source && short_name(item) == rest[..dot] { say(out, kind, ".", item.name, rest[dot..]); return; } }
    }
    say(out, key);
}

// The item that an entry of "change" means; a text by its full name, in the file of the same language.
fn changed_item(d: const Store&, k: const Desk&, file: i32, name: const u8[:]) -> i32 {
    if d.kinds[k.kind].name != "text" { return find_item(k, k.kind, name); }
    var full: u8[..48] = [];
    text_name(d, k.source, name, full);
    for i in d.items.len { if d.items[i].kind == k.kind && d.items[i].name == full && stem_of(d.files[d.items[i].file]) == stem_of(d.files[file]) { return i as! i32; } }
    return -1;
}

fn take_out(d: Store&, file: i32) {
    let f = d.files[file];
    if f.root == 0 { return; }
    let k = desk(d, no_map, file, false);
    let list = member(k.doc, f.root, "remove");
    if list > 0 && d.nodes[list].is != Is.List { complain(d, f, d.nodes[list].line, "'remove' needs a list of names"); return; }
    each(k.doc, list) { c =>
        let name = text_of(k.doc, c);
        let i = find_item(k, f.kind, name);
        if i < 0 || d.items[i].source > f.source {
            var g = Guess { .. };
            for &other in k.items { if other.kind == f.kind { consider(g, name, short_name(other)); } }
            note(k, d.nodes[c].line, "there is no '", name, "' to take out", hint(g), "");
        } else if d.items[i].gone < 0 { d.items[i].gone = f.source; d.items[i].row = -3; }
    };
}
fn number_rows(d: Store&) {
    for &k in d.kinds { k.rows = 0; }
    for &item in d.items {
        if item.row == -1 { item.row = d.kinds[item.kind].rows; d.kinds[item.kind].rows += 1; }
        else if item.row == -3 { item.row = -1; }
    }
}

// ── settings and choices ────────────────────────────────────────────────────────────────

// mod.json is read by the library too; here only "settings" count, and what the pack says about them.
fn read_settings(d: Store&, source: i32, before: const Source[:]) {
    var f = File { source: source, kind: 0, name: "mod.json" };
    if host::storage_time(path_of(d, source, "mod.json")) == 0 { return; }
    read_file_quietly(d, f, before);
    if d.files.len == 0 || d.files[d.files.len - 1].kind != 0 || d.files[d.files.len - 1].source != source { return; }
    let k = Desk { doc: doc_of(d), map: no_map, items: no_items, settings: no_settings, kinds: no_kinds, source: source, file: "mod.json" };
    each(k.doc, member(k.doc, d.files[d.files.len - 1].root, "settings")) { c =>
        var s = Setting { source: source };
        say(s.name, key_of(k.doc, c));
        s.everyone = text_of(k.doc, max(member(k.doc, c, "for"), 0)) == "everyone";
        let chosen = pack_setting(k.doc, d.pack, d.sources[source].id, s.name);
        let fits = chosen > 0 && (member(k.doc, c, "slider") == 0 || k.doc.nodes[chosen].is == Is.Number);           // the mod may have changed since
        read_setting(k, c, if fits { chosen } else { member(k.doc, c, "start") }, s);
        d.settings.push(s);
    };
}
fn read_file_quietly(d: Store&, new: File, before: const Source[:]) {     // mod.json has other sections than a data file
    var f = new;
    f.raw.at = d.raw.len as! i32;
    if !host::storage_read(path_of(d, f.source, f.name), d.raw) { return; }
    f.raw.len = d.raw.len as! i32 - f.raw.at;
    let root, line, wrong = parse(d.raw[f.raw.at..], d.nodes, d.pool);
    f.root = root;
    if root == 0 { complain(d, f, line, wrong); }
    d.files.push(f);
}
// Finds the value that the pack gives a setting, or 0.
fn pack_setting(k: Doc, pack: i32, id: const u8[:], name: const u8[:]) -> i32 {
    var found: i32 = 0;
    each(k, member(k, pack, "mods")) { m =>
        let who = member(k, m, "id");
        if who > 0 && text_of(k, who) == id { let v = member(k, member(k, m, "settings"), name); if v > 0 { found = v; } }
    };
    return found;
}
// The kinds of settings: docs/MODDING.md §4. value: the start value or what the pack says; 0: neither.
fn read_setting(k: const Desk&, c: i32, value: i32, s: Setting&) {
    let d = k.doc;
    let slider = member(d, c, "slider");
    let choices = member(d, c, "choice");
    let on = member(d, c, "switch");
    let color = member(d, c, "color");
    let v: i32 = if value > 0 { value } else if on > 0 { on } else if color > 0 { color } else { 0 };
    if v > 0 {
        let n = d.nodes[v];
        if n.is == Is.Number { s.value = n.number; say(s.text, text_of(d, v)); }
        else if n.is == Is.Yes { s.value = 1.0; }
        else if n.is == Is.Text { say(s.text, text_of(d, v)); s.number = false; }
    }
    if slider > 0 {
        s.number = true;
        let lo = d.nodes[slider].first;
        let hi = if lo > 0 { d.nodes[lo].next } else { 0 };
        if hi == 0 || d.nodes[lo].is != Is.Number || d.nodes[hi].is != Is.Number { note(k, d.nodes[slider].line, "a slider needs its smallest and largest value: 'slider': [0, 10]", "", "", "", ""); return; }
        if v > 0 && d.nodes[v].is != Is.Number { note(k, d.nodes[v].line, "a slider starts with a plain number, without quotes or a unit: 'start': 30", "", "", "", ""); }
        if v == 0 || d.nodes[v].is != Is.Number { s.value = d.nodes[lo].number; }
        s.value = clamp(s.value, d.nodes[lo].number, d.nodes[hi].number);
    } else if choices > 0 {                                       // its number, and its word for texts
        var i = 0;
        var at = -1;
        each(d, choices) { w => if text_of(d, w) == s.text { at = i; } i += 1; };
        if at < 0 { at = 0; s.text.clear(); let first = d.nodes[choices].first; if first > 0 { say(s.text, text_of(d, first)); } }
        s.value = at;
        s.number = false;
    } else if color > 0 {
        let rgb, ok = color_of(s.text);
        if !ok { note(k, d.nodes[color].line, "a colour looks like '#E8A317'", "", "", "", ""); }
        s.value = rgb;
        s.number = false;
    }
}
fn read_choices(d: Store&) {                                      // "matter/water.boil_start": "philipi.geyser"
    let k = doc_of(d);
    each(k, member(k, d.pack, "choices")) { c =>
        let kind, rest, one = split_once(key_of(k, c), '/');
        let dot = rfind(rest, ".");
        var x = Choice { kind: find_kind(d, kind) };
        if one && dot > 0 && x.kind > 0 {
            say(x.item, rest[..dot]);
            say(x.field, rest[dot + 1..]);
            for i in d.sources.len { if i > 0 && d.sources[i].id == text_of(k, c) { x.source = i as! i32; } }
            d.choices.push(x);
        }
    };
}

// ── conflicts ───────────────────────────────────────────────────────────────────────────

// The tags of an item before any mod changed them: its own, or those of what it is like.
fn tag_node(k: const Desk&, item: i32) -> i32 {
    var i = item;
    for _ in 8 {
        if i < 0 || k.items[i].node <= 0 { return 0; }
        let tags = member(k.doc, k.items[i].node, "tags");
        if tags > 0 { return tags; }
        let like = member(k.doc, k.items[i].node, "like");
        if like == 0 { return 0; }
        let from = Desk { doc: k.doc, map: no_map, items: k.items, settings: no_settings, kinds: no_kinds, source: k.items[i].source, kind: k.items[i].kind };
        i = like_item(from, i, text_of(k.doc, like));
    }
    return 0;
}
fn tag_in(d: Doc, tags: i32, tag: const u8[:]) -> bool {
    if tags == 0 { return false; }
    var yes = false;
    if d.nodes[tags].is == Is.Text { each_word(text_of(d, tags)) { w => if w == tag { yes = true; } }; return yes; }
    return listed(d, tags, tag);
}
fn find_conflicts(d: Store&) {
    var touches: Touch[>..] = [];
    for f in d.files.len {
        let file = d.files[f];
        if file.source == 0 || file.kind == 0 || file.root == 0 || is_me(d, file.source) { continue; }
        let k = desk(d, no_map, f as! i32, false);
        each(k.doc, member(k.doc, file.root, "change")) { c =>
            let name = key_of(k.doc, c);
            if starts_with(name, "tag:") {
                for i in d.items.len { if d.items[i].kind == file.kind && tag_in(k.doc, tag_node(k, i as! i32), name[4..]) { touch(k.doc, touches, i as! i32, c, file.source); } }
            } else { let i = changed_item(d, k, f as! i32, name); if i >= 0 { touch(k.doc, touches, i, c, file.source); } }
        };
    }
    for i in touches.len {
        let t = touches[i];
        let item = d.items[t.item];
        if item.gone >= 0 && item.gone != t.source {              // one mod changes what another one takes out
            conflict(d, t.item, "", if item.gone < t.source { item.gone } else { t.source }, if item.gone < t.source { t.source } else { item.gone }, item.gone);
        }
        for j in i { // with the newest earlier mod that sets the same field
            let o = touches[i - 1 - j];
            if o.item == t.item && o.source != t.source && words(doc_of(d), o.field) == words(doc_of(d), t.field) {
                let wins = choice(d, t.item, words(doc_of(d), t.field));
                conflict(d, t.item, words(doc_of(d), t.field), o.source, t.source, if wins == -2 { t.source } else if wins == -1 { 0 } else { wins });
                break;
            }
        }
    }
    same_keys(d);
}
fn touch(k: Doc, touches: Touch[>..]&, item: i32, change: i32, source: i32) {
    if k.nodes[change].is != Is.Object { touches.push(Touch { item: item, source: source, line: k.nodes[change].line, field: Span { .. } }); return; }
    each(k, change) { f => if !is_operation(k, f) { touches.push(Touch { item: item, source: source, line: k.nodes[f].line, field: k.nodes[f].key }); } };
}
fn conflict(d: Store&, item: i32, field: const u8[:], first: i32, second: i32, wins: i32) {
    var c = Conflict { kind: d.kinds[d.items[item].kind].name, item: d.items[item].name, first: first, second: second, wins: wins };
    say(c.field, field);
    for &o in d.conflicts { if o == c { return; } }
    d.conflicts.push(c);
}
// The same key for two actions.
fn same_keys(d: Store&) {
    let kind = find_kind(d, "controls");
    if kind == 0 { return; }
    var keys: Touch[>..] = [];
    for i in d.items.len {
        if d.items[i].kind != kind || d.items[i].row < 0 { continue; }
        var key = Touch { item: i as! i32, source: d.items[i].source, line: 0, field: Span { .. } };
        let own = member(doc_of(d), d.items[i].node, "key");
        if own > 0 { key.field = d.nodes[own].text; }
        for f in d.files.len {
            if d.files[f].kind != kind || d.files[f].root == 0 { continue; }
            let k = desk(d, no_map, f as! i32, false);
            each(k.doc, member(k.doc, d.files[f].root, "change")) { c =>
                let to = member(k.doc, c, "key");
                if to > 0 && find_item(k, kind, key_of(k.doc, c)) == i { key.field = d.nodes[to].text; key.source = d.files[f].source; }
            };
        }
        if key.field.len == 0 { continue; }
        for &o in keys {
            if same_word(words(doc_of(d), o.field), words(doc_of(d), key.field)) && (o.source > 0 || key.source > 0) {
                conflict(d, key.item, "key", if o.source < key.source { o.source } else { key.source }, if o.source < key.source { key.source } else { o.source }, key.source);
            }
        }
        keys.push(key);
    }
}

// ── hashes and versions ─────────────────────────────────────────────────────────────────

let NOT_WORLD: u64 = 0xffffffff;
fn add_number(out: u8[>..]&, x: u64) { for i in 8 { out.push((x >> (i * 8)) as! u8); } }
fn make_hashes(d: Store&) {
    var world: u8[>..] = [];                                      // what has to be equal for all players
    var screen: u8[>..] = [];
    var place: u64[>..] = [];                                     // among those that bring something to the world; a language of one player changes nothing for the others
    var number: u64 = 0;
    for i in d.sources.len {
        place.push(NOT_WORLD);
        if is_me(d, i as! i32) { continue; }
        screen.append(d.sources[i].id); screen.push(0);
        var hooks: u8[>..] = [];
        hash_tree(d, i as! i32, "shaders/matter.glsl", hooks);    // this hook and patches of the world belong to it (docs/MODDING.md §21)
        hash_tree(d, i as! i32, "patch/", hooks);
        var brings = i == 0 || hooks.len > 0;
        for &f in d.files { if f.source == i && f.kind > 0 && d.kinds[f.kind].world { brings = true; } }
        if !brings { continue; }
        place[i] = number;
        number += 1;
        world.append(d.sources[i].id); world.push(0);
        world.append(hooks);
    }
    for &s in d.settings {
        if s.everyone && place[s.source] != NOT_WORLD { add_number(world, place[s.source]); world.append(s.name); world.push(0); format(world, s.value, s.text); world.push(0); }
    }
    for &c in d.choices { if d.kinds[c.kind].world { add_number(world, if c.source < 0 { NOT_WORLD } else { place[c.source] }); world.append(c.item); world.push('.'); world.append(c.field); world.push(0); } }
    for k in 1..max(d.kinds.len, 1) {
        var all: u8[>..] = [];
        for &f in d.files {
            if f.kind != k { continue; }
            add_number(all, f.source as! u64); all.append(f.name); all.push(0); add_number(all, f.hash);
            if f.formulas { for &s in d.settings { if s.source == f.source { all.append(s.name); all.push(0); format(all, s.value, s.text); all.push(0); } } }
        }
        for &c in d.choices { if c.kind == k { add_number(all, c.source as! u64); all.append(c.item); all.push('.'); all.append(c.field); all.push(0); } }
        let kind .= d.kinds[k];
        kind.hash = first_bytes(core::hash_of(all));
        if kind.hash != kind.was || kind.version == 0 { kind.was = kind.hash; kind.version += 1; d.changes += 1; }
    }
    for source in d.sources.len {                                 // in load order, whatever the order in which the kinds were met
        for &f in d.files {
            if f.source != source || f.kind == 0 || is_me(d, f.source) { continue; }
            if d.kinds[f.kind].world { world.append(f.name); world.push(0); add_number(world, f.hash); }
            else { screen.append(f.name); screen.push(0); add_number(screen, f.hash); }
        }
    }
    d.world = first_bytes(core::hash_of(world));
    d.screen = first_bytes(core::hash_of(screen));
}
fn hash_tree(d: const Store&, source: i32, name: const u8[:], out: u8[>..]&) {      // a file, or a folder and everything in it
    var open: u8[..260][>..] = [];                                // folders that are still to be looked into
    var bytes: u8[>..] = [];
    if !ends_with(name, "/") {
        if host::storage_read(path_of(d, source, name), bytes) { out.append(name); out.push(0); add_number(out, short_hash(bytes)); }
        return;
    }
    var first: u8[..260] = [];
    say(first, name[..name.len - 1]);
    open.push(first);
    var i = 0;
    while i < open.len && i < 1000 {
        var list: u8[>..] = [];
        let here = open[i];
        host::storage_list(path_of(d, source, here), list);
        each_split(list, '\n') { entry =>
            if entry.len > 0 {
                var path: u8[..260] = [];
                say(path, here, "/", if entry[entry.len - 1] == '/' { entry[..entry.len - 1] } else { entry });
                if entry[entry.len - 1] == '/' { open.push(path); }
                else { var b: u8[>..] = []; if host::storage_read(path_of(d, source, path), b) { out.append(path); out.push(0); add_number(out, short_hash(b)); } }
            }
        };
        i += 1;
    }
}
