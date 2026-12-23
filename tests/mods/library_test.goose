// tests/mods/library_test.goose (WS2): what is on the device. Folders become mods with true tags, a damaged mod.json is named, files from others
// are looked at before anything is stored, a shared mod arrives with the same hash, deleted mods come back, versions compare as people expect.
import std;
import core from "../../src/core";       import host from "../../src/host";       import data from "../../src/data";       import gfx from "../../src/gfx";
import world from "../../src/world";     import solid from "../../src/solid";     import matter from "../../src/matter";   import logic from "../../src/logic";
import render from "../../src/render";   import ui from "../../src/ui";           import audio from "../../src/audio";     import build from "../../src/build";
import session from "../../src/session"; import net from "../../src/net";         import player from "../../src/player";   import mods from "../../src/mods";

fn put(path: const u8[:], text: const u8[:]) {                    // ' stands for a double quote
    var t: u8[>..] = [];
    data::js(t, text);
    assert(host::storage_write(path, t));
}
fn read(path: const u8[:]) -> u8[>..] { var t: u8[>..] = []; host::storage_read(path, t); return t; }
fn is_json(text: const u8[:]) -> bool {
    var nodes: data::Node[>..] = [];
    var pool: u8[>..] = [];
    nodes.push(data::Node { .. });
    let root, _, _ = data::parse(text, nodes, pool);
    return root > 0;
}
fn says(text: const u8[:], part: const u8[:]) -> bool { return find(text, part) >= 0; }
fn there(path: const u8[:]) -> bool { return host::storage_time(path) != 0; }
fn own(id: const u8[:]) -> const mods::Installed& {
    let i = mods::find_own(id);
    if i < 0 { print("no own mod ", id); }
    assert(i >= 0);
    return mods::installed[i];
}
fn tags(m: const mods::Installed&, wanted: const u8[:]) {         // each of these, and in front of a - not
    each_word(wanted) { w =>
        let not = w[0] == '-';
        let tag = if not { w[1..] } else { w };
        if mods::tagged(m, tag) == not { print(m.id, " has the tags ", mods::tags_of(m), "\nwanted ", w); assert(false); }
    };
}
fn count(place: mods::Place) -> i64 { var n = 0; for &m in mods::installed { if m.place == place { n += 1; } } return n; }

fn glow() {
    put("mods/ana.glow/mod.json", "{\n  // my first mod\n  'name': 'Glowing honey', 'version': '1.2.0', 'author': 'Ana', 'tags': ['Matter', 'night life'],\n  'needs': { 'philipi.honey': '^1.0' },\n}\n");
    put("mods/ana.glow/matter/glow.json", "{ 'change': { 'philipi.honey:honey': { 'glow': 3 } } }");
    put("mods/ana.glow/notes.txt", "for me");
}

fn scanning() {
    mods::scan();
    assert(count(mods::Place.Own) == 0 && count(mods::Place.Store) == 0);
    glow();
    put("mods/ben.view/mod.json", "{ 'name': 'View', 'permissions': ['mouse'], 'api': 1 }");
    put("mods/ben.view/screen.goose", "fn on_frame() {}\n");
    put("mods/ben.deep/mod.json", "{ 'name': 'Deep' }");
    put("mods/ben.deep/screen.goose", "fn on_frame() {}\n");
    put("mods/ben.deep/world.goose", "fn on_tick() {}\n");
    put("mods/ben.deep/shaders/matter.glsl", "");
    put("mods/ben.deep/patch/src/matter/heat.goose", "");
    put("mods/ben.sky/mod.json", "{ 'name': 'Sky' }");
    put("mods/ben.sky/shaders/sky.glsl", "");
    put("mods/ben.fish/mod.json", "{ 'name': 'Fish' }");
    put("mods/ben.fish/fish/pond.json", "{}");                    // a folder that another mod opened
    put("mods/ben.broken/mod.json", "{ 'name': 'Broken',\n  'version' '1.0.0' }");
    put("mods/ben.list/mod.json", "[1, 2]");
    put("mods/No Dots/mod.json", "{ 'name': 'Wrong place' }");
    put("mods/ben.bare/matter/a.json", "{}");
    put("mods/readme.txt", "not a mod");
    mods::scan();
    assert(count(mods::Place.Own) == 9);

    let g .= own("ana.glow");
    assert(g.name == "Glowing honey" && g.version == "1.2.0" && g.author == "Ana" && g.problem.len == 0 && !g.code && !g.shaders && !g.patches);
    tags(g, "matter night-life has:materials for:everyone needs:philipi.honey author:ana version:1.2.0 -has:code -for:me -Matter");
    tags(own("ben.view"), "has:code for:me permission:mouse api:1 -for:everyone");
    assert(mods::permitted(own("ben.view"), "mouse") && !mods::permitted(own("ben.view"), "engine"));
    tags(own("ben.deep"), "has:code has:shaders has:patches for:everyone -for:me");
    assert(own("ben.deep").code && own("ben.deep").shaders && own("ben.deep").patches);
    tags(own("ben.sky"), "has:shaders for:me -for:everyone");     // only shaders/matter.glsl changes the world
    tags(own("ben.fish"), "has:fish for:everyone");
    let bare .= own("ben.bare");
    assert(bare.name == "bare" && bare.author == "ben" && bare.version == "0.0.0" && bare.problem.len == 0);

    let broken .= own("ben.broken");
    assert(broken.problem.starts_with("mod.json line 2: ") && broken.name == "broken");
    assert(own("ben.list").problem == "mod.json line 1: it has to begin with {");
    for &m in mods::installed { if m.id == "No Dots" { assert(m.problem.starts_with("its folder has to be named author.name")); } }
    print("problems are told like this: ", broken.problem);
}

