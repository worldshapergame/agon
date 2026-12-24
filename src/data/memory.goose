// src/data/memory.goose (WS2): values of any type in memory, with the form of the type as the map. The language fixes how a value lies there
// (Goose, appendix C): fields one behind another without gaps; a list is its length and room for all its elements; an enum is the number
// of its case and room for the largest one. So one piece of ordinary code fills, reads, saves and converts them all. unraw() checks the
// bytes before they are a typed value again.
import std;
import binary;
import .fields;
import .parse;
import .units;
namespace data;

struct Form {                                                     // one type inside another one
    tag: u8 = 0, parent: i32 = 0,
    name: Span = Span { .. },                                     // of a field or a case; the element of a list has none
    first: i32 = 0, next: i32 = 0, count: i32 = 0,                // fields of a struct or case, cases of an enum, the element of a list; 0: none
    room: i32 = 0,                                                // elements or bytes; 0: no limit
    at: i32 = 0, size: i32 = 0,                                   // where it begins inside its parent, and its bytes
    fresh: i32 = -1,                                              // elements and cases: where a new one lies in Map.fresh
}
struct About { field: Field = Field { .. }, kind: u8[..16] = "?" }                    // what describe() and refers() say
root struct Map { forms: Form[>..] = [], names: u8[>..] = [], fresh: u8[>..] = [], about: About[>..] = [] }       // form 0: none; 1: the whole

let SIZES: i32[12] = [0, 1, 2, 4, 8, 1, 2, 4, 8, 1, 4, 8];        // of the numbers, by tag
let TOP: i32 = 1;
struct Bytes { from: const u8[:], at: i64 = 0, bad: bool = false, work: i64 = 0 }

// ── the map ─────────────────────────────────────────────────────────────────────────────

fn learn<T>(map: Map&) {
    map.forms.clear(); map.names.clear(); map.fresh.clear(); map.about.clear();
    let v: T[1] = [default<T>()];
    var w = Shape { form: map.names, fresh: map.fresh };
    shape(v[0], v[0], one, w);
    let ok = read_map(map);
    if !ok || map.forms[TOP].size != bytes_of(v).len { abort("data: a struct for data files may hold only numbers, bool, texts, lists, structs and enums"); }
}
fn ask<T>(map: Map&) {                                            // what the owner of the struct says about each field
    let v = default<T>();
    map.about.clear();
    map.about.push(About { .. });
    for i in 1..map.forms.len {
        let path = path_of_form(map, i as! i32);
        var a = About { field: v.describe(path) };
        a.kind.clear();
        say(a.kind, v.refers(path));
        map.about.push(a);
    }
}
fn read_map(map: Map&) -> bool {                                  // map.names is the form as bytes, map.fresh its new elements and cases
    var b = Bytes { from: map.names };
    map.forms.clear();
    map.forms.push(Form { .. });
    read_form(b, map.forms, 0, 0, 0);
    if b.bad { return false; }
    var at = 0;
    for i in 1..map.forms.len {
        let up = map.forms[map.forms[i].parent].tag;
        if up != LIST && up != ARRAY && map.forms[i].tag != CASE { continue; }
        let new = next_chunk(map.fresh, at);
        map.forms[i].fresh = (at - new.len) as! i32 + (if map.forms[i].tag == CASE { map.forms[i].at } else { 0 });
        if new.len == 0 { return false; }
    }
    return true;
}
fn head(room: i32) -> i32 { return if room < 256 { 1 } else if room < 65536 { 2 } else { 4 }; }       // bytes of the length of a list
recursive fn read_form(b: Bytes&, forms: Form[>..]&, parent: i32, depth: i64, given: u8) -> i32 {
    let me = forms.len as! i32;
    if b.bad || depth > 24 || me > 6000 || b.at >= b.from.len { b.bad = true; return 0; }
    var tag = given;
    if given == 0 { tag = b.from[b.at]; b.at += 1; if tag == 0 || tag > ENUM { b.bad = true; return 0; } }
    forms.push(Form { tag: tag, parent: parent });
    if tag < TEXT { forms[me].size = SIZES[tag]; return me; }
    if tag < STRUCT {
        let room = take_varint(b);
        if room < 0 || room > 1 << 24 { b.bad = true; return 0; }
        forms[me].room = room as! i32;
        let ahead: i64 = if tag == ARRAY || room == 0 { 0 } else { head(room as! i32) };
        if tag == TEXT { forms[me].size = (ahead + room) as! i32; return me; }
        let e = read_form(b, forms, me, depth + 1, 0);
        if b.bad || forms[e].size * room > 1 << 28 { b.bad = true; return 0; }
        forms[me].first = e;
        forms[me].count = 1;
        forms[me].size = (ahead + forms[e].size * room) as! i32;
        forms[e].at = ahead as! i32;
        return me;
    }
    var last: i32 = 0;
    var at: i64 = 0;
    loop {
        let size = counted(b);
        if b.bad { return 0; }
        if size == 0 { break; }
        let name = Span { at: b.at as! i32, len: size as! i32 };
        b.at += size;
        let c = read_form(b, forms, me, depth + 1, if tag == ENUM { CASE } else { 0 });
        if b.bad { return 0; }
        forms[c].name = name;
        if last == 0 { forms[me].first = c; } else { forms[last].next = c; }
        last = c;
        forms[me].count += 1;
        if tag == ENUM { at = max(at, forms[c].size); } else { forms[c].at = at as! i32; at += forms[c].size; }
        if at > 1 << 28 { b.bad = true; return 0; }
    }
    if tag == ENUM {
        let ahead: i32 = if forms[me].count <= 256 { 1 } else { 2 };
        var c = forms[me].first;
        if c == 0 { b.bad = true; return 0; }
        while c != 0 { forms[c].at = ahead; c = forms[c].next; }
        at += ahead;
    }
    forms[me].size = (if tag == STRUCT && at == 0 { 1 } else { at }) as! i32;        // a struct without fields still takes a byte
    return me;
}

