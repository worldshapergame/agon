// tests/matter/files.goose (WS4): reads mods/agon.base/matter/*.json without the data layer, as long as src/data is only a stand-in.
// It knows just what these files use: comments, commas at the end, "like", texts with a unit, colours, and names in burns_to.
// The real reader is WS2's src/data; materials_test takes that one as soon as it is there, and both must give the same values.
import host from "../../src/host";
import data from "../../src/data";
import matter from "../../src/matter";
import std;
namespace files;

struct Scan { text: const u8[:], at: i64 = 0 }
struct Wish { item: i64 = 0, burns: i64 = 0, name: u8[..48] = "", what: i32 = 0 }        // who is meant, known when all files are read. what: 0 burns_to, 1 reacts with, 2 reacts into

fn blank(s: Scan&) {
    while s.at < s.text.len {
        let c = s.text[s.at];
        if c == '/' && s.at + 1 < s.text.len && s.text[s.at + 1] == '/' { while s.at < s.text.len && s.text[s.at] != '\n' { s.at += 1; } continue; }
        if c != ' ' && c != '\t' && c != '\r' && c != '\n' && c != ',' { return; }
        s.at += 1;
    }
}
fn peek(s: Scan&) -> u8 { blank(s); return if s.at < s.text.len { s.text[s.at] } else { 0 }; }
fn sign(s: Scan&, c: u8) { let here = peek(s); assert(here == c); s.at += 1; }
fn text(s: Scan&) -> const u8[:] { sign(s, '"'); let from = s.at; while s.text[s.at] != '"' { s.at += 1; } s.at += 1; return s.text[from..s.at - 1]; }
fn plain(s: Scan&) -> const u8[:] { peek(s); let from = s.at; while s.at < s.text.len && s.text[s.at] != ',' && s.text[s.at] != ' ' && s.text[s.at] != ']' && s.text[s.at] != '}' && s.text[s.at] != '\n' { s.at += 1; } return s.text[from..s.at]; }
fn skip(s: Scan&) {                              // one value, whatever it is
    let c = peek(s);
    if c == '"' { text(s);  return; }
    if c != '[' { plain(s);  return; }
    var deep = 0;
    loop { let d = peek(s);  if d == '"' { text(s);  continue; }  s.at += 1;  if d == '[' { deep += 1; }  if d == ']' { deep -= 1;  if deep == 0 { return; } } }
}
fn number(t: const u8[:]) -> f64 {              // "24 GPa", "300 °C", "0.00005"
    var i = 0;
    var v: f64 = 0.0;
    var part: f64 = 1.0;
    let minus = t[0] == '-';
    if minus { i = 1; }
    while i < t.len && t[i] >= '0' && t[i] <= '9' { v = v * 10.0 + (t[i] - '0'); i += 1; }
    if i < t.len && t[i] == '.' { i += 1; while i < t.len && t[i] >= '0' && t[i] <= '9' { v = v * 10.0 + (t[i] - '0'); part = part * 10.0; i += 1; } }
    v = v / part;
    if minus { v = -v; }
    while i < t.len && t[i] == ' ' { i += 1; }
    let unit = t[i..];
    if unit == "GPa" { return v * 1.0e9; }
    if unit == "MPa" { return v * 1.0e6; }
    if unit == "kPa" { return v * 1.0e3; }
    if unit == "°C" { return v + 273.15; }
    assert(unit == "");
    return v;
}
fn hex(c: u8) -> u8 { return if c <= '9' { c - '0' } else if c >= 'a' { c - 'a' + 10 } else { c - 'A' + 10 }; }

