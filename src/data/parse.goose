// src/data/parse.goose (WS2): reads JSON as people write it: with // and /* */ comments and trailing commas. Every value
// knows its line. All values of all files lie in one flat list, texts decoded in one pool. Plan: docs/plans/ws2-data-layer-and-on-device-compile.md.
import std;
namespace data;

struct Span { at: i32 = 0, len: i32 = 0 }                         // a text in a pool
enum Is { Null, No, Yes, Number, Text, List, Object }
struct Node {
    is: Is = Is.Null, line: i32 = 0,
    key: Span = Span { .. },                                      // the name in front of it, in an object
    text: Span = Span { .. },                                     // of a text; of a number as it was written
    number: f64 = 0.0,
    first: i32 = 0, next: i32 = 0, count: i32 = 0,                // children; 0: none, because node 0 is never used
}
struct Doc { nodes: const Node[:], pool: const u8[:] }            // to read in
struct Scan { text: const u8[:], at: i64 = 0, line: i32 = 1 }

let DEEPEST: i64 = 32;
let QUOTE: u8 = 34;                                               // scripts/contracts.py cannot read this one as a character

fn words(d: Doc, s: Span) -> const u8[:] { return d.pool[s.at..s.at + s.len]; }
fn key_of(d: Doc, node: i32) -> const u8[:] { return words(d, d.nodes[node].key); }
fn text_of(d: Doc, node: i32) -> const u8[:] { return words(d, d.nodes[node].text); }
fn member(d: Doc, object: i32, name: const u8[:]) -> i32 {        // 0: not there; of two with the same name the last one counts
    var found: i32 = 0;
    if object <= 0 || d.nodes[object].is != Is.Object { return 0; }
    var i = d.nodes[object].first;
    while i != 0 {
        if key_of(d, i) == name { found = i; }
        i = d.nodes[i].next;
    }
    return found;
}
fn each<F>(d: Doc, node: i32) {                                   // F(child) for every value of a list or object
    var i: i32 = if node > 0 { d.nodes[node].first } else { 0 };
    while i != 0 {
        let after = d.nodes[i].next;
        F(i);
        i = after;
    }
}

fn blank(s: Scan&) {
    while s.at < s.text.len {
        let c = s.text[s.at];
        let after: u8 = if s.at + 1 < s.text.len { s.text[s.at + 1] } else { 0 };
        if c == '\n' { s.line += 1; s.at += 1; }
        else if c == ' ' || c == '\t' || c == '\r' { s.at += 1; }
        else if c == '/' && after == '/' { while s.at < s.text.len && s.text[s.at] != '\n' { s.at += 1; } }
        else if c == '/' && after == '*' {
            s.at += 2;
            while s.at < s.text.len && !(s.text[s.at] == '/' && s.text[s.at - 1] == '*') {
                if s.text[s.at] == '\n' { s.line += 1; }
                s.at += 1;
            }
            s.at += 1;
        }
        else { return; }
    }
    s.at = s.text.len;
}
fn peek(s: const Scan&) -> u8 { return if s.at < s.text.len { s.text[s.at] } else { 0 }; }

