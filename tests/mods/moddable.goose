// tests/mods/moddable.goose (WS2): what every package reads from the data files, for scripts/check_moddable.py. It opens only the base
// game, calls `reload` of each package as src/main/game.goose does, and writes one JSON object. Never run alone: the script puts in the
// packages that are there, and gives it a copy of src/ in which `data` keeps the form of every struct that is asked for (data::seen).
import std;
import vec;
import core from "../../src/core";       import host from "../../src/host";       import gfx from "../../src/gfx";
import data from "../../src/data";
// the packages: written here by scripts/check_moddable.py

var d = data::Store { .. };
var out: u8[>..] = [];
var first = true;

fn put(text: const u8[:]) { for q in text { out.push(if q == 39 { '"' } else { q }); } }                     // ' stands for "
fn put_text(text: const u8[:]) { json::format_string(out, text); }

// Which fields the files of the base game write. hit: one for each form of the map.
recursive fn mark(map: const data::Map&, f: i32, k: data::Doc, n: i32, hit: bool[:]) {
    hit[f] = true;
    let tag = map.forms[f].tag;
    let node = k.nodes[n];
    if tag == data::STRUCT || tag == data::CASE {
        if node.is == data::Is.Object { data::each(k, n) { x => mark_field(map, f, k, x, hit); }; return; }
        var to = map.forms[f].first;
        if node.is == data::Is.List { data::each(k, n) { x => if to != 0 { mark(map, to, k, x, hit); to = map.forms[to].next; } }; return; }
        if to != 0 && data::name_of(map, to) == "name" && map.forms[to].next != 0 { to = map.forms[to].next; }
        if to != 0 { mark(map, to, k, n, hit); }
    } else if tag == data::ENUM {
        let object = node.is == data::Is.Object && node.count == 1;
        let to = data::find_case(map, f, if object { data::key_of(k, node.first) } else { data::text_of(k, n) });
        if to > 0 { hit[to] = true; if object { mark(map, to, k, node.first, hit); } }
    } else if tag == data::LIST || tag == data::ARRAY {
        let e = map.forms[f].first;
        if node.is == data::Is.List { data::each(k, n) { x => mark(map, e, k, x, hit); }; }
        else if node.is == data::Is.Object && data::member(k, n, "append") > 0 { mark(map, f, k, data::member(k, n, "append"), hit); }
        else if node.is == data::Is.Object && data::takes_entries(map, f) { data::each(k, n) { x => hit[data::child(map, e, "name")] = true; mark(map, e, k, x, hit); }; }
        else { mark(map, e, k, n, hit); }
    }
}
fn mark_field(map: const data::Map&, f: i32, k: data::Doc, x: i32, hit: bool[:]) {
    let key = data::key_of(k, x);
    let own = data::child(map, f, key);
    if own > 0 { mark(map, own, k, x, hit); return; }
    var i = map.forms[f].first;
    var list: i32 = 0;
    while i != 0 {
        let to = data::find_case(map, i, key);
        if to > 0 { hit[i] = true; mark(map, to, k, x, hit); return; }
        if data::takes_entries(map, i) { list = i; }
        i = map.forms[i].next;
    }
    if list > 0 { let e = map.forms[list].first; hit[list] = true; hit[data::child(map, e, "name")] = true; mark(map, e, k, x, hit); }
}

// Everything that was read since the last call belongs to this package.
var told = 0;
fn read_by(package: const u8[:]) {
    while told < data::seen.len {
        let x = data::seen[told];
        told += 1;
        var map = data::Map { .. };
        map.names.append(data::seen_bytes[x.names..x.names + x.names_len]);
        map.fresh.append(data::seen_bytes[x.fresh..x.fresh + x.fresh_len]);
        assert(data::read_map(map));
        map.about.append(data::seen_about[x.about..x.about + map.forms.len]);
        let reader .= data::readers[x.reader - 1];
        let k = data::doc_of(d);
        let folder, stem, one_file = split_once(reader.kind[..], '/');
        let kind = data::find_kind(d, folder);
        var hit: bool[>..] = [];
        for _ in map.forms.len { hit.push(false); }
        var items: u8[>..] = [];
        for &item in d.items {
            if kind == 0 || item.kind != kind || !data::matches(data::short_name(item), reader.only) || (one_file && data::stem_of(d.files[item.file]) != stem) { continue; }
            if items.len > 0 { items.append(", "); }
            json::format_string(items, item.name);
            if item.node > 0 { mark(map, data::TOP, k, item.node, hit); }
        }
        put(if first { "\n" } else { ",\n" });
        first = false;
        put("{ 'package': "); put_text(package);
        put(", 'kind': "); put_text(reader.kind);
        put(", 'only': "); put_text(reader.only);
        put(", 'items': ["); out.append(items);
        put("],\n 'fields': [");
        var some = false;
        for i in 2..map.forms.len {
            let f = i as! i32;
            if !data::is_field(map, f) { continue; }
            put(if some { ",\n  " } else { "\n  " });
            some = true;
            let what .= map.about[f].field;
            put("{ 'path': "); put_text(data::path_of_form(map, f));
            put(", 'top': "); put(if map.forms[f].parent == data::TOP { "true" } else { "false" });
            put(", 'base': "); put(if hit[f] { "true" } else { "false" });
            put(", 'number': "); put(if map.forms[f].tag < data::TEXT && map.forms[f].tag != data::BOOL { "true" } else { "false" });
            put(", 'described': "); put(if what.help.len > 0 || what.unit != data::Unit.None || what.lo > -1.0e29 || what.hi < 1.0e29 { "true" } else { "false" });
            put(" }");
        }
        put("],\n 'free_names': "); put(if data::free_names(map) { "true" } else { "false" });
        put(",\n 'schema': {\n      'like': { 'type': 'string', 'description': 'Copy this item first' }");
        data::put_schema_fields(map, out);
        put(" } }");
    }
}

fn put_problems() {
    var any = false;
    for &x in data::problems(d) {
        put(if any { ",\n  " } else { "\n  " });
        any = true;
        put("{ 'source': "); put_text(data::source(d, x.source).id); put(", 'file': "); put_text(x.file); put(", 'line': "); format(out, x.line); put(", 'text': "); put_text(x.text); put(" }");
    }
}

fn ::main() {
    assert(host::init() && gfx::init(true));
    let base = data::Source { id: "agon.base", version: "0", dir: "base" };
    assert(data::open(d, [base], ""));
    put("{ 'read': [");
    reload_all(true);
    put("\n],\n'kinds': [");
    first = true;
    for i in 1..d.kinds.len { if !first { put(", "); } first = false; put_text(d.kinds[i].name); }
    put("],\n'problems': [");
    put_problems();
    put("],\n'mods': {");
    var mods: u8[>..] = [];                                       // their names, with blanks between them
    host::storage_read("mods.txt", mods);
    first = true;
    each_word(mods) { name =>
        var mod = data::Source { version: "1.0.0" };
        data::say(mod.id, name);
        data::say(mod.dir, "mods/", name);
        assert(data::open(d, [base, mod], ""));
        reload_all(false);
        put(if first { "\n " } else { ",\n " });
        first = false;
        put_text(name); put(": ["); put_problems(); put("]");
    };
    put("} }\n");
    host::storage_write("moddable.json", out);
}
