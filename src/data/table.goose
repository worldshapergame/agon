// src/data/table.goose (WS2): puts the values of one kind together: for each mod in load order first what it adds, then what it changes,
// then its formulas. Works on bytes with a map (memory.goose); table() in data.goose turns them into rows of the package's own struct.
import std;
import .fields;
import .parse;
import .memory;
import .fill;
import .merge;
namespace data;

struct Line { item: i32, from: i32 }                              // one row of the result; its value lies at (number × size) in `out`
struct Work {                                                     // one table while it is made
    d: const Store&, map: const Map&, only: const u8[:], kind: i32,
    slot: i32[:],                                                 // item → its place in m, or -1
    from: i32[:],                                                 // place → the source that changed it last
}

fn build(d: const Store&, kind: const u8[:], only: const u8[:], map: const Map&, start: const u8[:], lines: Line[>..]&, out: u8[>..]&) -> bool {
    let folder, stem, one_file = split_once(kind, '/');
    let number = find_kind(d, folder);
    noting = reader_of(kind, only, map);                          // first: also a folder that nobody has yet is one that the game reads
    if number == 0 { return false; }
    drop_notes() { n => n.reader == noting };                     // what it noted the last time
    var m: u8[>..] = [];                                          // also those that are taken out later, because others may be `like` them
    var slot: i32[>..] = [];
    var from: i32[>..] = [];
    for &item in d.items {
        let wanted = item.kind == number && (!one_file || stem_of(d.files[item.file]) == stem) && matches(short_name(item), only) && item.row != -2;      // -2: added twice, the later one counts
        slot.push(if wanted { from.len as! i32 } else { -1 });
        if wanted { from.push(item.source); m.append(start); }
    }
    let w = Work { d: d, map: map, only: only, kind: number, slot: slot, from: from };
    for source in d.count {
        add_all(w, source, m);
        for round in 2 {                                          // first everything plain, then the formulas
            for f in d.files.len {
                let file .= d.files[f];
                if file.source != source || file.kind != number || file.root == 0 || (one_file && stem_of(file) != stem) || (round == 1 && !file.formulas) { continue; }
                let k = desk(d, map, f as! i32, round == 1);
                if round == 1 { each(k.doc, member(k.doc, file.root, "add")) { c => let i = item_at(d, c); if i >= 0 && slot[i] >= 0 { fill_row(w, i, c, k, m); } }; }
                each(k.doc, member(k.doc, file.root, "change")) { c => change(w, f as! i32, c, k, m); };
            }
        }
    }
    let size = map.forms[TOP].size as i64;
    for i in d.items.len {
        if slot[i] < 0 || d.items[i].row < 0 { continue; }
        lines.push(Line { item: i as! i32, from: from[slot[i]] });
        out.append(m[slot[i] * size..(slot[i] + 1) * size]);
    }
    noting = 0;
    return true;
}
fn row_at(w: const Work&, i: i32) -> i64 { return w.slot[i] as i64 * w.map.forms[TOP].size; }
fn fill_row(w: const Work&, i: i32, node: i32, k: const Desk&, m: u8[:]) { begin_item(w.d, i); let at = row_at(w, i); fill(m, at, TOP, at, node, k); }
fn begin_item(d: const Store&, i: i32) { noting_item.clear(); say(noting_item, short_name(d.items[i])); }        // for the notes

// The "add" of one source: an item that is `like` another one waits until that one is there.
fn add_all(w: const Work&, source: i64, m: u8[:]) {
    let d .= w.d;
    var done: bool[>..] = [];
    for _ in d.items.len { done.push(false); }
    var waiting = 1;
    var stuck = false;
    while waiting > 0 {
        waiting = 0;
        var moved = false;
        for i in d.items.len {
            let item .= d.items[i];
            if item.kind != w.kind || item.source != source || w.slot[i] < 0 || item.node < 0 || done[i] { continue; }
            let k = desk(d, w.map, item.file, false);
            let like = member(k.doc, item.node, "like");
            if like > 0 && k.doc.nodes[like].is == Is.Text && !stuck {
                let name = text_of(k.doc, like);
                let from = like_item(k, i as! i32, name);
                if from < 0 || w.slot[from] < 0 {
                    var g = Guess { .. };
                    for &other in d.items { if other.kind == w.kind { consider(g, name, short_name(other)); } }
                    note(k, k.doc.nodes[like].line, "there is no '", name, "' to be like", hint(g), "");
                } else {
                    if d.items[from].source == source && !done[from] { waiting += 1; continue; }
                    let to = row_at(w, i as! i32);
                    let old = row_at(w, from);
                    for j in w.map.forms[TOP].size { m[to + j] = m[old + j]; }
                }
            } else if like > 0 && stuck { note(k, k.doc.nodes[like].line, "'", short_name(item), "' is like itself, in a circle", "", ""); }
            fill_row(w, i as! i32, item.node, k, m);
            done[i] = true;
            moved = true;
        }
        if waiting > 0 && !moved { stuck = true; }
    }
}
// "like": "water" in the item `water` of a mod means the water of the base game.
fn like_item(k: const Desk&, me: i32, name: const u8[:]) -> i32 {
    var base: i32 = -1;
    for i in k.items.len {
        let item .= k.items[i];
        if item.kind != k.items[me].kind || i == me { continue; }
        if item.source == k.source && short_name(item) == name { return i as! i32; }
        if item.name == name { base = i as! i32; }
    }
    return base;
}

fn change(w: const Work&, file: i32, c: i32, k: const Desk&, m: u8[:]) {
    let d .= w.d;
    let name = key_of(k.doc, c);
    if starts_with(name, "tag:") {
        var any = false;
        for i in d.items.len {
            if w.slot[i] < 0 || !there(d.items[i], k.source) || !has_tag(w.map, m, row_at(w, i as! i32), name[4..]) { continue; }
            any = true;
            change_row(w, i as! i32, c, k, m);
        }
        if !any && !k.late && w.only.len == 0 { note(k, k.doc.nodes[c].line, "nothing has the tag '", name[4..], "'", "", ""); }
        return;
    }
    let i = changed_item(d, k, file, name);
    if i >= 0 && w.slot[i] >= 0 { if there(d.items[i], k.source) { change_row(w, i, c, k, m); } return; }
    if i >= 0 || k.late || !matches(name, w.only) { return; }
    var g = Guess { .. };
    for &other in d.items { if other.kind == k.kind { consider(g, name, short_name(other)); } }
    note(k, k.doc.nodes[c].line, "there is no '", name, "' to change", hint(g), "");
}
fn there(item: const Item&, source: i32) -> bool { return item.gone < 0 || item.gone >= source; }
fn change_row(w: const Work&, i: i32, c: i32, k: const Desk&, m: u8[:]) {
    let d .= w.d;
    w.from[w.slot[i]] = k.source;
    if k.doc.nodes[c].is != Is.Object || k.source == 0 || !is_choice(d, i) { fill_row(w, i, c, k, m); return; }
    // The player decided a conflict: fields that another mod sets are left out.
    begin_item(d, i);
    let at = row_at(w, i);
    each(k.doc, c) { f =>
        let wins = choice(d, i, key_of(k.doc, f));
        if wins == -2 || wins == k.source || is_me(d, k.source) || is_operation(k.doc, f) { fill_field(m, at, TOP, at, f, k); }
    };
}
