// tests/mods/packs_test.goose (WS2): packs and load order. Turning on with needs, circles, clashes, versions, moving, sorting, settings and choices
// that reach the data, two versions of one mod in two packs, updates and undo, a pack as one file on a second device, damaged files.
import std;
import core from "../../src/core";       import host from "../../src/host";       import data from "../../src/data";       import gfx from "../../src/gfx";
import world from "../../src/world";     import solid from "../../src/solid";     import matter from "../../src/matter";   import logic from "../../src/logic";
import render from "../../src/render";   import ui from "../../src/ui";           import audio from "../../src/audio";     import build from "../../src/build";
import session from "../../src/session"; import net from "../../src/net";         import player from "../../src/player";   import mods from "../../src/mods";
import .device;

fn put(path: const u8[:], text: const u8[:]) { device::put(path, text); }                 // ' stands for a double quote
fn read(path: const u8[:]) -> u8[>..] { var t: u8[>..] = []; host::storage_read(path, t); return t; }
fn there(path: const u8[:]) -> bool { return host::storage_time(path) != 0; }
fn make(id: const u8[:], version: const u8[:], more: const u8[:], boil: f64 = 0.0) {         // an own mod that perhaps sets when water boils
    let _, name, _ = split_once(id, '.');
    put(str("mods/", id, "/mod.json"), str("{ 'name': '", name, "', 'version': '", version, "', 'author': 'Ana', 'tags': ['test'], ", more, " }"));
    if boil > 0.0 { put(str("mods/", id, "/matter/a.json"), str("{ 'change': { 'water': { 'boil_start': '", boil, " °C' } } }")); }
}
fn at(id: const u8[:]) -> i32 { let i = mods::find_mod(id, ""); if i < 0 { print("no mod ", id); } assert(i >= 0); return i; }
fn order() -> u8[>..] {                                           // the running set, as names
    var t: u8[>..] = [];
    for &r in mods::running { let _, name, _ = split_once(mods::installed[r.at].id, '.'); format(t, if t.len > 0 { " " } else { "" }, name); }
    return t;
}
fn runs(wanted: const u8[:]) {
    let got = order();
    if got != wanted { print("running: ", got, "\nwanted:  ", wanted); for &t in mods::troubles { print("  ", t.id, ": ", t.text); } assert(false); }
}
fn says(id: const u8[:], wanted: const u8[:]) {
    if mods::trouble_of(id) != wanted { print(id, ": ", mods::trouble_of(id), "\nwanted: ", wanted); assert(false); }
    if wanted.len > 0 { print("told: ", id, ": ", wanted); }
}
fn list(all: const mods::Want[:]) -> u8[>..] { var t: u8[>..] = []; for &w in all { format(t, if t.len > 0 { " " } else { "" }, w.id, if w.at < 0 { "?" } else { "" }); } return t; }
fn fresh(name: const u8[:]) { mods::active.entries.clear(); mods::active.winners.clear(); mods::active.chosen.clear(); mods::pack_changed(); print("- ", name); }
fn on(ids: const u8[:]) {                                         // exactly these are on, in this order, without asking for needs
    mods::active.entries.clear();
    each_word(ids) { id => mods::put_entry(mods::active, at(id)); };
    mods::pack_changed();
}
fn boils(d: data::Store&) -> f64 {                                // what the running set says about water, in °C
    var s: data::Source[>..] = [];
    mods::sources(s);
    var text: u8[>..] = [];
    mods::write_pack(mods::active, text);
    assert(data::open(d, s, text));
    for &p in data::problems(d) { print("problem: ", p.file, " ", p.line, " ", p.text); assert(false); }
    var rows: data::Row<matter::MaterialRecipe>[>..] = [];
    assert(data::table(d, "matter", rows));
    for &r in rows { if r.name == "water" { return round((r.value.boil_start as f64 - 273.15) * 10.0) / 10.0; } }
    return 0.0;
}

fn first_start() {
    put("base/matter/all.json", "{ 'add': { 'water': { 'boil_start': '100 °C' } } }");
    mods::base_dir.clear();
    data::say(mods::base_dir, "base");
    mods::first_look();
    assert(mods::active.file == "my-mods" && mods::active.name == "My mods" && mods::active.entries.len == 0 && there("packs/my-mods.json"));
    runs("");
}

