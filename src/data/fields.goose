// src/data/fields.goose (WS2): describes any plain struct, and turns its values into bytes and back. The only loops over fields are here,
// and they are short on purpose: the compiler allows 100,000 generated nodes for `const for` in the whole game, and every kind of data
// comes through this file. What the bytes mean, and everything done with them, is ordinary code in memory.goose.
// Imports nothing of Agon, because the program made of all code mods uses this same file to keep their `State`.
import std;
namespace data;

// A type as bytes, its form:
//   1 i8   2 i16   3 i32   4 i64   5 u8   6 u16   7 u32   8 u64   9 bool   10 f32   11 f64
//   12 room                            text with room for so many bytes
//   13 room form                       list with room for so many elements
//   14 count form                      array
//   15 (name form)* 0                  struct
//   16 (name (name form)* 0)* 0        enum: every case with its fields
// A name is its length and its bytes. Lengths, room and count: 7 bits a byte, the low ones first. Room 0: no limit, only in a State.
let I8: u8 = 1;    let I64: u8 = 4;    let U8: u8 = 5;    let U32: u8 = 7;    let U64: u8 = 8;    let BOOL: u8 = 9;    let F32: u8 = 10;    let F64: u8 = 11;
let TEXT: u8 = 12; let LIST: u8 = 13;  let ARRAY: u8 = 14; let STRUCT: u8 = 15; let ENUM: u8 = 16; let CASE: u8 = 17;       // CASE: only in memory.goose

// form: see above. fresh: a new element of every list and a new value of every case, in the order in which the form names them.
struct Shape { form: u8[>..]&, fresh: u8[>..]& }

// Goose has no question "is this type a list?", but it picks functions by their parameters. shape() is three functions of one name, called
// with a value twice and the whole number `one`: numbers and structs are chosen last, because `one` has to be converted for them.
let one: i64 = 1;
fn shape<T, S>(v: const T&, s: const S&, r: f64, w: Shape&) {
    const if same<T, f32> { w.form.push(F32); } else const if same<T, f64> { w.form.push(F64); } else const if same<T, bool> { w.form.push(BOOL); }
    else const if same<T, i8> { w.form.push(I8); } else const if same<T, i16> { w.form.push(2); } else const if same<T, i32> { w.form.push(3); }
    else const if same<T, i64> { w.form.push(I64); } else const if same<T, u8> { w.form.push(U8); } else const if same<T, u16> { w.form.push(6); }
    else const if same<T, u32> { w.form.push(U32); } else const if same<T, u64> { w.form.push(U64); }
    else { w.form.push(STRUCT); shape_fields(v, w); w.form.push(0); }
}
fn shape<T, S>(v: const T&, s: S.., r: i64, w: Shape&) {
    w.form.push(ENUM);
    const for <N, V> in variants<S> { shape_case<S, V>(N, w); }
    w.form.push(0);
}
fn shape<L, E>(v: const L&, s: const E[:], r: i64, w: Shape&) {
    let most, grows = room(v, v);
    const if same<E, u8> { if grows { w.form.push(TEXT); put_varint(w.form, most); return; } }
    w.form.push(if grows { LIST } else { ARRAY });
    put_varint(w.form, most);
    let new: E[1] = [default<E>()];
    chunk(w.fresh, bytes_of(new));
    shape(new[0], new[0], one, w);
}
fn shape_fields<T>(v: const T&, w: Shape&) { const for <N, A> in fields<T> { shape_field(N, v.A, w); } }
fn shape_field<T>(name: const u8[:], v: const T&, w: Shape&) { chunk(w.form, name); shape(v, v, one, w); }
fn shape_case<S, V>(name: const u8[:], w: Shape&) {
    chunk(w.form, name);
    let new: S[1] = [default<V>()];
    chunk(w.fresh, bytes_of(new));
    let c = default<V>();
    shape_fields(c, w);
    w.form.push(0);
}
// How many elements fit into a list, and whether its length can change. 0: no limit. Told by the size in memory: the length in 1, 2 or 4
// bytes, then the elements.
fn room<L, E>(l: const L&, s: const E[:]) -> i64, bool {
    const if same<L, E[>..]> { return 0, true; }
    else {
        let list: L[1] = [default<L>()];
        let element: E[1] = [default<E>()];
        let all = bytes_of(list).len;
        let each = bytes_of(element).len;
        if list[0].len > 0 { return list[0].len, false; }
        if (all - 1) % each == 0 && (all - 1) / each < 256 { return (all - 1) / each, true; }
        if (all - 2) % each == 0 && (all - 2) / each < 65536 { return (all - 2) / each, true; }
        return (all - 4) / each, true;
    }
}

