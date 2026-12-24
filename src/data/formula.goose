// src/data/formula.goose (WS2): "= rate * power / 12" as a short program. Every device gets the same result, bit for bit: only
// + - * / and sqrt of the processor, and core::exact_sin and exact_cos (docs/ARCHITECTURE.md §11 rule 6).
//
// Formula.code, for packages that translate it further (terrain on the GPU): one byte per step, values lie on a stack.
//   1 n        whole number, one signed byte      2 bbbb      f32, low byte first      3 bbbbbbbb   f64
//   4 n        input number n                     5 to 8      + - * /                  9            minus sign
//   10 to 15   <  <=  >  >=  ==  != (1 or 0)      16 min   17 max   18 clamp(x, lo, hi)   19 abs   20 sqrt   21 sin   22 cos   23 floor
import std;
import binary;
import core;
import .parse;
namespace data;

struct Name { word: u8[..8], code: u8, takes: i64 }
let FUNCTIONS: Name[] = [
    Name { word: "min", code: 16, takes: 2 }, Name { word: "max", code: 17, takes: 2 }, Name { word: "clamp", code: 18, takes: 3 }, Name { word: "abs", code: 19, takes: 1 },
    Name { word: "sqrt", code: 20, takes: 1 }, Name { word: "sin", code: 21, takes: 1 }, Name { word: "cos", code: 22, takes: 1 }, Name { word: "floor", code: 23, takes: 1 },
];
struct Waiting { code: u8 = 0, rank: i64 = 0, takes: i64 = 0, given: i64 = 0 }   // an operator, a function or a bracket (rank 0) on the way
enum Meaning { Unknown, Input { number: u8 }, Known { value: f64 } }

fn formula(text: const u8[:], names: const u8[..32][:]) -> Formula, bool {        // "= rate * power / 12"
    var f = Formula { .. };
    let wrong = translate(text, f) { name =>
        var what: Meaning = Meaning.Unknown;
        for i in names.len { if names[i] == name { what = Meaning.Input { number: i as! u8 }; } }
        what
    };
    if wrong.len > 0 { return Formula { .. }, false; }
    f.inputs = names.len as! u8;
    return f, true;
}

// Divided by zero, the root of a negative number and everything endless give 0: a formula never makes a value that spreads.
fn value(f: const Formula&, inputs: const f64[:]) -> f64 {
    var v: f64[24] = [0.0; 24];                                   // translate() allows a depth of 16
    var n = 0;
    var i = 0;
    let c = f.code;
    while i < c.len {
        let op = c[i];
        i += 1;
        if op >= 1 && op <= 4 {
            let size = if op == 2 { 4 } else if op == 3 { 8 } else { 1 };
            if i + size > c.len || n >= 23 { return 0.0; }
            if op == 1 { v[n] = c[i] as! i8; }
            else if op == 2 { v[n] = binary::f32_of_bits(binary::u32le(c, i)); }
            else if op == 3 { v[n] = binary::f64_of_bits(binary::u64le(c, i)); }
            else { v[n] = if c[i] < inputs.len { tame(inputs[c[i]]) } else { 0.0 }; }
            i += size;
            n += 1;
            continue;
        }
        let takes = if op == 18 { 3 } else if op == 9 || (op >= 19 && op <= 23) { 1 } else { 2 };
        if n < takes || op == 0 || op > 23 { return 0.0; }
        n -= takes;
        let a = v[n];
        let b = v[n + 1];
        v[n] = tame(match op {
            5 => a + b, 6 => a - b, 7 => a * b, 8 => if b == 0.0 { 0.0 } else { a / b }, 9 => -a,
            10 => truth(a < b), 11 => truth(a <= b), 12 => truth(a > b), 13 => truth(a >= b), 14 => truth(a == b), 15 => truth(a != b),
            16 => if b < a { b } else { a }, 17 => if b > a { b } else { a }, 18 => if a < b { b } else if a > v[n + 2] { v[n + 2] } else { a },
            19 => if a < 0.0 { -a } else { a }, 20 => if a <= 0.0 { 0.0 } else { sqrt(a) }, 21 => core::exact_sin(a), 22 => core::exact_cos(a),
            _ => down(a),
        });
        n += 1;
    }
    return if n > 0 { v[0] } else { 0.0 };
}
fn truth(b: bool) -> f64 { return if b { 1.0 } else { 0.0 }; }
fn tame(x: f64) -> f64 { return if x == x && x < 1.0e300 && x > -1.0e300 { x } else { 0.0 }; }
fn down(x: f64) -> f64 {                                          // floor
    if x > 9.0e15 || x < -9.0e15 { return x; }
    let whole = (x as! i64) as f64;
    return if whole > x { whole - 1.0 } else { whole };
}

fn word_letter(c: u8) -> bool { return ascii::is_alnum(c) || c == '_' || c == '.' || c == ':'; }