fn name_of(map: const Map&, f: i32) -> const u8[:] { let s = map.forms[f].name; return map.names[s.at..s.at + s.len]; }
fn child(map: const Map&, f: i32, name: const u8[:]) -> i32 {     // the field or case of this name; 0: none
    var c = map.forms[f].first;
    while c != 0 { if map.forms[c].name.len == name.len && name_of(map, c) == name { return c; } c = map.forms[c].next; }
    return 0;
}
fn is_field(map: const Map&, f: i32) -> bool { let t = map.forms[map.forms[f].parent].tag; return t == STRUCT || t == CASE; }
fn called(map: const Map&, f: i32) -> const u8[:] {               // for messages: the field that f is or belongs to
    var i = f;
    while i > 0 && !is_field(map, i) { i = map.forms[i].parent; }
    return name_of(map, i);
}
// "reacts.above": the names of the fields on the way to f, without numbers and cases.
fn path_of_form(map: const Map&, f: i32) -> u8[..96] {
    var way: i32[..24] = [];
    var i = f;
    while i > 0 && way.len < 24 { if is_field(map, i) { way.push(i); } i = map.forms[i].parent; }
    var path: u8[..96] = [];
    for j in way.len { if j > 0 { say(path, "."); } say(path, name_of(map, way[way.len - 1 - j])); }
    return path;
}

// ── one value ───────────────────────────────────────────────────────────────────────────

