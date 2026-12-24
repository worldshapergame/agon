// tests/mods/pages.goose (WS2): the program of pages_test.py: the real src/mods, src/data and src/host, with a double for ui (FINGER in doubles.py)
// that writes down what is drawn and presses what it is told to by the text on it. Argument: which of the two devices this is.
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
extern fn drop(path: const u8[:]) = "test_drop";

var open = false;                                                 // is the page Mods of the quick menu open
fn frame() {                                                      // as src/main/game.goose does it
    lists.events.clear();
    ui::drawn.clear();
    host::poll(lists.events);
    mods::steps(lists.events, open);
    if open { mods::frame(); }
    mods::sync();
    mods::poll();
}
fn page() { print("  ┌ ", (if ui::drawn.len > 0 { ui::drawn[0].text[..] } else { "nothing" })); for &x in ui::drawn { if x.what != "card" { print("  │ ", x.what, " ", x.text, if x.what == "toggle" && x.on { " (on)" } else { "" }, if x.what == "slider" { str(" ", x.value) } else { str() }); } } }
fn wrong(what: const u8[:], text: const u8[:]) { print(what, ": ", text); page(); assert(false); }
fn use_it(text: const u8[:]) {
    ui::press.clear();
    data::say(ui::press, text);
    frame();
    if ui::press.len > 0 { wrong("there is nothing to press called", text); }
    frame();                                                      // what the page looks like after it
}
fn press(text: const u8[:]) { use_it(text); print("- ", text); page(); }
fn enter(field: const u8[:], text: const u8[:]) { ui::enter.clear(); data::say(ui::enter, text); use_it(field); print("- ", field, " = ", text); }
fn slide(name: const u8[:], to: f32) { ui::number = to; use_it(name); print("- ", name, " = ", to); }
fn tight(text: const u8[:], out: u8[>..]&) { for c in text { if c != ' ' { out.push(c); } } }
fn is_there(text: const u8[:]) -> bool {                          // a long sentence stands in several rows, broken at a space or inside a long word
    var wanted: u8[>..] = [];
    tight(text, wanted);
    for i in 0..ui::drawn.len {
        if ui::drawn[i].text.starts_with(text) { return true; }
        var whole: u8[>..] = [];
        for j in i..ui::drawn.len {
            if ui::drawn[j].what != "label" || whole.len >= wanted.len { break; }
            tight(ui::drawn[j].text, whole);
        }
        if whole.len > 0 && whole.starts_with(wanted) { return true; }
    }
    return false;
}
fn shows(text: const u8[:]) { if !is_there(text) { wrong("this is missing", text); } }
fn hides(text: const u8[:]) { if is_there(text) { wrong("this should not be here", text); } }
fn titled(text: const u8[:]) { if ui::drawn.len == 0 || ui::drawn[0].what != "card" || ui::drawn[0].text != text { wrong("the page should be called", text); } }
fn is_flipped(text: const u8[:]) -> bool { for &x in ui::drawn { if x.what == "toggle" && x.text.starts_with(text) { return x.on; } } wrong("no switch called", text); return false; }

