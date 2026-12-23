// src/data/text.goose (WS2): structs as JSON, for packs, the lists of the manager and "Save as mod"; the player's own settings in me/;
// JSON schemas for editors.
import std;
import json;
import host;
import .fields;
import .parse;
import .units;
import .memory;
import .fill;
import .merge;
namespace data;

// ── the player's own settings ───────────────────────────────────────────────────────────

// Writes one value into me/<kind>/chosen.json. value as in a data file: 0.5, left, #E8A317, 60 °C, [1, 2]; "" takes it out again.
fn choose(d: Store&, kind: const u8[:], item: const u8[:], field: const u8[:], value: const u8[:]) {
    let me = d.count - 1;
    if me < 0 || !is_me(d, me) || kind.len > 16 { return; }
    var name: u8[..80] = [];
    say(name, kind, "/chosen.json");
    var old: i32 = -1;
    for i in d.files.len { if d.files[i].source == me && d.files[i].name == name { old = i as! i32; } }
    var out: u8[>..] = [];
    js(out, "{\n  'change': {");
    var any = false;
    var placed = value.len == 0;
    if old >= 0 {
        let k = doc_of(d);
        each(k, member(k, d.files[old].root, "change")) { c =>
            var inner: u8[>..] = [];
            each(k, c) { f => if !(key_of(k, c) == item && key_of(k, f) == field) { put_entry(inner, key_of(k, f)); put_node(inner, k, f); } };
            if key_of(k, c) == item && !placed { put_entry(inner, field); put_value(inner, value); placed = true; }
            if inner.len > 0 { put_item(out, any, key_of(k, c), inner); any = true; }
        };
    }
    if !placed { var inner: u8[>..] = []; put_entry(inner, field); put_value(inner, value); put_item(out, any, item, inner); }
    js(out, "\n  }\n}\n");
    let path = path_of(d, me, name);
    host::storage_write_later(path, out);
    // Only this one file is read again, so a slider can call this in every frame.
    var number = find_kind(d, kind);
    if number == 0 { number = d.kinds.len as! i32; var k = Kind { world: !contains_text(SCREEN, kind) }; say(k.name, kind); d.kinds.push(k); }
    if old < 0 { old = d.files.len as! i32; d.files.push(File { source: me, kind: number, name: name }); }
    let from = d.nodes.len;
    let root, _, _ = parse(out, d.nodes, d.pool);
    d.files[old].root = root;
    d.files[old].formulas = false;
    for i in from..d.nodes.len { if is_formula(doc_of(d), i as! i32) { d.files[old].formulas = true; } }
    d.files[old].hash = short_hash(out);
    d.kinds[number].version += 1;
    d.changes += 1;
}

// For the page of conflicts: what one source writes there, as in its file: "60 °C". source 0: what the item was made with. "": nothing.
fn conflict_value(d: const Store&, c: const Conflict&, source: i32) -> u8[..80] {
    var t: u8[..80] = [];
    let k = doc_of(d);
    let kind = find_kind(d, c.kind);
    for i in d.items.len {
        let item .= d.items[i];
        if item.kind != kind || item.name != c.item { continue; }
        var found = if item.source == source && item.node > 0 { member(k, item.node, c.field) } else { 0 };
        for f in d.files.len {
            let file .= d.files[f];
            if source == 0 || file.source != source || file.kind != kind || file.root == 0 { continue; }
            let own = desk(d, no_map, f as! i32, false);
            each(k, member(k, file.root, "change")) { e =>
                let name = key_of(k, e);
                let meant = if starts_with(name, "tag:") { tag_in(k, tag_node(own, i as! i32), name[4..]) } else { changed_item(d, own, f as! i32, name) == i };
                if meant { let v = member(k, e, c.field); if v > 0 { found = v; } }
            };
        }
        if found > 0 { var all: u8[>..] = []; if d.nodes[found].is == Is.Text { all.append(text_of(k, found)); } else { put_node(all, k, found); } say(t, all); }
    }
    return t;
}

// ── JSON text ───────────────────────────────────────────────────────────────────────────