// Turns the text into f.code. F(name) says what a name means. Returns "" or what is wrong.
fn translate<F>(text: const u8[:], f: Formula&) -> u8[..120] {
    var wrong: u8[..120] = [];
    var stack: Waiting[..24] = [];
    var depth = 0;                                                // values on the stack while calculating
    var due = true;                                               // a value must come next, not an operator
    var i = if text.len > 0 && text[0] == '=' { 1 } else { 0 };
    f.code.clear();
    loop {
        while i < text.len && (text[i] == ' ' || text[i] == '\t') { i += 1; }
        if i >= text.len { break; }
        let c = text[i];
        if due {
            if c == '(' { if !hold(stack, Waiting { .. }) { return "too many brackets"; } i += 1; continue; }
            if c == '-' { if !hold(stack, Waiting { code: 9, rank: 5, takes: 1 }) { return "too many brackets"; } i += 1; continue; }
            if c == '+' { i += 1; continue; }
            if ascii::is_digit(c) {
                let size = number_length(text[i..]);
                let v, ok = parse_flt(text[i..i + size]);
                if !ok || !constant(f, v) { return "the formula is too long"; }
                i += size;
            } else if ascii::is_alpha(c) || c == '_' {
                let from = i;
                while i < text.len && word_letter(text[i]) { i += 1; }
                let word = text[from..i];
                var j = i;
                while j < text.len && text[j] == ' ' { j += 1; }
                if j < text.len && text[j] == '(' {
                    let k = FUNCTIONS.find_index() { it.word == word };
                    if k < 0 { say(wrong, "there is no function '", word, "'"); return wrong; }
                    if !hold(stack, Waiting { code: FUNCTIONS[k].code, takes: FUNCTIONS[k].takes }) { return "too many brackets"; }
                    i = j + 1;
                    continue;
                }
                match F(word) {
                    Unknown => { say(wrong, "'", word, "' is not known here"); return wrong; },
                    Input n => { if !emit(f, 4) || !emit(f, n.number) { return "the formula is too long"; } },
                    Known k => { if !constant(f, k.value) { return "the formula is too long"; } },
                }
            } else { say(wrong, "a value is missing before '", text[i..i + 1], "'"); return wrong; }
            depth += 1;
            if depth > 16 { return "the formula has too many parts"; }
            due = false;
            continue;
        }
        if c == ')' || c == ',' {
            while stack.len > 0 && stack[stack.len - 1].rank > 0 { if !finish(stack, f, depth) { return "the formula is too long"; } }
            if stack.len == 0 { return if c == ')' { "a ) without a (" } else { "a comma outside of brackets" }; }
            let top .= stack[stack.len - 1];
            top.given += 1;
            if c == ',' {
                if top.takes == 0 { return "a comma outside of a function"; }
                due = true;
            } else {
                if top.takes > 0 && top.given != top.takes {
                    let k = FUNCTIONS.find_index() { it.code == stack[stack.len - 1].code };
                    say(wrong, "'", FUNCTIONS[k].word, "' needs ", if top.takes == 1 { "1 value" } else if top.takes == 2 { "2 values" } else { "3 values" });
                    return wrong;
                }
                if top.takes > 0 { if !emit(f, top.code) { return "the formula is too long"; } depth -= top.takes - 1; }
                stack.pop();
            }
            i += 1;
            continue;
        }
        let two = if i + 1 < text.len { text[i..i + 2] } else { text[i..i + 1] };
        var o = Waiting { .. };
        if two == "<=" { o = Waiting { code: 11, rank: 1 }; i += 1; }
        else if two == ">=" { o = Waiting { code: 13, rank: 1 }; i += 1; }
        else if two == "==" { o = Waiting { code: 14, rank: 1 }; i += 1; }
        else if two == "!=" { o = Waiting { code: 15, rank: 1 }; i += 1; }
        else if c == '<' { o = Waiting { code: 10, rank: 1 }; }
        else if c == '>' { o = Waiting { code: 12, rank: 1 }; }
        else if c == '+' { o = Waiting { code: 5, rank: 2 }; }
        else if c == '-' { o = Waiting { code: 6, rank: 2 }; }
        else if c == '*' { o = Waiting { code: 7, rank: 3 }; }
        else if c == '/' { o = Waiting { code: 8, rank: 3 }; }
        else { say(wrong, "'", text[i..i + 1], "' is no operator"); return wrong; }
        while stack.len > 0 && stack[stack.len - 1].rank >= o.rank { if !finish(stack, f, depth) { return "the formula is too long"; } }
        if !hold(stack, o) { return "too many brackets"; }
        i += 1;
        due = true;
    }
    if due { return "the formula ends too early"; }
    while stack.len > 0 {
        if stack[stack.len - 1].rank == 0 { return "a ) is missing"; }
        if !finish(stack, f, depth) { return "the formula is too long"; }
    }
    return "";
}
fn hold(stack: Waiting[..24]&, w: Waiting) -> bool {
    if stack.len == stack.cap { return false; }
    stack.push(w);
    return true;
}
fn finish(stack: Waiting[..24]&, f: Formula&, depth: i64&) -> bool {              // the operator on top has both its values
    let o = stack.pop();
    if o.code != 9 { depth -= 1; }
    return emit(f, o.code);
}
fn emit(f: Formula&, b: u8) -> bool {
    if f.code.len == f.code.cap { return false; }
    f.code.push(b);
    return true;
}
fn constant(f: Formula&, v: f64) -> bool {
    if v >= -128.0 && v <= 127.0 && v == (v as! i64) { return emit(f, 1) && emit(f, (v as! i64) as! u8); }
    let short = v as f32;
    let small = short == v;
    if f.code.len + (if small { 5 } else { 9 }) > f.code.cap { return false; }
    f.code.push(if small { 2 } else { 3 });
    let bits = if small { binary::bits_of_f32(short) as u64 } else { binary::bits_of_f64(v) };
    for i in if small { 4 } else { 8 } { f.code.push((bits >> (i * 8)) as! u8); }
    return true;
}
