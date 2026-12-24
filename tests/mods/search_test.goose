// tests/mods/search_test.goose (WS2): every filter of docs/MODDING.md §16 with its opposite, free words, sorting, chips.
import std;
import core from "../../src/core";       import host from "../../src/host";       import data from "../../src/data";       import gfx from "../../src/gfx";
import world from "../../src/world";     import solid from "../../src/solid";     import matter from "../../src/matter";   import logic from "../../src/logic";
import render from "../../src/render";   import ui from "../../src/ui";           import audio from "../../src/audio";     import build from "../../src/build";
import session from "../../src/session"; import net from "../../src/net";         import player from "../../src/player";   import mods from "../../src/mods";
import .device;

fn put(path: const u8[:], text: const u8[:]) { device::put(path, text); }                 // ' stands for a double quote
fn at(id: const u8[:]) -> i32 { let i = mods::find_mod(id, ""); if i < 0 { print("no mod ", id); } assert(i >= 0); return i; }
fn finds(d: const data::Store&, words: const u8[:], sort_by: mods::Sort, wanted: const u8[:]) {
    var found: i32[>..] = [];
    mods::find_mods(d, words, sort_by, found);
    var got: u8[>..] = [];
    for i in found { let author, name, _ = split_once(mods::installed[i].id, '.'); if author != "philipi" { format(got, if got.len > 0 { " " } else { "" }, name); } }       // without the examples of the game
    if got != wanted { print("search: ", words, "\nfound:  ", got, "\nwanted: ", wanted); assert(false); }
}
// The filter finds exactly these, and with a - exactly the others.
fn both(d: const data::Store&, words: const u8[:], wanted: const u8[:], others: const u8[:]) {
    finds(d, words, mods::Sort.Name, wanted);
    finds(d, str("-", words), mods::Sort.Name, others);
}

