// tests/mods/live.goose (WS2): the program of live_test.py: the real src/mods and src/data with the real agonc beside it, frame by frame as the
// game calls them. Data and code of mods arrive, change and break while it runs; then starts from the cache and after a crash.
import std;
import os;
import core from "../../src/core";       import host from "../../src/host";       import data from "../../src/data";       import gfx from "../../src/gfx";
import world from "../../src/world";     import solid from "../../src/solid";     import matter from "../../src/matter";   import logic from "../../src/logic";
import render from "../../src/render";   import ui from "../../src/ui";           import audio from "../../src/audio";     import build from "../../src/build";
import session from "../../src/session"; import net from "../../src/net";         import player from "../../src/player";   import mods from "../../src/mods";
import .device;

var d = data::Store { .. };       var w = world::World { .. };      var m = matter::Matter { .. };
var c = logic::Circuit { .. };    var s = session::Session { .. };  var n = net::Net { .. };
var u = ui::Ui { .. };            var b = build::Builder { .. };    var r = render::Renderer { .. };
var a = audio::Mixer { .. };      var view = core::View { .. };     var lists = mods::Lists { .. };
var all = mods::Reach { d: d, w: w, m: m, c: c, s: s, n: n, u: u, b: b, r: r, a: a, view: view, lists: lists };

var units = 0;                                                    // how many arrived, and the last one
var unit: u8[>..] = [];
fn frame() -> bool {                                              // as native/platform/main.c and mod.c do it
    let news = mods::poll();
    let text = mods::next_unit();
    if text.len > 0 { units += 1; unit.clear(); unit.append(text); }
    sleep_ms(1);
    return news;
}
fn put(path: const u8[:], text: const u8[:]) { device::put(path, text); }
fn at(id: const u8[:]) -> i32 { let i = mods::find_mod(id, ""); if i < 0 { print("no mod ", id); } assert(i >= 0); return i; }
fn boils() -> f64 {
    var rows: data::Row<matter::MaterialRecipe>[>..] = [];
    data::table(d, "matter", rows);
    for &x in rows { if x.name == "water" { return round((x.value.boil_start as f64 - 273.15) * 10.0) / 10.0; } }
    return 0.0;
}
fn until_boils(wanted: f64) -> f64 {                              // milliseconds until the packages are told
    let began = host::now_ms();
    while host::now_ms() - began < 5000.0 { if frame() && boils() == wanted { return host::now_ms() - began; } }
    print("water boils at ", boils(), ", wanted ", wanted);
    assert(false);
    return 0.0;
}
fn until_unit(before: i64) -> f64 {                               // milliseconds until the next unit
    let began = host::now_ms();
    while host::now_ms() - began < 20000.0 { frame(); if units > before { return host::now_ms() - began; } }
    print("no new unit; compiling: ", mods::is_compiling());
    for &x in mods::said { print("  ", mods::sentence_of(x)); }
    assert(false);
    return 0.0;
}
fn quiet(ms: f64) { let began = host::now_ms(); while host::now_ms() - began < ms || mods::is_compiling() { frame(); } }
fn has(part: const u8[:]) -> bool { return find(unit, part) >= 0; }
fn told_once(id: const u8[:]) {
    if mods::said.len == 1 && mods::said[0].id == id { return; }
    print("wanted one sentence about ", id, ", got ", mods::said.len, ", units ", units, ", compiling ", mods::is_compiling());
    for &x in mods::said { print("  ", mods::sentence_of(x)); }
    assert(false);
}
fn same(a: const u8[:], b: const u8[:]) { if a != b { print("got:    ", a, "\nwanted: ", b); assert(false); } }

let TICKS = "struct State { n: i32 = 0 }\nfn on_tick(s: State&) { s.n += 1; if s.n % 60 == 0 { agon::log(s.n); } }\n";

