// native/mod/loader.goose (WS2): checks the code of all mods and makes one Goose program of it. What the compiler says about that program
// is put into plain sentences by explain.goose.
// What it promises to modders: docs/MODDING.md §5, §12, §18, §22. It runs inside agonc, so a mistake in here cannot end the game.
import std;
import os;
import words;
namespace loader;

enum Kind { Word, Number, Text, Mark }
struct Token { kind: Kind, at: i32, end: i32, line: i32 }         // as compiler.cpp writes them; the text is Job.text[at..end]
extern fn agonc_text(path: const u8[:], text: const u8[:]);       // a file of the program that agonc_compile then reads
extern fn agonc_tokens(text: const u8[:], tokens: Token[>..]&, problem: u8[>..]&) -> i32;      // 0, or the line of the mistake

enum Side { Both, World, Screen }                                 // a file that both use, world.goose, screen.goose
// What the game calls. The place in this list is the number that native/mod/mod.c and src/mods/bridge.goose use.
struct Event { name: u8[..12], side: Side, takes: u8[..8], answers: bool }
let EVENTS: Event[] = [
    Event { name: "on_start", side: Side.World, takes: "", answers: false },
    Event { name: "on_tick", side: Side.World, takes: "Tick", answers: false },
    Event { name: "on_action", side: Side.World, takes: "Action", answers: true },
    Event { name: "on_event", side: Side.World, takes: "Event", answers: false },
    Event { name: "on_part", side: Side.World, takes: "Part", answers: false },
    Event { name: "on_message", side: Side.World, takes: "Message", answers: false },
    Event { name: "on_stop", side: Side.World, takes: "", answers: false },
    Event { name: "on_open", side: Side.Screen, takes: "", answers: false },
    Event { name: "on_frame", side: Side.Screen, takes: "Frame", answers: false },
    Event { name: "on_ui", side: Side.Screen, takes: "Ui", answers: false },
    Event { name: "on_input", side: Side.Screen, takes: "Input", answers: true },
    Event { name: "on_tool", side: Side.Screen, takes: "Stroke", answers: false },
    Event { name: "on_camera", side: Side.Screen, takes: "Camera", answers: false },
    Event { name: "on_note", side: Side.Screen, takes: "Message", answers: false },
];
struct Name { word: u8[..24] }
let KEPT: Name[] = [Name { word: "State" }, Name { word: "Shared" }, Name { word: "Local" }];       // the memory of a mod
let MODULES: Name[] = [                                           // of the standard library: they only calculate
    Name { word: "std" }, Name { word: "math" }, Name { word: "vec" }, Name { word: "mat" }, Name { word: "quat" }, Name { word: "dictionary" },
    Name { word: "slot_pool" }, Name { word: "slice_pool" }, Name { word: "regex" }, Name { word: "base64" }, Name { word: "csv" }, Name { word: "agon" },
];
let SPACES: Name[] = [Name { word: "agon" }, Name { word: "ascii" }, Name { word: "regex" }, Name { word: "base64" }, Name { word: "csv" }];
let REFUSED: Name[] = [                                           // functions of the language that reach out of the mod
    Name { word: "exit" }, Name { word: "embed_file" }, Name { word: "embed_shader" }, Name { word: "thread_spawn" }, Name { word: "thread_spawn_contained" },
    Name { word: "thread_wait" }, Name { word: "hardware_threads" }, Name { word: "qput" }, Name { word: "qget" }, Name { word: "qpoll" }, Name { word: "qlimit" },
];
fn among(list: const Name[:], word: const u8[:]) -> i32 { for i in list.len { if list[i].word == word { return i as! i32; } } return -1; }

struct Mod { id: u8[..48] = "", space: u8[..64] = "", bad: bool = false, has: bool[3] = [false; 3] }
struct Span { at: i64 = 0, len: i64 = 0 }
struct File { mod: i32 = 0, name: u8[..96] = "", side: Side = Side.Both, text: Span = Span { .. }, tokens: Span = Span { .. } }
struct Need { mod: i32, short: u8[..48], of: i32 }                // of: the other mod's number; -1: it is on, but has no code
enum Is { Setting, Folder, Struct }
struct Known { mod: i32, is: Is, name: u8[..48] }                 // settings and opened folders from mod.json, structs from the code
struct Call { event: i32, mod: i32, with: u8[..240] }
struct List { mod: i32, of: u8[..48], folder: u8[..64] }
struct Api { name: u8[..24], side: Side, inner: bool }              // inner: a field or a case, only for "Did you mean"
root struct Job {
    mods: Mod[>..] = [], files: File[>..] = [], needs: Need[>..] = [], known: Known[>..] = [],
    text: u8[>..] = [], tokens: Token[>..] = [], roots: i32[>..] = [],                          // roots: tokens that get `root` in front
    calls: Call[>..] = [], lists: List[>..] = [], api: Api[>..] = [], sdk: u8[>..] = [],        // sdk: agon.goose
    owner: i32[>..] = [],                                         // the mod of each line of the root file
    said: u8[>..] = [],                                           // the messages: error or note, mod, file, line, sentence, with tabs between
}