fn put_varint(out: u8[>..]&, x: i64) {
    var n = x as! u64;
    while n >= 128 { out.push((n & 127) as! u8 | 128); n >>= 7; }
    out.push(n as! u8);
}
fn chunk(out: u8[>..]&, bytes: const u8[:]) { put_varint(out, bytes.len); out.append(bytes); }
fn next_chunk(from: const u8[:], at: i64&) -> const u8[:] {       // the one that begins at `at`; empty at the end or when damaged
    var n: i64 = 0;
    for i in 5 {
        if at >= from.len { return from[..0]; }
        let c = from[at];
        at += 1;
        n |= ((c & 127) as i64) << (i * 7);
        if c < 128 { break; }
    }
    if n > from.len - at { at = from.len; return from[..0]; }
    at += n;
    return from[at - n..at];
}

// ── values as bytes ─────────────────────────────────────────────────────────────────────

fn raw<T>(v: const T&, out: u8[>..]&) { let a: T[1] = [v]; out.append(bytes_of(a)); }
// Bytes as typed values, checked: number of the case, true or false, lengths. Anything impossible gives false and nothing.
fn unraw<T>(m: const u8[:], out: T[>..]&) -> bool {
    var image: u8[>..] = [];
    chunk(image, m);
    let list, ok = from_bytes<T[>..]>(image);
    if ok { out.append(list); }
    return ok;
}

// ── State: a root struct, whose lists may grow without limit ────────────────────────────

// chunk(form) chunk(fresh), then a chunk with the bytes of each field.
fn keep<T>(state: const T&, out: u8[>..]&) {
    var form: u8[>..] = [];
    var fresh: u8[>..] = [];
    var w = Shape { form: form, fresh: fresh };
    form.push(STRUCT);
    shape_fields(state, w);
    form.push(0);
    chunk(out, form);
    chunk(out, fresh);
    const for <N, A> in fields<T> { keep_field(state.A, state.A, one, out); }
}
fn keep_field<T, S>(v: const T&, s: const S&, r: f64, out: u8[>..]&) { let a: T[1] = [v]; chunk(out, bytes_of(a)); }
fn keep_field<T, S>(v: const T&, s: S.., r: i64, out: u8[>..]&) { let a: T[1] = [v]; chunk(out, bytes_of(a)); }
fn keep_field<L, E>(v: const L&, s: const E[:], r: i64, out: u8[>..]&) {
    const if same<L, E[>..]> { chunk(out, bytes_of(v)); } else { let a: L[1] = [v]; chunk(out, bytes_of(a)); }
}
// from: only the chunks of the fields, in the order of T.
fn restore<T>(state: T&, from: const u8[:]) { var at = 0; const for <N, A> in fields<T> { restore_field(state.A, state.A, one, next_chunk(from, at)); } }
fn restore_field<T, S>(v: T&, s: S&, r: f64, m: const u8[:]) { var a: T[>..] = []; if unraw(m, a) && a.len == 1 { v = a[0]; } }
fn restore_field<T, S>(v: T&, s: S.., r: i64, m: const u8[:]) { var a: T[>..] = []; if unraw(m, a) && a.len == 1 { v = a[0]; } }
fn restore_field<L, E>(v: L&, s: E[:], r: i64, m: const u8[:]) {
    const if same<L, E[>..]> { v.clear(); unraw(m, v); } else { var a: L[>..] = []; if unraw(m, a) && a.len == 1 { v = a[0]; } }
}
