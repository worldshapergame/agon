// src/data/data.goose (WS2): the data layer. Every number, colour, text and limit a player could want to change comes through here:
// the files of the base game and of all mods in load order, merged field by field into typed tables.
// Contract: docs/ARCHITECTURE.md §10.8 and §13. For mod makers: docs/MODDING.md §3. Plan: docs/plans/ws2-data-layer-and-on-device-compile.md.
import std;
import core;
import host;
import .fields;
import .parse;
import .units;
import .formula;
import .memory;
import .fill;
import .merge;
import .table;
import .text;
namespace data;

root struct Store {
    count: i32 = 0,                                               // sources
    sources: Source[>..] = [], kinds: Kind[>..] = [], files: File[>..] = [], items: Item[>..] = [],
    settings: Setting[>..] = [], choices: Choice[>..] = [], conflicts: Conflict[>..] = [],
    nodes: Node[>..] = [], pool: u8[>..] = [],                    // all values of all files
    raw: u8[>..] = [], old_raw: u8[>..] = [], old_files: File[>..] = [],   // as read; the last version of a file that worked stays in use
    pack: i32 = 0, world: u64 = 0, screen: u64 = 0, changes: u32 = 0,
}
struct Source { id: u8[..48] = "", version: u8[..16] = "", dir: u8[..160] = "" }      // one mod; the base game is the first
struct Row<T> { name: u8[..48], from: i32, value: T }                                    // from: index of the source, for "changed by"
enum Unit {
    None, Metre, MetrePerSecond, MetrePerSecond2, Kilogram, Density, Second, Kelvin, Pascal, PascalSecond, Volt, Ohm,
    Siemens, Watt, Joule, LitrePerSecond, Degree, Share, Text,
}
struct Field {                                                                           // what describe() returns
    unit: Unit = Unit.None, lo: f64 = -1.0e30, hi: f64 = 1.0e30, log_scale: bool = false,
    group: u8[..24] = "", help: u8[..120] = "",
}
struct Problem { source: i32 = 0, file: u8[..80] = "", line: i32 = 0, text: u8[..160] = "" }
struct Conflict {
    kind: u8[..16] = "", item: u8[..48] = "", field: u8[..32] = "",
    first: i32 = 0, second: i32 = 0, wins: i32 = 0,                                      // sources
}
struct Formula { code: u8[..96] = [], inputs: u8 = 0 }

// ── the table of a kind ─────────────────────────────────────────────────────────────────

// kind: "matter", or "text/de" for the files of one name.
fn table<T>(d: const Store&, kind: const u8[:], out: Row<T>[>..]&) -> bool { return table(d, kind, "", out); }

// only: "on_*" takes these items, "-on_* -theme" all but these. For kinds whose items have different structs.
fn table<T>(d: const Store&, kind: const u8[:], only: const u8[:], out: Row<T>[>..]&) -> bool {
    out.clear();
    var map = Map { .. };
    learn<T>(map);
    ask<T>(map);
    var start: u8[>..] = [];
    let plain = default<T>();
    raw(plain, start);
    var lines: Line[>..] = [];
    var m: u8[>..] = [];
    if !build(d, kind, only, map, start, lines, m) { return false; }
    var values: T[>..] = [];
    if !unraw(m, values) || values.len != lines.len { abort("data: the values of a table do not fit their type"); }
    for i in lines.len { out.push(Row<T> { name: d.items[lines[i].item].name, from: lines[i].from, value: values[i] }); }
    return out.len > 0;
}

// One item with a struct of its own: item(d, "rules", "player", movement). false: there is no such item.
fn item<T>(d: const Store&, kind: const u8[:], name: const u8[:], v: T&) -> bool {
    var rows: Row<T>[>..] = [];
    table(d, kind, name, rows);
    for &row in rows { if row.name == name { v = row.value; return true; } }
    return false;
}

// ── answers ─────────────────────────────────────────────────────────────────────────────