fn word(j: const Job&, i: i64) -> const u8[:] { return if i >= 0 && i < j.tokens.len { j.text[j.tokens[i].at..j.tokens[i].end] } else { "" }; }
fn is_word(j: const Job&, i: i64) -> bool { return i >= 0 && i < j.tokens.len && j.tokens[i].kind == Kind.Word; }
fn quoted(j: const Job&, i: i64) -> const u8[:] {                 // what stands inside the quotes of a text
    let w = word(j, i);
    return if w.starts_with("\"\"\"") && w.len >= 6 { w[3..w.len - 3] } else { w[1..max(w.len - 1, 1)] };
}

// A sentence for people. In it ' stands for a double quote.
fn tell(j: Job&, kind: const u8[:], mod: i64, file: const u8[:], line: i64, sentence: const u8[:]) {
    if kind == "error" { j.mods[mod].bad = true; }
    var clean: u8[..400] = [];
    data::clear(clean, sentence);
    let whole = str(kind, "\t", mod, "\t", file, "\t", line, "\t", clean, "\n");
    if find(j.said, whole[..]) < 0 { j.said.append(whole); }
}
fn wrong<A, B, C, D, E>(j: Job&, f: i64, i: i64, a: A, b: B, c: C, d: D, e: E) {
    var t: u8[..400] = [];
    data::say(t, a, b, c, d, e);
    let file = j.files[f];
    tell(j, "error", file.mod, file.name, j.tokens[min(i, j.tokens.len - 1)].line, t);
}
fn wrong<A, B, C>(j: Job&, f: i64, i: i64, a: A, b: B, c: C) { wrong(j, f, i, a, b, c, "", ""); }

// ── reading the job ─────────────────────────────────────────────────────────────────────

// job.txt, one line each, written by src/mods/code.goose. All code lies in this one file: it is written once, and nothing can change meanwhile.
//   mod philipi.honey          what follows belongs to this mod; the first one is number 0
//   file world.goose 1234      a file of 1234 bytes; they follow in the next lines
//   setting pause              the settings of its mod.json
//   opens fish                 the folders it opens for other mods
//   needs jars someone.jars    the short name, and the mod it stands for
fn read(j: Job&, folder: const u8[:], sdk: const u8[:]) -> bool {
    api(j, sdk);
    var job: u8[>..] = [];
    let path = str(folder, "/job.txt");
    if !read_file(path[..], job) { return false; }
    var needs: Span[>..] = [];                                    // these lines wait until all mods have a number
    var by: i64[>..] = [];
    var at = 0;
    while at < job.len {
        var end = at;
        while end < job.len && job[end] != '\n' { end += 1; }
        let line = trim(job[at..end]);
        let what, rest, _ = split_once(line, ' ');
        let mod = j.mods.len - 1;
        if what == "mod" { var m = Mod { .. }; data::say(m.id, rest); j.mods.push(m); space(j, mod + 1); }
        else if mod < 0 {}
        else if what == "file" {
            let size = rfind(rest, " ");
            let n, ok = parse_int(rest[size + 1..]);
            let from = end + 1;
            if size < 0 || !ok || n < 0 || from + n > job.len { return false; }              // cut off
            load(j, mod, rest[..size], job[from..from + n]);
            end = from + n;                                       // the line end behind the file
        }
        else if what == "setting" { known(j, mod, Is.Setting, rest); }
        else if what == "opens" { known(j, mod, Is.Folder, rest); }
        else if what == "needs" { needs.push(Span { at: at, len: end - at }); by.push(mod); }
        at = end + 1;
    }
    for k in needs.len {
        let _, rest, _ = split_once(trim(job[needs[k].at..needs[k].at + needs[k].len]), ' ');
        let short, id, _ = split_once(rest, ' ');
        var n = Need { mod: by[k] as! i32, short: [], of: -1 };
        for c in short { if n.short.len < n.short.cap { n.short.push(if c == '-' { '_' } else { c }); } }
        for i in j.mods.len { if j.mods[i].id == id { n.of = i as! i32; } }
        j.needs.push(n);
    }
    return j.mods.len > 0;
}
fn known(j: Job&, mod: i64, is: Is, name: const u8[:]) { var k = Known { mod: mod as! i32, is: is, name: [] }; data::say(k.name, name); j.known.push(k); }
fn knows(j: const Job&, mod: i32, is: Is, name: const u8[:]) -> bool { for &k in j.known { if k.mod == mod && k.is == is && k.name == name { return true; } } return false; }