fn examples() {
    assert(count(mods::Place.Example) == 12);
    let i = mods::find_mod("philipi.honey", "");
    assert(i >= 0 && mods::installed[i].place == mods::Place.Example && mods::installed[i].name == "Honey");
    tags(mods::installed[i], "has:materials has:parts has:tools has:code for:everyone author:philipi");
    assert(!mods::throw_away(i));                                 // comes with the game
}

fn making() {
    let honey = mods::find_mod("philipi.honey", "");
    let id = mods::make_mod(mods::installed[honey].dir, "Hot Honey!", "Ana", "philipi.honey");
    assert(id == "ana.hot-honey");
    let m .= own(id);
    assert(m.name == "Hot Honey!" && m.author == "Ana" && m.version == "1.0.0" && mods::text_in(m, "based_on") == "philipi.honey");
    let text = read("mods/ana.hot-honey/mod.json");
    let before = read(str(mods::installed[mods::find_mod("philipi.honey", "")].dir, "/mod.json"));
    assert(text.len > before.len && is_json(text));        // still JSON
    tags(m, "has:materials has:parts has:tools has:code");
    assert(mods::make_mod("", "Hot honey", "Ana", "") == "ana.hot-honey-2");
    assert(mods::make_mod("", "", "", "") == "me.mod" && mods::make_mod("no/such/folder", "x", "y", "") == "");
    assert(!there("mods/y.x"));
    assert(mods::lacks(own("ana.glow")) == "" && mods::lacks(own("me.mod")) == "name, author, tags");
}

fn setting_values() {
    let was = "// a list\n{\n  \"name\": \"A\", // the name\n  \"tags\": [\"a\", { \"b\": [1, 2] }], \"version\" : \"1.0.0\"\n}\n";
    assert(mods::put_top(was, "name", "\"B\"") == "// a list\n{\n  \"name\": \"B\", // the name\n  \"tags\": [\"a\", { \"b\": [1, 2] }], \"version\" : \"1.0.0\"\n}\n");
    assert(mods::put_top(was, "tags", "[]") == "// a list\n{\n  \"name\": \"A\", // the name\n  \"tags\": [], \"version\" : \"1.0.0\"\n}\n");
    assert(mods::put_top(was, "version", "2") == "// a list\n{\n  \"name\": \"A\", // the name\n  \"tags\": [\"a\", { \"b\": [1, 2] }], \"version\" : 2\n}\n");
    assert(mods::put_top(was, "b", "true") == "// a list\n{\n  \"b\": true,\n  \"name\": \"A\", // the name\n  \"tags\": [\"a\", { \"b\": [1, 2] }], \"version\" : \"1.0.0\"\n}\n");
    assert(mods::put_top("{ }", "a", "1") == "{\n  \"a\": 1 }" && mods::put_top("", "a", "1") == "{\n  \"a\": 1\n}\n");
    assert(mods::put_top("{ \"a\": 1.5 }", "a", "2") == "{ \"a\": 2 }" && mods::put_top("{\"a\":true}", "a", "2") == "{\"a\":2}");
    assert(mods::put_top("{ \"a\": \"x, \\\" }\", \"b\": 1, }", "b", "2") == "{ \"a\": \"x, \\\" }\", \"b\": 2, }");
}