// Reads one text with its quotes. Returns "" or what is wrong with it.
fn quoted(s: Scan&, pool: u8[>..]&, out: Span&) -> const u8[:] {
    out.at = pool.len as! i32;
    s.at += 1;
    loop {
        if s.at >= s.text.len { return "a text has no closing quote"; }
        let c = s.text[s.at];
        if c == QUOTE { break; }
        if c == '\n' { return "a text has no closing quote on its line"; }
        s.at += 1;
        if c != '\\' { pool.push(c); continue; }
        let e = peek(s);
        s.at += 1;
        if e == 'n' { pool.push('\n'); }
        else if e == 't' { pool.push('\t'); }
        else if e == 'r' { pool.push('\r'); }
        else if e == 'b' { pool.push(8); }
        else if e == 'f' { pool.push(12); }
        else if e == QUOTE || e == '\\' || e == '/' { pool.push(e); }
        else if e == 'u' {
            var code = four(s);
            if code >= 0xd800 && code < 0xdc00 && peek(s) == '\\' && s.at + 1 < s.text.len && s.text[s.at + 1] == 'u' {
                s.at += 2;
                let low = four(s);
                code = if low >= 0xdc00 && low < 0xe000 { 0x10000 + (code - 0xd800) * 1024 + (low - 0xdc00) } else { -1 };
            }
            if code < 0 || (code >= 0xd800 && code < 0xe000) { return "\\u needs four hexadecimal digits of a letter"; }
            push_utf8(pool, code);
        }
        else { return "after \\ only ' \\ / n t r b f and u may follow; write \\\\ for a single one"; }
    }
    s.at += 1;
    out.len = pool.len as! i32 - out.at;
    return "";
}
fn four(s: Scan&) -> i64 {
    var v: i64 = 0;
    for i in 4 {
        let h = ascii::hex_value(peek(s));
        if h < 0 { return -1; }
        v = v * 16 + h;
        s.at += 1;
    }
    return v;
}

// How many letters of the text are a number: -12.5e3. 0: it does not start with one.
fn number_length(t: const u8[:]) -> i64 {
    var i = 0;
    if i < t.len && (t[i] == '-' || t[i] == '+') { i += 1; }
    let from = i;
    while i < t.len && ascii::is_digit(t[i]) { i += 1; }
    if i == from { return 0; }
    if i + 1 < t.len && t[i] == '.' && ascii::is_digit(t[i + 1]) {
        i += 1;
        while i < t.len && ascii::is_digit(t[i]) { i += 1; }
    }
    if i < t.len && (t[i] == 'e' || t[i] == 'E') {
        var j = i + 1;
        if j < t.len && (t[j] == '-' || t[j] == '+') { j += 1; }
        if j < t.len && ascii::is_digit(t[j]) {
            while j < t.len && ascii::is_digit(t[j]) { j += 1; }
            i = j;
        }
    }
    return i;
}