fn bits_at(m: const u8[:], at: i64, size: i64) -> u64 { var x: u64 = 0; for i in size { x |= (m[at + i] as u64) << (i * 8); } return x; }
fn put_bits(m: u8[:], at: i64, size: i64, x: u64) { for i in size { m[at + i] = (x >> (i * 8)) as! u8; } }
fn whole_at(f: const Form&, m: const u8[:], at: i64) -> i64 {     // exact, also beyond the 53 bits of an f64; u64 as its bits
    let x = bits_at(m, at, f.size) as! i64;
    let left = 64 - f.size as i64 * 8;
    return if f.tag <= I64 { (x << left) >> left } else { x };
}
fn number_at(f: const Form&, m: const u8[:], at: i64) -> f64 {
    if f.tag == F32 { return binary::f32_of_bits(bits_at(m, at, 4) as! u32); }
    if f.tag == F64 { return binary::f64_of_bits(bits_at(m, at, 8)); }
    if f.tag == U64 { return bits_at(m, at, 8); }
    return if f.tag < TEXT { whole_at(f, m, at) } else { 0.0 };
}
fn whole(x: f64, lo: f64, hi: f64) -> i64 {                       // the nearest one inside the range
    if !(x > lo) { return if x == x { lo as! i64 } else { 0 }; }
    if x >= hi { return hi as! i64; }
    let down = (x as! i64) as f64;
    let floor = if down > x { down - 1.0 } else { down };
    return (if x - floor >= 0.5 { floor + 1.0 } else { floor }) as! i64;
}
let LOWEST: f64[9] = [0.0, -128.0, -32768.0, -2147483648.0, -9.2e18, 0.0, 0.0, 0.0, 0.0];
let HIGHEST: f64[9] = [0.0, 127.0, 32767.0, 2147483647.0, 9.2e18, 255.0, 65535.0, 4294967295.0, 9.2e18];
fn put_number(f: const Form&, m: u8[:], at: i64, x: f64) {        // rounded, and kept inside what the field can hold
    if f.tag == F32 {
        let y = if x > 3.4028234e38 { 3.4028234e38 } else if x < -3.4028234e38 { -3.4028234e38 } else if x == x { x } else { 0.0 };
        put_bits(m, at, 4, binary::bits_of_f32(y as f32));
    } else if f.tag == F64 { put_bits(m, at, 8, binary::bits_of_f64(if x == x { x } else { 0.0 })); }
    else if f.tag == BOOL { m[at] = if x != 0.0 { 1 } else { 0 }; }
    else if f.tag >= I8 && f.tag <= U64 { put_bits(m, at, f.size, whole(x, LOWEST[f.tag], HIGHEST[f.tag]) as! u64); }
}

