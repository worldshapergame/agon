// src/mods/together.goose (WS2): playing together. Everybody in a world has the mods of its host: the same ones, in the same order, with the same
// settings for everyone. The host tells what it uses and hands the files out; a guest looks at the list, says yes, fetches what is missing and
// gets its own pack back when it leaves. A change while guests are here reaches all of them in the same tick. And what world code writes into
// Shared goes to the screens of the guests.
// For players: docs/MULTIPLAYER.md §12. Plan: docs/plans/ws2-manager-packs-and-bridge.md §2.9.
//
// A set travels as one line, "agon-mods 1 <id> <world hash or -> <0 or 1: may guests keep their own screen mods> <name of the host>", and below it
// the pack as JSON, with what a guest wants to know before it says yes. The id is a hash of the JSON: the same id means the same mods.
import std;
import core;
import data;
import host;
import net;
import session;
import ui;
import .library;
import .order;
import .packs;
import .code;
import .live;
import .memory;
import .turns;
import .bridge;
import .pages;
import .mods;
namespace mods;

let ENGINE: u16 = 0xffff;                                         // in Say orders: from the game itself, not from a mod
let MOST_MODS: i64 = 1000;                                        // of a host
let WAIT_READY: f64 = 20000.0;                                    // milliseconds: then the host changes its mods without those who are still fetching
let WAIT_ON: f64 = 60000.0;                                       // and so long it waits for them before the change after that one
struct Item {                                                     // a mod of the host's set
    id: u8[..48] = "", version: u8[..16] = "", hash: u8[..64] = "", name: u8[..48] = "", author: u8[..32] = "", bytes: i64 = 0,
    code: bool = false, shaders: bool = false, patches: bool = false, here: bool = false, asked: i32 = 0,
}
root struct Set { id: u8[..16] = "", world: u8[..16] = "", host: u8[..32] = "", pack: u8[..48] = "", personal: bool = true, json: u8[>..] = [], items: Item[>..] = [] }
var used = Set { .. };                                            // what everybody here has now
var coming = Set { .. };                                          // what everybody gets next

fn copy_set(to: Set&, from: const Set&) {
    to.id = from.id; to.world = from.world; to.host = from.host; to.pack = from.pack; to.personal = from.personal;
    to.json.clear(); to.json.append(from.json);
    to.items.clear(); to.items.append(from.items);
}
fn clear_set(s: Set&) { s.id.clear(); s.world.clear(); s.json.clear(); s.items.clear(); }
fn item_with(s: const Set&, hash: const u8[:]) -> i64 { for i in s.items.len { if s.items[i].hash == hash { return i; } } return -1; }
fn item_named(s: const Set&, id: const u8[:]) -> i64 { for i in s.items.len { if s.items[i].id == id { return i; } } return -1; }
fn hex16(v: u64) -> u8[..16] {
    var t: u8[..16] = [];
    let digits: const u8[:] = "0123456789abcdef";
    for i in 16 { t.push(digits[(v >> (60 - i * 4)) & 15]); }
    return t;
}
fn for_everyone(m: const Installed&, setting: const u8[:]) -> bool { return data_text(data::member(paper(), data::member(paper(), paper_of(m, "settings"), setting), "for")) == "everyone"; }
fn is_personal(m: const Installed&) -> bool { return tagged(m, "for:me"); }             // it only changes what its own player sees and hears

// ── the set as text ─────────────────────────────────────────────────────────────────────

// Out of what runs here. Settings that are only for the host, and screen mods that a guest brought along, stay out.
fn make_set(all: Reach&, out: Set&) {
    clear_set(out);
    out.host.clear();
    data::say(out.host, my_name(all));
    out.personal = true;
    out.pack = active.name;
    data::js(out.json, str("{ 'name': ", quote(active.name), ", 'mods': ["));
    for &r in running {
        let hash = hash_of_mod(r.at);
        let m = installed[r.at];
        if visiting && item_named(used, m.id) < 0 { continue; }
        out.items.push(Item { id: m.id, version: m.version, hash: hash, name: m.name, author: m.author, bytes: m.bytes, code: m.code, shaders: m.shaders, patches: m.patches, here: true });
        if m.place == Place.Own { keep_copy(m.id, m.dir, hash); }                          // it may be another one tomorrow, and a guest wants this one
        data::js(out.json, str(if out.items.len > 1 { "," } else { "" }, "\n  { 'id': ", quote(m.id), ", 'version': ", quote(m.version), ", 'hash': 'b2:", hash, "', 'bytes': ", m.bytes));
        data::js(out.json, str(", 'name': ", quote(m.name), ", 'author': ", quote(m.author), ", 'brings': '", if m.code { "code " } else { "" }, if m.shaders { "shaders " } else { "" }, if m.patches { "patches" } else { "" }, "'"));
        var n = 0;
        for &c in active.chosen {
            if c.id != m.id || !for_everyone(m, c.name) { continue; }
            data::js(out.json, if n == 0 { ", 'settings': { " } else { ", " });
            n += 1;
            format(out.json, quote(c.name), ": ", c.value);
        }
        out.json.append(if n > 0 { " } }" } else { " }" });
    }
    data::js(out.json, "\n], 'choices': {");
    var n = 0;
    for &w in active.winners {
        if w.id.len > 0 && item_named(out, w.id) < 0 { continue; }
        format(out.json, if n > 0 { ", " } else { " " }, quote(w.field), ": ", quote(w.id));
        n += 1;
    }
    out.json.append(" } }\n");
    data::say(out.id, hex(core::hash_of(out.json))[..16]);
}
fn set_text(s: const Set&) -> u8[>..] { return str("agon-mods 1 ", s.id, " ", if s.world.len == 16 { s.world[..] } else { "-" }, " ", if s.personal { "1 " } else { "0 " }, s.host, "\n", s.json); }