fn put(path: const u8[:], text: const u8[:]) { device::put(path, text); }
fn there(path: const u8[:]) -> bool { return host::storage_time(path) != 0; }
fn read(path: const u8[:]) -> u8[>..] { var t: u8[>..] = []; host::storage_read(path, t); return t; }
fn boils() -> f64 {
    var rows: data::Row<matter::MaterialRecipe>[>..] = [];
    data::table(d, "matter", rows);
    for &x in rows { if x.name == "water" { return round((x.value.boil_start as f64 - 273.15) * 10.0) / 10.0; } }
    return 0.0;
}
fn until_boils(wanted: f64) {
    let began = host::now_ms();
    while host::now_ms() - began < 5000.0 { if boils() == wanted { frame(); return; } frame(); sleep_ms(1); }
    print("water boils at ", boils(), ", wanted ", wanted);
    wrong("the page", "");
}
fn rest() { let began = host::now_ms(); while host::now_ms() - began < 300.0 { frame(); sleep_ms(1); } }              // the finger is off the slider
fn runs(wanted: const u8[:]) {                                    // the running set, first to last
    var t: u8[>..] = [];
    for &x in mods::running { format(t, if t.len > 0 { " " } else { "" }, mods::installed[x.at].id); }
    if t != wanted { print("running: ", t, "\nwanted:  ", wanted); page(); assert(false); }
}
fn start() {
    assert(host::init());
    put("base/matter/all.json", "{ 'add': { 'water': { 'boil_start': '100 °C' } } }");
    mods::base_dir.clear();
    data::say(mods::base_dir, "base");
    assert(mods::boot(all));
    open = true;
    frame();
    titled("Mods");
}
fn fits_on_the_screen(what: const u8[:]) {                        // phones upright and lying, with a notch, a small window and a large one
    let sizes: f32[6][] = [[360.0, 780.0, 0.0, 32.0, 0.0, 24.0], [780.0, 360.0, 32.0, 0.0, 0.0, 20.0], [480.0, 320.0, 0.0, 0.0, 0.0, 0.0], [1920.0, 1080.0, 0.0, 0.0, 0.0, 0.0]];
    for z in sizes {
        let was = host::window;
        host::window.width = z[0]; host::window.height = z[1]; host::window.insets = [z[2], z[3], z[4], z[5]];
        ui::drawn.clear();
        mods::frame();
        for i in 0..ui::drawn.len {
            if ui::drawn[i].what != "card" { continue; }
            let q = ui::drawn[i].rect;
            // Lying, the lower buttons stand beside the list, in a card without a title: a column of buttons may be narrower than a list, and as low as one button.
            let column = z[0] > z[1] && ui::drawn[i].text.len == 0;
            let least_w: f32 = if column { 200.0 } else { 280.0 };
            let least_h: f32 = if column { 48.0 } else { 50.0 };
            if !(q.x >= z[2] && q.y >= z[3] && q.x + q.w <= z[0] - z[4] && q.y + q.h <= z[1] - z[5] && q.w >= least_w && q.h >= least_h) { print(z, " ", q); wrong("a card is not on the screen", what); }
            for j in 0..i {
                if ui::drawn[j].what != "card" { continue; }
                let o = ui::drawn[j].rect;
                if q.x < o.x + o.w && o.x < q.x + q.w && q.y < o.y + o.h && o.y < q.y + q.h { print(z, " ", o, " ", q); wrong("two cards lie on each other", what); }
            }
        }
        host::window = was;
    }
}

// ── the first device ────────────────────────────────────────────────────────────────────

fn make() {
    shows("More about Honey");                                    // the examples of the game are there
    fits_on_the_screen("the list");
    press("Make a mod");
    titled("Make");
    press("Start with an empty folder");
    shows("It needs a name first.");
    enter("Name of the new mod", "Lava lamp");
    enter("Your name", "Ana");
    press("Start with an empty folder");
    titled("Lava lamp");
    shows("1.0.0 by Ana");
    shows("Its files are in mods/ana.lava-lamp.");
    assert(is_flipped("On") && there("mods/ana.lava-lamp/mod.json"));
    runs("ana.lava-lamp");
    fits_on_the_screen("a mod");
    print("ok      a new mod in one page: a name, a tap, and it runs");
}