fn count_at(f: const Form&, m: const u8[:], at: i64) -> i64 {     // of a list or text
    if f.tag == ARRAY { return f.room; }
    return min(bits_at(m, at, head(f.room)) as! i64, f.room);
}
fn element_at(map: const Map&, f: i32, at: i64, i: i64) -> i64 { let e .= map.forms[map.forms[f].first]; return at + e.at + i * e.size; }
fn put_fresh(map: const Map&, f: i32, m: u8[:], at: i64) {        // a new element or case
    let g .= map.forms[f];
    for i in g.size { m[at + i] = map.fresh[g.fresh + i]; }
}
fn set_count(map: const Map&, f: i32, m: u8[:], at: i64, to: i64) -> i64 {        // new elements with their defaults, as far as there is room
    let g .= map.forms[f];
    let old = count_at(g, m, at);
    if g.tag != LIST { return old; }
    let n = clamp(to, 0, g.room);
    for i in old..max(n, old) { put_fresh(map, g.first, m, element_at(map, f, at, i)); }
    put_bits(m, at, head(g.room), n as! u64);
    return n;
}
fn text_at(f: const Form&, m: const u8[:], at: i64) -> const u8[:] {
    let from = at + head(f.room);
    return if f.tag == TEXT { m[from..from + count_at(f, m, at)] } else { m[..0] };
}
fn put_text(f: const Form&, m: u8[:], at: i64, text: const u8[:]) -> bool {       // false: it was cut
    if f.tag != TEXT { return false; }
    var n = min(text.len, f.room);
    while n > 0 && n < text.len && (text[n] & 0xc0) == 0x80 { n -= 1; }           // not through a letter of several bytes
    put_bits(m, at, head(f.room), n as! u64);
    for i in n { m[at + head(f.room) + i] = text[i]; }
    return n == text.len;
}
fn case_at(map: const Map&, f: i32, m: const u8[:], at: i64) -> i32 {              // the form of the case that an enum has now
    var k = bits_at(m, at, if map.forms[f].count <= 256 { 1 } else { 2 });
    var c = map.forms[f].first;
    while k > 0 && map.forms[c].next != 0 { c = map.forms[c].next; k -= 1; }
    return c;
}
fn put_case(map: const Map&, f: i32, m: u8[:], at: i64, c: i32) {
    var k: u64 = 0;
    var i = map.forms[f].first;
    while i != c && i != 0 { i = map.forms[i].next; k += 1; }
    for j in map.forms[f].size { m[at + j] = 0; }
    put_bits(m, at, if map.forms[f].count <= 256 { 1 } else { 2 }, k);
    put_fresh(map, c, m, at + map.forms[c].at);
}
// The name of an element: its field `name`, or the text itself.
fn name_at(map: const Map&, f: i32, m: const u8[:], at: i64) -> const u8[:] {
    let g .= map.forms[f];
    if g.tag == TEXT { return text_at(g, m, at); }
    let n = if g.tag == STRUCT { child(map, f, "name") } else { 0 };
    return if n > 0 { text_at(map.forms[n], m, at + map.forms[n].at) } else { m[..0] };
}
recursive fn same(map: const Map&, f: i32, a: const u8[:], at: i64, b: const u8[:], bt: i64) -> bool {
    let g .= map.forms[f];
    if g.tag == F32 || g.tag == F64 { return number_at(g, a, at) == number_at(g, b, bt); }
    if g.tag < TEXT { return bits_at(a, at, g.size) == bits_at(b, bt, g.size); }
    if g.tag == TEXT { return text_at(g, a, at) == text_at(g, b, bt); }
    if g.tag == LIST || g.tag == ARRAY {
        let n = count_at(g, a, at);
        if n != count_at(g, b, bt) { return false; }
        for i in n { if !same(map, g.first, a, element_at(map, f, at, i), b, element_at(map, f, bt, i)) { return false; } }
        return true;
    }
    if g.tag == ENUM {
        let c = case_at(map, f, a, at);
        return c == case_at(map, f, b, bt) && same(map, c, a, at + map.forms[c].at, b, bt + map.forms[c].at);
    }
    var c = g.first;
    while c != 0 { if !same(map, c, a, at + map.forms[c].at, b, bt + map.forms[c].at) { return false; } c = map.forms[c].next; }
    return true;
}

// ── the number of a value: field_of, get, set ───────────────────────────────────────────