fn needs() {
    fresh("needs");
    make("ana.jars", "1.2.0", "'about': 'jars'");
    make("ana.cook", "1.0.0", "'needs': { 'ana.jars': '^1.2' }");
    make("ana.pan", "1.0.0", "'needs': { 'ana.cook': '*', 'eva.far': '>=2.0' }");
    mods::first_look();
    var w: mods::Want[>..] = [];
    mods::wants(at("ana.cook"), w);
    assert(list(w) == "ana.jars");
    mods::turn_on(at("ana.cook"));
    runs("jars cook");                                            // jars was turned on with it, and comes first
    mods::needed_by("ana.jars", w);
    assert(list(w) == "ana.cook");
    mods::wants(at("ana.pan"), w);
    assert(list(w) == "eva.far?");
    mods::turn_on(at("ana.pan"));
    runs("jars cook");
    says("ana.pan", "it needs eva.far 2.0 or newer, which is not on this device");
    mods::turn_off("ana.jars");
    runs("");
    says("ana.cook", "it needs jars 1.2 or newer, below 2, which is off");
    says("ana.pan", "it needs cook, which cannot run");
    assert(mods::active.entries.len == 3 && !mods::is_on("ana.jars") && mods::is_on("ana.cook"));
    mods::turn_on(at("ana.jars"));
    runs("jars cook");

    make("ana.jars", "1.1.0", "'about': 'older'");
    mods::first_look();
    runs("jars");
    says("ana.cook", "it needs jars 1.2 or newer, below 2, and 1.1.0 is on");
    make("ana.jars", "1.2.0", "'about': 'jars'");

    make("ana.a", "1.0.0", "'needs': { 'ana.b': '*' }");
    make("ana.b", "1.0.0", "'needs': { 'ana.c': '*' }");
    make("ana.c", "1.0.0", "'needs': { 'ana.a': '*' }");
    make("ana.d", "1.0.0", "'needs': { 'ana.a': '*', 'ana.jars': '*' }");
    make("ana.self", "1.0.0", "'needs': { 'ana.self': '*' }");
    make("ana.new", "1.0.0", "'game': '>=7.5'");
    make("ana.api", "1.0.0", "'api': 2");
    put("mods/ana.torn/mod.json", "{ 'name': 'torn'\n 'version': 1 }");
    mods::first_look();
    on("ana.d ana.self ana.a ana.jars ana.b ana.c ana.new ana.api ana.torn");
    runs("jars");
    says("ana.a", "a needs b, b needs c, c needs a");
    says("ana.c", "a needs b, b needs c, c needs a");
    says("ana.d", "it needs a, which cannot run");
    says("ana.self", "it needs itself");
    says("ana.new", "it needs Agon 7.5 or newer");
    says("ana.api", "it needs a newer Agon");
    says("ana.torn", "mod.json line 2: a comma is missing before this");
    assert(mods::troubles.len == 8);
}

fn clashes() {
    fresh("clashes");
    make("ana.dry", "1.0.0", "'clashes': ['ana.wet']");
    make("ana.wet", "1.0.0", "'about': ''");
    mods::first_look();
    on("ana.wet ana.dry");
    runs("wet");
    says("ana.dry", "it cannot be on together with wet");
    on("ana.dry ana.wet");                                        // only one of them has to say it
    runs("dry");
    says("ana.wet", "it cannot be on together with dry");
}