fn space(j: Job&, mod: i64) {                                     // philipi.hot-springs → m_philipi_hot_springs
    let m .= j.mods[mod];
    data::say(m.space, "m_");
    for c in m.id { if m.space.len < m.space.cap - 4 { m.space.push(if ascii::is_alnum(c) { c } else { '_' }); } }
    for i in mod { if j.mods[i].space == m.space { let n = str("_", mod); data::say(m.space, n); break; } }     // a.b-c and a-b.c
}
fn load(j: Job&, mod: i64, name: const u8[:], text: const u8[:]) {
    var f = File { mod: mod as! i32, side: if name == "world.goose" { Side.World } else if name == "screen.goose" { Side.Screen } else { Side.Both } };
    data::say(f.name, name);
    let at = j.text.len;
    j.text.append(text);
    let bom = j.text[at..].starts_with("\xEF\xBB\xBF");
    f.text = Span { at: if bom { at + 3 } else { at }, len: j.text.len - at - (if bom { 3 } else { 0 }) };
    var problem: u8[>..] = [];
    f.tokens = Span { at: j.tokens.len, len: 0 };
    let line = agonc_tokens(j.text[f.text.at..], j.tokens, problem);
    f.tokens.len = j.tokens.len - f.tokens.at;
    for i in f.tokens.at..j.tokens.len { j.tokens[i].at += f.text.at as! i32; j.tokens[i].end += f.text.at as! i32; }
    j.files.push(f);
    if line != 0 { var at_line: i64 = line; let t = plain(j, mod, name, at_line, problem); tell(j, "error", mod, name, at_line, t[..]); }
}
// The names of agon.goose, and which file may use them: its headings say it.
fn api(j: Job&, sdk: const u8[:]) {
    j.sdk.append(sdk);
    let changing = find(sdk, "(world.goose only)");
    let handlers = find(sdk, "// ── What handlers receive");
    let drawing = find(sdk, "(screen.goose only)");
    var tokens: Token[>..] = [];
    var none: u8[>..] = [];
    agonc_tokens(sdk, tokens, none);
    var depth = 0;
    for i in tokens.len - 1 {
        let t = tokens[i];
        let w = sdk[t.at..t.end];
        if t.kind == Kind.Mark { if w == "{" { depth += 1; } else if w == "}" { depth -= 1; } }
        if depth > 0 && t.kind == Kind.Word { var a = Api { name: [], side: Side.Both, inner: true }; data::say(a.name, w); j.api.push(a); }
        if depth != 0 || !(w == "fn" || w == "struct" || w == "enum" || w == "let") { continue; }
        let calls = w == "fn";                                    // types may be named everywhere
        var a = Api { name: [], side: if calls && t.at > changing && t.at < handlers { Side.World } else if calls && t.at > drawing { Side.Screen } else { Side.Both }, inner: false };
        data::say(a.name, sdk[tokens[i + 1].at..tokens[i + 1].end]);
        if !a.name.starts_with("mx_") { j.api.push(a); }
    }
}

// ── the check of the source ─────────────────────────────────────────────────────────────

fn check(j: Job&) {
    for f in j.files.len { check_file(j, f); }
    for f in j.files.len { top(j, f) { i => if word(j, i) == "struct" { a_struct(j, f, i); } }; }        // first, because handlers ask for them
    for f in j.files.len { top(j, f) { i => if word(j, i) == "fn" { a_function(j, f, i); } }; }
}
fn top<F>(j: Job&, f: i64) {                                      // F(token) for every word outside of all brackets
    var depth = 0;
    let all = j.files[f].tokens;
    for i in all.at..all.at + all.len {
        let kind = j.tokens[i].kind;
        if kind == Kind.Mark { depth += open(word(j, i)); }
        if kind == Kind.Word && depth == 0 { F(i); }
    }
}
fn open(mark: const u8[:]) -> i64 { return if mark == "(" || mark == "[" || mark == "{" { 1 } else if mark == ")" || mark == "]" || mark == "}" { -1 } else { 0 }; }