// "viscosity", "albedo.1", "reacts.0.above", "shape.0.form.tube.radius". Without a number: the first element. A list alone: its length, an
// enum alone: its case. The number is the place in memory, so it is the same on every device and in every run of this version.
fn place_of(map: const Map&, name: const u8[:]) -> i64 {          // -1: there is no such value
    var f = TOP;
    var at: i64 = 0;
    var path = name;
    while path.len > 0 {
        let g .= map.forms[f];
        let word, rest, _ = split_once(path, '.');
        var next: i32 = 0;
        if g.tag == LIST || g.tag == ARRAY {
            let i, numbered = parse_int(word);
            if numbered && (i < 0 || i >= g.room) { return -1; }
            at += if numbered { i * map.forms[g.first].size } else { 0 };
            next = g.first;
            path = if numbered { rest } else { path };
        } else {
            next = child(map, f, word);
            path = rest;
            if g.tag == ENUM {
                var c = g.first;                                  // the case by its name, or the first one with such a field
                while c != 0 && next == 0 { if same_word(name_of(map, c), word) { next = c; } c = map.forms[c].next; }
                c = g.first;
                while c != 0 && next == 0 { let inner = child(map, c, word); if inner > 0 { at += map.forms[c].at; next = inner; } c = map.forms[c].next; }
            }
        }
        if next == 0 { return -1; }
        at += map.forms[next].at;
        f = next;
    }
    while map.forms[f].tag == STRUCT && map.forms[f].first != 0 { f = map.forms[f].first; }
    return at;
}
fn field_of<T>(name: const u8[:]) -> u16, bool {
    var map = Map { .. };
    learn<T>(map);
    let at = if name.len > 0 { place_of(map, name) } else { -1 };
    if at < 0 || at > 65535 { return 0, false; }
    return at as! u16, true;
}
fn get<T>(v: const T&, field: u16) -> f64 {                       // a text, or no such value: 0
    var map = Map { .. };
    learn<T>(map);
    var m: u8[>..] = [];
    raw(v, m);
    return value_at(map, m, field);
}
fn set<T>(v: T&, field: u16, to: f64) {                           // kept inside what the field can hold
    var map = Map { .. };
    learn<T>(map);
    var m: u8[>..] = [];
    raw(v, m);
    if !put_value_at(map, m, field, to) { return; }
    var a: T[>..] = [];
    if unraw(m, a) && a.len == 1 { v = a[0]; }
}
// The same for callers that keep the map and the bytes: no work is done twice.
fn value_at(map: const Map&, m: const u8[:], place: i64) -> f64 {
    let f, at, new = descend(map, m, place);
    if f == 0 { return 0.0; }
    let g .= map.forms[f];
    if new { return if g.tag < TEXT { number_at(g, map.fresh, at) } else { 0.0 }; }
    if g.tag < TEXT { return number_at(g, m, at); }
    if g.tag == LIST { return count_at(g, m, at); }
    return if g.tag == ENUM { bits_at(m, at, if g.count <= 256 { 1 } else { 2 }) } else { 0.0 };
}
fn put_value_at(map: const Map&, m: u8[:], place: i64, to: f64) -> bool {
    var f, at, new = descend(map, m, place);
    if f == 0 { return false; }
    if new { lengthen(map, m, place); f, at, new = descend(map, m, place); if f == 0 || new { return false; } }       // a value behind the end makes the list longer
    let g .= map.forms[f];
    if g.tag < TEXT { put_number(g, m, at, to); return true; }
    if g.tag == LIST { set_count(map, f, m, at, whole(to, 0.0, g.room)); return true; }
    if g.tag != ENUM { return false; }
    var k = whole(to, 0.0, 65535.0);
    var c = g.first;
    while k > 0 && c != 0 { c = map.forms[c].next; k -= 1; }
    if c != 0 && c != case_at(map, f, m, at) { put_case(map, f, m, at, c); }
    return c != 0;
}
// From the top down to the value that lies at `place`. Behind the end of a list its elements are read from map.fresh: the answer is then
// the place there, and true.
fn descend(map: const Map&, m: const u8[:], place: i64) -> i32, i64, bool {
    var f = TOP;
    var at: i64 = 0;                                              // where f begins
    var to = place;                                               // the value, in the same memory
    var new = false;
    if place < 0 || place >= map.forms[TOP].size { return 0, 0, false; }
    loop {
        let g .= map.forms[f];
        if g.tag <= TEXT { return f, at, new; }
        var next: i32 = 0;
        if g.tag == LIST || g.tag == ARRAY {
            let e .= map.forms[g.first];
            if to < at + e.at { return f, at, new; }
            let i = (to - at - e.at) / e.size;
            let have = if g.tag == ARRAY { g.room as i64 } else if new { 0 } else { count_at(g, m, at) };
            if i < have { at += e.at + i * e.size; f = g.first; continue; }
            to = to - at - e.at - i * e.size + e.fresh;
            at = e.fresh;
            f = g.first;
            new = true;
            continue;
        }
        if g.tag == ENUM {
            next = if new { case_at(map, f, map.fresh, at) } else { case_at(map, f, m, at) };
            if to < at + map.forms[next].at { return f, at, new; }
            if to >= at + map.forms[next].at + map.forms[next].size { return 0, 0, false; }
        } else {
            var c = g.first;
            while c != 0 && next == 0 { if to < at + map.forms[c].at + map.forms[c].size { next = c; } c = map.forms[c].next; }
        }
        if next == 0 { return 0, 0, false; }
        at += map.forms[next].at;
        f = next;
    }
}
fn lengthen(map: const Map&, m: u8[:], place: i64) {              // the lists on the way get so long that the value exists
    for _ in 24 {
        var f = TOP;
        var at: i64 = 0;
        var done = true;
        loop {
            let g .= map.forms[f];
            if g.tag <= TEXT { return; }
            if g.tag == LIST || g.tag == ARRAY {
                let e .= map.forms[g.first];
                if place < at + e.at { return; }
                let i = (place - at - e.at) / e.size;
                if i >= count_at(g, m, at) { set_count(map, f, m, at, i + 1); done = false; break; }
                at += e.at + i * e.size;
                f = g.first;
                continue;
            }
            var next: i32 = 0;
            if g.tag == ENUM { next = case_at(map, f, m, at); if place < at + map.forms[next].at { return; } }
            else {
                var c = g.first;
                while c != 0 && next == 0 { if place < at + map.forms[c].at + map.forms[c].size { next = c; } c = map.forms[c].next; }
            }
            if next == 0 { return; }
            at += map.forms[next].at;
            f = next;
        }
        if done { return; }
    }
}