fn settings() {                                                   // its author writes files with another program meanwhile
    sleep_ms(20);
    put("mods/ana.lava-lamp/mod.json", "{ 'name': 'Lava lamp', 'version': '1.0.0', 'author': 'Ana', 'about': 'Warm and slow.', // a comment\n 'settings': { 'boil': { 'name': 'Water boils at', 'slider': [20, 200], 'start': 90, 'for': 'everyone' }, 'thick': { 'slider': [0, 1], 'start': 0.5, 'for': 'everyone' }, 'size': { 'name': 'Size', 'choice': ['small', 'very tall'], 'start': 'small', 'for': 'everyone' }, 'glow': { 'name': 'Glow', 'switch': true, 'for': 'me' }, 'light': { 'name': 'Light', 'color': '#ff8000', 'for': 'me' } } }");
    put("mods/ana.lava-lamp/matter/water.json", "{ 'change': { 'water': { 'boil_start': '= boil + 273.15 + size * 1000' } } }");
    until_boils(90.0);
    shows("Warm and slow.");
    shows("For everyone in the world:");
    shows("Only for you:");
    shows("Size: small");
    shows("Light|#ff8000");
    assert(is_flipped("Glow"));
    let opened = data::changes(d);
    for i in 10 { slide("Water boils at", 60.2 + i); }     // a finger on the slider: the data waits until it rests
    assert(data::changes(d) == opened && boils() == 90.0);
    until_boils(69.0);                                            // whole numbers, as its ends are whole
    assert(data::changes(d) == opened + 1);
    slide("thick", 0.12345);
    enter("Light", "#00FF00");
    press("Glow");
    assert(!is_flipped("Glow"));
    press("Size: very tall");
    shows("Size: very tall");
    until_boils(1069.0);
    press("Size: small");
    rest();
    let v, ok = data::setting(d, "ana.lava-lamp:light");
    assert(ok && v == 0xff00ff00);
    let text = read("packs/my-mods.json");
    if find(text, "\"boil\": 69") < 0 || find(text, "\"thick\": 0.123") < 0 || find(text, "\"light\": \"#00FF00\"") < 0 || find(text, "\"glow\": false") < 0 { print(text); assert(false); }
    press("All settings as at the start");
    until_boils(90.0);
    shows("Light|#ff8000");
    slide("Water boils at", 75.0);
    until_boils(75.0);
    print("ok      settings of every sort reach the data and the pack; a slider only once it rests");
}

fn questions() {
    put("mods/ana.jars/mod.json", "{ 'name': 'Jars', 'version': '1.0.0', 'author': 'Ana', 'tags': ['glass'] }");
    put("mods/ana.jars/matter/water.json", "{ 'change': { 'water': { 'boil_start': '40 °C' } } }");
    put("mods/ana.jam/mod.json", "{ 'name': 'Jam', 'version': '1.0.0', 'author': 'Ana', 'tags': ['food'], 'needs': { 'ana.jars': '>=1.0' } }");
    put("mods/ana.jam/shaders/surface.glsl", "// none");
    put("mods/ana.far/mod.json", "{ 'name': 'Far', 'version': '1.0.0', 'author': 'Ana', 'needs': { 'eva.sky': '2.x' } }");
    mods::scan();
    press("Back");
    titled("Make");
    press("Mods");
    titled("Mods");
    press("Jam 1.0.0 · Ana · food");
    titled("One moment");
    shows("Jam uses its own graphics code.");
    shows("Jam needs Jars: it is turned on too.");
    fits_on_the_screen("a question");
    press("Not now");
    titled("Mods");
    assert(!is_flipped("Jam 1.0.0") && !mods::is_on("ana.jars"));
    press("Jam 1.0.0");
    press("Turn on");
    runs("ana.lava-lamp ana.jars ana.jam");
    assert(is_flipped("Jam 1.0.0") && is_flipped("Jars 1.0.0"));
    press("Jars 1.0.0");
    shows("Jam needs Jars and will stop.");
    press("Not now");
    assert(is_flipped("Jars 1.0.0"));
    press("Far 1.0.0");
    shows("Far needs eva.sky, which is not on this device.");
    press("Turn on");
    shows("Far: it needs eva.sky version 2.x, which is not on this device");
    press("Far 1.0.0");
    print("ok      a change that brings another one along, stops one or needs trust asks first");
}