fn check_file(j: Job&, f: i64) {
    let file = j.files[f];
    for i in file.tokens.at..file.tokens.at + file.tokens.len {
        if !is_word(j, i) { continue; }
        let w = word(j, i);
        let before = if i > file.tokens.at { word(j, i - 1) } else { "" };
        let after = if i + 1 < file.tokens.at + file.tokens.len { word(j, i + 1) } else { "" };
        if w == "extern" || w == "export" || w == "thread_fn" || (w == "trusted" && after == "fn") {
            wrong(j, f, i, "a mod cannot use '", w, "': it could reach out of the game. Everything it can do is in mods/sdk/agon.goose");
        } else if w == "import" { check_import(j, f, i); }
        else if w == "namespace" { wrong(j, f, i, "leave out '", w, "': the game gives every mod its own"); }
        else if w.starts_with("mx_") && before != "." { wrong(j, f, i, "'", w, "' belongs to the engine. Use the function of agon without mx_"); }
        else if after == "::" && before != "." { check_space(j, f, i); }
        else if before == "::" && word(j, i - 2) == "agon" { check_agon(j, f, i); }
        else if (after == "(" || after == "<") && before != "." && before != "fn" && among(REFUSED[..], w) >= 0 {
            wrong(j, f, i, "a mod cannot use '", w, "': it could reach out of the game");
        }
    }
}
fn check_import(j: Job&, f: i64, i: i64) {
    let mod = j.files[f].mod;
    if word(j, i + 1) != "." {
        if word(j, i + 2) != ";" { wrong(j, f, i, "a mod can only import its own files, like import .helpers; and modules like math or vec", "", ""); }
        else if among(MODULES[..], word(j, i + 1)) < 0 { wrong(j, f, i, "a mod cannot import '", word(j, i + 1), "'. Own files are written with a dot: import .helpers;"); }
        return;
    }
    var path: u8[..96] = [];                                      // counts from the folder of the file that imports
    let slash = data::last_slash(j.files[f].name);
    data::say(path, j.files[f].name[..slash]);
    var k = i + 2;
    while k < j.tokens.len && word(j, k) != ";" { data::say(path, if word(j, k) == "." { "/" } else { word(j, k) }); k += 1; }
    data::say(path, ".goose");
    for &g in j.files { if g.mod == mod && g.name == path { return; } }
    wrong(j, f, i, "there is no file '", path, "' in this mod");
}
fn check_space(j: Job&, f: i64, i: i64) {
    let w = word(j, i);
    if among(SPACES[..], w) >= 0 { return; }
    for &n in j.needs {
        if n.mod != j.files[f].mod || n.short != w { continue; }
        if n.of < 0 { wrong(j, f, i, "the mod '", w, "' has no code that could be called"); }
        return;
    }
    if w.starts_with("m_") || w == "agon_unit" || w == "data" || w == "turn" { wrong(j, f, i, "'", w, "' belongs to the engine"); return; }
    var g = data::Guess { .. };
    data::consider(g, w, "agon");
    for &n in j.needs { if n.mod == j.files[f].mod { data::consider(g, w, n.short); } }
    wrong(j, f, i, "'", w, "' is not known here", data::hint(g), if g.word.len > 0 { "" } else { ". Another mod is called by its short name when mod.json lists it under 'needs'" });
}
fn check_agon(j: Job&, f: i64, i: i64) {
    let w = word(j, i);
    let side = j.files[f].side;
    for &a in j.api {
        if a.inner || a.name != w { continue; }
        if a.side == Side.World && side == Side.Screen {
            wrong(j, f, i, "agon::", w, " changes the world, and a screen cannot do that. Use agon::send('…') here and on_message in world.goose");
        }
        if a.side == Side.Screen && side == Side.World {
            wrong(j, f, i, "agon::", w, " belongs to a screen, and world.goose has none. Use agon::note(player, '…') here and on_note in screen.goose");
        }
        if w == "setting" && word(j, i + 1) == "(" && j.tokens[min(i + 2, j.tokens.len - 1)].kind == Kind.Text { check_setting(j, f, i + 2); }
        return;
    }
    var g = data::Guess { .. };
    for &a in j.api { if !a.inner { data::consider(g, w, a.name); } }
    wrong(j, f, i, "agon has no '", w, "'", data::hint(g), "");
}
fn check_setting(j: Job&, f: i64, i: i64) {
    let mod = j.files[f].mod;
    let w = quoted(j, i);
    if knows(j, mod, Is.Setting, w) { return; }
    var g = data::Guess { .. };
    var any = false;
    for &k in j.known { if k.mod == mod && k.is == Is.Setting { any = true; data::consider(g, w, k.name); } }
    wrong(j, f, i, "'", w, "' is not a setting", data::hint(g), if any { "" } else { ": mod.json has no 'settings'" });
}