fn moving() {
    fresh("moving");
    on("ana.jars ana.wet ana.cook");
    runs("jars wet cook");
    assert(mods::move_entry(2, 0) == "jars has to stay before cook, which needs it");
    assert(mods::move_entry(0, 2) == "jars has to stay before cook, which needs it");
    runs("jars wet cook");
    assert(mods::move_entry(2, 1) == "" && mods::move_entry(0, 0) == "" && mods::move_entry(9, 0) == "");
    runs("jars cook wet");
    assert(mods::move_entry(2, 0) == "");
    runs("wet jars cook");
    on("ana.cook ana.wet ana.jars");                              // the pack may say it the wrong way round: cook waits, the others stay
    runs("wet jars cook");

    make("ana.lib", "1.0.0", "'tags2': 0");
    put("mods/ana.lib/mod.json", "{ 'name': 'lib', 'tags': ['library'] }");
    make("ana.steel", "1.0.0", "'about': ''", 90.0);
    put("mods/ana.lang/text/de.json", "{}");
    put("mods/ana.code/world.goose", "fn on_tick() {}\n");
    put("mods/ana.late/mod.json", "{ 'after': ['ana.lang', 'ana.nobody'] }");
    put("mods/ana.late/tools/a.json", "{}");
    mods::first_look();
    on("ana.lang ana.code ana.late ana.steel ana.cook ana.jars ana.lib");
    mods::sort_for_me();
    runs("jars cook lib steel code lang late");                   // cook and jars bring nothing: like libraries; late asked to come after lang
    on("ana.b ana.c ana.a ana.lib");
    mods::sort_for_me();                                          // a circle must not hang it
    assert(mods::active.entries.len == 4);
    runs("lib");
}

fn settings_and_choices() {
    fresh("settings and choices");
    make("ana.hot", "1.0.0", "'settings': { 'power': { 'slider': [0, 10], 'start': 4 }, 'loud': { 'switch': true }, 'word': { 'choice': ['one', 'two'] } }", 60.0);
    make("ana.cold", "1.0.0", "'about': ''", 40.0);
    mods::first_look();
    on("ana.hot ana.cold");
    var d = data::Store { .. };
    assert(boils(d) == 40.0);                                     // the later one wins
    let power, _ = data::setting(d, "ana.hot:power");
    assert(power == 4.0 && data::conflicts(d).len == 1 && data::conflicts(d)[0].wins == 2);
    mods::set_value("ana.hot", "power", "7.5");
    mods::set_value("ana.hot", "loud", "false");
    mods::set_value("ana.hot", "word", "\"two\"");
    mods::choose_winner("matter/water.boil_start", "ana.hot");
    assert(boils(d) == 60.0);
    let power2, _ = data::setting(d, "ana.hot:power");
    let loud, _ = data::setting(d, "ana.hot:loud");
    let word, _ = data::setting(d, "ana.hot:word");
    assert(power2 == 7.5 && loud == 0.0 && word == 1.0 && mods::chosen_value("ana.hot", "word") == "\"two\"");
    mods::choose_winner("matter/water.boil_start", "", true);
    assert(boils(d) == 100.0);                                    // keep the original
    mods::choose_winner("matter/water.boil_start", "");
    assert(boils(d) == 40.0 && mods::active.winners.len == 0);
    mods::set_value("ana.hot", "power", "\"7.5 kW\"");         // no number: the start value counts
    boils(d);
    let power4, _ = data::setting(d, "ana.hot:power");
    assert(power4 == 4.0);
    mods::set_value("ana.hot", "power", "7.5");
    mods::set_value("ana.hot", "word", "two");                    // forgotten quotes: a text, and the pack stays readable
    boils(d);
    let power5, _ = data::setting(d, "ana.hot:power");
    let word5, _ = data::setting(d, "ana.hot:word");
    assert(power5 == 7.5 && word5 == 1.0);
    mods::set_value("ana.hot", "loud", "");
    mods::turn_off("ana.hot");
    mods::turn_on(at("ana.hot"));                                 // its settings are still there
    boils(d);
    let power3, _ = data::setting(d, "ana.hot:power");
    let loud3, _ = data::setting(d, "ana.hot:loud");
    assert(power3 == 7.5 && loud3 == 1.0);
}