// A list from another device: nothing in it is taken for granted.
fn read_set(out: Set&, text: const u8[:]) -> bool {
    clear_set(out);
    let line, json, two = split_once(text, '\n');
    let form, a, one = split_once(line, ' ');
    let version, b, _ = split_once(a, ' ');
    let id, c, _ = split_once(b, ' ');
    let world, e, _ = split_once(c, ' ');
    let personal, name, _ = split_once(e, ' ');
    if !one || !two || form != "agon-mods" || version != "1" || id.len != 16 || text.len > 4000000 { return false; }
    if hex(core::hash_of(json))[..16] != id { return false; }
    data::say(out.id, id);
    if world.len == 16 { data::say(out.world, world); }
    out.personal = personal == "1";
    out.host.clear();
    data::say(out.host, name);
    make_calm(out.host);
    out.json.append(json);
    var p = Pack { .. };
    if read_pack(p, json).len > 0 { return false; }
    out.pack = p.name;
    make_calm(out.pack);
    var nodes: data::Node[>..] = [];
    var pool: u8[>..] = [];
    let root, _, _ = data::parse(json, nodes, pool);
    let d = data::Doc { nodes: nodes, pool: pool };
    var fine = true;
    var bytes: i64 = 0;
    data::each(d, data::member(d, root, "mods")) { n =>
        var i = Item { .. };
        data::say(i.id, data::text_of(d, data::member(d, n, "id")));
        data::say(i.version, data::text_of(d, data::member(d, n, "version")));
        data::say(i.name, data::text_of(d, data::member(d, n, "name")));
        data::say(i.author, data::text_of(d, data::member(d, n, "author")));
        make_calm(i.name);
        make_calm(i.author);
        let hash = data::text_of(d, data::member(d, n, "hash"));
        if hash.starts_with("b2:") { data::say(i.hash, hash[3..]); }
        let _, whole = unhex(i.hash);
        let size = data::member(d, n, "bytes");
        let room = if size > 0 && nodes[size].is == data::Is.Number { nodes[size].number } else { -1.0 };
        if !valid_id(i.id) || !whole || !(room >= 0.0 && room <= MOST_BYTES as f64) || item_named(out, i.id) >= 0 { fine = false; }
        else { i.bytes = room as! i64; bytes += i.bytes; }
        let brings = data::text_of(d, data::member(d, n, "brings"));
        i.code = has_word(brings, "code");
        i.shaders = has_word(brings, "shaders");
        i.patches = has_word(brings, "patches");
        i.here = find_mod(i.id, i.hash) >= 0;
        out.items.push(i);
    };
    return fine && out.items.len <= MOST_MODS && out.items.len == p.entries.len && bytes <= 4 * MOST_BYTES;
}
fn make_calm<B>(t: B&) { for i in t.len { if t[i] < 32 { t[i] = 32; } } }                 // names from others: no line ends and the like

// ── the host ────────────────────────────────────────────────────────────────────────────

struct Heard { slot: u8 = 0, ready: u8[..16] = "", on: u8[..16] = "" }                    // what a guest said last: it has this set, it uses this set
var sharing = false;              var heard_from: Heard[>..] = [];    var wishes: u8[..64][>..] = [];
var asked_for: u32 = 0xffffffff;                                  // the state of `changes` that `coming` is made of
var offered_at: f64 = 0.0;        var switched_at: f64 = -1.0e9;      var news_waiting = false;

fn guests_here(all: Reach&) -> bool { for &p in session::people(all.s) { if !p.hosting { return true; } } return false; }
fn everybody(all: Reach&, id: const u8[:], uses: bool) -> bool {
    for &p in session::people(all.s) {
        if p.hosting { continue; }
        var yes = false;
        for &h in heard_from { if h.slot == p.who.slot && (h.on == id || (!uses && h.ready == id)) { yes = true; } }
        if !yes { return false; }
    }
    return true;
}
fn host_sync(all: Reach&) {
    if !sharing {
        sharing = true;
        heard_from.clear();
        wishes.clear();
        if !visiting || used.id.len == 0 { make_set(all, used); }                       // one who takes over from a host goes on with its mods
        used.world = hex16(data::world_hash(all.d));
        asked_for = 0xffffffff;
        tell_set(all, used);
        tell_world(all);
    }
    serve(all);
}
fn tell_set(all: Reach&, s: const Set&) {
    net::set_manifest(all.n, set_text(s));
    if s.world.len == 16 { session::keep(all.s, "mods:set", str(s.id, " ", s.world)); }  // in every snapshot, for those who come later
}
fn stop_sharing() {
    if !sharing { return; }
    sharing = false;
    host::storage_remove("cache/serve");
}