// ── structs and handlers ────────────────────────────────────────────────────────────────

fn a_struct(j: Job&, f: i64, i: i64) {
    let file = j.files[f];
    let name = word(j, i + 1);
    let which = among(KEPT[..], name);
    known(j, file.mod, Is.Struct, name);
    if which < 0 { return; }
    if (which == 0 && file.side == Side.Screen) || (which == 2 && file.side == Side.World) {
        wrong(j, f, i, if which == 0 { "State is the memory of the world and belongs into world.goose. The memory of a screen is called Local" }
                       else { "Local is the memory of a screen and belongs into screen.goose. The memory of the world is called State" }, "", "");
        return;
    }
    j.mods[file.mod].has[which] = true;
    if word(j, i - 1) != "root" { j.roots.push(i as! i32); }      // so that it may hold lists
    // Every field needs a start value, because the game makes the first one.
    var depth = 0;
    var k = i + 2;
    let end = file.tokens.at + file.tokens.len;
    while k < end {
        let w = word(j, k);
        if w == "{" || w == "(" || w == "[" { depth += 1; }
        if w == "}" || w == ")" || w == "]" { depth -= 1; if depth <= 0 { return; } }
        if depth == 1 && is_word(j, k) && word(j, k + 1) == ":" {
            let field = k;
            var inner = 0;
            var starts = false;
            k += 2;
            while k < end {
                let v = word(j, k);
                if inner == 0 && (v == "," && !(is_word(j, k + 1) && word(j, k + 2) != ":") || v == "}") { break; }
                if v == "=" && inner == 0 { starts = true; }
                inner += open(v);
                k += 1;
            }
            if !starts { wrong(j, f, field, "'", word(j, field), "' in ", name, " needs a start value, for example = 0"); }
            continue;
        }
        k += 1;
    }
}

fn a_function(j: Job&, f: i64, i: i64) {
    let file = j.files[f];
    let name = word(j, i + 1);
    if name == "main" || name == "::" { wrong(j, f, i, "a mod has no main: the game calls on_start, on_tick and the others in docs/MODDING.md §12", "", ""); return; }
    if !name.starts_with("on_") { return; }
    var e = -1;
    var g = data::Guess { .. };
    for k in EVENTS.len { if EVENTS[k].name == name { e = k; } data::consider(g, name, EVENTS[k].name); }
    if e < 0 {
        if g.word.len > 0 { let t = str("the game never calls '", name, "'", data::hint(g)); tell(j, "note", file.mod, file.name, j.tokens[i].line, t[..]); }
        return;
    }
    let event = EVENTS[e];
    if event.side != file.side { wrong(j, f, i, name, if event.side == Side.World { " belongs into world.goose" } else { " belongs into screen.goose" }, ""); return; }
    var k = i + 2;
    if word(j, k) != "(" { wrong(j, f, i, name, " needs brackets with what it asks for, or empty ones: ()", ""); return; }
    k += 1;
    var call = Call { event: e as! i32, mod: file.mod, with: [] };
    let end = file.tokens.at + file.tokens.len;
    while k < end && word(j, k) != ")" {
        var to = k;
        var depth = 0;
        while to < end && !(depth == 0 && (word(j, to) == "," || word(j, to) == ")")) { depth += open(word(j, to)); to += 1; }
        argument(j, f, event, k, to, call.with);
        k = if word(j, to) == "," { to + 1 } else { to };
    }
    if event.answers && !(word(j, k + 1) == "->" && word(j, k + 2) == "bool") { wrong(j, f, i, name, " has to answer true or false. Write -> bool behind its brackets", ""); }
    j.calls.push(call);
}

