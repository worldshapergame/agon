// src/mods/code.goose (WS2): the life of the code of mods: one job for agonc with the code of all running mods, its result from the cache or
// fresh, the unit for libagonmod, sentences about mistakes, mods that were stopped. For players: docs/MODDING.md §7, §21, §22.
// Plan: docs/plans/ws2-manager-packs-and-bridge.md §2.4. The other side: native/mod/agonc.goose and mod.c.
import std;
import core;
import host;
import data;
import .library;
import .order;
import .packs;
import .hooks;
namespace mods;

let FORM: i64 = 2;                                                // grows when job.txt or unit.c get another form
struct Said { id: u8[..48] = "", file: u8[..64] = "", line: i32 = 0, error: bool = true, text: u8[..200] = "" }
struct Fault { id: u8[..48] = "", file: u8[..64] = "", line: i32 = 0, text: u8[..200] = "", code: u8[..64] = "" }     // code: hash of its files at that time
var said: Said[>..] = [];                                         // about the newest code: mistakes and notes
var faults: Fault[>..] = [];                                      // stopped while running; out until their code changes or the player turns them on again

enum Work { Nothing, Writing, Compiling, Made }
var work = Work.Nothing;          var work_id: i32 = 0;           var work_since: f64 = 0.0;
var job: u8[>..] = [];                                            // of the set that should run, with all its code
var wanted_key: u8[..64] = "";                                    // hash of this job; "": no mod has code
var answered_key: u8[..64] = "";                                  // the last wanted_key that is dealt with
var work_key: u8[..64] = "";      var work_for: u8[..64] = "";    // the folder agonc works in, and the wanted_key it is for
var second_round = false;                                         // with the last good text of mods that have mistakes now
var heard: u8[>..] = [];                                          // what agonc said about work_key, with ids of mods
var unit: u8[>..] = [];           var unit_key: u8[..64] = "";    // what libagonmod got last, and its folder
var unit_ready = false;           var unit_none = false;          var broken_key: u8[..64] = "";
var runner_there = false;         var on_its_way = false;         // mod.c asks for units at all (a build without it never does); it has one that does not run yet

// ── the job ─────────────────────────────────────────────────────────────────────────────

struct CodeFile { name: u8[..160] = "" }
fn code_files(m: const Installed&, out: CodeFile[>..]&) {         // its .goose files, without those that replace parts of the engine
    var all: Path[>..] = [];
    files_of(m.dir, all);
    out.clear();
    for &f in all { if f.name.ends_with(".goose") && !f.name.starts_with("patch/") { out.push(CodeFile { name: f.name }); } }
}
fn code_hash(m: const Installed&) -> u8[..64] {
    var files: CodeFile[>..] = [];
    var all: u8[>..] = [];
    code_files(m, files);
    for &f in files { all.append(f.name); all.push(0); host::storage_read(str(m.dir, "/", f.name), all); all.push(0); }
    return hex(core::hash_of(all));
}
// Called when another set should run, or its code changed. The unit that runs goes on until the new one is ready.
fn want_code() {
    forgive_changed();
    job.clear();
    for &r in running {
        let m .= installed[r.at];
        if m.code && fault_of(m.id) < 0 { put_section(m, job); }
    }
    wanted_key = if job.len > 0 { key_of(job) } else { "" };
}
fn put_section(m: const Installed&, out: u8[>..]&) {              // the form is told in native/mod/loader.goose, read()
    format(out, "mod ", m.id, "\n");
    var files: CodeFile[>..] = [];
    code_files(m, files);
    for &f in files {
        var text: u8[>..] = [];
        host::storage_read(str(m.dir, "/", f.name), text);
        format(out, "file ", f.name, " ", text.len, "\n");
        out.append(text);
        out.push('\n');
    }
    data::each(paper(), paper_of(m, "settings")) { n => format(out, "setting ", data::key_of(paper(), n), "\n"); };
    data::each(paper(), paper_of(m, "opens")) { n => format(out, "opens ", data::text_of(paper(), n), "\n"); };
    data::each(paper(), paper_of(m, "needs")) { n => let _, short, _ = split_once(data::key_of(paper(), n), '.'); format(out, "needs ", short, " ", data::key_of(paper(), n), "\n"); };
}
fn key_of(text: const u8[:]) -> u8[..64] {                        // another version of the game has another compiler
    var all: u8[>..] = [];
    let engine = core::simulation_id();
    format(all, FORM, " ");
    all.append(engine.bytes[..]);
    all.append(text);
    return hex(core::hash_of(all));
}
fn each_section<F>(text: const u8[:]) {                           // F(id, from, to) for the part of each mod in a job
    var at = 0;
    var from: i64 = -1;
    var id: u8[..48] = "";
    while at < text.len {
        var end = at;
        while end < text.len && text[end] != '\n' { end += 1; }
        let line = text[at..end];
        if line.starts_with("mod ") {
            if from >= 0 { F(id, from, at); }
            from = at;
            id.clear();
            data::say(id, line[4..]);
        } else if line.starts_with("file ") { let n, ok = parse_int(line[rfind(line, " ") + 1..]); if ok && n >= 0 { end += n + 1; } }
        at = end + 1;
    }
    if from >= 0 { F(id, from, text.len); }
}
fn code_folder(key: const u8[:]) -> u8[..96] { var t: u8[..96] = []; data::say(t, "cache/code/", key); return t; }
fn code_file(key: const u8[:], name: const u8[:]) -> u8[..120] { var t: u8[..120] = []; data::say(t, code_folder(key), "/", name); return t; }