// Before the data of the host changes: guests need the new files first. False: not now, switch_together() will do it.
fn may_take() -> bool {
    let all = reach;
    guard all else { return true; }
    if !sharing || !guests_here(all) { return true; }
    if asked_for == changes { return false; }
    if !everybody(all, used.id, true) && host::now_ms() - switched_at < WAIT_ON { return false; }                  // somebody still works on the change before
    make_set(all, coming);
    asked_for = changes;
    offered_at = host::now_ms();
    if coming.id == used.id { asked_for = 0xffffffff; tell_set(all, used); return true; }                       // only something of the host's own
    tell_set(all, coming);
    return false;
}
fn after_take(all: Reach&) {                                      // the data is another one now
    if visiting || !sharing { return; }
    make_set(all, coming);
    if coming.id == used.id { return; }
    copy_set(used, coming);
    used.world = hex16(data::world_hash(all.d));
    asked_for = 0xffffffff;
    tell_set(all, used);
    tell_world(all);
}
// The world knows with which data it runs. `net` lets in only those who calculate with the same.
fn tell_world(all: Reach&) { session::submit_world(all.s, session::Command.UseMods { world_hash: data::world_hash(all.d) }, ENGINE); }
// In every tick of the host, before world code: what guests say, and the change itself. The next tick runs with the new data everywhere.
fn switch_together(all: Reach&) {
    for &o in session::orders(all.s) { match o.command { Say t => { if t.mod == ENGINE && t.what == session::Talk.Message { hear(o.from.slot, t.name, t.text); } }, _ => {} } }
    if !sharing || taken == changes || asked_for != changes { return; }
    if guests_here(all) && !everybody(all, coming.id, false) && host::now_ms() - offered_at < WAIT_READY { return; }
    if take_over(all.d) { news_waiting = true; }
    copy_set(used, coming);
    used.world = hex16(data::world_hash(all.d));
    asked_for = 0xffffffff;
    switched_at = host::now_ms();
    tell_set(all, used);
    tell_world(all);
    session::submit_world(all.s, of_engine(session::Talk.Note, ALL_PLAYERS, "#set", 0.0, str(used.id, " ", used.world)), ENGINE);
}
fn hear(slot: u8, what: const u8[:], text: const u8[:]) {
    if what == "#shared?" { share_all = true; return; }
    var at: i64 = -1;
    for i in heard_from.len { if heard_from[i].slot == slot { at = i; } }
    if at < 0 { at = heard_from.len; heard_from.push(Heard { slot: slot }); }
    if what == "#ready" { heard_from[at].ready.clear(); data::say(heard_from[at].ready, text); }
    if what == "#on" { heard_from[at].on.clear(); data::say(heard_from[at].on, text); }
}
fn of_engine(what: session::Talk, to: core::PlayerId, name: const u8[:], value: f64, bytes: const u8[:], mod: u16 = ENGINE) -> session::Command {
    var n: u8[..24] = [];
    var t: u8[..120] = [];
    data::say(n, name);
    data::say(t, bytes);
    return session::Command.Say { what: what, to: to, mod: mod, name: n, value: value, at: core::FinePos { .. }, text: t };
}

// Guests ask for files by hash. They only get what is in the set, one file per frame.
fn serve(all: Reach&) {
    var list: core::Hash[>..] = [];
    net::wanted(all.n, list);
    for h in list { let t = hex(h); if !contains_text(wishes[..], t) && wishes.len < MOST_MODS { wishes.push(t); } }
    if wishes.len == 0 { return; }
    let hash = wishes[0];
    wishes.remove_at(0);
    let a = item_with(used, hash);
    let b = item_with(coming, hash);
    if a < 0 && b < 0 { return; }
    let id = if a >= 0 { used.items[a].id } else { coming.items[b].id };
    let file = str("cache/serve/", hash, ".agonmod");
    if host::storage_time(file) == 0 {
        for i in installed.len { if installed[i].id == id && hash_of_mod(i as! i32) == hash { keep_copy(id, installed[i].dir, hash); break; } }
        let have, _ = hash_files(str("cache/serve/", hash, "/", id));
        if have != hash || !host::zip_make(str("cache/serve/", hash), file) { host::log(2, str("a guest wants ", id, ", but its files changed meanwhile")); return; }
    }
    var bytes: u8[>..] = [];
    let h, _ = unhex(hash);
    if host::storage_read(file, bytes) { net::offer(all.n, h, bytes); }
}
fn contains_text(list: const u8[..64][:], text: const u8[:]) -> bool { for &x in list { if x == text { return true; } } return false; }
fn keep_copy(id: const u8[:], dir: const u8[:], hash: const u8[:]) {
    let to = str("cache/serve/", hash, "/", id);
    if host::storage_time(to) == 0 { copy_files(dir, to); }
}

// ── a guest ─────────────────────────────────────────────────────────────────────────────