// Adds the values of a text to nodes and pool. Returns its first value; or 0, the line and what is wrong there.
fn parse(text: const u8[:], nodes: Node[>..]&, pool: u8[>..]&) -> i32, i32, u8[..120] {
    if nodes.len == 0 { nodes.push(Node { .. }); }
    var s = Scan { text: text };
    if text.len >= 3 && text[0] == 0xef && text[1] == 0xbb && text[2] == 0xbf { s.at = 3; }     // written by Windows Notepad
    var open: i32[..32] = [];                                     // lists and objects that are not closed yet
    var last: i32[..32] = [];                                     // and the newest value in each
    var root: i32 = 0;
    blank(s);
    if s.at >= text.len { return 0, s.line, "the file is empty"; }
    loop {
        blank(s);
        var closed = false;
        var key = Span { .. };
        if open.len > 0 {
            let object = nodes[open[open.len - 1]].is == Is.Object;
            if peek(s) == (if object { '}' } else { ']' }) { closed = true; }
            else if object {
                if s.at >= text.len { return 0, s.line, "the file ends too early: } is missing"; }
                if peek(s) != QUOTE { return 0, s.line, "a name in double quotes is needed here"; }
                let wrong = quoted(s, pool, key);
                if wrong.len > 0 { return 0, s.line, wrong; }
                blank(s);
                if peek(s) != ':' {
                    var what: u8[..120] = [];
                    say(what, "after '", pool[key.at..key.at + key.len], "' a : is missing");
                    return 0, s.line, what;
                }
                s.at += 1;
                blank(s);
            }
        }
        if !closed {
            let me = nodes.len as! i32;
            var n = Node { line: s.line, key: key };
            let c = peek(s);
            if s.at >= text.len { return 0, s.line, if open.len > 0 { "the file ends too early: a closing bracket is missing" } else { "a value is missing" }; }
            if c == '{' { n.is = Is.Object; s.at += 1; }
            else if c == '[' { n.is = Is.List; s.at += 1; }
            else if c == QUOTE {
                n.is = Is.Text;
                let wrong = quoted(s, pool, n.text);
                if wrong.len > 0 { return 0, s.line, wrong; }
            }
            else {
                let rest = text[s.at..];
                let size = number_length(rest);
                if size > 0 && c != '+' {
                    let v, ok = parse_flt(rest[..size]);
                    if !ok || v > 1.0e300 || v < -1.0e300 { return 0, s.line, "this number is too large"; }
                    n.is = Is.Number;
                    n.number = v;
                    n.text = Span { at: pool.len as! i32, len: size as! i32 };
                    pool.append(rest[..size]);
                    s.at += size;
                }
                else if starts_with(rest, "true") { n.is = Is.Yes; s.at += 4; }
                else if starts_with(rest, "false") { n.is = Is.No; s.at += 5; }
                else if starts_with(rest, "null") { s.at += 4; }
                else if c == ',' || c == '}' || c == ']' { return 0, s.line, "a value is missing here"; }
                else {
                    var word = 0;
                    while word < rest.len && word < 24 && rest[word] > ' ' && rest[word] != ',' && rest[word] != ']' && rest[word] != '}' { word += 1; }
                    var what: u8[..120] = [];
                    say(what, "'", rest[..word], "' is no value; texts need double quotes");
                    return 0, s.line, what;
                }
            }
            nodes.push(n);
            if open.len > 0 {
                let inside = open[open.len - 1];
                nodes[inside].count += 1;
                if last[last.len - 1] == 0 { nodes[inside].first = me; } else { nodes[last[last.len - 1]].next = me; }
                last[last.len - 1] = me;
            } else { root = me; }
            if n.is == Is.Object || n.is == Is.List {
                if open.len >= DEEPEST { return 0, s.line, "too many brackets inside each other"; }
                open.push(me);
                last.push(0);
                continue;
            }
        }
        loop {                                                    // after a value: a comma, or the end of what it lies in
            if closed { s.at += 1; open.pop(); last.pop(); closed = false; }
            blank(s);
            if open.len == 0 {
                if s.at < text.len { return 0, s.line, "something follows after the end; is a bracket closed too early?"; }
                return root, 0, "";
            }
            let c = peek(s);
            if c == ',' { s.at += 1; break; }
            if c == (if nodes[open[open.len - 1]].is == Is.Object { '}' } else { ']' }) { closed = true; continue; }
            if s.at >= text.len { return 0, s.line, "the file ends too early: a closing bracket is missing"; }
            return 0, s.line, if c == '}' || c == ']' { "this bracket does not fit the one that was opened" } else { "a comma is missing before this" };
        }
    }
}

// Builds a sentence from parts, as long as there is room. In sentences of this package ' stands for a double quote, see clear().
fn say<B, P>(out: B&, a: P) { for c in a { if out.len < out.cap { out.push(c); } } }
fn say<B, P, Q>(out: B&, a: P, b: Q) { say(out, a); say(out, b); }
fn say<B, P, Q, R>(out: B&, a: P, b: Q, c: R) { say(out, a); say(out, b); say(out, c); }
fn say<B, P, Q, R, S>(out: B&, a: P, b: Q, c: R, d: S) { say(out, a, b); say(out, c, d); }
fn say<B, P, Q, R, S, T>(out: B&, a: P, b: Q, c: R, d: S, e: T) { say(out, a, b, c); say(out, d, e); }
fn say<B, P, Q, R, S, T, U>(out: B&, a: P, b: Q, c: R, d: S, e: T, f: U) { say(out, a, b, c); say(out, d, e, f); }
fn clear<B, P>(out: B&, a: P) { for c in a { if out.len < out.cap { out.push(if c == 39 { QUOTE } else { c }); } } }     // the finished sentence