// ── every frame ─────────────────────────────────────────────────────────────────────────

fn code_poll() {
    match work {
        Nothing => {
            if wanted_key == answered_key { return; }
            second_round = false;
            if wanted_key.len > 0 { begin_work(job); return; }
            answered_key.clear();
            heard.clear();
            read_said(false);
            unit_ready = false;
            unit_none = unit_key.len > 0;
            unit_key.clear();
        },
        Writing => {                                              // the background needs 60 to 170 ms until job.txt is on the disk; asking sooner would wait for it
            if host::now_ms() - work_since < 180.0 || host::storage_time(code_file(work_key, "job.txt")) == 0 { return; }
            work_id = host::compile("code", code_folder(work_key));
            work = Work.Compiling;
        },
        Compiling => {
            var text: u8[>..] = [];
            let done, worked = host::compile_done(work_id, text);
            if !done { return; }
            keep_messages(text, worked);
            work = Work.Made;
        },
        Made => {
            work = Work.Nothing;
            if work_for == wanted_key { end_work(); }             // else something changed meanwhile: look again
        },
    }
}
fn is_compiling() -> bool { return work != Work.Nothing || wanted_key != answered_key; }

fn begin_work(text: const u8[:]) {
    work_key = key_of(text);
    work_for = wanted_key;
    heard.clear();
    if host::storage_read(code_file(work_key, "said.txt"), heard) { work = Work.Made; return; }    // made before, it lies in the cache
    host::storage_write_later(code_file(work_key, "job.txt"), text);
    work_since = host::now_ms();
    work = Work.Writing;
}
// agonc is through with work_key, now or some time before: there is a unit.c when at least one mod was fine.
fn end_work() {
    var text: u8[>..] = [];
    if !second_round {
        read_said(false);
        if with_last_good(text) { second_round = true; begin_work(text); return; }
    }
    answered_key = wanted_key;
    text.clear();
    if work_key == unit_key || !host::storage_read(code_file(work_key, "unit.c"), text) || text.len == 0 { return; }      // what runs goes on
    unit.clear();
    unit.append(text);
    unit_key = work_key;
    unit_ready = true;
    unit_none = false;
}
// A mod with a mistake goes on as it was when it worked last: the job of the unit that runs still has that text.
fn with_last_good(out: u8[>..]&) -> bool {
    var old: u8[>..] = [];
    var old_said: u8[>..] = [];
    if unit_key.len == 0 || !host::storage_read(code_file(unit_key, "job.txt"), old) { return false; }
    host::storage_read(code_file(unit_key, "said.txt"), old_said);
    var some = false;
    each_section(job) { id, from, to =>
        var wrong = false;
        for &s in said { if s.error && s.id == id { wrong = true; } }
        var put = false;
        if wrong && find(old_said, str("error\t", id, "\t")) < 0 { each_section(old) { was, a, b => if was == id { out.append(old[a..b]); put = true; some = true; } }; }
        if !put { out.append(job[from..to]); }
    };
    return some;
}

// The messages of agonc: error|note, number of the mod, file, line, sentence, with tabs between them. They are kept with its id.
fn keep_messages(text: const u8[:], worked: bool) {
    var own: u8[>..] = [];
    host::storage_read(code_file(work_key, "job.txt"), own);
    if !with_ids(text, worked, own, heard) { return; }            // nothing about the mods: it is not kept, so the next start tries again
    host::storage_write_later(code_file(work_key, "said.txt"), heard);
}
fn with_ids(text: const u8[:], worked: bool, own: const u8[:], out: u8[>..]&) -> bool {       // own: the job. False: agonc gave no answer about the mods
    var answered = worked;                                        // else it only counts when agonc itself named a mistake
    var ids: u8[..48][>..] = [];
    out.clear();
    each_section(own) { id, from, to => var i: u8[..48] = []; data::say(i, id); ids.push(i); };
    for line in split(text, '\n') {
        if trim(line).len == 0 { continue; }
        let kind, a, one = split_once(line, '\t');
        let mod, rest, two = split_once(a, '\t');
        let n, ok = parse_int(mod);
        if !one || !two || !ok { format(out, "error\t\t\t0\t", line, "\n"); continue; }       // not from agonc itself: it is missing, for example
        if kind == "error" { answered = true; }
        format(out, kind, "\t", if n >= 0 && n < ids.len { ids[n][..] } else { "" }, "\t", rest, "\n");
    }
    if !answered && out.len == 0 { format(out, "error\t\t\t0\tthe compiler of mods stopped without an answer. Turn a mod off and on to try again.\n"); }
    if out.len == 0 { out.push('\n'); }
    return answered;
}
fn read_said(hooks: bool) {                                       // hooks: the news are about shader hooks, not about code
    said.clear();
    add_said(heard, !hooks);
    add_said(hook_heard, hooks);
}
fn add_said(text: const u8[:], news: bool) {
    for line in split(text, '\n') {
        let kind, a, one = split_once(line, '\t');
        let id, b, two = split_once(a, '\t');
        let file, c, three = split_once(b, '\t');
        let number, sentence, four = split_once(c, '\t');
        if !one || !two || !three || !four { continue; }
        var s = Said { error: kind == "error" };
        data::say(s.id, id);
        data::say(s.file, file);
        data::say(s.text, sentence);
        let n, _ = parse_int(number);
        s.line = n as! i32;
        said.push(s);
        if news { host::log(if s.error { 2 } else { 1 }, sentence_of(s)); }
    }
}
fn sentence_of(s: const Said&) -> u8[>..] { return str(if s.id.len > 0 { s.id[..] } else { "mods" }, ": ", s.file, if s.line > 0 { str(" line ", s.line) } else { str() }, if s.file.len > 0 { ": " } else { "" }, s.text); }