enum Stage { Nothing, Asking, Fetching, Prepared, Used }
var visiting = false;             var own_text: u8[>..] = [];     var own_file: u8[..64] = "";        // the player's own pack while the one of a host is used
var stage = Stage.Nothing;        var seen: u8[>..] = [];         var looked: f64 = 0.0;
var told_id: u8[..16] = "";       var told_world: u8[..16] = "";  // the set that everybody switched to, as the host told it
var said_ready: u8[..16] = "";    var said_on: u8[..16] = "";     var said_net = false;
var switch_now = false;           var said_yes = false;           // said_yes: the player waits, so the page tells how far it is
struct Agreed { hash: u8[..64] = "", engine: bool = false }
var agreed: Agreed[>..] = [];                                     // mods with graphics or engine code that the player said yes to: exactly these files
var asked_by: u8[..64] = "";      var trust_on = false;           // the key of the host whose mods the page asks about, and its switch "Always trust"
var visit_wrong: u8[..200] = "";                                  // why it did not work
var visit_chosen: Chosen[>..] = [];                               // the player's own settings for mods of the host, for this visit

fn guest_sync(all: Reach&, state: net::State) {
    let first = state == net::State.AskMods || state == net::State.Joining;              // not in the world yet
    for &o in session::talk(all.s) { match o.command {
        Say t => { if o.from.slot == 255 && t.mod == ENGINE && t.what == session::Talk.Note && t.name == "#set" { let id, world, _ = split_once(t.text, ' '); told_id.clear(); data::say(told_id, id); told_world.clear(); data::say(told_world, world); } },
        _ => {},
    } }
    if held { return; }                                           // first the player answers what happens after the crash
    if host::now_ms() - looked > 100.0 {
        looked = host::now_ms();
        look_at_set(all);
        if stage == Stage.Prepared && !first && told_id != coming.id {                  // one who came in the middle of a change
            var now: u8[>..] = [];
            if session::kept(all.s, "mods:set", now) && now[..].starts_with(coming.id) { told_id = coming.id; }
        }
    }
    if stage == Stage.Fetching { fetch_next(all); }
    if stage == Stage.Prepared {
        if first || told_id == coming.id { switch_now = true; }
        else if said_ready != coming.id { said_ready = coming.id; session::submit(all.s, of_engine(session::Talk.Message, WORLD, "#ready", 0.0, coming.id)); }
    }
    if !first { said_net = false; }
    if stage != Stage.Used { return; }
    if first && !said_net && !is_compiling() { said_net = true; net::ready(all.n, data::world_hash(all.d)); }
    if state == net::State.In && said_on != used.id { said_on = used.id; session::submit(all.s, of_engine(session::Talk.Message, WORLD, "#on", 0.0, used.id)); }
}
fn look_at_set(all: Reach&) {
    var text: u8[>..] = [];
    if !net::manifest(all.n, text) || text[..] == seen[..] { return; }
    seen.clear();
    seen.append(text);
    let before = coming.id;
    if !read_set(coming, text) { give_up(all, t(all, "set_damaged", "The list of mods from this world cannot be read.")); return; }
    if coming.id == before && stage != Stage.Nothing { return; }  // only its world hash is new
    if visiting && coming.id == used.id { used.world = coming.world; stage = Stage.Used; return; }
    asked_by = key_of_host(all);
    trust_on = false;
    let trusted = is_trusted(asked_by);
    let asks = has_question(trusted);
    said_yes = !asks && !visiting && trusted;                     // nobody was asked, but there may be a lot to fetch: the page shows it
    stage = if asks { Stage.Asking } else { Stage.Fetching };
}
// The mods of a host are on already, and its world is not here yet: the player's own world is still open, and world code of others must not touch it.
fn on_the_way(all: Reach&) -> bool { return visiting && session::role(all.s) != session::Role.Guest && net::status(all.n).state != net::State.Hosting; }
fn runs_here(i: const Item&) -> bool { for &r in running { if installed[r.at].id == i.id && hash_of_mod(r.at) == i.hash { return true; } } return false; }
fn is_warned(i: const Item&) -> bool {                            // graphics and engine code are never taken in silence
    if !i.shaders && !i.patches { return false; }
    let was = if visiting { item_named(used, i.id) } else { -1 };
    if was >= 0 && !i.patches && used.items[was].shaders { return false; }              // the same mod, and its author works on it
    for &a in agreed { if a.hash == i.hash { return false; } }
    return !runs_here(i);
}
fn has_question(trusted: bool) -> bool {                          // before the first visit: when anything is new. Later: only when it may do more than before
    for &i in coming.items { if is_warned(i) || (!visiting && !trusted && !is_here(i)) { return true; } }
    return false;
}
// "Always trust mods from this host". A name is easy to copy, so a host is known by its key: only it has the secret half (net::host_key).
fn key_of_host(all: Reach&) -> u8[..64] {                         // "" when nobody can say for certain who it is
    var text: u8[..64] = "";
    let key, known = net::host_key(all.n);
    let nobody = core::Hash { .. };
    if known && hex(key) != hex(nobody) { data::say(text, hex(key)); }
    return text;
}
fn is_trusted(key: const u8[:]) -> bool { for &h in book.trusted { if key.len == 64 && h.key == key { return true; } } return false; }
fn trust(key: const u8[:], name: const u8[:]) {
    if key.len != 64 || is_trusted(key) { return; }
    var h = Trusted { .. };
    data::say(h.key, key);
    data::say(h.name, name);
    book.trusted.push(h);
    write_book();
}
fn trust_no_more(key: const u8[:]) {
    var i = 0;
    while i < book.trusted.len { if book.trusted[i].key == key { book.trusted.remove_at(i); } else { i += 1; } }
    write_book();
}
fn twin_of(i: const Item&) -> i32 { for k in installed.len { if installed[k].id == i.id && hash_of_mod(k as! i32) == i.hash { return k as! i32; } } return -1; }
fn is_here(i: const Item&) -> bool { return i.here || twin_of(i) >= 0; }                 // perhaps as an example, or as an own mod

