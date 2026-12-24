// native/mod/explain.goose (WS2): sentences for people of what the compiler says about a mod. It belongs to loader.goose.
import std;
import words;
import loader;
namespace loader;

struct Found { mod: i64, file: u8[..96], line: i64, text: const u8[:] }
// Lines of compiler.cpp: kind, file, line, message, then more places the mistake was reached through, each with file, line and text.
// The first place inside a mod is the one a modder can change. False: a mistake that belongs to no mod.
fn explain(j: Job&, problems: const u8[:]) -> bool {
    var all: Found[>..] = [];
    var ours = true;
    let lines = split(problems, '\n');
    for text in lines {
        let part = split(text, '\t');
        if part.len < 4 || part[0] != "error" { continue; }
        var f = Found { mod: -1, file: "", line: 0, text: part[3] };
        var i = 1;
        while i + 2 < part.len && f.mod < 0 {
            let mod, file = place(part[i]);
            if mod >= 0 { f.mod = mod; data::say(f.file, file); f.line = number(part[i + 1]); }
            else if part[i] == "unit.goose" {
                let n = number(part[i + 1]) - 1;
                if n >= 0 && n < j.owner.len && j.owner[n] >= 0 { f.mod = j.owner[n]; data::say(f.file, "world.goose"); }
            }
            i += 3;
        }
        if f.mod < 0 { ours = false; format(j.said, "error\t-1\t", part[1], "\t", part[2], "\t", part[3], "\n"); }
        all.push(f);
    }
    // When a mod is broken, the compiler also stumbles where others use it. Those hear about it from spread().
    var struck: bool[>..] = [];
    for &m in j.mods { struck.push(false); }
    for f in all { if f.mod >= 0 { struck[f.mod] = true; } }
    var told = 0;
    for all_of_them in 2 {                                        // the second round only when all of them wait for each other
        for f in all {
            if f.mod < 0 || (all_of_them == 0 && waits(j, f.mod, struck[..])) { continue; }
            var line = f.line;
            let t = plain(j, f.mod, f.file, line, f.text);
            tell(j, "error", f.mod, f.file, line, t[..]);
            told += 1;
        }
        if told > 0 { break; }
    }
    return ours && told > 0;                                      // each round of agonc has to leave out at least one more mod
}
fn waits(j: const Job&, mod: i64, struck: const bool[:]) -> bool {         // it needs a mod that is broken, or one that needs such a mod
    var reached: bool[>..] = [];
    for &m in j.mods { reached.push(false); }
    reached[mod] = true;
    for _ in j.mods.len {
        for n in j.needs { if n.of >= 0 && reached[n.mod] && n.of != mod { if struck[n.of] { return true; } reached[n.of] = true; } }
    }
    return false;
}
fn place(path: const u8[:]) -> i64, const u8[:] {                 // m3/world.goose
    let folder, file, ok = split_once(path, '/');
    if !ok || folder.len < 2 || folder[0] != 'm' || !ascii::is_digit(folder[1]) { return -1, file; }
    return number(folder[1..]), file;
}
fn number(text: const u8[:]) -> i64 { let n, ok = parse_int(text); return if ok { n } else { -1 }; }

// ── its sentences in plain words ────────────────────────────────────────────────────────

