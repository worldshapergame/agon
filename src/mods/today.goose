// src/mods/today.goose (WS2): what of a mod does nothing in this version of the game, because the part of Agon that would use it is not there yet.
// The page Mods says it before a mod is turned on, so nobody waits for something that cannot come. Most of it is found while the game runs: a folder
// that no package reads does nothing. The two lists below are compared with the code by scripts/check_moddable.py (--write makes them new).
import std;
import core;
import data;
import host;
import .library;
import .code;
namespace mods;

let HOOKS_CALLED = "sky";                                            // the hooks that a shader of the engine includes, from shaders/
let CALLS_EMPTY = "light line ring";                              // functions of the contract whose other side has no code yet, from ui and render

let POURED_IS_DRAWN = false;                                      // the renderer has a shader that looks at loose matter

struct Need { call: u8[..16], tag: u8[..16] }
let NEEDS: Need[] = [                                             // calls that need materials or parts, whatever else the code does
    Need { call: "pour", tag: "materials" }, Need { call: "take", tag: "materials" }, Need { call: "turn", tag: "materials" }, Need { call: "heat", tag: "materials" },
    Need { call: "charge", tag: "materials" }, Need { call: "push", tag: "materials" }, Need { call: "build", tag: "materials" }, Need { call: "material", tag: "materials" },
    Need { call: "place", tag: "parts" }, Need { call: "wire", tag: "parts" }, Need { call: "volts", tag: "parts" }, Need { call: "set_volts", tag: "parts" },
    Need { call: "knob", tag: "parts" }, Need { call: "set_knob", tag: "parts" }, Need { call: "each_part", tag: "parts" }, Need { call: "start", tag: "parts" },
    Need { call: "put", tag: "pieces" },
];

fn world_is_drawn() -> bool { return data::read_items("light") == "*"; }         // the renderer asks for all of light/ as soon as there is one
// What a player can see of the work of mods, for the top of the list. Each part of it was looked at in the game (docs/status/ws2.md, "Mods that can be seen").
fn seen_today(all: Reach&) -> u8[>..] {
    if !world_is_drawn() { return str(t(all, "not_drawn", "Agon does not show the world yet. What mods change in it cannot be seen.")); }
    let seen = t(all, "drawn", "Mods can change what you see: the land and its colours, things they build, the light and the sky.");
    if POURED_IS_DRAWN { return str(seen); }
    return str(seen, " ", t(all, "poured_unseen", "What they pour cannot be seen yet."));
}

// "materials, shaders/finish.glsl": all of it that does nothing yet, for a sentence. whole: nothing else is in the mod.
fn idle_today(all: Reach&, at: i64) -> u8[>..], bool {
    var out: u8[>..] = [];
    var works = false;
    let m .= installed[at];
    for &c in CONTENT {
        if c.tag == "code" || c.tag == "shaders" || c.tag == "patches" || !tagged(m, str("has:", c.tag)) { continue; }
        let read = data::read_items(c.name);
        if read == "*" { works = true; continue; }
        let name = t(all, str("brings_", c.tag), c.tag);
        if read.len > 0 { add_word(out, with(t(all, "only_these", "{1} (all but {2})"), name, read)); } else { add_word(out, name); }
    }
    if m.patches { add_word(out, t(all, "brings_patches", "patches")); }
    if m.shaders {
        var files: Path[>..] = [];
        files_of(m.dir, files);
        for &f in files {
            if !f.name.starts_with("shaders/") || !f.name.ends_with(".glsl") { continue; }
            if has_word(HOOKS_CALLED, f.name[8..f.name.len - 5]) { works = true; } else { add_word(out, f.name); }
        }
    }
    if m.code {
        works = true;                                             // it runs, whatever it calls
        for tag in ["materials", "parts", "pieces"] {
            let folder = if tag == "materials" { "matter" } else if tag == "parts" { "parts" } else { "builds" };
            if m.uses & use_bit(tag) != 0 && data::read_items(folder).len == 0 && !tagged(m, str("has:", tag)) { add_word(out, t(all, str("brings_", tag), tag)); }
        }
        if m.uses & use_bit("marks") != 0 { add_word(out, t(all, "marks", "lines, rings and lamps in the world")); }
    }
    return out, !works;
}
fn add_word(out: u8[>..]&, word: const u8[:]) { if out.len > 0 { out.append(", "); } out.append(word); }
fn use_bit(tag: const u8[:]) -> u8 { return if tag == "materials" { 1 } else if tag == "parts" { 2 } else if tag == "pieces" { 4 } else { 8 }; }

// What its code calls, looked up once for each reading of the folder. It is a search for words: a call inside a remark counts too.
fn look_at_code(at: i64) {
    if !installed[at].code || installed[at].uses != 0 { return; }
    var files: CodeFile[>..] = [];
    var text: u8[>..] = [];
    code_files(installed[at], files);
    for &f in files { host::storage_read(str(installed[at].dir, "/", f.name), text); }
    var uses: u8 = 128;                                           // looked at
    for &n in NEEDS { if find(text, str("agon::", n.call, "(")) >= 0 { uses |= use_bit(n.tag); } }
    if find(text, "fn on_part(") >= 0 { uses |= use_bit("parts"); }
    each_word(CALLS_EMPTY) { w => if find(text, str("agon::", w, "(")) >= 0 { uses |= use_bit("marks"); } };
    installed[at].uses = uses;
}

// One sentence for the page; nothing: all of the mod can work.
fn today_sentence(all: Reach&, at: i64) -> u8[>..] {
    look_at_code(at);
    let what, whole = idle_today(all, at);
    if what.len == 0 { return str(); }
    if whole { return with(t(all, "idle_whole", "Does nothing yet: {1}"), what); }
    return with(t(all, "idle_part", "A part does nothing yet: {1}"), what);
}