fn give_up(all: Reach&, why: const u8[:]) {
    visit_wrong.clear();
    data::say(visit_wrong, why);
    stage = Stage.Nothing;
    clear_set(coming);
    net::refuse(all.n);
}

// One step per frame: look for the same files here, ask for the others, unpack what came.
fn fetch_next(all: Reach&) {
    var missing = false;
    for &i in coming.items {
        if i.here { continue; }
        let to = str("cache/guest/", i.hash);
        if i.asked == 0 {
            let twin = twin_of(i);
            if twin >= 0 { i.here = copy_files(installed[twin].dir, str(to, "/", i.id)); if i.here { return; } }
            i.asked = 1;
            let h, _ = unhex(i.hash);
            net::fetch(all.n, h);
        }
        missing = true;
        let h, _ = unhex(i.hash);
        var bytes: u8[>..] = [];
        if !net::arrived(all.n, h, bytes) { continue; }
        i.here = unpack(i, bytes);
        if i.here { return; }
        i.asked += 1;
        if i.asked > 3 { give_up(all, with(t(all, "set_broken", "{1} arrived damaged three times."), i.name)); return; }
        net::fetch(all.n, h);
        return;
    }
    if missing { return; }
    scan();
    arrange();
    stage = Stage.Prepared;
}
fn unpack(i: const Item&, bytes: const u8[:]) -> bool {           // only when it is exactly what the list says
    let box = "cache/guest/box";
    let file = "cache/guest/box.agonmod";
    host::storage_remove(box);
    var fine = host::storage_write(file, bytes) && host::zip_open(file, box, i.bytes, MOST_FILES) && only_folder(box) == i.id;
    if fine { let hash, _ = hash_files(str(box, "/", i.id)); fine = hash == i.hash; }
    if fine { fine = copy_files(str(box, "/", i.id), str("cache/guest/", i.hash, "/", i.id)); }
    host::storage_remove(box);
    host::storage_remove(file);
    return fine;
}

// At the end of a frame: from here on this device has the mods of the host. The player's own pack stays in own_text and on the disk.
fn use_coming(all: Reach&) {
    switch_now = false;
    if stage != Stage.Prepared { return; }
    if !visiting {
        settle();                                                 // a slider of the own pack that has just moved
        write_pack(active, own_text);
        own_file = active.file;
        visit_chosen.clear();
        visiting = true;
    }
    copy_set(used, coming);
    dress();
    stage = Stage.Used;
}
fn check_visit(all: Reach&) {                                     // after the data was read
    var fine = running.len >= used.items.len;
    var who: u8[..200] = "";
    for i in used.items.len {
        if i < running.len && installed[running[i].at].id == used.items[i].id && hash_of_mod(running[i].at) == used.items[i].hash { continue; }
        fine = false;
        if who.len == 0 { data::say(who, used.items[i].name, ": ", if trouble_of(used.items[i].id).len > 0 { trouble_of(used.items[i].id) } else { "it cannot run here" }); }
    }
    let world = hex16(data::world_hash(all.d));
    let wanted = if told_id == used.id { told_world } else { used.world };
    if fine && (wanted.len != 16 || wanted == world) { used.world = world; return; }
    let why: u8[>..] = if fine { t(all, "set_other", "The same mods make another world here. Both sides need the same version of Agon.") } else { with(t(all, "set_cannot", "The mods of this world cannot run here. {1}"), who) };
    give_up(all, why);
}
// The set of the host, then the screen mods of the player and their own values for settings that are "for me".
fn dress() {
    var own = Pack { .. };
    read_pack(own, own_text);
    read_pack(active, used.json);
    active.file.clear();
    var i = 0;
    while i < active.chosen.len {                                 // a host has no say in these
        let at = find_mod(active.chosen[i].id, active.entries[entry_of(active, active.chosen[i].id)].hash);
        if at >= 0 && for_everyone(installed[at], active.chosen[i].name) { i += 1; } else { active.chosen.remove_at(i); }
    }
    if used.personal {
        for &e in own.entries {
            let at = find_mod(e.id, e.hash);
            if e.on && at >= 0 && entry_of(active, e.id) < 0 && is_personal(installed[at]) { active.entries.push(e); }
        }
    }
    for &c in own.chosen { put_own_value(c); }
    for &c in visit_chosen { put_own_value(c); }
    arrange();
    changes += 1;
}
fn put_own_value(c: const Chosen&) {
    let e = entry_of(active, c.id);
    let at = if e >= 0 { find_mod(c.id, active.entries[e].hash) } else { -1 };
    if at < 0 || (e < used.items.len && for_everyone(installed[at], c.name)) { return; }
    var i = 0;
    while i < active.chosen.len && !(active.chosen[i].id == c.id && active.chosen[i].name == c.name) { i += 1; }
    if i < active.chosen.len { active.chosen[i].value = c.value; } else { active.chosen.push(c); }
}
fn go_home() {                                                    // the own pack is back
    stage = Stage.Nothing;
    clear_set(coming);
    seen.clear(); told_id.clear(); said_ready.clear(); said_on.clear();
    var i = 0;
    while i < agreed.len { if agreed[i].engine { agreed.remove_at(i); } else { i += 1; } }        // a yes for graphics code lasts until the game ends, one for the engine for this visit
    switch_now = false;
    if !visiting { return; }
    visiting = false;
    clear_set(used);
    read_pack(active, own_text);
    active.file = own_file;
    arrange();
    changes += 1;
}