// A sentence of the compiler with * for the parts that differ, and what to say instead: 1, 2, 3 after $ are those parts, # is a hint with a
// name that looks similar, @ how the function of agon has to be called. The first one that fits counts; all others stay as they are.
struct Plain { says: u8[..80], means: u8[..140] }
let PLAIN: Plain[] = [
    Plain { says: "unknown identifier: *", means: "'$1' is not known here#" },
    Plain { says: "unknown function: *", means: "there is no function '$1'#" },
    Plain { says: "unknown type: *", means: "there is no type '$1'#" },
    Plain { says: "struct * has no field *", means: "$1 has no '$2'#" },
    Plain { says: "enum * has no variant named *", means: "$1 has no '$2'#" },
    Plain { says: "cannot assign to let * (*", means: "'$1' was made with let, so it stays as it is. Make it with var to change it" },
    Plain { says: "expected a value of type *, got * (narrowing*", means: "here belongs $1, and this is $2, which may not fit. If you are sure that it does, write as! and the type behind it" },
    Plain { says: "expected a value of type *, got *", means: "here belongs $1, and this is $2" },
    Plain { says: "condition must be bool or an optional, got *", means: "here belongs something that is true or false, like x > 0, and this is $1" },
    Plain { says: "function * can fall off the end*", means: "'$1' has to give something back on every way through it: a return is missing" },
    Plain { says: "no matching overload for call to agon::log*too many arguments*", means: "log takes one or two values. print( ) takes as many as you like and writes to the same place" },
    Plain { says: "no matching overload for call to agon::tell*too many arguments*", means: "tell takes at most three values behind the player. Put more of them together first: str(a, b, c, d)" },
    Plain { says: "no matching overload for call to *label*too many arguments*", means: "label takes at most three values. Put more of them together first: str(a, b, c, d)" },
    Plain { says: "no matching overload for call to * candidate * at *: argument *: *", means: "'$1' cannot be called like this: number $4 in its brackets does not fit, $5@" },
    Plain { says: "no matching overload for call to * candidate * at *: *", means: "'$1' cannot be called like this: $4@" },
    Plain { says: "unterminated string literal", means: "the ' at the end of the text is missing" },
    Plain { says: "expected closing * of character literal", means: "a text stands between two '" },
    Plain { says: "expected `{` in * body, found `=`", means: "to compare two things write ==, a single = gives a value" },
    Plain { says: "expected * in *, found *", means: "$1 is missing here, before $3" },
];
struct Other { word: u8[..12], here: u8[..12] }
let OTHERS: Other[] = [                                           // words of other languages
    Other { word: "and", here: "&&" }, Other { word: "or", here: "||" }, Other { word: "not", here: "!" }, Other { word: "elif", here: "else if" },
    Other { word: "float", here: "f32" }, Other { word: "double", here: "f64" }, Other { word: "int", here: "i32" }, Other { word: "string", here: "u8[..24]" },
    Other { word: "def", here: "fn" }, Other { word: "function", here: "fn" }, Other { word: "func", here: "fn" }, Other { word: "println", here: "print" },
    Other { word: "None", here: "null" }, Other { word: "True", here: "true" }, Other { word: "False", here: "false" },
];