// One parameter of a handler, the tokens k..to: `name: [const] Type`. Writes what the game passes for it.
fn argument(j: Job&, f: i64, event: Event, k: i64, to: i64, out: u8[..240]&) {
    let file = j.files[f];
    let screen = file.side == Side.Screen;
    if out.len > 0 { data::say(out, ", "); }
    var i = k + 2;
    let fixed = word(j, i) == "const";
    if fixed { i += 1; }
    let ours = word(j, i) == "agon" && word(j, i + 1) == "::";
    if ours { i += 2; }
    let sort = word(j, i);
    let mark = word(j, i + 1);
    if word(j, k + 1) != ":" || !is_word(j, i) { wrong(j, f, k, "write what ", event.name, " asks for as name: Type"); return; }
    if ours {
        if sort == event.takes { data::say(out, "v"); return; }
        if sort == "Tick" && !screen { data::say(out, "tick"); return; }
        if sort == "Frame" && screen { data::say(out, "frame"); return; }
        wrong(j, f, k, event.name, " cannot get agon::", sort, offers(j, event, screen), "");
        return;
    }
    let which = among(KEPT[..], sort);
    if which < 0 {
        let folder = data::snake(sort);
        if to - i != 4 || mark != "[" || !knows(j, file.mod, Is.Struct, sort) { wrong(j, f, k, event.name, " cannot get ", sort, offers(j, event, screen), ""); return; }
        if !knows(j, file.mod, Is.Folder, folder) { wrong(j, f, k, "for the list of ", sort, " mod.json has to open its folder: 'opens': ['", folder, "']"); return; }
        let n = str("list_", list(j, file.mod, sort), "[..]");
        data::say(out, n);
        return;
    }
    if screen && which == 0 { wrong(j, f, k, "a screen cannot see State, only the host has it. Put what it shows into Shared", "", ""); return; }
    if !screen && which == 2 { wrong(j, f, k, "Local is the memory of a screen. The world has State", "", ""); return; }
    if !j.mods[file.mod].has[which] { wrong(j, f, k, "there is no struct ", sort, " in this mod"); return; }
    if mark != "&" || to - i != 2 { wrong(j, f, k, "write ", sort, "& with an & behind it, so that it is the original and not a copy"); return; }
    if screen && which == 1 && !fixed { wrong(j, f, k, "a screen can read Shared, but not change it: write const Shared&", "", ""); return; }
    let n = str(if which == 0 { "state_" } else if which == 1 { "shared_" } else { "local_" }, file.mod);
    data::say(out, n);
}
fn offers(j: const Job&, event: Event, screen: bool) -> u8[..160] {
    var t: u8[..160] = [];
    data::say(t, ". It can ask for ");
    if event.takes.len > 0 { data::say(t, "agon::", event.takes, ", "); }
    data::say(t, if screen { "Local&, const Shared&" } else { "State&, Shared&" }, if screen && event.takes != "Frame" { ", agon::Frame" } else if !screen && event.takes != "Tick" { ", agon::Tick" } else { "" }, " and lists of opened folders");
    return t;
}
fn list(j: Job&, mod: i32, sort: const u8[:]) -> i64 {
    for i in j.lists.len { if j.lists[i].mod == mod && j.lists[i].of == sort { return i; } }
    var l = List { mod: mod, of: [], folder: data::snake(sort) };
    data::say(l.of, sort);
    j.lists.push(l);
    return j.lists.len - 1;
}

// ── the program ─────────────────────────────────────────────────────────────────────────

// A mod that needs a broken one is taken out as well.
fn spread(j: Job&) {
    var again = true;
    while again {
        again = false;
        for n in j.needs {
            if n.of < 0 || !j.mods[n.of].bad || j.mods[n.mod].bad { continue; }
            let t = str("it needs ", j.mods[n.of].id, ", which has a mistake");
            tell(j, "error", n.mod, "mod.json", 0, t[..]);
            again = true;
        }
    }
}
fn healthy(j: const Job&) -> i64 { var n = 0; for &m in j.mods { if !m.bad { n += 1; } } return n; }

// Gives every file its first line. It stands on the author's own first line, so that all line numbers stay right.
fn put_files(j: const Job&) {
    for f in j.files.len {
        let file .= j.files[f];
        let mod .= j.mods[file.mod];
        if mod.bad { continue; }
        var t: u8[>..] = [];
        format(t, "import agon; import turn; namespace ", mod.space, "; ");
        for &n in j.needs {
            if n.mod == file.mod && n.of >= 0 && n.short != "agon" && has_code(j, n.of) { format(t, "namespace ", n.short, " = ", j.mods[n.of].space, "; "); }
        }
        format(t, "let agon_turn_", f, " = turn::set(", file.mod, "); ");        // whose start values are calculated now
        var at = file.text.at;
        for r in j.roots {
            let s = j.tokens[r].at as i64;
            if s < file.text.at || s >= file.text.at + file.text.len { continue; }
            t.append(j.text[at..s]);
            t.append("root ");
            at = s;
        }
        t.append(j.text[at..file.text.at + file.text.len]);
        let path = str("m", file.mod, "/", file.name);
        agonc_text(path[..], t[..]);
    }
}
fn has_code(j: const Job&, mod: i32) -> bool { for &f in j.files { if f.mod == mod { return true; } } return false; }

