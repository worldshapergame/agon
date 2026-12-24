// tests/mods/together.goose (WS2): the program of together_test.py: one device, host or guest, with the real src/mods, src/data and src/host in the
// frame order of src/main/game.goose. session, net and ui are doubles (TOGETHER in doubles.py). It follows a script, one line after the other.
import std;
import os;
import core from "../../src/core";       import host from "../../src/host";       import data from "../../src/data";       import gfx from "../../src/gfx";
import world from "../../src/world";     import solid from "../../src/solid";     import matter from "../../src/matter";   import logic from "../../src/logic";
import render from "../../src/render";   import ui from "../../src/ui";           import audio from "../../src/audio";     import build from "../../src/build";
import session from "../../src/session"; import net from "../../src/net";         import player from "../../src/player";   import mods from "../../src/mods";
namespace test;

var d = data::Store { .. };       var w = world::World { .. };      var m = matter::Matter { .. };
var c = logic::Circuit { .. };    var s = session::Session { .. };  var n = net::Net { .. };
var u = ui::Ui { .. };            var b = build::Builder { .. };    var r = render::Renderer { .. };
var a = audio::Mixer { .. };      var view = core::View { .. };     var lists = mods::Lists { .. };
var all = mods::Reach { d: d, w: w, m: m, c: c, s: s, n: n, u: u, b: b, r: r, a: a, view: view, lists: lists };
extern fn wire_open(path: const u8[:], listens: bool) -> bool = "wire_open";

var script: u8[>..] = [];         var line = 0;                     var frames = 0;               var began: f64 = 0.0;
var waits: u8[..200] = "";        var pressed: u8[..200] = "";      var open = false;             var ticks = 0;