// The player changes something of their own while they are a guest: their screen mods, their own settings. It happens in their own pack.
fn begin_own() -> bool {
    if !visiting { return false; }
    visiting = false;
    read_pack(active, own_text);
    active.file = own_file;
    return true;
}
fn end_own(was: bool) {
    if !was { return; }
    write_pack(active, own_text);
    visiting = true;
    dress();
}
fn for_visit(id: const u8[:], name: const u8[:], value: const u8[:]) {                      // also for a mod that is not in the own pack
    var i = 0;
    while i < visit_chosen.len && !(visit_chosen[i].id == id && visit_chosen[i].name == name) { i += 1; }
    if i < visit_chosen.len { visit_chosen.remove_at(i); }
    if value.len == 0 { return; }
    var c = Chosen { .. };
    data::say(c.id, id);
    data::say(c.name, name);
    data::say(c.value, value);
    visit_chosen.push(c);
}
fn keep_guest(at: i32) -> bool {                                  // a mod that came with a visit stays on this device
    let m = installed[at];
    if !m.guest || !keep_in_store(m.dir, m.id, m.hash) { return false; }
    scan();
    arrange();
    return true;
}
fn clean_guests() {                                               // files of visits stay for 30 days, so that coming back costs nothing
    each_entry("cache/guest") { name, folder => if name.len != 64 || host::clock() - newest_file(str("cache/guest/", name)) > 30 * DAY { host::storage_remove(str("cache/guest/", name)); } };
}

// ── a world remembers its pack ──────────────────────────────────────────────────────────

// The section mods:pack of a world holds the pack it was used with last. When mods of it are off here, the player is asked once.
var world_text: u8[>..] = [];     var world_for: u32 = 0;         var world_looked: f64 = 0.0;    var world_asks = false;

fn world_sync(all: Reach&) {
    if visiting || held || host::now_ms() - world_looked < 500.0 { return; }
    world_looked = host::now_ms();
    var there: u8[>..] = [];
    let has = session::kept(all.s, "mods:pack", there);
    if !has { world_asks = false; }                               // that world was closed
    if has && there[..] != world_text[..] {                       // another world was opened
        world_asks = false;
        world_text.clear();
        world_text.append(there);
        world_for = 0;
        if off_here(world_text).len > 0 { world_asks = true; return; }
    }
    if world_asks || (has && world_for == changes) { return; }
    world_for = changes;
    var now: u8[>..] = [];                                         // a list of its own: the session may not hold on to a global one
    write_pack(active, now);
    session::keep(all.s, "mods:pack", now);
    world_text.clear();
    world_text.append(now);
}
fn off_here(text: const u8[:]) -> u8[>..] {                       // names of mods in this pack that are not on now
    var p = Pack { .. };
    var out: u8[>..] = [];
    if read_pack(p, text).len > 0 { return out; }
    for &e in p.entries { if e.on && !is_on(e.id) { format(out, if out.len > 0 { " · " } else { "" }, name_of(e.id), if find_mod(e.id, e.hash) < 0 && find_mod(e.id, "") < 0 { " (?)" } else { "" }); } }
    return out;
}
fn rows_world(all: Reach&) {
    var p = Pack { .. };
    read_pack(p, world_text);
    say_text(with(t(all, "world_pack", "This world was last used with the pack {1}. These mods of it are off now:"), p.name));
    say_text(off_here(world_text));
    for &e in p.entries { if e.on && find_mod(e.id, "") < 0 && find_mod(e.id, e.hash) < 0 { say_text(with(t(all, "needs_file", "{1} is not on this device."), e.id)); } }
    let end = widgets.len;
    put_button(Act.WorldPack, t(all, "world_yes", "Use the pack of this world"), "", 1);
    put_button(Act.WorldPack, t(all, "world_no", "Go on with mine"), "", 0);
    end_of_list(end);
}
fn answer_world(all: Reach&, yes: bool) {
    world_asks = false;
    if !yes { return; }
    var p = Pack { .. };
    read_pack(p, world_text);
    var packs: Listed[>..] = [];
    list_packs(packs);
    for &l in packs {                                             // the same pack is still here
        var mine = Pack { .. };
        if l.name != p.name || open_pack(mine, l.file).len > 0 { continue; }
        var whole = true;
        for &e in p.entries { let i = entry_of(mine, e.id); if e.on && (i < 0 || !mine.entries[i].on) { whole = false; } }
        if whole { let wrong = switch_to(l.file); return; }
    }
    p.file = free_file(p.name);
    if keep_pack(p) { let wrong = switch_to(p.file); }
}