fn line(j: Job&, out: u8[>..]&, mod: i64, text: const u8[:]) { out.append(text); out.push('\n'); j.owner.push(mod as! i32); }
// The root file: the memory of all mods, and one function per handler.
fn put_root(j: Job&) {
    var t: u8[>..] = [];
    j.owner = [];
    line(j, t, -1, "import agon; import turn; import fields; namespace agon_unit; var tick: agon::Tick; var frame: agon::Frame; var kept: u8[>..] = [];");
    for f in j.files.len {
        let file = j.files[f];
        if j.mods[file.mod].bad || file.side == Side.Both { continue; }
        let s = str("import m", file.mod, ".", file.name[..file.name.len - 6], ";");
        line(j, t, file.mod, s[..]);
    }
    for m in j.mods.len {
        if j.mods[m].bad { continue; }
        for w in 3 {                                              // turn: a mistake in these start values is told of this mod, not of the last one
            if !j.mods[m].has[w] { continue; }
            let s = str("let turn_", KEPT_AS[w].word, m, " = turn::set(", m, "); var ", KEPT_AS[w].word, m, " = ", j.mods[m].space, "::", KEPT[w].word, " { .. }; var sent_", KEPT_AS[w].word, m, ": u8[>..] = [];");
            line(j, t, m, s[..]);
        }
    }
    for i in j.lists.len {
        let l = j.lists[i];
        if j.mods[l.mod].bad { continue; }
        let s = str("var list_", i, ": ", j.mods[l.mod].space, "::", l.of, "[>..] = [];");
        line(j, t, l.mod, s[..]);
    }
    for i in j.calls.len {
        let c = j.calls[i];
        if j.mods[c.mod].bad { continue; }
        let event = EVENTS[c.event];
        let takes: const u8[:] = if event.takes.len > 0 { event.takes[..] } else if event.side == Side.Screen { "Frame" } else { "Tick" };
        let back = if event.answers { "return " } else { "" };
        let s = str("export 'agon_on_", i, "' fn on_", i, "(v: agon::", takes, "&) -> bool { ", back, j.mods[c.mod].space, "::", event.name, "(", c.with, "); ", if event.answers { "}" } else { "return false; }" });
        exported(j, t, c.mod, s[..]);
    }
    exported(j, t, -1, "export 'agon_on_tick' fn set_tick(v: agon::Tick&) -> bool { tick = v; return false; }");
    exported(j, t, -1, "export 'agon_on_frame' fn set_frame(v: agon::Frame&) -> bool { frame = v; return false; }");
    put_memory(j, t);
    agonc_text("unit.goose", t[..]);
    agonc_text("turn.goose", "namespace turn; extern fn agon_turn(mod: i32) -> i32; fn set(mod: i32) -> i32 { return agon_turn(mod); }");
}
let KEPT_AS: Name[] = [Name { word: "state_" }, Name { word: "shared_" }, Name { word: "local_" }];
fn exported(j: Job&, t: u8[>..]&, mod: i64, text: const u8[:]) { var s: u8[>..] = []; data::clear_all(s, text); line(j, t, mod, s[..]); }