export "together_boot" fn boot() -> bool {                        // script, name of the player, the socket, "listen" or not
    read_file(args()[1], script);
    host::init();
    data::say(net::name, args()[2]);
    session::alone(net::name);
    if args().len > 3 && !wire_open(args()[3], args()[4] == "listen") { print("BAD: no wire"); return false; }
    let fine = mods::boot(all);
    session::reload(s, d);
    return fine;
}
fn shown(text: const u8[:]) -> bool { for &x in ui::drawn { if x.text.starts_with(text) { return true; } } return false; }
fn page() { for &x in ui::drawn { print("  | ", x.what, " ", x.text, if x.what == "toggle" && x.on { " (on)" } else { "" }); } }
fn is_so(what: const u8[:]) -> bool {
    let word, rest, _ = split_once(what, ' ');
    if word == "state" { return str(net::double_state).ends_with(rest); }
    if word == "shown" { return shown(rest); }
    if word == "gone" { return !shown(rest); }
    if word == "word" { for i in net::words.len { if net::words[i].text == rest { net::words.remove_at(i); return true; } } return false; }
    if word == "quiet" { return !mods::is_compiling() && mods::taken == mods::changes; }
    if word == "runs" { for &x in mods::running { if mods::installed[x.at].id == rest { return true; } } return false; }
    if word == "same" { return mods::everybody(all, mods::used.id, true) && mods::taken == mods::changes; }              // the host: all have what I have
    print("BAD: until ", what);
    return true;
}
export "together_step" fn step() -> i32 {
    if frames > 0 { frames -= 1; return 1; }
    if pressed.len > 0 { if ui::press.len > 0 { print("BAD: there is nothing to press called ", pressed); page(); return 0; } pressed.clear(); return 1; }
    if waits.len > 0 {
        if is_so(waits) { waits.clear(); }
        else if host::now_ms() - began > 25000.0 { print("BAD: never ", waits, "; ", net::double_state, " ", mods::stage, " tick ", session::double_tick, " ", mods::visit_wrong); page(); return 0; }
        else { return 1; }
    }
    let lines = split(script[..], '\n');
    while line < lines.len {
        let l = trim(lines[line]);
        line += 1;
        let word, rest, _ = split_once(l, ' ');
        let first, more, _ = split_once(rest, ' ');
        if word == "frame" { let v, _ = parse_int(rest); frames = v - 1; return 1; }
        if word == "until" { waits.clear(); data::say(waits, rest); began = host::now_ms(); return 1; }
        if word == "press" { ui::press.clear(); data::say(ui::press, rest); data::say(pressed, rest); return 1; }
        if word == "stop" { return 2; }
        if word == "say" { print(rest); }
        if word == "tell" { net::wire_send(87, rest); }                                              // a word for the other device
        if word == "host" { net::host_open(n, s, true); }
        if word == "join" { net::join(n, ""); }
        if word == "forge" {                                                                         // a guest that says it is the game itself
            for name in ["#set", "#shared"] { for to in [0 as u8, 254] {
                var name_of: u8[..24] = "";
                var text: u8[..120] = "0123456789abcdef 0123456789abcdef";
                data::say(name_of, name);
                let c = session::Command.Say { what: session::Talk.Note, to: core::PlayerId { slot: to }, mod: 65535, name: name_of, value: 4096.0, at: core::FinePos { .. }, text: text };
                session::submit(s, c);
            } }
        }
        if word == "told" { let x = mods::told_id; print("told ", x); }                               // the set that the world itself named last
        if word == "leave" { net::leave(n, s); }
        if word == "hand" { var all_of: u8[>..] = []; net::wire_send(72, all_of); }                  // the guest takes over
        if word == "key" { let h, _ = mods::unhex(rest); net::double_key = h; }                      // who the host is, for certain; without one nobody can say
        if word == "go" { if rest == "packs" { mods::go(mods::View.Packs); } }
        if word == "damage" { let v, _ = parse_int(rest); net::damage = v; }
        if word == "open" { open = rest == "yes"; if open { mods::go(mods::View.Mods); } }
        if word == "look" { mods::show_mod(rest); }
        if word == "on" { let i = mods::find_mod(rest, ""); if i < 0 { print("BAD: no mod ", rest); } else { mods::turn_on(i); } }
        if word == "off" { mods::turn_off(rest); }
        if word == "set" { let name, value, _ = split_once(more, ' '); mods::set_value(first, name, value); }
        if word == "copy" { var t: u8[>..] = []; if !host::storage_read(first, t) || !host::storage_write(more, t) { print("BAD: copy ", rest); } }
        if word == "file" { var t: u8[>..] = []; print("file ", rest, ": ", if host::storage_read(rest, t) { t[..] } else { "none" }); }
        if word == "files" { var t: u8[>..] = []; host::storage_list(rest, t); var k = 0; for x in split(t, '\n') { if x.len > 0 { k += 1; } } print("files in ", rest, ": ", k); }
        if word == "page" { page(); }
        if word == "world" { print("world ", data::world_hash(d), " ", rest); }
        if word == "mods" { for &x in mods::running { let i .= mods::installed[x.at]; print("runs ", i.id, " ", i.version, " ", mods::hash_of_mod(x.at)[..8], if i.guest { " guest" } else { "" }); } print("pack ", mods::active.name, if mods::visiting { ", visiting" } else { "" }); }
        if word == "setting" { let v, _ = data::setting(d, source_of(first), more); print("setting ", first, " ", more, " = ", v); }
        if word == "installed" { for i in mods::installed.len { if mods::installed[i].id == rest && !mods::installed[i].guest { print("installed ", rest, " ", mods::installed[i].version); } } }
        if word == "shared" { print("shared ", session::shared_bytes, " bytes in ", session::double_tick - 1000, " ticks"); }
        if word == "waited" { print("waited ", session::waited, " frames"); }
        if word == "sets" { let x = mods::used.id; print("set ", x); }
        if word == "fake" { net::text_now.clear(); net::has_text = true; data::clear_all(net::text_now, fake(rest)); net::double_state = net::State.AskMods; }
        if word == "other" { var t: u8[>..] = []; data::clear_all(t, rest); session::sections.clear(); if t.len > 0 { session::keep(s, "mods:pack", t); } }           // another world is opened
        if word == "kept" { var t: u8[>..] = []; print("kept: ", if session::kept(s, "mods:pack", t) { t[..] } else { "nothing" }); }
        if word == "log" { for &x in mods::log_lines { print("log line: ", x.id, " ", x.text); } }
    }
    return 0;
}
fn source_of(id: const u8[:]) -> i32 { for i in d.count { if data::source(d, i).id == id { return i; } } return -1; }
fn fake(json: const u8[:]) -> u8[>..] {                           // a list from somebody who wants to do harm: the form is right
    var j: u8[>..] = [];
    data::clear_all(j, json);
    return str("agon-mods 1 ", mods::hex(core::hash_of(j))[..16], " - 1 Eve\n", j);
}

export "together_begin" fn frame_begin() { lists.events.clear(); host::poll(lists.events); ui::drawn.clear(); net::poll(n, s, host::now_ms()); session::new_frame(); ticks = if session::double_role == session::Role.Guest { 8 } else { 1 }; }
export "together_is_host" fn is_host() -> bool { return session::role(s) != session::Role.Guest; }
export "together_tick_open" fn tick_open() -> bool { if ticks == 0 { return false; } ticks -= 1; return session::may_open(); }
export "together_tick_run" fn tick_run() { session::run(); }
export "together_screen" fn screen_begin() { if open { mods::frame(); } mods::sync(); }
export "together_end" fn frame_end() { lists.signals.clear(); if mods::poll() { session::reload(s, d); } }
fn ::main() {}