fn several_packs() {
    fresh("two versions of one mod in two packs");
    var lost: u8[..200] = "";
    make("ana.tea", "1.0.0", "'about': 'first'", 70.0);
    mods::first_look();
    let one = mods::share_mod(at("ana.tea"));
    make("ana.tea", "2.0.0", "'about': 'second'", 80.0);
    mods::first_look();
    let two = mods::share_mod(at("ana.tea"));
    host::storage_remove("mods/ana.tea");
    assert(mods::look_into(one) && mods::take_offer() && mods::look_into(two) && mods::take_offer());
    var old: i32 = -1;
    var new: i32 = -1;
    for i in mods::installed.len { if mods::installed[i].id == "ana.tea" { if mods::installed[i].version == "1.0.0" { old = i as! i32; } else { new = i as! i32; } } }
    assert(old >= 0 && new >= 0 && mods::installed[at("ana.tea")].version == "2.0.0");

    var d = data::Store { .. };
    let a = mods::new_pack("Volcano night", "Ana", false);
    let b = mods::new_pack("Volcano night", "Ana", false);
    assert(a == "volcano-night" && b == "volcano-night-2");
    assert(mods::switch_to(a) == "");
    mods::turn_on(old);
    assert(boils(d) == 70.0);
    assert(mods::switch_to(b) == "");
    runs("");
    mods::turn_on(new);
    assert(boils(d) == 80.0);
    assert(mods::switch_to(a) == "" && boils(d) == 70.0);         // both versions are kept

    var u: mods::Update[>..] = [];
    mods::updates(u);
    assert(u.len == 1 && mods::installed[u[0].at].version == "2.0.0" && !mods::can_undo());
    assert(mods::update_all() == 1 && boils(d) == 80.0 && mods::can_undo());
    assert(mods::undo_update() && boils(d) == 70.0 && !mods::can_undo() && !mods::undo_update());
    mods::updates(u);
    assert(u.len == 1);

    var all: mods::Listed[>..] = [];
    mods::list_packs(all);
    assert(all.len == 3 && all[0].name == "My mods" && all[1].name == "Volcano night" && all[1].mods == 1);
    mods::packs_with(mods::installed[old], all);
    assert(all.len == 1 && all[0].file == a);
    mods::packs_with(mods::installed[at("ana.hot")], all);
    assert(all.len == 0);
    mods::first_look();                                           // the next start: the same pack is active
    assert(mods::active.file == a && boils(d) == 70.0);
    assert(mods::delete_pack(b) && !mods::delete_pack("my-mods") && mods::switch_to(b) == "it is not there" && mods::active.file == a);
    let copy = mods::new_pack("From this", "Eva", true);
    var p = mods::Pack { .. };
    assert(mods::open_pack(p, copy) == "" && p.entries.len == 1 && p.author == "Eva");
    assert(mods::delete_pack(a) && mods::active.file == "my-mods");
}

fn on_another_device() {
    fresh("a pack as one file");
    on("ana.hot ana.tea ana.cold");
    mods::turn_on(at("philipi.geyser"));
    mods::turn_on(at("ana.wet"));
    mods::turn_off("ana.wet");
    mods::set_value("ana.hot", "power", "9");
    mods::set_value("philipi.geyser", "pause", "20");
    mods::choose_winner("matter/water.boil_start", "ana.tea");
    mods::active.version.clear();
    data::say(mods::active.version, "1.1.0");
    mods::active.tags.clear();
    data::say(mods::active.tags, "lava night");
    mods::pack_changed();
    runs("hot tea cold geyser");
    var d = data::Store { .. };
    assert(boils(d) == 80.0);
    let world = data::world_hash(d);
    var lost: u8[..200] = "";
    let file = mods::share_pack("my-mods", lost);
    if lost.len > 0 { print("lost: ", lost); }
    assert(file == "shared/my-mods-1.1.0.agonpack" && there(file));

    for name in ["mods", "store", "packs", "cache", "bin", "mods.json"] { host::storage_remove(name); }                     // a new phone
    mods::first_look();
    runs("");
    assert(mods::look_into(file) && mods::offered.len == 5);
    var p = mods::Pack { .. };
    assert(mods::read_pack(p, mods::offered_pack) == "" && p.name == "My mods" && p.tags == "lava night" && p.entries.len == 5);
    var kept: u8[>..] = [];
    kept.append(mods::offered_pack);
    let got = mods::take_pack(kept);
    assert(got == "my-mods-2" && mods::switch_to(got) == "");
    runs("hot tea cold geyser");
    assert(boils(d) == 80.0 && data::world_hash(d) == world);     // the same world for both
    let power, _ = data::setting(d, "ana.hot:power");
    let pause, _ = data::setting(d, "philipi.geyser:pause");
    assert(power == 9.0 && pause == 20.0 && !mods::is_on("ana.wet") && mods::entry_of(mods::active, "ana.wet") >= 0);

    host::storage_remove(str("store/", mods::active.entries[0].hash, ".agonmod"));               // somebody deleted one of them
    host::storage_remove(str("cache/mods/", mods::active.entries[0].hash));
    mods::first_look();
    runs("tea cold geyser");
    says("ana.hot", "it is not on this device");
    assert(mods::share_pack(got, lost) == "" && lost == "ana.hot");
    mods::drop_offer();
    assert(mods::take_pack(kept) == "my-mods-3");                 // only its list, as text: it says what is missing
}

