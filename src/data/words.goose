// src/data/words.goose (WS2): sentences for people, and the nearest known word for "Did you mean". Imports nothing of Agon, because agonc, the
// compiler of mods, speaks with the same words.
import std;
namespace data;

let QUOTE: u8 = 34;                                               // scripts/contracts.py cannot read this one as a character

// Builds a sentence from parts, as long as there is room. In sentences of this package ' stands for a double quote, see clear().
fn say<B, P>(out: B&, a: P) { for c in a { if out.len < out.cap { out.push(c); } } }
fn say<B, P, Q>(out: B&, a: P, b: Q) { say(out, a); say(out, b); }
fn say<B, P, Q, R>(out: B&, a: P, b: Q, c: R) { say(out, a); say(out, b); say(out, c); }
fn say<B, P, Q, R, S>(out: B&, a: P, b: Q, c: R, d: S) { say(out, a, b); say(out, c, d); }
fn say<B, P, Q, R, S, T>(out: B&, a: P, b: Q, c: R, d: S, e: T) { say(out, a, b, c); say(out, d, e); }
fn say<B, P, Q, R, S, T, U>(out: B&, a: P, b: Q, c: R, d: S, e: T, f: U) { say(out, a, b, c); say(out, d, e, f); }
fn clear<B, P>(out: B&, a: P) { for c in a { if out.len < out.cap { out.push(if c == 39 { QUOTE } else { c }); } } }     // the finished sentence
fn clear_all(out: u8[>..]&, a: const u8[:]) { for c in a { out.push(if c == 39 { QUOTE } else { c }); } }                                  // the same without a limit

fn same_word(a: const u8[:], b: const u8[:]) -> bool {            // "in_out", "InOut" and "in out" are one word
    var i = 0;
    var j = 0;
    loop {
        while i < a.len && (a[i] == '_' || a[i] == ' ' || a[i] == '-') { i += 1; }
        while j < b.len && (b[j] == '_' || b[j] == ' ' || b[j] == '-') { j += 1; }
        if i >= a.len || j >= b.len { return i >= a.len && j >= b.len; }
        if small(a[i]) != small(b[j]) { return false; }
        i += 1;
        j += 1;
    }
}
fn small(c: u8) -> u8 { return if c >= 'A' && c <= 'Z' { c + 32 } else { c }; }

fn distance(a: const u8[:], b: const u8[:]) -> i64 {              // letters to change; swapped neighbours count as one
    if a.len > 40 || b.len > 40 || abs(a.len - b.len) > 3 { return 99; }
    var rows: i64[41][3] = [[0; 41]; 3];
    for j in b.len + 1 { rows[0][j] = j; }
    for i in 1..a.len + 1 {
        let now = i % 3;
        let before = (i + 2) % 3;
        rows[now][0] = i;
        for j in 1..b.len + 1 {
            let same = small(a[i - 1]) == small(b[j - 1]);
            var best = min(min(rows[before][j] + 1, rows[now][j - 1] + 1), rows[before][j - 1] + (if same { 0 } else { 1 }));
            if i > 1 && j > 1 && small(a[i - 1]) == small(b[j - 2]) && small(a[i - 2]) == small(b[j - 1]) { best = min(best, rows[(i + 1) % 3][j - 2] + 1); }
            rows[now][j] = best;
        }
    }
    return rows[a.len % 3][b.len];
}
struct Guess { word: u8[..48] = "", far: i64 = 4 }                // the nearest known word, for "Did you mean"
fn consider(g: Guess&, wanted: const u8[:], word: const u8[:]) {
    let far = distance(wanted, word);
    if far < g.far && far * 2 < max(wanted.len, 3) { g.far = far; g.word.clear(); say(g.word, word); }
}
fn hint(g: const Guess&) -> u8[..72] {
    var t: u8[..72] = [];
    if g.word.len > 0 { say(t, ". Did you mean '", g.word, "'?"); }
    return t;
}
fn snake(name: const u8[:]) -> u8[..64] {                         // InOut → in_out
    var t: u8[..64] = [];
    for i in min(name.len, 40) { if name[i] >= 'A' && name[i] <= 'Z' && i > 0 && t.len < 60 { t.push('_'); } t.push(small(name[i])); }
    return t;
}
fn last_slash(path: const u8[:]) -> i64 { var n = path.len; while n > 0 && path[n - 1] != '/' { n -= 1; } return n; }        // the length of its folder, with the /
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