fn data_live() {
    assert(mods::running.len == 0 && !host_has("cache/starting") && boils() == 100.0);
    put("mods/ana.hot/mod.json", "{ 'name': 'Hot' }");
    put("mods/ana.hot/matter/a.json", "{ 'change': { 'water': { 'boil_start': '60 °C' } } }");
    mods::scan();
    mods::turn_on(at("ana.hot"));
    let on = until_boils(60.0);
    put("mods/ana.hot/matter/a.json", "{ 'change': { 'water': { 'boil_start': '70 °C' } } }");
    let saved = until_boils(70.0);
    put("mods/ana.hot/matter/a.json", "{ 'change': { 'water': { 'boil_start': '75 °C' } }");
    let began = host::now_ms();
    while data::problems(d).len == 0 && host::now_ms() - began < 5000.0 { frame(); }
    assert(data::problems(d).len == 1 && data::problems(d)[0].file == "matter/a.json" && boils() == 70.0);       // the last version that worked
    put("mods/ana.hot/matter/b.json", "{ 'change': { 'water': { 'boil_start': '80 °C' } } }");                   // a new file
    put("mods/ana.hot/matter/a.json", "{ 'change': { 'water': { 'viscosity': 3 } } }");
    until_boils(80.0);
    host::storage_remove("mods/ana.hot/matter/b.json");
    until_boils(100.0);
    assert(units == 0);
    print("data: turned on after ", on, " ms, a saved file after ", saved, " ms");
}
fn until_named(id: const u8[:], name: const u8[:]) -> f64 {       // milliseconds until the list shows this mod with this name; "": not at all
    let began = host::now_ms();
    while host::now_ms() - began < 5000.0 {
        frame();
        let i = mods::find_mod(id, "");
        if if i < 0 { name.len == 0 } else { mods::installed[i].name == name } { return host::now_ms() - began; }
    }
    print(id, " is never called ", name);
    assert(false);
    return 0.0;
}
fn folder_live() {                                                // somebody puts a mod into the folder while the game runs. It is off, and in the list
    let runs = mods::running.len;
    put("mods/ana.late/world.goose", "fn on_tick() {}\n");
    let there = until_named("ana.late", "late");
    put("mods/ana.late/mod.json", "{ 'name': 'Late one' }");
    let named = until_named("ana.late", "Late one");
    host::storage_remove("mods/ana.late");
    until_named("ana.late", "");
    quiet(400.0);
    let settled = mods::changes;
    quiet(600.0);
    assert(mods::changes == settled && mods::running.len == runs && units == 0);         // nothing is read again while nobody writes
    print("folder: a new mod is in the list after ", there, " ms, its new name after ", named, " ms");
}
fn host_has(path: const u8[:]) -> bool { return host::storage_time(path) != 0; }

fn code_live() {
    put("mods/ana.tick/mod.json", "{ 'name': 'Tick', 'settings': { 'speed': { 'slider': [1, 9], 'start': 2 } } }");
    put("mods/ana.tick/world.goose", TICKS);
    put("mods/ana.tock/world.goose", "fn on_tick() {}\n");
    mods::scan();
    mods::turn_on(at("ana.tick"));
    let fresh = until_unit(0);
    assert(has("mod 0 ana.tick\\n") && has("agon_on_tick") && mods::said.len == 0);
    mods::turn_on(at("ana.tock"));
    until_unit(1);
    assert(has("mod 0 ana.tick\\n") && has("mod 1 ana.tock\\n"));
    quiet(1200.0);
    assert(units == 2);                                           // nothing changed: nothing is made

    // A mistake: it is told, and the version that worked goes on, so nothing new arrives.
    put("mods/ana.tick/world.goose", "struct State { n: i32 = 0 }\nfn on_tick(s: State&) { s.n += agon::setting(\"sped\"); }\n");
    let began = host::now_ms();
    while mods::said.len == 0 && host::now_ms() - began < 20000.0 { frame(); }
    let told = host::now_ms() - began;
    quiet(300.0);
    assert(units == 2 && mods::said.len == 1 && mods::said[0].id == "ana.tick" && mods::said[0].file == "world.goose" && mods::said[0].line == 2);
    same(mods::sentence_of(mods::said[0]), "ana.tick: world.goose line 2: \"sped\" is not a setting. Did you mean \"speed\"?");
    // Meanwhile another mod changes: it is taken over, and the broken one still runs as it was.
    put("mods/ana.tock/world.goose", "fn on_tick() { agon::log(\"tock\"); }\n");
    until_unit(2);
    assert(has("mod 0 ana.tick\\n") && has("mod 1 ana.tock\\n") && has("tock") && mods::said.len == 1);
    put("mods/ana.tick/world.goose", str(TICKS, "// better\n"));
    let better = until_unit(3);
    assert(mods::said.len == 0 && has("mod 0 ana.tick\\n"));
    // One that never worked is left out, the others run.
    put("mods/ana.torn/world.goose", "fn on_tick( { }\n");
    mods::scan();
    mods::turn_on(at("ana.torn"));
    quiet(300.0);
    told_once("ana.torn");
    assert(!has("ana.torn") && starts_with(unit, "#define"));      // C and nothing else
    print("told: ", mods::sentence_of(mods::said[0]));
    mods::turn_off("ana.torn");
    quiet(300.0);
    print("code: fresh after ", fresh, " ms, a mistake told after ", told, " ms, a saved file after ", better, " ms");
}