fn files_and_notes() {
    fresh("files, labels, searches");
    var p = mods::Pack { .. };
    var out: u8[>..] = [];
    let text = read("packs/my-mods-3.json");
    assert(mods::read_pack(p, text) == "");
    mods::write_pack(p, out);
    assert(out == text);                                          // read and written again it is the same
    assert(mods::read_pack(p, "{ \"mods\": [ { \"id\": \"ana.hot\" }, { \"id\": \"ana.hot\" }, { \"id\": \"../x\" }, 5 ], \"new\": [1] }") == "" && p.entries.len == 1 && p.version == "1.0.0");
    fn damaged(text: const u8[:]) {
        var p = mods::Pack { .. };
        let why = mods::read_pack(p, text);
        if !why.starts_with("line 1: ") || p.entries.len > 0 { print("accepted: ", text, " ", why); assert(false); }
    }
    damaged(""); damaged("[]"); damaged("{ \"mods\": ["); damaged("hello");
    put("packs/broken.json", "{ 'name': 'Broken',\n 'mods': [ }");
    var all: mods::Listed[>..] = [];
    mods::list_packs(all);
    for &l in all { if l.file == "broken" { assert(l.problem.starts_with("line 2: ") && l.name == "broken"); print("told: ", l.problem); } }
    let was = mods::active.file;
    assert(mods::switch_to("broken").len > 0 && mods::active.file == was);

    mods::label("ana.tea", "Favourite", true);
    mods::label("ana.tea", "my tests!", true);
    mods::label("ana.tea", "favourite", true);
    assert(mods::labels_of("ana.tea") == "my-tests favourite");
    mods::label("ana.tea", "my tests", false);
    mods::book.chips.push(mods::Chip { name: "Hot \"ones\"", words: "tag:heat is:on" });
    let key = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
    mods::trust(key, "Philipi");
    mods::trust(key, "somebody else");                             // the same key: the same host
    mods::trust("0123", "no key");
    mods::write_book();
    let used = mods::used_at("ana.tea");
    let before = read("mods.json");
    mods::first_look();
    assert(mods::labels_of("ana.tea") == "favourite" && mods::book.chips.len == 1 && mods::book.chips[0].name == "Hot \"ones\"" && mods::book.trusted.len == 1 && mods::book.trusted[0].name == "Philipi" && mods::is_trusted(key) && mods::used_at("ana.tea") == used);
    mods::write_book();
    assert(read("mods.json") == before);
    put("mods.json", "{ 'pack': 'gone'");                         // damaged: the game starts with My mods
    mods::first_look();
    assert(mods::active.file == "my-mods");
}

fn many() {
    fresh("200 mods");
    for i in 200 { if i > 0 && i % 3 == 0 { make(str("many.m", i), "1.0.0", str("'needs': { 'many.m", 199 - i, "': '*' }")); } else { make(str("many.m", i), "1.0.0", "'about': ''"); } }
    mods::first_look();
    mods::active.entries.clear();
    for i in 200 { mods::put_entry(mods::active, at(str("many.m", i))); }
    let began = host::now_ms();
    mods::arrange();
    let arranged = host::now_ms();
    mods::pack_changed();
    let kept = host::now_ms();
    mods::first_look();
    print(mods::running.len, " of 200 mods run, ", mods::troubles.len, " cannot; load order ", arranged - began, " ms, with writing the pack ", kept - arranged, " ms, the whole start ", host::now_ms() - kept, " ms");
    assert(mods::running.len + mods::troubles.len == 200 && mods::running.len > 100);
}

fn ::main() {
    assert(host::init());
    first_start();
    needs();
    clashes();
    moving();
    settings_and_choices();
    several_packs();
    on_another_device();
    files_and_notes();
    many();
    print("ok");
}