fn sharing() {
    let i = mods::find_own("ana.glow");
    let hash = mods::hash_of_mod(i);
    let size = mods::size_of_mod(i);
    let file = mods::share_mod(i);
    assert(hash.len == 64 && size > 0 && file == "shared/ana.glow-1.2.0.agonmod" && there(file) && !there("cache/share-mod"));

    assert(mods::look_into(file) && mods::offered.len == 1 && mods::offered_pack.len == 0);
    let o = mods::offered[0];
    assert(o.id == "ana.glow" && o.hash == hash && o.bytes == size && o.at.name == "Glowing honey" && o.at.version == "1.2.0");
    assert(count(mods::Place.Store) == 0 && !there("store"));    // nothing is stored before a yes
    mods::drop_offer();
    assert(mods::offered.len == 0 && !there("cache/import"));

    host::storage_remove("mods/ana.glow");                        // as on another device
    mods::scan();
    assert(mods::look_into(file) && !mods::offered[0].have && mods::take_offer());
    let got = mods::find_mod("ana.glow", hash);
    assert(got >= 0 && mods::installed[got].place == mods::Place.Store && mods::installed[got].name == "Glowing honey" && there(str("store/", hash, ".agonmod")));
    let again, _ = mods::hash_files(mods::installed[got].dir);
    assert(again == hash);
    tags(mods::installed[got], "matter has:materials for:everyone needs:philipi.honey");
    assert(mods::look_into(file) && mods::offered[0].have && mods::take_offer() && count(mods::Place.Store) == 1);         // a second time changes nothing

    host::storage_remove("cache");                                // the player may empty the cache at any time
    mods::scan();
    assert(mods::find_mod("ana.glow", hash) >= 0);
}

// Files that are no mods, damaged ones, and ones that want to write somewhere else.
fn refused() {
    fn wrong(file: const u8[:], why: const u8[:]) {
        if mods::look_into(file) || mods::offered.len > 0 || !says(mods::offered_wrong, why) { print(file, ": ", mods::offered_wrong, "\nwanted: ", why); assert(false); }
        print("refused: ", mods::offered_wrong);
    }
    let stored = count(mods::Place.Store);
    wrong("shared/nothing.agonmod", "damaged");
    put("in/words.agonmod", "hello");
    wrong("in/words.agonmod", "damaged");
    let whole = read("shared/ana.glow-1.2.0.agonmod");
    host::storage_write("in/half.agonmod", whole[..whole.len / 2]);
    wrong("in/half.agonmod", "damaged");
    var bent = whole;                                             // the same length, another content: the checksum in the file tells
    bent[60] = bent[60] ^ 85;
    bent[80] = bent[80] ^ 85;
    host::storage_write("in/bent.agonmod", bent);
    wrong("in/bent.agonmod", "damaged");

    put("cache/make/xx/evil.goose", "fn on_tick() {}\n");         // a path that leaves the folder
    assert(host::zip_make("cache/make", "in/evil.agonmod"));
    var evil = read("in/evil.agonmod");
    for i in evil.len - 3 { if evil[i] == 'x' && evil[i + 1] == 'x' && evil[i + 2] == '/' { evil[i] = '.'; evil[i + 1] = '.'; } }
    host::storage_write("in/evil.agonmod", evil);
    wrong("in/evil.agonmod", "damaged");
    assert(!there("cache/evil.goose") && !there("cache/import/evil.goose"));
    host::storage_remove("cache/make");

    put("cache/make/mod.json", "{ 'name': 'Loose' }");            // the files alone: then the name of the file has to say whose they are
    assert(host::zip_make("cache/make", "in/my mod.agonmod") && host::zip_make("cache/make", "in/eva.loose-2.0.agonmod") && host::zip_make("cache/make", "in/eva.loose.agonmod"));
    wrong("in/my mod.agonmod", "the file has to be named like philipi.honey-1.0.0.agonmod, and this one is \"my mod.agonmod\"");
    assert(mods::look_into("in/eva.loose-2.0.agonmod") && mods::offered[0].id == "eva.loose");
    assert(mods::look_into("in/eva.loose.agonmod") && mods::offered[0].id == "eva.loose");
    host::storage_remove("cache/make");
    put("cache/make/eva.bad/mod.json", "{ 'name': }");
    assert(host::zip_make("cache/make", "in/eva.bad-1.0.agonmod"));
    wrong("in/eva.bad-1.0.agonmod", "eva.bad: mod.json line 1: ");
    host::storage_remove("cache/make");
    mods::drop_offer();
    mods::scan();
    assert(count(mods::Place.Store) == stored);
}

fn several() {                                                    // a pack: its text and the mods in it
    put("cache/make/pack.json", "{ 'name': 'Two' }");
    put("mods/eva.one/mod.json", "{ 'name': 'One', 'version': '1.0.0' }");
    put("mods/eva.two/mod.json", "{ 'name': 'Two', 'version': '3.0.0' }");
    mods::scan();
    assert(mods::share_mod(mods::find_own("eva.one"), "cache/make") == "cache/make/eva.one-1.0.0.agonmod" && mods::share_mod(mods::find_own("eva.two"), "cache/make").len > 0);
    assert(host::zip_make("cache/make", "in/two.agonpack"));
    let before = count(mods::Place.Store);
    assert(mods::look_into("in/two.agonpack") && mods::offered.len == 2 && says(mods::offered_pack, "Two"));
    assert(mods::take_offer() && count(mods::Place.Store) == before + 2);
    host::storage_remove("cache/make");
}

