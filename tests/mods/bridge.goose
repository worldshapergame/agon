// tests/mods/bridge.goose (WS2): the program of bridge_test.py: the real src/mods, src/data and src/host in the frame order of src/main/game.goose.
// The other packages are stand-ins with doubles inside (doubles.py) that print what reaches them. It follows a script, one line after the other.
import std;
import os;
import vec;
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

var script: u8[>..] = [];         var line = 0;
var frames = 0;                   var began: f64 = 0.0;           var ticks = 0;
var waits = false;                var before = 0;

export "bridge_boot" fn boot() -> bool {
    read_file(args()[1], script);
    host::init();
    mods::base_dir = "base";
    return mods::boot(all);
}
// 0: the end, 1: a frame, 2: the mods stop as at the end of the game, 3: what the frames since the last 3 cost
export "bridge_step" fn step() -> i32 {
    if frames > 0 { frames -= 1; return 1; }
    if waits {
        if mods::units_begun > before && !mods::is_compiling() { waits = false; before = mods::units_begun; } else if host::now_ms() - began > 25000.0 {
            print("BAD: no new unit");
            for &x in mods::said { print("  ", mods::sentence_of(x)); }
            return 0;
        } else { sleep_ms(1); return 1; }
    }
    let lines = split(script[..], '\n');
    while line < lines.len {
        let l = trim(lines[line]);
        line += 1;
        let word, rest, _ = split_once(l, ' ');
        if word == "frame" { frames = number(rest) - 1; return 1; }
        if word == "wait" { waits = true; began = host::now_ms(); return 1; }        // for the next unit
        if word == "stop" { return 2; }
        if word == "time" { return 3; }
        if word == "say" { print(rest); }
        if word == "on" { before = mods::units_begun; let i = mods::find_mod(rest, ""); if i < 0 { print("BAD: no mod ", rest); } else { mods::turn_on(i); } }
        if word == "off" { before = mods::units_begun; mods::turn_off(rest); }
        if word == "set" { let id, more, _ = split_once(rest, ' '); let name, value, _ = split_once(more, ' '); mods::set_value(id, name, value); }
        if word == "units" { print("units begun: ", mods::units_begun); }
        if word == "copy" { before = mods::units_begun; let from, to, _ = split_once(rest, ' '); var t: u8[>..] = []; host::storage_read(from, t); host::storage_write(to, t); }
        if word == "orders" { session::feed_orders(rest); }
        if word == "events" { session::feed_events(); }
        if word == "signal" { let id, v, _ = split_once(rest, ' '); lists.signals.push(logic::Signal { pin: logic::Pin { part: core::PartId { id: number(id) as! u32 }, pin: 1 }, volts: number(v) }); }
        if word == "part" { logic::feed_part(rest); }
        if word == "note" { session::feed_note(number(rest)); }
        if word == "press" { ui::pressed.clear(); data::say(ui::pressed, rest); }
        if word == "room" { var r: f32[..4] = []; for x in split(rest, ' ') { r.push(number(x) as f32); } mods::room(core::Rect { x: r[0], y: r[1], w: r[2], h: r[3] }); }
        if word == "key" { build::feed_key(rest); }
        if word == "tool" { build::feed_tool(); }
        if word == "world" { session::other_world(rest); }
        if word == "view" { print("view ", view.anchor, " ", view.position, " ", view.fov_y_rad); }
        if word == "costs" { for &x in mods::costs { print("cost of ", x.id, ": tick ", x.tick, " ms, frame ", x.frame, " ms"); } }
        if word == "log" { for &x in mods::log_lines { print("log line: ", x.id, " ", x.tick, " ", x.text); } }
    }
    return 0;
}
fn number(text: const u8[:]) -> i64 { let v, ok = parse_int(text); return if ok { v } else { 1 }; }

export "bridge_begin" fn frame_begin() { lists.events.clear(); host::poll(lists.events); session::new_frame(); ticks = 1; }
export "bridge_input" fn input() { for &g in build::double_gestures { if g.used { print("gesture ", g.key, " is used"); } } build::double_gestures.clear(); }
export "bridge_tick_open" fn tick_open() -> bool { if ticks == 0 { return false; } ticks -= 1; session::open(); return true; }
export "bridge_tick_run" fn tick_run() { session::run(); }
export "bridge_screen" fn screen_begin() { mods::sync(); }
export "bridge_end" fn frame_end() { lists.signals.clear(); build::double_strokes.clear(); if mods::poll() { print("data is new"); } }
fn ::main() {}