fn conflicts() {
    press("Conflicts and mistakes: 1");
    shows("water · boil start");
    shows("Lava lamp sets = boil + 273.15 + size * 1000 Jars sets 40 °C");
    shows("Now: Jars (it is later)");
    fits_on_the_screen("conflicts");
    assert(boils() == 40.0);
    press("Use Lava lamp: ");
    until_boils(75.0);
    shows("Now: Lava lamp (you chose it)");
    press("Keep the original");
    until_boils(100.0);
    shows("Now: the original (you chose it)");
    press("Let the order decide");
    until_boils(40.0);
    press("Back");
    press("Pack: My mods");
    press("My mods 1.0.0 · 4 mods · in use");
    press("Load order");
    shows("1. Lava lamp");
    press("3. Jam");
    press("Earlier");
    shows("Jars has to stay before Jam, which needs it");
    press("1. Lava lamp");
    press("Later");
    shows("2. Lava lamp");
    until_boils(75.0);                                            // now it is the later one
    runs("ana.jars ana.lava-lamp ana.jam");
    press("Sort for me");
    press("Back");
    titled("My mods");
    print("ok      conflicts in plain words, each way out of them works, and so does the load order");
}

fn packs() {
    press("Back");
    titled("Packs");
    enter("Name of a new pack", "Volcano night");
    press("Make it from what is on now");
    titled("Volcano night");
    enter("Version", "1.1.0");
    enter("What it does", "Lava, ash and \"thunder\".");
    enter("Author", "Ana");
    press("Use this pack");
    shows("This pack is in use.");
    runs("ana.jars ana.lava-lamp ana.jam");
    fits_on_the_screen("a pack");
    press("Share as one file");
    shows("The file is shared/volcano-night-1.1.0.agonpack.");
    press("Copy as text, for someone who has the mods");
    press("Back");
    press("Take a pack from the clipboard");
    titled("Volcano night");
    assert(there("packs/volcano-night-2.json"));
    press("Delete this pack");
    shows("Delete the pack Volcano night? The mods stay.");
    press("Delete");
    titled("Packs");
    assert(!there("packs/volcano-night-2.json") && mods::active.file == "volcano-night");
    press("Mods");
    print("ok      packs: made from what is on, described, used, shared as a file and as text, deleted");
}

fn finding() {
    enter("Search", "ana");
    shows("Jars 1.0.0");
    hides("More about Honey");
    press("Show only");
    titled("Show only");
    shows("4 mods fit");
    press("On (");
    shows("3 mods fit");
    enter("Name for this search", "Mine on");
    press("Keep this search");
    press("Show all");
    titled("Mods");
    shows("More about Honey");
    press("Show only");
    press("Mine on");
    shows("Search|ana is:on");
    hides("Far 1.0.0");
    press("Sort: name");
    shows("Sort: last changed");
    press("Show only");
    press("Forget the search Mine on");
    press("Show all");
    while !is_there("Sort: name") { use_it("Sort: "); }
    press("Select several");
    press("Jars 1.0.0");
    press("Jam 1.0.0");
    shows("2 selected");
    enter("New label", "Kitchen");
    press("Give them this label");
    assert(mods::labels_of("ana.jars") == "kitchen" && mods::labels_of("ana.jam") == "kitchen");
    press("Turn off");
    runs("ana.lava-lamp");
    press("Turn on");
    press("Turn on");                                             // jam has graphics code: it asks
    runs("ana.jars ana.lava-lamp ana.jam");
    press("Done");
    print("ok      finding, sorting, keeping a search, and many mods at once");
}

fn goes_back(e: host::Event) -> bool { var one: host::Event[>..] = []; one.push(e); mods::steps(one, open); frame(); return one.len == 0; }    // Back or Esc: did we use it up?
fn stepping() {                                                   // the cross, Back and Esc go one step, and the first page closes
    press("More about Jars");
    press("Share it");
    titled("Share");
    press("x");
    titled("Jars");
    assert(goes_back(host::Event.Back));
    titled("Mods");
    press("Jars 1.0.0");
    titled("One moment");
    press("x");
    titled("Mods");
    assert(is_flipped("Jars 1.0.0") && !mods::closes());
    press("Make a mod");
    assert(goes_back(host::Event.Key { name: "esc", down: true, repeat: false, held: 0 }));
    titled("Mods");
    assert(!goes_back(host::Event.Key { name: "a", down: true, repeat: false, held: 0 }) && !goes_back(host::Event.Back) && !mods::closes());        // the shell closes the page then
    press("x");
    assert(mods::closes() && !mods::closes());
    open = false;
    assert(!goes_back(host::Event.Back));                          // no page of ours is there
    open = true;
    frame();
    titled("Mods");
    print("ok      the cross, Back and Esc: one page back, no to a question, and the first page closes");
}