fn put_text<T>(v: T&, t: const u8[:]) -> bool {
    const if same<T, f32> { v = number(t) as! f32; return true; }
    else const if same<T, u8[..32]> { v = t; return true; }
    else const if same<T, u8[..64]> { v = t; return true; }
    else const if same<T, f32[8]> {             // [1, 2, 3, ...]
        var s = Scan { text: t };
        sign(s, '[');
        for i in 0..8 { v[i] = number(plain(s)) as! f32; }
        sign(s, ']');
        return true;
    }
    else const if same<T, u8[4]> { for i in 0..3 { v[i] = hex(t[1 + i * 2]) * 16 + hex(t[2 + i * 2]); } v[3] = 255; return true; }
    else { return false; }
}
fn put(r: matter::MaterialRecipe&, field: const u8[:], t: const u8[:]) {
    var known = false;
    const for <N, A> in fields<matter::MaterialRecipe> { if N == field { known = put_text(r.A, t); } }
    if !known { print("no such field: ", field); }
    assert(known);
}

fn read(dir: const u8[:], out: data::Row<matter::MaterialRecipe>[>..]&) -> bool {
    var wishes: Wish[>..] = [];
    for file in ["ground.json", "liquids-and-gases.json", "things.json"] {
        var path: u8[>..] = [];
        format(path, dir, "/", file);
        var bytes: u8[>..] = [];
        if !host::storage_read(path, bytes) { return false; }
        var s = Scan { text: bytes };
        sign(s, '{');
        assert(text(s) == "add");
        sign(s, ':');
        sign(s, '{');
        while peek(s) != '}' {
            var row = data::Row<matter::MaterialRecipe> { name: "", from: 0, value: matter::MaterialRecipe { .. } };
            row.name = text(s);
            sign(s, ':');
            sign(s, '{');
            let begin = s.at;
            for round in 0..2 {                    // "like" may stand anywhere, but it comes first
            s.at = begin;
            while peek(s) != '}' {
                let field = text(s);
                sign(s, ':');
                if (field == "like") != (round == 0) { skip(s); }
                else if field == "like" {
                    let other = text(s);
                    var found = false;
                    for &o, i in out { if o.name == other { row.value = o.value;  found = true;  for k in 0..wishes.len { if wishes[k].item == i { var w = wishes[k];  w.item = out.len;  wishes.push(w); } } } }
                    assert(found);
                }
                else if field == "burns_to" {
                    row.value.burns_to.clear();
                    let me = out.len;
                    for &w in wishes { if w.item == me && w.what == 0 { w.item = -1; } }
                    sign(s, '[');
                    while peek(s) != ']' {
                        sign(s, '[');
                        wishes.push(Wish { item: out.len, burns: row.value.burns_to.len, name: text(s) });
                        row.value.burns_to.push(matter::Share { share: number(plain(s)) as! f32 });
                        sign(s, ']');
                    }
                    sign(s, ']');
                }
                else if field == "reacts" {              // [["with", above, "into", heat], ...]; nobody is "like" one that reacts
                    row.value.reacts.clear();
                    sign(s, '[');
                    while peek(s) != ']' {
                        var x = matter::Reaction { .. };
                        sign(s, '[');
                        wishes.push(Wish { item: out.len, burns: row.value.reacts.len, name: text(s), what: 1 });
                        x.above = number(plain(s)) as! f32;
                        wishes.push(Wish { item: out.len, burns: row.value.reacts.len, name: text(s), what: 2 });
                        x.heat = number(plain(s)) as! f32;
                        row.value.reacts.push(x);
                        sign(s, ']');
                    }
                    sign(s, ']');
                }
                else if peek(s) == '[' { let from = s.at;  skip(s);  put(row.value, field, s.text[from..s.at]); }
                else { put(row.value, field, if peek(s) == '"' { text(s) } else { plain(s) }); }
            } }
            sign(s, '}');
            out.push(row);
        }
    }
    for w in wishes {
        if w.item < 0 { continue; }
        var found = false;
        for &o, i in out { if o.name == w.name {
            let r .= out[w.item].value;
            if w.what == 0 { r.burns_to[w.burns].recipe = i as u32; } else if w.what == 1 { r.reacts[w.burns].with = i as u32; } else { r.reacts[w.burns].into = i as u32; }
            found = true;
        } }
        assert(found);
    }
    return true;
}