// ── write and read ──────────────────────────────────────────────────────────────────────
//
// The form, then the values. The form names every field once, so later versions of a struct may add, drop and reorder fields, change
// numbers into other numbers and give lists more room; and a list of a thousand elements does not repeat the names.
//   values: i8, u8 and bool one byte; other whole numbers as varint with the sign in the lowest bit; f32 and f64 low byte first; text: length and bytes;
//           list: count and elements; enum: number of the case and its fields; a struct without fields one byte

let FORMAT: u8 = 0xa1;

fn write<T>(v: const T&, out: u8[>..]&) {                         // any plain struct, by field name and type
    var map = Map { .. };
    learn<T>(map);
    var m: u8[>..] = [];
    raw(v, m);
    out.push(FORMAT);
    out.append(map.names);
    pack(map.forms, TOP, m, 0, out);
}
fn read<T>(v: T&, from: const u8[:]) -> i64 {                     // bytes used, 0: damaged; unknown fields skipped, missing ones default
    v = default<T>();
    var old: Form[>..] = [];
    var b = Bytes { from: from };
    if !open_saved(b, old) { return 0; }
    var map = Map { .. };
    learn<T>(map);
    var m: u8[>..] = [];
    raw(v, m);
    unpack(b, old, TOP, map, TOP, m, 0);
    if b.bad { return 0; }
    var a: T[>..] = [];
    if !unraw(m, a) || a.len != 1 { return 0; }
    v = a[0];
    return b.at;
}
fn open_saved(b: Bytes&, old: Form[>..]&) -> bool {               // reads the form; b then stands at the values
    if b.from.len == 0 || b.from[0] != FORMAT { return false; }
    b.at = 1;
    old.push(Form { .. });
    read_form(b, old, 0, 0, 0);
    return !b.bad;
}

fn take_varint(b: Bytes&) -> i64 {
    var x: u64 = 0;
    for i in 10 {
        if b.at >= b.from.len { break; }
        let c = b.from[b.at];
        b.at += 1;
        x |= ((c & 127) as u64) << (i * 7);
        if c < 128 { return x as! i64; }
    }
    b.bad = true;
    return 0;
}
fn counted(b: Bytes&) -> i64 {                                    // a length or count: never more than bytes are left
    let n = take_varint(b);
    if n < 0 || n > b.from.len - b.at { b.bad = true; return 0; }
    return n;
}
fn piece(b: Bytes&, n: i64) -> const u8[:] {
    if b.bad || n < 0 || n > b.from.len - b.at { b.bad = true; return b.from[..0]; }
    b.at += n;
    return b.from[b.at - n..b.at];
}
fn folded(x: i64) -> i64 { return (x << 1) ^ (x >> 63); }
fn unfolded(x: i64) -> i64 { return (((x as! u64) >> 1) as! i64) ^ -(x & 1); }