fn until_shown(text: const u8[:]) { let began = host::now_ms(); while !is_there(text) && host::now_ms() - began < 5000.0 { frame(); sleep_ms(1); } shows(text); }
// This program has neither agonc nor mod.c: no code of a mod can run here, and the pages have to say so. What mod.c would tell is told by hand then.
fn until_hidden(text: const u8[:]) { let began = host::now_ms(); while is_there(text) && host::now_ms() - began < 5000.0 { frame(); sleep_ms(1); } hides(text); }
fn honest_about_code() {
    put("mods/ana.clock/mod.json", "{ 'name': 'Clock', 'version': '1.0.0', 'author': 'Ana' }");
    put("mods/ana.clock/world.goose", "fn on_tick() {}\n");
    mods::scan();
    until_shown("More about Clock");                              // off: nothing to say
    shows("Its graphics code does not run: the compiler is missing in this version of Agon");          // on, and it has a shader
    press("Clock 1.0.0");
    shows("Its code is being made ready and does not run yet.");
    until_shown("Its code does not run: the compiler is missing in this version of Agon");
    shows("No code of mods runs now: the compiler is missing in this version of Agon");
    press("More about Clock");
    titled("Clock");
    assert(is_flipped("On"));
    shows("Its code does not run: the compiler is missing in this version of Agon");
    fits_on_the_screen("a mod whose code does not run");

    mods::built("mod 0 ana.clock\n", "");                         // mod.c has the machine code: it still does not run
    until_shown("Its code does not run: ");
    mods::attached(true);                                         // now it does
    let began = host::now_ms();
    while is_there("Its code does not run") && host::now_ms() - began < 5000.0 { frame(); sleep_ms(1); }
    hides("Its code does not run");
    press("Back");
    hides("Its code does not run");
    shows("Not all code of mods runs now: ");                     // the newest job had no answer
    mods::attached(false);                                        // it ended
    until_shown("Its code does not run: ");

    let key = str(mods::wanted_key);                              // a unit from the cache, and a game without mod.c: nobody ever asks for it
    host::storage_write(str("cache/code/", key, "/said.txt"), "\n");
    host::storage_write(str("cache/code/", key, "/unit.c"), "int x;");
    mods::answered_key.clear();
    until_shown("Its code does not run: this version of Agon has no part that runs it");
    assert(mods::next_unit() == "int x;");                        // somebody asks
    until_shown("Its code is being made ready and does not run yet.");
    mods::built("", "no memory");                                 // refused: made once more, then it is told
    until_shown("Its code does not run: ");
    mods::built("mod 0 ana.clock\n", "");
    mods::attached(true);
    until_hidden("Its code");
    mods::fault(0, 0, "goose runtime error: index 7 out of bounds (length 3) (m0/world.goose:1)");
    until_shown("Clock: It was stopped: world.goose line 1: index 7 out of bounds (length 3)");
    press("Clock: It was stopped");
    shows("Its code does not run.");
    press("Delete Clock");
    press("Delete");
    titled("Mods");
    mods::attached(false);
    until_shown("More about Jars");
    hides("Clock 1.0.0");
    print("ok      a mod whose code does not run says so, in the list and on its own page, with the reason");
}