fn js(out: u8[>..]&, text: const u8[:]) { for c in text { out.push(if c == 39 { QUOTE } else { c }); } }      // ' stands for a double quote
fn put_entry(out: u8[>..]&, key: const u8[:]) { if out.len > 0 { js(out, ", "); } json::format_string(out, key); js(out, ": "); }
fn put_item(out: u8[>..]&, more: bool, name: const u8[:], inner: const u8[:]) {
    js(out, if more { ",\n    " } else { "\n    " });
    json::format_string(out, name);
    js(out, ": { ");
    out.append(inner);
    js(out, " }");
}
fn put_value(out: u8[>..]&, value: const u8[:]) {                 // a number, true, false or brackets stay as they are, everything else is a text
    var nodes: Node[>..] = [];
    var pool: u8[>..] = [];
    let root, _, _ = parse(value, nodes, pool);
    if root > 0 && nodes[root].is != Is.Text && nodes[root].is != Is.Null { out.append(trim(value)); } else { json::format_string(out, value); }
}
recursive fn put_node(out: u8[>..]&, d: Doc, n: i32) {            // a value as it was read
    let node = d.nodes[n];
    match node.is {
        Null => js(out, "null"), No => js(out, "false"), Yes => js(out, "true"),
        Number => out.append(text_of(d, n)), Text => json::format_string(out, text_of(d, n)),
        List => { js(out, "["); var i = node.first; while i != 0 { if i != node.first { js(out, ", "); } put_node(out, d, i); i = d.nodes[i].next; } js(out, "]"); },
        Object => {
            js(out, "{ ");
            var i = node.first;
            while i != 0 { if i != node.first { js(out, ", "); } json::format_string(out, key_of(d, i)); js(out, ": "); put_node(out, d, i); i = d.nodes[i].next; }
            js(out, " }");
        },
    }
}

// Only what differs from the defaults, so files stay short and new defaults reach them. from_json() reads it back.
fn to_json<T>(v: const T&, out: u8[>..]&) {
    var map = Map { .. };
    learn<T>(map);
    var m: u8[>..] = [];
    var plain: u8[>..] = [];
    let fresh = default<T>();
    raw(v, m);
    raw(fresh, plain);
    put_json(map, TOP, m, 0, plain, 0, 0, out);
    js(out, "\n");
}
fn indent(out: u8[>..]&, depth: i64) { js(out, "\n"); for _ in depth { js(out, "  "); } }
// plain: the same value with its defaults, at pt; -1: write every field.
recursive fn put_json(map: const Map&, f: i32, m: const u8[:], at: i64, plain: const u8[:], pt: i64, depth: i64, out: u8[>..]&) {
    let g .= map.forms[f];
    if g.tag == BOOL { js(out, if m[at] != 0 { "true" } else { "false" }); }
    else if g.tag == F32 { format(out, number_at(g, m, at) as f32); }                 // the shortest text that gives this value again
    else if g.tag == F64 { json::format_number(out, number_at(g, m, at)); }
    else if g.tag == U64 { format(out, bits_at(m, at, 8)); }
    else if g.tag < TEXT { format(out, whole_at(g, m, at)); }
    else if g.tag == TEXT { json::format_string(out, text_at(g, m, at)); }
    else if g.tag == LIST || g.tag == ARRAY {
        let e .= map.forms[g.first];
        let lines = e.tag > TEXT && depth < 2;
        js(out, "[");
        for i in count_at(g, m, at) {
            if i > 0 { js(out, if lines { "," } else { ", " }); }
            if lines { indent(out, depth + 1); }
            put_json(map, g.first, m, element_at(map, f, at, i), map.fresh, e.fresh, depth + 1, out);
        }
        if lines && count_at(g, m, at) > 0 { indent(out, depth); }
        js(out, "]");
    } else if g.tag == ENUM {
        let c = case_at(map, f, m, at);
        let word = map.forms[c].first == 0;
        js(out, if word { "'" } else { "{ '" });
        out.append(snake(name_of(map, c)));
        js(out, if word { "'" } else { "': " });
        if !word { put_json(map, c, m, at + map.forms[c].at, plain, -1, depth + 2, out); js(out, " }"); }
    } else {
        var any = false;
        js(out, "{");
        var c = g.first;
        while c != 0 {
            let from = map.forms[c].at;
            if pt < 0 || !same(map, c, m, at + from, plain, pt + from) {
                if any { js(out, ","); }
                any = true;
                if depth < 2 { indent(out, depth + 1); } else { js(out, " "); }
                json::format_string(out, name_of(map, c));
                js(out, ": ");
                put_json(map, c, m, at + from, plain, if pt < 0 { -1 } else { pt + from }, depth + 1, out);
            }
            c = map.forms[c].next;
        }
        if any { if depth < 2 { indent(out, depth); } else { js(out, " "); } }
        js(out, "}");
    }
}