// ── every frame ─────────────────────────────────────────────────────────────────────────

fn together(all: Reach&) {
    let state = net::status(all.n).state;
    world_sync(all);
    if state == net::State.Hosting { host_sync(all); return; }
    stop_sharing();
    if state == net::State.Off || state == net::State.Looking { if visiting || stage != Stage.Nothing || seen.len > 0 { go_home(); } return; }
    guest_sync(all, state);
}

// ── Shared, from world code to the screens of guests ────────────────────────────────────

// In pieces of 120 bytes, all of one state in the same tick. value: count of pieces × 4096 + number of this one.
let BUDGET: i64 = 34;                                             // bytes per tick for each guest: 2 KB a second (docs/MODDING.md §19)
let SAVED: i64 = 512;                                             // bytes a mod may save up. One that sent more waits alone, the others go on
let MOST_SHARED: i64 = 65536;
var share_next = 0;               var share_all = false;          var shared_asked = -1;
struct Got { mod: i32 = 0, at: i64 = 0, len: i64 = 0 }
var got: Got[>..] = [];           var got_bytes: u8[>..] = [];

fn ask_shared(all: Reach&) {                                      // after world code of this tick
    if !guests_here(all) { return; }
    var takers = 0;
    for &m in coded { if m.keeps[SHARED] && m.credit < SAVED { takers += 1; } }
    for i in coded.len { if coded[i].keeps[SHARED] && coded[i].credit < SAVED { coded[i].credit += max(BUDGET / takers, 1); } }
    if share_all {                                                // somebody is new here
        share_all = false;
        for i in coded.len { if coded[i].keeps[SHARED] { ask(KEEP, i, SHARED); } }
        return;
    }
    var most = 4;                                                 // of them per tick, in turns
    for _ in coded.len {
        if most == 0 { break; }
        share_next = (share_next + 1) % coded.len;
        if coded[share_next].keeps[SHARED] && coded[share_next].credit > 0 { most -= 1; ask(NEWS, share_next, SHARED); }          // else too much lately: later, and then only the newest
    }
}
fn send_shared(all: Reach&, mod: i32, bytes: const u8[:]) {
    var saved: u8[>..] = [];
    if coded[mod].place < 0 || !data::save_state(bytes, saved) { return; }
    if saved.len > MOST_SHARED { unknown_once(str("Shared is larger than 64 KB: guests do not get it"), coded[mod].id); return; }
    let count = (saved.len + 119) / 120;
    for i in count {
        session::submit_world(all.s, of_engine(session::Talk.Note, ALL_PLAYERS, "#shared", (count * 4096 + i) as f64, saved[i * 120..min(saved.len, i * 120 + 120)]), coded[mod].place as! u16);
    }
    coded[mod].credit -= saved.len + count * 40;
}
fn unknown_once(text: const u8[:], id: const u8[:]) {
    let whole = str(id, ": ", text);
    for &s in said_once { if s.text == whole { return; } }
    var s = Sentence { .. };
    data::say(s.text, whole);
    said_once.push(s);
    host::log(2, whole);
}
var said_once: Sentence[>..] = [];

fn hear_shared(all: Reach&) {                                     // before the screen code of a frame
    got.clear();
    got_bytes.clear();
    if session::role(all.s) != session::Role.Guest { return; }
    if shared_asked != units_begun && net::status(all.n).state == net::State.In {       // new code here starts with an empty Shared
        shared_asked = units_begun;
        for &m in coded { if m.keeps[SHARED] { session::submit(all.s, of_engine(session::Talk.Message, WORLD, "#shared?", 0.0, "")); break; } }
    }
    var place: i64 = -1;
    var next: i64 = 0;
    var start: i64 = 0;
    for &o in session::talk(all.s) { match o.command {
        Say t => { if o.from.slot == 255 && t.what == session::Talk.Note && t.name == "#shared" && t.value >= 0.0 && t.value < 16777216.0 {
            let n = t.value as! i64;
            if n & 4095 == 0 { place = t.mod; next = 0; start = got_bytes.len; }
            if t.mod == place && n & 4095 == next {
                got_bytes.append(t.text);
                next += 1;
                if next == n >> 12 { take_shared(place, start); place = -1; }
            }
        } },
        _ => {},
    } }
    for &g in got { ask(RESTORE, g.mod, SHARED); }
}
fn take_shared(place: i64, start: i64) {
    for i in coded.len {
        if coded[i].place != place || !coded[i].keeps[SHARED] { continue; }
        var at: i64 = -1;
        for k in got.len { if got[k].mod == i { at = k; } }
        if at < 0 { at = got.len; got.push(Got { mod: i as! i32 }); }
        got[at].at = start;
        got[at].len = got_bytes.len - start;
    }
}
fn give_shared(mod: i32, empty: const u8[:]) -> const u8[:] {
    restored.clear();
    for &g in got { if g.mod == mod && !data::load_state(got_bytes[g.at..g.at + g.len], empty, restored) { restored.clear(); } }
    return restored[..];
}