fn version(d: const Store&, kind: const u8[:]) -> u32 {           // grows when a file of this kind changed
    let folder, _, _ = split_once(kind, '/');
    let k = find_kind(d, folder);
    return if k > 0 { d.kinds[k].version } else { 0 };
}
fn changes(d: const Store&) -> u32 { return d.changes; }          // grows whenever any kind changed
fn problems(d: const Store&) -> const Problem[:] { return noted; }
fn is_unread(d: const Store&, problem: i64) -> bool { return notes[problem].path != 0; }     // problems()[problem] is about a field that no reader knows so far; one may still come
fn conflicts(d: const Store&) -> const Conflict[:] { return d.conflicts; }
// Which items of this folder does the game read? "*": all. "layout": only those. "": no part of the game asks for the folder, so what lies in it does nothing.
fn read_items(kind: const u8[:]) -> u8[..96] {
    var some: u8[..96] = [];
    if add_read(readers, kind, some) || add_read(asked, kind, some) { some.clear(); say(some, "*"); }
    return some;
}
fn add_read(list: const Reader[:], kind: const u8[:], some: u8[..96]&) -> bool {               // true: all items
    for &r in list {
        let folder, _, _ = split_once(r.kind, '/');
        if folder != kind { continue; }
        if r.only.len == 0 || r.only[0] == '-' { return true; }
        if find(some, r.only) < 0 { say(some, if some.len > 0 { " " } else { "" }, r.only); }
    }
    return false;
}
fn world_hash(d: const Store&) -> u64 { return d.world; }    fn screen_hash(d: const Store&) -> u64 { return d.screen; }
fn source(d: const Store&, i: i32) -> Source { return if i >= 0 && i < d.sources.len { d.sources[i] } else { Source { .. } }; }
fn owner(d: const Store&, name: const u8[:]) -> i32 {             // the mod an item belongs to: "philipi.honey:honey"; 0: the base game
    let id, _, long = split_once(name, ':');
    if long { for i in d.sources.len { if d.sources[i].id == id { return i as! i32; } } }
    return 0;
}
fn has(d: const Store&, kind: const u8[:], name: const u8[:]) -> bool {      // is there an item with this full name
    let k = find_kind(d, kind);
    for &i in d.items { if k > 0 && i.kind == k && i.name == name && i.row >= 0 { return true; } }
    return false;
}
fn each_name<F>(d: const Store&, kind: const u8[:], source: i32) {      // F(full name) for every item of this kind that this source added
    let k = find_kind(d, kind);
    for &i in d.items { if k > 0 && i.kind == k && i.source == source && i.row >= 0 { F(i.name[..]); } }
}
// A folder that a mod opened for others (docs/MODDING.md §5): the struct belongs to the mod, so only its form is known here. form: what
// shape() of fields.goose wrote about one row; out: the rows as bytes, for unraw() in the program of the mods.
fn rows(d: const Store&, kind: const u8[:], form: const u8[:], out: u8[>..]&) -> bool {
    var map = Map { .. };
    var at = 0;
    if !open_kept(form, map, at) { return false; }
    let start = next_chunk(form, at);
    if start.len != map.forms[TOP].size { return false; }
    for _ in map.forms.len { map.about.push(About { .. }); }
    var lines: Line[>..] = [];
    return build(d, kind, "", map, start, lines, out);
}
fn setting(d: const Store&, source: i32, name: const u8[:]) -> f64, bool {      // a choice is its number, a switch 0 or 1, a colour 0xAARRGGBB
    for &s in d.settings { if s.source == source && s.name == name { return s.value, true; } }
    return 0.0, false;
}
fn setting(d: const Store&, full: const u8[:]) -> f64, bool {     // "philipi.honey:stickiness", as fields of ui/ hold it after "setting:"
    let id, name, long = split_once(full, ':');
    let v, ok = setting(d, if long { owner(d, full) } else { 0 }, if long { name } else { id });
    return v, ok;
}

// ── one struct alone: mod.json, packs, lists of the manager ─────────────────────────────

fn from_json<T>(text: const u8[:], file: const u8[:], v: T&) -> bool {          // false: damaged; what is wrong comes with problems()
    var map = Map { .. };
    learn<T>(map);
    ask<T>(map);
    var m: u8[>..] = [];
    raw(v, m);
    if !fill_alone(text, file, map, m) { return false; }
    var a: T[>..] = [];
    if unraw(m, a) && a.len == 1 { v = a[0]; }
    return true;
}
fn fill_alone(text: const u8[:], file: const u8[:], map: const Map&, m: u8[:]) -> bool {
    var nodes: Node[>..] = [];
    var pool: u8[>..] = [];
    let root, line, wrong = parse(text, nodes, pool);
    var k = Desk { doc: Doc { nodes: nodes, pool: pool }, map: map, items: no_items, settings: no_settings, kinds: no_kinds, file: file };
    if root == 0 { note(k, line, wrong, "", "", "", ""); return false; }
    fill(m, 0, TOP, 0, root, k);
    k.late = true;                                                // the formulas
    fill(m, 0, TOP, 0, root, k);
    return true;
}