fn bin() {
    glow();
    mods::scan();
    let i = mods::find_own("ana.glow");
    let hash = mods::hash_of_mod(i);
    assert(mods::throw_away(i) && mods::find_own("ana.glow") < 0 && !there("mods/ana.glow/mod.json"));
    var times: u8[..40][>..] = [];
    mods::each_entry("bin") { name, folder => var t: u8[..40] = []; data::say(t, name); times.push(t); };
    assert(times.len == 1);
    mods::empty_bin();
    assert(there(str("bin/", times[0], "/mods/ana.glow/mod.json")));                         // it is not seven days old
    assert(mods::bring_back(times[0]) && mods::hash_of_mod(mods::find_own("ana.glow")) == hash && !there(str("bin/", times[0])));

    let s = mods::find_mod("eva.two", mods::hash_of_mod(mods::find_own("eva.two")));        // one from the store
    let stored = mods::installed[s];
    assert(stored.place == mods::Place.Store && mods::throw_away(s) && !there(str("store/", stored.hash, ".agonmod")));
    times.clear();
    mods::each_entry("bin") { name, folder => var t: u8[..40] = []; data::say(t, name); times.push(t); };
    assert(mods::bring_back(times[0]) && mods::find_mod("eva.two", stored.hash) >= 0);

    assert(mods::throw_away(mods::find_own("ana.glow")));         // somebody made a new one with the same name meanwhile
    glow();
    times.clear();
    mods::each_entry("bin") { name, folder => var t: u8[..40] = []; data::say(t, name); times.push(t); };
    assert(!mods::bring_back(times[0]) && there(str("bin/", times[0])));
    let old = str("bin/", host::clock() - 8 * mods::DAY);
    put(str(old, "/mods/ana.old/mod.json"), "{}");
    put("bin/notes/x.txt", "something else");
    mods::empty_bin();
    assert(!there(old) && !there("bin/notes") && there(str("bin/", times[0])));
}

fn versions() {
    assert(mods::newer("1.10.0", "1.9.9") && mods::newer("2.0", "1.99.99") && !mods::newer("1.2", "1.2.0") && !mods::newer("1.2.0", "1.2") && mods::newer("1.2.1", "1.2"));
    let yes: u8[..12][2][] = [["1.2.0", "*"], ["1.2.0", ""], ["1.2.0", ">=1.2"], ["2.0.0", ">=1.2"], ["1.9.0", "^1.2"], ["1.2.7", "1.2.x"], ["1.2.7", "1.2"], ["1.2.0", "1.2.0"], ["1.5.0", " >= 1.2"]];
    let no: u8[..12][2][] = [["1.1.9", ">=1.2"], ["2.0.0", "^1.2"], ["1.1.0", "^1.2"], ["1.3.0", "1.2.x"], ["1.2.1", "1.2.0"], ["1.2.0", "new"]];
    for &p in yes { if !mods::fits_range(p[0], p[1]) { print(p); assert(false); } }
    for &p in no { if mods::fits_range(p[0], p[1]) { print(p); assert(false); } }
    assert(mods::range_in_words(">=1.2") == "1.2 or newer" && mods::range_in_words("^1.2") == "1.2 or newer, below 2" && mods::range_in_words("1.2.x") == "version 1.2.x" && mods::range_in_words("*") == "");
    for name in ["ana.glow", "a.b", "a-1.b-2"] { assert(mods::valid_id(name)); }
    for name in ["ana", "Ana.glow", "ana.glow.more", "ana.", ".glow", "ana.my glow", "a/b.c", "", "..", "ana.glow.."] { if mods::valid_id(name) { print(name); assert(false); } }
}

fn many() {                                                       // as many as a collector may have
    for i in 200 {
        let dir = str("mods/many.m", i);
        put(str(dir, "/mod.json"), str("{ 'name': 'Number ", i, "', 'version': '1.", i, ".0', 'author': 'Many', 'tags': ['test', 'group", i % 7, "'], 'needs': { 'many.m0': '*' } }"));
        put(str(dir, "/matter/a.json"), "{}");
        put(str(dir, "/world.goose"), "fn on_tick() {}\n");
    }
    let began = host::now_ms();
    mods::scan();
    let scanned = host::now_ms();
    for i in mods::installed.len { mods::hash_of_mod(i as! i32); }
    print(mods::installed.len, " mods: reading them all takes ", scanned - began, " ms, the hashes of all their files ", host::now_ms() - scanned, " ms");
    assert(count(mods::Place.Own) >= 200);
}

fn ::main() {
    assert(host::init());
    scanning();
    examples();
    making();
    setting_values();
    sharing();
    refused();
    several();
    bin();
    versions();
    many();
    print("ok");
}