// line: where the compiler noticed it; may become the line where it has to be changed.
fn plain(j: const Job&, mod: i64, file: const u8[:], line: i64&, text: const u8[:]) -> u8[..300] {
    var t: u8[..300] = [];
    var said: u8[>..] = [];                                       // without the names that only the loader knows
    let space .= j.mods[mod].space;
    var i = 0;
    while i < text.len {
        let rest = text[i..];
        if rest.starts_with(space[..]) && rest[space.len..].starts_with("::") { i += space.len + 2; continue; }
        if rest.starts_with("agon_unit::") { i += 11; continue; }
        if rest.starts_with("::<") { break; }                     // of a list of all possible calls the first one is enough
        said.push(if text[i] == '\'' { '`' } else { text[i] });
        i += 1;
    }
    let from, end = tokens_of(j, mod, file);
    var first = from;                                             // the first word of the line
    while first < end && j.tokens[first].line < line { first += 1; }
    if (said[..].starts_with("expected `;`") || said[..].starts_with("`;` expected")) && first > from && first < end && ends_with_mark(said[..], word(j, first)) {
        line = j.tokens[first - 1].line;
        data::say(t, "a ; is missing at the end of this line");
        return t;
    }
    if find(said[..], "end of file") >= 0 {
        let i = never_closed(j, from, end);
        if i >= 0 { line = j.tokens[i].line; let s = str("this ", word(j, i), " is never closed"); data::say(t, s); return t; }
    }
    for i in first..end {
        if j.tokens[i].line > line { break; }
        for &o in OTHERS { if j.tokens[i].kind == Kind.Word && word(j, i) == o.word { let s = str("'", o.word, "' is written ", o.here, " here"); data::say(t, s); return t; } }
    }
    for &p in PLAIN {
        var parts: Span[..6] = [];
        if !fits(said[..], p.says, parts) { continue; }
        var i = 0;
        while i < p.means.len {
            let c = p.means[i];
            if c == '$' { i += 1; let s = parts[p.means[i] - '1']; let k = sort(said[s.at..s.at + s.len]); data::say(t, k); }
            else if c == '#' { let h = similar(j, mod, said[parts[parts.len - 1].at..]); data::say(t, h); }
            else if c == '@' { data::say(t, written(j, said[parts[2].at..parts[2].at + parts[2].len])); }
            else { data::say(t, p.means[i..i + 1]); }
            i += 1;
        }
        return t;
    }
    data::say(t, said);
    return t;
}
fn tokens_of(j: const Job&, mod: i64, file: const u8[:]) -> i64, i64 {
    for &f in j.files { if f.mod == mod && f.name == file { return f.tokens.at, f.tokens.at + f.tokens.len; } }
    return 0, 0;
}
fn ends_with_mark(said: const u8[:], word: const u8[:]) -> bool { let m = str("found `", word, "`"); return said.ends_with(m[..]); }
fn never_closed(j: const Job&, from: i64, end: i64) -> i64 {      // the last bracket that is still open at the end of the file
    var open_ones: i64[>..] = [];
    for i in from..end {
        if j.tokens[i].kind != Kind.Mark { continue; }
        let o = open(word(j, i));
        if o > 0 { open_ones.push(i); } else if o < 0 && open_ones.len > 0 { open_ones.pop(); }
    }
    return if open_ones.len > 0 { open_ones[open_ones.len - 1] } else { -1 };
}
fn fits(text: const u8[:], pattern: const u8[:], parts: Span[..6]&) -> bool {
    var at = 0;
    let pieces = split(pattern, '*');
    for i in pieces.len {
        let p = pieces[i];
        if i == 0 { if !text.starts_with(p) { return false; } at = p.len; continue; }
        let found = if i == pieces.len - 1 && p.len == 0 { text.len - at } else { find(text[at..], p) };
        if found < 0 { return false; }
        parts.push(Span { at: at, len: found });
        at += found + p.len;
    }
    return at == text.len || (pieces.len > 1 && pieces[pieces.len - 1].len == 0);
}
fn sort(type_name: const u8[:]) -> u8[..100] {                    // what a type is for people; anything else stays
    var t: u8[..100] = [];
    let w = if type_name.starts_with("const ") { type_name[6..] } else { type_name };
    let whole = w.len >= 2 && w.len <= 3 && (w[0] == 'i' || w[0] == 'u') && ascii::is_digit(w[1]);
    if w.starts_with("u8[") && (w.len < 9 || w == "u8[:]") { data::say(t, "text"); }
    else if whole { let s = str("a whole number (", w, ")"); data::say(t, s); }
    else if w == "f32" || w == "f64" { let s = str("a number with a point (", w, ")"); data::say(t, s); }
    else if w == "bool" { data::say(t, "true or false"); }
    else { data::say(t, trim(type_name)); }
    return t;
}
fn written(j: const Job&, place: const u8[:]) -> u8[..180] {      // agon.goose:113
    var t: u8[..180] = [];
    let file, n, ok = split_once(place, ':');
    if !ok || file != "agon.goose" { return t; }
    let lines = split(j.sdk[..], '\n');
    let line = number(n) - 1;
    if line < 0 || line >= lines.len || !lines[line].starts_with("fn ") { return t; }
    let gives = find(lines[line], ") ->");
    let end = if gives >= 0 { gives } else { find(lines[line], ") {") };
    data::say(t, ". It is written agon::", lines[line][3..max(end + 1, 3)]);
    return t;
}
fn similar(j: const Job&, mod: i64, name: const u8[:]) -> u8[..80] {       // among the words of this mod and those of agon
    var g = data::Guess { .. };
    let wanted = trim(name);
    for &f in j.files { if f.mod == mod { for i in f.tokens.at..f.tokens.at + f.tokens.len { if j.tokens[i].kind == Kind.Word && word(j, i) != wanted { data::consider(g, wanted, word(j, i)); } } } }
    for &a in j.api { data::consider(g, wanted, a.name); }
    return data::hint(g);
}