fn clean_cache() {                                                // units and shaders nobody used for two weeks
    each_entry("cache/shaders") { name, folder =>
        if host::clock() - host::storage_time(hook_file(name, "said.txt")) > 14 * DAY { host::storage_remove(str("cache/shaders/", name)); }
    };
    each_entry("cache/code") { name, folder =>
        let made = host::storage_time(str("cache/code/", name, "/unit.c"));
        if host::clock() - made > 14 * DAY { host::storage_remove(str("cache/code/", name)); }
    };
}

// ── what libagonmod asks and says (native/mod/mod.c) ────────────────────────────────────

// C text of a new unit, "-": no mod has code any more, nothing: all is as it should be. mod.c copies the text at once.
export "mods_unit" fn next_unit() -> const u8[:] {
    runner_there = true;
    if unit_none { unit_none = false; return "-"; }
    if !unit_ready { return unit[..0]; }
    unit_ready = false;
    on_its_way = true;
    return unit[..];
}
// TinyCC refused the text: a damaged file in the cache. It is made once more, then it is told.
fn unit_refused(problem: const u8[:]) {
    on_its_way = false;
    host::log(3, str("the code of the mods cannot run: ", problem));
    host::storage_remove(code_folder(unit_key));
    if broken_key == unit_key {
        var s = Said { .. };
        data::say(s.text, "the code of the mods cannot run on this device: ", trim(problem));
        said.clear();
        said.push(s);
    } else { answered_key.clear(); data::say(answered_key, "once more"); }
    broken_key = unit_key;
    unit_key.clear();
}

// ── mods that were stopped ──────────────────────────────────────────────────────────────

fn fault_of(id: const u8[:]) -> i64 { for i in faults.len { if faults[i].id == id { return i; } } return -1; }
fn forgive(id: const u8[:]) { let i = fault_of(id); if i >= 0 { faults.remove_at(i); } }       // the player turns it on again
fn forgive_changed() {                                            // its author worked on it
    var i = 0;
    while i < faults.len {
        let at = find_mod(faults[i].id, if entry_of(active, faults[i].id) >= 0 { active.entries[entry_of(active, faults[i].id)].hash[..] } else { "" });
        if at >= 0 && code_hash(installed[at]) != faults[i].code { faults.remove_at(i); } else { i += 1; }
    }
}
// text: what the runtime said, "goose runtime error: index 7 out of bounds (length 3) (m1/world.goose:4)". The mod is out until its code changes.
fn stop_mod(id: const u8[:], text: const u8[:]) {
    if fault_of(id) >= 0 { return; }
    var f = Fault { .. };
    data::say(f.id, id);
    let at = find_mod(id, if entry_of(active, id) >= 0 { active.entries[entry_of(active, id)].hash[..] } else { "" });
    if at >= 0 { f.code = code_hash(installed[at]); }
    var t = trim(text);
    if t.starts_with("goose runtime error: ") { t = t[21..]; }
    let place = rfind(t, " (m");                                  // the place in the code comes last
    if place >= 0 && t[t.len - 1] == ')' {
        let _, where, one = split_once(t[place + 3..t.len - 1], '/');
        let colon = rfind(where, ":");
        if one && colon > 0 {
            let line, ok = parse_int(where[colon + 1..]);
            if ok { data::say(f.file, where[..colon]); f.line = line as! i32; t = t[..place]; }
        }
    }
    data::say(f.text, if t.starts_with("data stack overflow") { "a list grew past 16 MB" }
        else if t.starts_with("native call stack overflow") { "functions call each other without end" }
        else if t == "an endless loop" { "a loop does not end" }
        else { t });
    faults.push(f);
    host::log(2, fault_sentence(f));
    want_code();                                                  // a unit without it
}
fn fault_sentence(f: const Fault&) -> u8[>..] {
    return str(f.id, " was stopped: ", f.file, if f.line > 0 { str(" line ", f.line, ": ") } else { str() }, f.text);
}
