// src/main/game.goose (WS1): the root program and the order of a frame, docs/ARCHITECTURE.md §10.7.
// native/platform/main.c calls the exported phases (§5.3).
import vec;
import core from "../core";       import host from "../host";       import gfx from "../gfx";
import data from "../data";       import world from "../world";     import solid from "../solid";
import matter from "../matter";   import logic from "../logic";     import ui from "../ui";           import session from "../session";
import player from "../player";   import net from "../net";         import build from "../build";
import render from "../render";   import audio from "../audio";     import mods from "../mods";
import app from "../app";
import check;

var d = data::Store { .. };       var w = world::World { .. };      var m = matter::Matter { .. };
var c = logic::Circuit { .. };    var s = session::Session { .. };  var p = player::Player { .. };
var n = net::Net { .. };          var u = ui::Ui { .. };            var b = build::Builder { .. };
var r = render::Renderer { .. };  var a = audio::Mixer { .. };      var g = app::App { .. };
var view = core::View { .. };     var picture = render::Stats { .. };
var lists = mods::Lists { .. };   var wish = app::Wish.Stay;        var page = build::Page.None;      var dt: f32 = 0.0;
var all = mods::Reach { d: d, w: w, m: m, c: c, s: s, n: n, u: u, b: b, r: r, a: a, view: view, lists: lists };

export fn agon_boot() -> bool {
    if !host::init() || !gfx::init(false) { return false; }
    let wide, high = host::pixel_size();
    if !mods::boot(all) || !ui::create(u) || !render::create(r, wide, high) { return false; }
    audio::create(a); build::create(b); reload_all();
    wish = app::open(g);
    if app::wants_check(g) { check::open(); }
    return true;
}
export fn agon_frame_begin() -> bool {
    gfx::frame_begin();                                       // waits for a free slot first, so that the input is fresh
    lists.events.clear(); host::poll(lists.events); dt = host::frame_time();
    let asked = app::events(g, lists.events);  if asked != app::Wish.Stay { wish = asked; }
    keys();
    if app::wants_check(g) { check::open(); }                 // the page Check this phone stands in place of the world
    if check::is_open() {
        if check::events(lists.events) { check::close(); wish = app::leave_check(g); }
        if wish != app::Wish.Quit { return true; }
    }
    if wish == app::Wish.Quit { return false; }
    if wish != app::Wish.Stay { open_or_close(); wish = app::Wish.Stay; }
    net::poll(n, s, host::now_ms());
    ui::begin(u, lists.events, host::screen(), host::safe_insets(), host::scale());
    build::recognise(b, lists.events, u, host::now_ms());           // on_input of mods comes next and may take a gesture
    return true;
}
export fn agon_input() {
    if check::is_open() { return; }
    page = build::frame(b, lists.events, s, w, m, c, view, u, dt);
    player::frame(p, s, w, view, lists.events, dt);
    session::clock(s, host::now_ms(), host::refresh_hz());
}
export fn agon_tick_open() -> bool { return !check::is_open() && session::open_tick(s, w, m); }
export fn agon_is_host() -> bool { return session::role(s) != session::Role.Guest; }
export fn agon_tick_run() { session::run_tick(s, w, m, c, lists.signals); }
export fn agon_screen_begin() {
    if check::is_open() { return; }
    let link = net::status(n);
    let asked = app::frame(g, u, d, picture, link);  if asked != app::Wish.Stay { wish = asked; }
    if page == build::Page.Mods { mods::frame(); }
    if page == build::Page.Together { net::frame(n, s, u); }
    mods::sync();                                             // the host's set for guests, consent page
    for o in session::talk(s) {                               // messages and notes for mods: the bridge; pings: build
        match o.command {
            Say t => {
                if t.what == session::Talk.Tell { app::tell(g, t.text); }
                if t.what == session::Talk.Sound { audio::play(a, t.text, t.at.cell, t.value as f32); }
            },
            _ => {},
        }
    }
}
export fn agon_frame_end() {
    if check::is_open() { check::frame(dt); gfx::frame_end(); return; }
    ui::camera(u, view); player::draw(p, s, view, u);
    world::prepare_frame(w, view, player::hidden(p, s));
    picture = render::frame(r, w, m, c, view, dt);
    ui::draw(u); gfx::frame_end();
    audio::frame(a, view, session::events(s), lists.signals, dt); lists.signals.clear();
    net::flush(n, s, host::now_ms());
    session::autosave(s, w, m, c, host::now_ms());
    if mods::poll() { reload_all(); }                         // files saved, switches used, builds finished
}
export fn agon_close() { net::leave(n, s); session::save(s, w, m, c); host::close_app(); }

fn reload_all() {
    matter::reload(m, d); logic::reload(c, d); world::reload(w, d); session::reload(s, d); player::reload(p, d);
    ui::reload(u, d); build::reload(b, d); render::reload(r, d); audio::reload(a, d);
}
fn open_or_close() {
    if wish == app::Wish.CloseWorld { session::save(s, w, m, c); return; }
    var file: u8[>..] = []; app::world_file(g, file);
    session::open(s, w, m, c, d, file, wish == app::Wish.NewWorld);
}
// F11: the whole screen, F12: a picture of it. On a phone the system does both.
var filled = false;               var shot: u32 = 0;                var shot_w: u32 = 0;               var shot_h: u32 = 0;
fn keys() {
    for &e in lists.events { match e {
        Key k => {
            if k.down && !k.repeat && k.name == "f11" { filled = !filled; host::full_screen(filled); }
            if k.down && !k.repeat && k.name == "f12" && shot == 0 { shot = gfx::screenshot(); shot_w, shot_h = gfx::surface_size(); }
        },
        _ => {},
    } }
    var pixels: u8[>..] = [];
    if shot == 0 || !gfx::read(shot, pixels, false) { return; }
    shot = 0;
    var name: u8[>..] = "screenshots/";  host::date(host::clock(), name);
    for i in 0..name.len { if name[i] == ':' { name[i] = '-'; } }                    // Windows allows no ":" in names
    format(name, " ", host::clock() / 1000000000 % 60, ".png");
    if host::png_write(name, pixels, shot_w as! i32, shot_h as! i32) { host::log(1, name); }
}
fn main() {}