// What the engine does with the memory of the mods, see native/mod/mod.c. what: 0 State, 1 Shared, 2 Local; for shape and rows: the list.
fn put_memory(j: Job&, t: u8[>..]&) {
    line(j, t, -1, "fn write_kept(what: i32, mod: i32) { kept = [];");
    each_kept(j) { m, w => let s = str("    if what == ", w, " && mod == ", m, " { data::keep(", KEPT_AS[w].word, m, ", kept); }"); line(j, t, m, s[..]); };
    line(j, t, -1, "}");
    exported(j, t, -1, "export 'agon_keep' fn keep(what: i32, mod: i32) -> const u8[:] { write_kept(what, mod); return kept[..]; }");
    // The same, but nothing when it is what was given last time.
    exported(j, t, -1, "export 'agon_news' fn news(what: i32, mod: i32) -> const u8[:] { write_kept(what, mod);");
    each_kept(j) { m, w => let s = str("    if what == ", w, " && mod == ", m, " { if kept[..] == sent_", KEPT_AS[w].word, m, "[..] { kept = []; } else { sent_", KEPT_AS[w].word, m, " = []; sent_", KEPT_AS[w].word, m, ".append(kept); } }"); line(j, t, m, s[..]); };
    line(j, t, -1, "    return kept[..]; }");
    // The start values again, and what they are.
    line(j, t, -1, "fn start_again<T>(v: T&, new: const T&) { kept = []; data::keep(new, kept); var at: i64 = 0; data::next_chunk(kept, at); data::next_chunk(kept, at); data::restore(v, kept[at..]); }");
    exported(j, t, -1, "export 'agon_fresh' fn fresh(what: i32, mod: i32) -> const u8[:] { kept = [];");
    each_kept(j) { m, w => let s = str("    if what == ", w, " && mod == ", m, " { let new = ", j.mods[m].space, "::", KEPT[w].word, " { .. }; start_again(", KEPT_AS[w].word, m, ", new); }"); line(j, t, m, s[..]); };
    line(j, t, -1, "    return kept[..]; }");
    exported(j, t, -1, "export 'agon_restore' fn restore(what: i32, mod: i32, from: const u8[:]) {");
    each_kept(j) { m, w => let s = str("    if what == ", w, " && mod == ", m, " { data::restore(", KEPT_AS[w].word, m, ", from); }"); line(j, t, m, s[..]); };
    line(j, t, -1, "}");
    // The lists of opened folders: what one row looks like, and the rows.
    exported(j, t, -1, "export 'agon_shape' fn shape(list: i32, mod: i32) -> const u8[:] { kept = [];");
    each_list(j) { i, l => let s = str("    if list == ", i, " { row_shape(list_", i, "); }"); line(j, t, l.mod, s[..]); };
    line(j, t, -1, "    return kept[..]; }");
    line(j, t, -1, "fn row_shape<T>(rows: const T[>..]&) { let new: T[1] = [default<T>()]; var form: u8[>..] = []; var fresh: u8[>..] = []; var w = data::Shape { form: form, fresh: fresh }; data::shape(new[0], new[0], data::one, w); data::chunk(kept, form); data::chunk(kept, fresh); data::chunk(kept, bytes_of(new)); }");
    exported(j, t, -1, "export 'agon_rows' fn rows(list: i32, mod: i32, from: const u8[:]) {");
    each_list(j) { i, l => let s = str("    if list == ", i, " { list_", i, " = []; data::unraw(from, list_", i, "); }"); line(j, t, l.mod, s[..]); };
    line(j, t, -1, "}");
}
fn each_kept<F>(j: Job&) { for m in j.mods.len { if !j.mods[m].bad { for w in 3 { if j.mods[m].has[w] { F(m, w); } } } } }
fn each_list<F>(j: Job&) { for i in j.lists.len { let l = j.lists[i]; if !j.mods[l.mod].bad { F(i, l); } } }

// C behind the program: the table of its handlers, what it keeps, and how libagonmod brings it back after a fault.
fn put_tail(j: const Job&, out: u8[>..]&) {
    out.append("\n#undef for\nvoid gs_jit_cleanup(void) { gs_aligned_free(gs_stks); gs_stks = NULL; gs_nstks = 0; }\n");
    out.append("static gs_stack *agon_marks;\nvoid agon_mark(void) { if (!agon_marks) agon_marks = malloc(sizeof(gs_stack) * gs_nstks); memcpy(agon_marks, gs_stks, sizeof(gs_stack) * gs_nstks); }\n");
    out.append("void agon_rest(void) { if (agon_marks) memcpy(gs_stks, agon_marks, sizeof(gs_stack) * gs_nstks); gs_entry_state = 1; }\nvoid agon_forget(void) { free(agon_marks); agon_marks = NULL; }\n");
    out.append("const struct { int32_t event, mod; void *run; } agon_handlers[] = {\n");
    for i in j.calls.len { if !j.mods[j.calls[i].mod].bad { format(out, "    { ", j.calls[i].event, ", ", j.calls[i].mod, ", agon_on_", i, " },\n"); } }
    format(out, "    { ", EVENTS.len, ", -1, agon_on_tick }, { ", EVENTS.len + 1, ", -1, agon_on_frame }, { -1, -1, NULL }\n};\nconst char agon_about[] =\n");
    for m in j.mods.len {
        if j.mods[m].bad { continue; }
        format(out, "    \"mod ", m, " ", j.mods[m].id, "\\n\"\n");
        for w in 3 { if j.mods[m].has[w] { format(out, "    \"keeps ", m, " ", w, "\\n\"\n"); } }
    }
    for &c in j.calls { if !j.mods[c.mod].bad { format(out, "    \"calls ", c.mod, " ", c.event, "\\n\"\n"); } }
    for i in j.lists.len { if !j.mods[j.lists[i].mod].bad { format(out, "    \"list ", i, " ", j.lists[i].mod, " ", j.lists[i].folder, "\\n\"\n"); } }
    out.append("    \"\";\n");
}