// What the game has no part for yet is told before a mod is turned on. Nobody reads matter/, parts/ and tools/ in this program.
struct Lamp { lumens: f32 = 0.0 }
fn honest_about_today() {
    shows("Agon does not show the world yet.");
    put("mods/ana.ice/mod.json", "{ 'name': 'Ice', 'version': '1.0.0', 'author': 'Ana' }");
    put("mods/ana.ice/parts/fan.json", "{ 'add': { 'fan': {} } }");
    put("mods/ana.ice/shaders/finish.glsl", "// none");
    put("mods/ana.smoke/mod.json", "{ 'name': 'Smoke', 'version': '1.0.0', 'author': 'Ana' }");
    put("mods/ana.smoke/world.goose", "fn on_part(p: agon::Part, t: agon::Tick) { agon::pour(p.at, 0.1, \"smoke\"); }\n");
    mods::scan();
    until_shown("Ice 1.0.0");
    shows("Does nothing yet: parts, shaders/finish.glsl");
    assert(data::read_items("matter").len == 0 && data::read_items("tools").len == 0);        // nobody asks for them in this program
    press("More about Ice");
    titled("Ice");
    shows("Does nothing yet: parts, shaders/finish.glsl");
    fits_on_the_screen("a mod that does nothing yet");
    press("Delete Ice");
    press("Delete");
    press("More about Smoke");
    shows("A part does nothing yet: materials, parts");
    var rows: data::Row<Lamp>[>..] = [];
    data::table(d, "light", rows);                                // as the renderer does it, once the world is drawn
    press("Delete Smoke");
    press("Delete");                                              // all data is read anew, and nobody has asked for light/ again yet: the page may not say the old sentence for a moment
    until_shown("Mods can change what you see");
    hides("Agon does not show the world yet.");
    print("ok      what this version has no part for is told, also for a mod that is off");
}

fn bin() {
    press("More about Far");
    press("Add to a pack");
    press("My mods");
    shows("Added to My mods.");
    press("Delete Far");
    shows("Delete Far? It stays in the bin for 7 days.");
    shows("The pack My mods uses it.");
    press("Delete");
    titled("Mods");
    hides("Far 1.0.0");
    assert(!there("mods/ana.far/mod.json"));
    press("Make a mod");
    press("Bin");
    shows("Bring back Far 1.0.0, deleted ");
    press("Bring back Far 1.0.0");
    assert(there("mods/ana.far/mod.json"));
    press("Back");
    press("Mods");
    shows("Far 1.0.0");
    print("ok      the bin gives back what was deleted");
}

fn sharing() {
    press("More about Jars");
    press("Share it");
    titled("Share");
    enter("Tags, with spaces between", "glass kitchen");
    enter("What it does", "Jars for honey.");
    press("Share it");
    shows("The file is shared/ana.jars-1.0.0.agonmod.");
    if find(read("mods/ana.jars/mod.json"), "[\"glass\", \"kitchen\"]") < 0 { print(read("mods/ana.jars/mod.json")); assert(false); }
    press("Back");
    press("Back");
    press("More about Honey");                                    // an example: a copy of my own keeps the credit
    press("Make my own copy");
    shows("Made from philipi.honey 1.0.0");
    press("Delete Honey");
    press("Delete");
    titled("Honey");                                             // back to the mod it was made from, the page before
    shows("1.0.0 by Philipi");
    press("Back");
    titled("Mods");
    shows("moon · philipi");                                     // one file, no version written: none is shown
    print("ok      sharing asks for what is missing; a copy keeps the credit");
}

fn after_a_crash() {
    let before = mods::running.len;
    host::storage_write("cache/starting", "x");
    mods::boot(all);
    open = false;                                                 // it comes by itself
    frame();
    titled("The last start did not work");
    runs("");
    press("Try again with all");
    assert(mods::running.len == before && ui::drawn.len == 0);
    host::storage_write("cache/starting", "x");
    mods::after_crash = true;
    mods::boot(all);
    frame();
    press("Play without mods");
    assert(mods::running.len == 0 && ui::drawn.len == 0 && !there("cache/starting"));
    mods::held = false;
    mods::pack_changed();
    frame();
    open = true;
    frame();
    print("ok      after a crash the game asks, on any page");
}

fn languages() {
    ui::german = true;
    mods::stale = true;
    press("Pack: ");
    titled("Pakete");
    ui::german = false;
    press("Mods");
    print("ok      a translation of text/ reaches the pages");
}