fn stopped() {
    let before = units;
    mods::stop_mod("ana.tick", "goose runtime error: index 7 out of bounds (length 3) (m0/world.goose:4)\n");
    assert(mods::faults.len == 1);
    same(mods::fault_sentence(mods::faults[0]), "ana.tick was stopped: world.goose line 4: index 7 out of bounds (length 3)");
    let without = until_unit(before);
    assert(!has("ana.tick") && has("ana.tock") && mods::is_on("ana.tick"));                     // on in the pack, but out
    quiet(300.0);
    put("mods/ana.tick/world.goose", str(TICKS, "// repaired\n"));
    until_unit(before + 1);
    assert(has("ana.tick") && mods::faults.len == 0);
    mods::stop_mod("ana.tock", "an endless loop");
    same(mods::fault_sentence(mods::faults[0]), "ana.tock was stopped: a loop does not end");
    until_unit(before + 2);
    mods::turn_on(at("ana.tock"));                                // the player wants it all the same
    until_unit(before + 3);
    assert(has("ana.tock") && mods::faults.len == 0);
    mods::stop_mod("ana.tick", "goose runtime error: data stack overflow: a value on main's data stacks grew past the 16 MB reserved for it");
    mods::stop_mod("ana.tock", "goose runtime error: native call stack overflow");
    same(mods::faults[0].text, "a list grew past 16 MB");
    same(mods::faults[1].text, "functions call each other without end");
    until_unit(before + 4);
    same(unit, "-");                                              // no mod with code is left
    mods::turn_on(at("ana.tick"));
    mods::turn_on(at("ana.tock"));
    until_unit(before + 5);
    print("stopped: a unit without it after ", without, " ms");
}

fn from_cache() {
    let before = units;
    mods::unit_key.clear();                                       // as in the next start of the game
    mods::answered_key.clear();
    assert(mods::boot(all));
    let began = host::now_ms();
    until_unit(before);
    print("the next start: the unit from the cache after ", host::now_ms() - began, " ms");
    assert(has("ana.tick") && has("ana.tock"));
    // TinyCC refuses it: made again once, then told.
    mods::unit_refused("unit.c:7: error: ';' expected");
    until_unit(before + 1);
    assert(has("ana.tick") && mods::said.len == 0);
    mods::unit_refused("unit.c:7: error: ';' expected");
    quiet(500.0);
    assert(units == before + 2 && mods::said.len == 1);
    same(mods::said[0].text, "the code of the mods cannot run on this device: unit.c:7: error: ';' expected");
}

fn after_a_crash() {
    quiet(500.0);
    assert(!host_has("cache/starting"));                          // 300 good frames are over
    mods::boot(all);
    assert(host_has("cache/starting") && mods::running.len > 0);
    mods::boot(all);                                              // the start before did not get so far
    assert(mods::held && mods::running.len == 0 && boils() == 100.0);
    for i in 320 { frame(); }
    assert(mods::held && mods::running.len == 0);
    sleep_ms(20);
    put("mods/ana.hot/matter/a.json", "{ 'change': { 'water': { 'boil_start': '65 °C' } } }");                   // changed last
    mods::decide(d, mods::AfterCrash.WithoutLast);
    assert(!mods::held && !mods::is_on("ana.hot") && mods::is_on("ana.tick") && mods::running.len == 2 && host_has("cache/starting"));
    for i in 320 { frame(); }
    assert(!host_has("cache/starting"));
    host::storage_write("cache/starting", "x");
    mods::boot(all);
    mods::decide(d, mods::AfterCrash.Again);
    assert(mods::running.len == 2);
    host::storage_write("cache/starting", "x");
    mods::boot(all);
    mods::decide(d, mods::AfterCrash.WithoutMods);
    assert(mods::running.len == 0 && !host_has("cache/starting"));
    mods::held = false;
}
fn a_short_start() {                                              // no crash: closed soon, or ended by a phone in the background
    mods::turn_on(at("ana.tick"));
    mods::boot(all);
    for i in 20 { frame(); }
    assert(host_has("cache/starting"));
    mods::closed();                                               // mod_detach() calls it
    assert(!host_has("cache/starting"));
    mods::boot(all);
    assert(!mods::held && mods::running.len > 0);
    lists.events.push(host::Event.Focus { focused: false });
    for i in 20 { frame(); }
    assert(host_has("cache/starting"));                           // too early to say
    for i in 20 { frame(); }
    lists.events.clear();
    assert(!host_has("cache/starting"));
    mods::boot(all);
    assert(!mods::held);
}

fn without_compiler(sentence: const u8[:]) {                      // the Python side took it away, or put one there that crashes: argument "alone" or "crash"
    put("mods/ana.tick/world.goose", TICKS);
    mods::scan();
    mods::turn_on(at("ana.tick"));
    quiet(400.0);
    assert(units == 0 && mods::said.len == 1);
    same(mods::said[0].text, sentence);
    assert(host_has(str("cache/code/", mods::work_key, "/job.txt")) && !host_has(str("cache/code/", mods::work_key, "/said.txt")));      // the next start tries again
    quiet(600.0);
    assert(units == 0);                                           // and it does not try for ever
}

fn ::main() {
    assert(host::init());
    put("base/matter/all.json", "{ 'add': { 'water': { 'boil_start': '100 °C' } } }");
    mods::base_dir.clear();
    data::say(mods::base_dir, "base");
    assert(mods::boot(all));
    if args().len > 1 {
        without_compiler(if args()[1] == "alone" { "the compiler is missing in this version of Agon" } else { "the compiler of mods stopped without an answer. Turn a mod off and on to try again." });
        print("ok");
        return;
    }
    data_live();
    folder_live();
    code_live();
    stopped();
    from_cache();
    after_a_crash();
    a_short_start();
    print("ok");
}