// ── the page ────────────────────────────────────────────────────────────────────────────

fn visit_asks() -> bool { return world_asks || visit_wrong.len > 0 || stage == Stage.Asking || (said_yes && stage == Stage.Fetching); }
fn rows_visit(all: Reach&) {                                      // docs/MULTIPLAYER.md §12, 3
    if visit_wrong.len > 0 {
        say_text(visit_wrong);
        let end = widgets.len;
        put_button(Act.VisitOver, t(all, "ok", "OK"));
        end_of_list(end);
        return;
    }
    if world_asks { rows_world(all); return; }
    var new = 0;
    var bytes: i64 = 0;
    for &i in coming.items { if !is_here(i) { new += 1; bytes += i.bytes; } }
    if stage == Stage.Fetching {
        say_text(with(t(all, "visit_fetching", "Fetching mods. Still missing: {1} ({2})"), str(new), megabytes(bytes)));
    } else {
        let what: u8[>..] = if visiting { t(all, "visit_change", "{1} changed the mods of this world. Now there are {2}.") } else { t(all, "visit_uses", "The world of {1} uses {2} mods.") };
        say_text(with(what, if coming.host.len > 0 { coming.host[..] } else { "?" }, str(coming.items.len)));
        if new > 0 { say_text(with(t(all, "visit_new", "{1} of them are new to you ({2})."), str(new), megabytes(bytes))); }
        var names: u8[>..] = [];
        for &i in coming.items { format(names, if names.len > 0 { " · " } else { "" }, i.name); }
        say_text(names);
        for &i in coming.items {
            if !is_warned(i) { continue; }
            if i.patches { say_text(with(t(all, "warn_engine", "{1} changes the engine. Only turn this on if you trust {2}."), i.name, i.author)); }
            if i.shaders { say_text(with(t(all, "warn_shaders", "{1} uses its own graphics code."), i.name)); }
        }
        say_text(t(all, "visit_home", "Your own mods come back when you leave."));
        if !visiting && asked_by.len > 0 && !is_trusted(asked_by) {
            put_toggle(Act.Trust, with(t(all, "visit_trust", "Always trust mods from {1}"), if coming.host.len > 0 { coming.host[..] } else { "?" }), trust_on);
            if trust_on { say_text(t(all, "visit_trust_but", "Mods with graphics or engine code still ask.")); }
        }
    }
    let end = widgets.len;
    let yes: u8[>..] = if visiting { t(all, "visit_stay", "Go on") } else { t(all, "visit_join", "Join") };
    let no: u8[>..] = if visiting { t(all, "visit_leave", "Leave") } else if stage == Stage.Fetching { t(all, "cancel", "Cancel") } else { t(all, "not_now", "Not now") };
    if stage == Stage.Asking { put_button(Act.VisitYes, yes); }
    put_button(Act.VisitNo, no);
    end_of_list(end);
}
fn answer_visit(all: Reach&, yes: bool) {
    if !yes { stage = Stage.Nothing; clear_set(coming); net::refuse(all.n); return; }
    for &i in coming.items { if is_warned(i) { agreed.push(Agreed { hash: i.hash, engine: i.patches }); } }
    if trust_on && key_of_host(all) == asked_by { trust(asked_by, if coming.host.len > 0 { coming.host[..] } else { "?" }); }
    said_yes = true;
    stage = Stage.Fetching;
}
// While the mods of a host are used the player may only change what is their own.
fn may_change(all: Reach&, w: const Widget&) -> bool {
    if !visiting { return true; }
    let yes = match w.act {
        ManyOn => false, ManyOff => false, ManyDelete => false, DeleteMod => false, CopyMod => false, UseVersion => false, Restart => false, UsePack => false, Update => false, UndoUpdate => false, Earlier => false, Later => false,
        SortForMe => false, TakeOut => false, Prefer => false, PreferOriginal => false, PreferLater => false, NewMod => false, TakeAndUse => false,
        Switch => { let at = shown_mod(w.arg); at >= 0 && item_named(used, w.arg) < 0 && is_personal(installed[at]) },
        Setting => { let name = if w.arg.starts_with("setting ") { w.arg[8..] } else { w.arg[..] }; let at = shown_mod(open_mod); at >= 0 && !for_everyone(installed[at], name) },
        Choose => { let name, _, _ = split_once(w.arg, ' '); let at = shown_mod(open_mod); at >= 0 && !for_everyone(installed[at], name) },
        _ => true,
    };
    if !yes { tell_text(with(t(all, "visit_fixed", "You use the mods of {1}. They cannot be changed until you leave; your own screen mods and settings can."), if used.host.len > 0 { used.host[..] } else { "?" })); }
    return yes;
}