fn many() {                                                       // an open page with 500 mods
    for i in 500 { put(str("mods/zoe.m", i, "/mod.json"), str("{ 'name': 'Number ", i, "', 'version': '1.0.0', 'author': 'Zoe', 'tags': ['test'] }")); }
    mods::scan();
    ui::visible = 12;
    for again in 2 {
        let began = host::now_ms();
        var most = 0.0;
        for i in 600 {
            let from = host::now_ms();
            mods::stale = again == 1;
            ui::drawn.clear();
            mods::frame();
            most = max(most, host::now_ms() - from);
        }
        print("time    ", mods::installed.len, " mods, ", if again == 0 { "a page that nothing changes" } else { "a page made again each time" }, ": ", round((host::now_ms() - began) / 0.6) / 1000.0, " ms per frame, longest ", round(most * 100.0) / 100.0, " ms (made with every check)");
    }
    ui::visible = 1000000;
}

// ── the second device ───────────────────────────────────────────────────────────────────

fn drop_file(name: const u8[:]) { var here: u8[>..] = []; assert(env("PWD_OF_TEST", here)); drop(str(here, "/", name)); frame(); frame(); page(); }
fn second() {
    open = false;                                                 // a file from another app: it asks wherever the player is
    drop_file("broken.agonmod");
    titled("Mods from others");
    shows("broken.agonmod");
    shows("this file is damaged");
    press("OK");
    assert(ui::drawn.len == 0);
    drop_file("volcano-night-1.1.0.agonpack");
    shows("The pack Volcano night 1.1.0 by Ana");
    shows("Lava, ash and \"thunder\".");
    shows("3 mods, 3 of them new to you");
    shows("Jam uses its own graphics code.");
    fits_on_the_screen("a file");
    press("Not now");
    assert(ui::drawn.len == 0 && !there("packs/volcano-night.json") && mods::find_mod("ana.jam", "") < 0);
    drop_file("volcano-night-1.1.0.agonpack");
    open = true;
    press("Add and use it");
    titled("Volcano night");
    runs("ana.jars ana.lava-lamp ana.jam");
    until_boils(75.0);
    drop_file("volcano-night-1.1.0.agonpack");
    shows("3 mods, 0 of them new to you");
    press("Not now");
    print("ok      a file from others is only looked at until the player says yes; a damaged one is told");
}

fn templates() {                                                  // those of mods/sdk/templates/, as the game has them in its assets
    while !is_there("Make a mod") { press("Back"); }
    press("Make a mod");
    for name in ["change things", "landscape", "new material", "screen code", "small game", "translation", "world code", "world rules"] { shows(str("Start with: ", name)); }
    enter("Name of the new mod", "Dark syrup");
    enter("Your name", "Ana");
    press("Start with: new material");
    titled("Dark syrup");
    shows("A material of my own.");
    assert(is_flipped("On") && there("mods/ana.dark-syrup/matter/mine.json"));
    let file = read("mods/ana.dark-syrup/matter/mine.json");
    assert(find(file, "// what players read") > 0);               // the remarks are still there: they are the lesson
    var rows: data::Row<matter::MaterialRecipe>[>..] = [];
    data::table(d, "matter", rows);
    var syrup = false;
    for &x in rows { if x.name == "ana.dark-syrup:syrup" { syrup = x.value.name == "Syrup" && x.value.viscosity == 2.5 && round(x.value.melt_end as f64 * 100.0) == 24315.0; } }
    assert(syrup);
    for &p in data::problems(d) { if data::source(d, p.source).id == "ana.dark-syrup" { print(p.file, " ", p.line, " ", p.text); assert(false); } }
    use_it("On");
    press("Back");
    press("Mods");
    titled("Mods");
    print("ok      a new mod from a template: it is on, and its material is in the game");
}

fn ::main() {
    start();
    if args()[1] == "first" {
        make(); settings(); questions(); conflicts(); packs(); finding(); stepping(); honest_about_code(); honest_about_today(); bin(); sharing();
    } else { second(); }
    frame();
    runs("ana.jars ana.lava-lamp ana.jam");
    assert(boils() == 75.0);
    print("world ", data::world_hash(d), " ", data::screen_hash(d));
    if args()[1] == "first" { templates(); after_a_crash(); languages(); many(); }
    print("done");
}