recursive fn pack(forms: const Form[:], f: i32, m: const u8[:], at: i64, out: u8[>..]&) {
    let g .= forms[f];
    if g.tag <= U64 && g.size > 1 { put_varint(out, folded(whole_at(g, m, at))); return; }
    if g.tag < TEXT { for i in g.size { out.push(m[at + i]); } return; }
    if g.tag == TEXT { chunk(out, text_at(g, m, at)); return; }
    if g.tag == LIST || g.tag == ARRAY {
        let n = count_at(g, m, at);
        if g.tag == LIST { put_varint(out, n); }
        let e .= forms[g.first];
        for i in n { pack(forms, g.first, m, at + e.at + i * e.size, out); }
        return;
    }
    var c = g.first;
    if g.tag == ENUM {
        var k = bits_at(m, at, if g.count <= 256 { 1 } else { 2 }) as! i64;
        put_varint(out, k);
        while k > 0 && forms[c].next != 0 { c = forms[c].next; k -= 1; }
        pack(forms, c, m, at + forms[c].at, out);
        return;
    }
    if c == 0 && g.tag == STRUCT { out.push(0); }
    while c != 0 { pack(forms, c, m, at + forms[c].at, out); c = forms[c].next; }
}

// Every step counts, so that a few hostile bytes cannot keep the game busy.
fn step(b: Bytes&) -> bool {
    b.work += 1;
    if b.work > 100000 + b.from.len * 16 { b.bad = true; }
    return !b.bad;
}
// Reads the next value, whose form was `o`, into the form f at m[at..]; f 0: only skips it.
recursive fn unpack(b: Bytes&, old: const Form[:], o: i32, map: const Map&, f: i32, m: u8[:], at: i64) {
    if !step(b) { return; }
    let from = old[o];
    let to = map.forms[f];                                        // of form 0 the tag is 0, which fits nothing
    if from.tag <= U64 && from.size > 1 {
        let x = unfolded(take_varint(b));
        if b.bad { return; }
        let turned = x < 0 && (from.tag == U64) != (to.tag == U64);                  // the same bits would mean another number
        if to.tag == I64 { put_bits(m, at, 8, if turned { 0x7fffffffffffffff } else { x as! u64 }); }
        else if to.tag == U64 { put_bits(m, at, 8, if turned { 0 } else { x as! u64 }); }
        else { put_number(to, m, at, if from.tag == U64 { (x as! u64) as f64 } else { x as f64 }); }
    } else if from.tag < TEXT {
        let p = piece(b, from.size);
        if !b.bad { put_number(to, m, at, number_at(from, p, 0)); }
    } else if from.tag == TEXT {
        let n = counted(b);
        let p = piece(b, n);
        if !b.bad && to.tag == TEXT { put_text(to, m, at, p); }
    } else if from.tag == LIST || from.tag == ARRAY {
        let n = if from.tag == LIST { counted(b) } else { from.room };
        let most: i64 = if to.tag == LIST || to.tag == ARRAY { to.room } else { 0 };
        if to.tag == LIST { set_count(map, f, m, at, 0); set_count(map, f, m, at, n); }
        for i in n {
            if b.bad { return; }
            if i < most { unpack(b, old, from.first, map, to.first, m, element_at(map, f, at, i)); } else { unpack(b, old, from.first, map, 0, m, 0); }
        }
    } else if from.tag == ENUM {
        var k = take_varint(b);
        var c = from.first;
        while k > 0 && c != 0 { c = old[c].next; k -= 1; }
        if c == 0 || k != 0 { b.bad = true; return; }
        let g = if to.tag == ENUM { child(map, f, old_name(b, old, c)) } else { 0 };
        if g > 0 { put_case(map, f, m, at, g); }
        unpack(b, old, c, map, g, m, at + map.forms[g].at);
    } else {
        var c = from.first;
        if c == 0 && from.tag == STRUCT { piece(b, 1); }
        while c != 0 && !b.bad {
            let g = if to.tag == STRUCT || to.tag == CASE { child(map, f, old_name(b, old, c)) } else { 0 };
            unpack(b, old, c, map, g, m, at + map.forms[g].at);
            c = old[c].next;
        }
    }
}
fn old_name(b: const Bytes&, old: const Form[:], c: i32) -> const u8[:] { let s = old[c].name; return b.from[s.at..s.at + s.len]; }