fn ::main() {
    assert(host::init());
    put("base/matter/all.json", "{ 'add': { 'water': { 'boil_start': '100 °C' } } }");
    mods::base_dir.clear();
    data::say(mods::base_dir, "base");
    put("mods/ana.lava/mod.json", "{ 'name': 'Lava', 'version': '1.0.0', 'author': 'Ana B', 'tags': ['matter', 'Fire'], 'about': 'Hot and slow.', 'api': 1, 'game': '>=7.0' }");
    put("mods/ana.lava/matter/a.json", "{ 'change': { 'water': { 'boil_start': 350 } } }");
    put("mods/ben.view/mod.json", "{ 'name': 'Night view', 'version': '0.3.0', 'author': 'Ben', 'tags': ['graphics'], 'permissions': ['shaders'], 'api': 2 }");
    put("mods/ben.view/shaders/sky.glsl", "void main() {}");
    put("mods/ben.cook/mod.json", "{ 'name': 'Cook', 'version': '2.1.0', 'author': 'Ben', 'tags': ['food', 'matter'], 'needs': { 'ana.jars': '*' }, 'game': '^0.0' }");
    put("mods/ben.cook/world.goose", "fn on_tick() {}\n");
    put("mods/ana.jars/mod.json", "{ 'name': 'jars', 'version': '1.0.0', 'author': 'Ana B', 'tags': ['library'] }");
    var big: u8[>..] = [];
    big.resize(1500000, 7);
    assert(host::storage_write("mods/ana.jars/sounds/jar.ogg", big));
    put("mods/eva.ice/mod.json", "{ 'name': 'Ice', 'version': '1.0.0', 'author': 'Eva', 'tags': ['matter'] }");
    put("mods/eva.ice/matter/a.json", "{ 'change': { 'water': { 'boil_start': 340 } } }");
    mods::first_look();
    let first = mods::share_mod(at("eva.ice"));
    put("mods/eva.ice/mod.json", "{ 'name': 'Ice', 'version': '1.1.0', 'author': 'Eva', 'tags': ['matter'] }");
    mods::first_look();
    let second = mods::share_mod(at("eva.ice"));
    host::storage_remove("mods/eva.ice");
    assert(mods::look_into(first) && mods::take_offer());
    mods::turn_on(at("eva.ice"));                                 // the pack has 1.0.0, then 1.1.0 arrives
    assert(mods::look_into(second) && mods::take_offer());
    mods::arrange();
    let night = mods::new_pack("Night pack", "Ana", false);
    assert(mods::switch_to(night) == "");
    mods::turn_on(at("ben.view"));
    assert(mods::switch_to("my-mods") == "");
    mods::turn_on(at("ben.cook"));
    put("mods/ana.wet/matter/a.json", "{ 'change': { 'water': { 'boil_start': 330 } } }");
    mods::first_look();
    mods::turn_on(at("ana.wet"));
    mods::label("ana.jars", "testing", true);
    mods::costs.push(mods::Cost { id: "ben.cook", tick: 0.4, frame: 0.3 });
    var d = data::Store { .. };
    var s: data::Source[>..] = [];
    mods::sources(s);
    data::open(d, s, "");
    assert(data::conflicts(d).len == 1);                          // ice and wet say something else about water

    finds(d, "", mods::Sort.Name, "cook ice jars lava view wet");         // one row for a mod, also with two versions
    both(d, "is:on", "cook ice jars wet", "lava view");           // view is broken for this game and in another pack
    both(d, "is:off", "lava view", "cook ice jars wet");
    both(d, "is:mine", "cook jars lava view wet", "ice");
    both(d, "is:update", "ice", "cook jars lava view wet");
    both(d, "is:conflict", "ice wet", "cook jars lava view");
    both(d, "is:unused", "lava", "cook ice jars view wet");
    both(d, "is:new", "lava", "cook ice jars view wet");          // never turned on
    both(d, "tag:matter", "cook ice lava", "jars view wet");
    both(d, "tag:fire", "lava", "cook ice jars view wet");
    both(d, "tag:testing", "jars", "cook ice lava view wet");     // labels are tags too
    both(d, "label:test", "jars", "cook ice lava view wet");
    both(d, "author:ana", "jars lava wet", "cook ice view");
    both(d, "has:code", "cook", "ice jars lava view wet");
    both(d, "has:shaders", "view", "cook ice jars lava wet");
    both(d, "has:materials", "ice lava wet", "cook jars view");
    both(d, "for:everyone", "cook ice lava wet", "jars view");
    both(d, "for:me", "jars view", "cook ice lava wet");
    both(d, "needs:ana.jars", "cook", "ice jars lava view wet");
    both(d, "needs:jars", "cook", "ice jars lava view wet");
    both(d, "permission:shaders", "view", "cook ice jars lava wet");
    both(d, "api:1", "lava", "cook ice jars view wet");
    both(d, "version:1", "ice jars lava", "cook view wet");
    both(d, "game:0.0.3", "cook ice jars view wet", "lava");
    both(d, "game:7.1", "ice jars lava view wet", "cook");
    both(d, "size:<1MB", "cook ice lava view wet", "jars");
    both(d, "size:>1.2MB", "jars", "cook ice lava view wet");
    both(d, "size:small", "cook ice lava view wet", "jars");
    both(d, "cost:>0.5ms", "cook", "ice jars lava view wet");
    both(d, "pack:night", "view", "cook ice jars lava wet");
    both(d, "pack:my", "cook ice jars wet", "lava view");
    both(d, "slow", "lava", "cook ice jars view wet");            // a word of its text
    both(d, "NIGHT", "view", "cook ice jars lava wet");
    finds(d, "tag:matter author:ben is:on", mods::Sort.Name, "cook");       // all of them have to fit
    finds(d, "matter -is:on", mods::Sort.Name, "lava");
    finds(d, "tag:", mods::Sort.Name, "cook ice jars lava view wet");       // still typing
    finds(d, "size:<", mods::Sort.Name, "cook ice jars lava view wet");
    finds(d, "is:nonsense", mods::Sort.Name, "");
    finds(d, "nothing like this", mods::Sort.Name, "");
    mods::turn_on(at("ana.lava"));
    both(d, "is:error", "lava", "cook ice jars view wet");

    finds(d, "", mods::Sort.Author, "jars lava wet cook view ice");
    finds(d, "is:on", mods::Sort.Order, "ice jars cook wet lava");          // lava is on and does not run
    finds(d, "is:on", mods::Sort.Used, "lava wet cook jars ice");
    finds(d, "", mods::Sort.Cost, "cook ice jars lava view wet");
    var found: i32[>..] = [];
    mods::find_mods(d, "author:ana", mods::Sort.Size, found);
    assert(mods::installed[found[0]].id == "ana.jars");
    finds(d, "is:mine -author:ana", mods::Sort.Changed, "cook view");
    assert(mods::count_mods(d, "is:on") == 5 && mods::count_mods(d, "is:update") == 1);

    var top: mods::TagCount[>..] = [];
    mods::top_tags(top, 4);
    assert(top.len == 4 && top[0].tag == "matter" && top[0].mods >= 3 && top[0].mods >= top[1].mods && top[2].mods >= top[3].mods);
    mods::save_search("My fire", "tag:fire is:off");
    mods::save_search("Second", "is:on");
    mods::save_search("My fire", "tag:fire");
    mods::first_look();
    assert(mods::book.chips.len == 2 && mods::book.chips[0].name == "My fire" && mods::book.chips[0].words == "tag:fire");
    mods::save_search("My fire", "");
    assert(mods::book.chips.len == 1);

    for i in 500 { put(str("mods/many.m", i, "/mod.json"), str("{ 'name': 'Number ", i, "', 'tags': ['test', 'group", i % 7, "'], 'about': 'One of very many mods, with a text of usual length.' }")); }
    mods::first_look();
    let began = host::now_ms();
    mods::find_mods(d, "usual group3", mods::Sort.Name, found);
    let one = host::now_ms();
    assert(found.len >= 71);
    mods::find_mods(d, "is:unused", mods::Sort.Name, found);
    print("search in ", mods::installed.len, " mods: ", one - began, " ms for two words, ", host::now_ms() - one, " ms when all packs have to be read");
    print("ok");
}