// ── JSON schema, for editors ────────────────────────────────────────────────────────────

// mods/sdk/schemas/<kind>.json: completes and checks names in every editor that knows JSON schemas.
fn schema<T>(kind: const u8[:], out: u8[>..]&) {
    var map = Map { .. };
    learn<T>(map);
    ask<T>(map);
    put_schema(kind, map, out);
}
fn put_schema(kind: const u8[:], map: const Map&, out: u8[>..]&) {
    js(out, "{\n  '$schema': 'http:/");
    js(out, "/json-schema.org/draft-07/schema#',\n  'title': ");
    var title: u8[>..] = [];
    format(title, "Agon data folder ", kind, "/");
    json::format_string(out, title);
    js(out, ",\n  'type': 'object',\n  'additionalProperties': false,\n  'properties': {\n    '$schema': { 'type': 'string' },\n");
    js(out, "    'add': { 'description': 'New items', 'type': 'object', 'additionalProperties': { '$ref': '#/definitions/item' } },\n");
    js(out, "    'change': { 'description': 'Items that exist, or tag:metal for all with this tag', 'type': 'object', 'additionalProperties': { '$ref': '#/definitions/item' } },\n");
    js(out, "    'remove': { 'description': 'Items to take out', 'type': 'array', 'items': { 'type': 'string' } }\n  },\n  'definitions': {\n");
    js(out, "    'number': { 'anyOf': [{ 'type': 'number' }, { 'type': 'string' }, { 'type': 'object', 'additionalProperties': false, 'properties': {\n");
    js(out, "      'times': { 'type': ['number', 'string'] }, 'plus': { 'type': ['number', 'string'] }, 'at_least': { 'type': ['number', 'string'] }, 'at_most': { 'type': ['number', 'string'] } } }] },\n");
    js(out, "    'item': { 'type': ['object', 'string', 'number'], 'additionalProperties': false, 'properties': {\n      'like': { 'type': 'string', 'description': 'Copy this item first' }");
    var c = map.forms[TOP].first;
    while c != 0 {
        if name_of(map, c) != "like" { js(out, ",\n      "); json::format_string(out, name_of(map, c)); js(out, ": "); schema_of(map, c, out); }
        c = map.forms[c].next;
    }
    js(out, "\n    } }\n  }\n}\n");
}
recursive fn schema_of(map: const Map&, f: i32, out: u8[>..]&) {
    let g .= map.forms[f];
    if g.tag == BOOL { js(out, "{ 'type': 'boolean'"); }
    else if g.tag < TEXT { js(out, "{ 'allOf': [{ '$ref': '#/definitions/number' }]"); }
    else if g.tag == TEXT { js(out, "{ 'type': ['string', 'number', 'array', 'object'], 'maxLength': "); format(out, g.room); }
    else if g.tag == ENUM {
        js(out, "{ 'anyOf': [{ 'enum': [");
        var c = g.first;
        while c != 0 { if c != g.first { js(out, ", "); } js(out, "'"); out.append(snake(name_of(map, c))); js(out, "'"); c = map.forms[c].next; }
        js(out, "] }, { 'type': 'object' }]");
    } else if g.tag == LIST || g.tag == ARRAY {
        js(out, "{ 'anyOf': [{ 'type': 'array', 'items': ");
        schema_of(map, g.first, out);
        js(out, ", 'maxItems': ");
        format(out, g.room);
        js(out, " }, { 'type': ['object', 'number', 'string'] }]");
    } else {
        js(out, "{ 'type': ['object', 'array', 'string', 'number'], 'properties': { ");
        var c = g.first;
        while c != 0 { if c != g.first { js(out, ", "); } json::format_string(out, name_of(map, c)); js(out, ": "); schema_of(map, c, out); c = map.forms[c].next; }
        js(out, " }");
    }
    if is_field(map, f) { schema_help(map.about[f].field, out); }
    js(out, " }");
}
fn schema_help(f: const Field&, out: u8[>..]&) {
    var t: u8[>..] = [];
    t.append(f.help);
    if f.unit != Unit.None { if t.len > 0 { js(t, ". "); } js(t, unit_name(f.unit)); }
    if f.lo > -1.0e29 || f.hi < 1.0e29 { if t.len > 0 { js(t, ", "); } format(t, "from ", f.lo, " to ", f.hi); }
    if t.len > 0 { js(out, ", 'description': "); json::format_string(out, t); }
}