// ── State, between two versions of a mod and in a saved world ───────────────────────────

// What keep() of fields.goose wrote, in the format of write(): the same names and types, only what is used, no matter which device.
fn save_state(kept: const u8[:], out: u8[>..]&) -> bool {
    var map = Map { .. };
    var at = 0;
    if !open_kept(kept, map, at) { return false; }
    out.push(FORMAT);
    out.append(map.names);
    var c = map.forms[TOP].first;
    while c != 0 {
        let m = next_chunk(kept, at);
        let g .= map.forms[c];
        if (g.tag == LIST || g.tag == TEXT) && g.room == 0 {
            let size: i64 = if g.tag == TEXT { 1 } else { map.forms[g.first].size };
            put_varint(out, m.len / size);
            if g.tag == TEXT { out.append(m); } else { for i in m.len / size { pack(map.forms, g.first, m, i * size, out); } }
        } else { if m.len != g.size { return false; } pack(map.forms, c, m, 0, out); }
        c = g.next;
    }
    return true;
}
// The other way: saved by any version of the mod, for restore() of the version whose empty State was kept in `new`. Fields it does not
// know are left out, fields that are not in `saved` keep the value they have in `new`.
fn load_state(saved: const u8[:], new: const u8[:], out: u8[>..]&) -> bool {
    var map = Map { .. };
    var at = 0;
    if !open_kept(new, map, at) { return false; }
    var old: Form[>..] = [];
    var b = Bytes { from: saved };
    if !open_saved(b, old) || old[TOP].tag != STRUCT { return false; }
    var starts: i64[>..] = [];                                    // of the fields in `saved`
    var o = old[TOP].first;
    while o != 0 { starts.push(b.at); unpack(b, old, o, map, 0, out, 0); o = old[o].next; }
    if b.bad { return false; }
    var c = map.forms[TOP].first;
    while c != 0 {
        let start = next_chunk(new, at);
        let g .= map.forms[c];
        var i = 0;
        o = old[TOP].first;
        while o != 0 && old_name(b, old, o) != name_of(map, c) { o = old[o].next; i += 1; }
        var m: u8[>..] = [];
        m.append(start);
        if o != 0 {
            b.at = starts[i];
            b.work = 0;
            if (g.tag == LIST || g.tag == TEXT) && g.room == 0 {
                if old[o].tag == g.tag {
                    m.clear();
                    let n = counted(b);
                    if g.tag == TEXT { m.append(piece(b, n)); }
                    else { for k in n { let e .= map.forms[g.first]; let from = m.len; for j in e.size { m.push(map.fresh[e.fresh + j]); } unpack(b, old, old[o].first, map, g.first, m, from); } }
                }
            } else if m.len == g.size { unpack(b, old, o, map, c, m, 0); }
            if b.bad { return false; }
        }
        chunk(out, m);
        c = g.next;
    }
    return true;
}
fn open_kept(kept: const u8[:], map: Map&, at: i64&) -> bool {
    map.names.clear();
    map.names.append(next_chunk(kept, at));
    map.fresh.clear();
    map.fresh.append(next_chunk(kept, at));
    return map.names.len > 0 && read_map(map) && map.forms[TOP].tag == STRUCT;
}
