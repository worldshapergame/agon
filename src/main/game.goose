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

// The world is drawn. false: the scene of the solver stands behind everything, and the renderer is not even made.
let LAND = true;
export fn agon_boot() -> bool {
    if !host::init() || !gfx::init(false) { return false; }
    let wide, high = host::pixel_size();
    if !mods::boot(all) || !ui::create(u) { return false; }
    if LAND { let file = "cache/light.txt"; var notes: u8[>..] = []; host::storage_read(file, notes); render::care_begin(r, d, notes); world::limits(render::care_limits(r)); }        // how much this chip can do
    if LAND { render::early_open(r.early, wide, high); }                  // the smallest one first: with it there is always something to see
    check::prepare(false);                                    // shaders are made one after the other: those behind the pages first, or the page Check this phone waits for all of the land's
    began_at = host::now_ms();  r.lean = true;  world::pages.at_leisure = true;                                        // the first picture waits only for what it needs
    if LAND && r.care.level < 2 && !render::create(r, wide, high) { return false; }
    if LAND { said = r.care.level; if said == 2 && r.care.crashed { note_step(false); } say_step(); }
    audio::create(a); build::create(b); reload_all();
    var chip: u8[>..] = []; format(chip, gfx::device_info().name, "; "); gfx::driver(chip); app::chip(g, chip);
    wish = app::open(g);
    return true;
}
export fn agon_frame_begin() -> bool {
    gfx::frame_begin();                                       // waits for a free slot first, so that the input is fresh
    if gfx::renewals() != renewals { renewals = gfx::renewals(); again(); }
    lists.events.clear(); host::poll(lists.events); dt = host::frame_time();  leaves();
    mods::steps(lists.events, app::shown(g) == app::Page.Mods);                // Back and Esc go through its own pages first
    let asked = app::events(g, lists.events);  if asked != app::Wish.Stay { wish = asked; }
    keys();
    if check::is_open() && check::events(lists.events) { let done, exact = check::outcome(); app::leave_check(g, done, exact); }
    if app::wants_check(g) != check::is_open() { if check::is_open() { check::close(); } else { check::open(); } }
    if wish == app::Wish.Quit { return false; }
    if app::untested(g) { app::tested(g, gfx::check_self()); }                  // first start, or another driver (§11 rule 9); takes seconds, so before a world begins
    if wish != app::Wish.Stay { follow(); wish = app::Wish.Stay; }
    if check::is_open() { return true; }                      // the page Check this phone stands in place of everything else
    net::poll(n, s, host::now_ms());
    ui::begin(u, lists.events, host::screen(), host::safe_insets(), host::scale());
    build::recognise(b, lists.events, u, host::now_ms());           // on_input of mods comes next and may take a gesture
    return true;
}
export fn agon_input() {
    if check::is_open() { return; }
    page = build::frame(b, lists.events, s, w, m, c, view, u, dt);
    p.playing = b.mode == build::Mode.Play; player::fingers(p, u);          // in Play the player walks, and the fingers find stick and buttons
    player::frame(p, s, w, view, lists.events, dt);
    session::clock(s, host::now_ms(), host::refresh_hz());
}
export fn agon_tick_open() -> bool { return !check::is_open() && session::open_tick(s, w, m); }
export fn agon_is_host() -> bool { return session::role(s) != session::Role.Guest; }
export fn agon_tick_run() { session::run_tick(s, w, m, c, lists.signals); }
export fn agon_screen_begin() {
    if check::is_open() { return; }
    app::show(g, match page {                                 // what a gesture or key asked for
        Quick => app::Page.Quick, Settings => app::Page.Settings, Mods => app::Page.Mods, Together => app::Page.Together,
        Worlds => app::Page.Worlds, About => app::Page.About, _ => app::Page.None,
    });
    let link = net::status(n);
    let asked = app::frame(g, u, d, picture, link);  if asked != app::Wish.Stay { wish = asked; }
    // The world is opened behind the start page already; a player waits for it from the moment the page is gone
    if app::shown(g) != app::Page.None { entered = drawn > 0; } else if !entered { entered = true; opened_at = host::now_ms(); }
    if early() { say_wait(); }
    say_report();
    if app::shown(g) == app::Page.Mods { mods::frame(); if mods::closes() { app::back(g); } }                  // its cross
    mods::room(if app::shown(g) == app::Page.Together { core::Rect { .. } } else { app::room(g) });             // no panel of a mod covers a page
    if app::shown(g) == app::Page.Together { net::frame(n, s, u); }
    net::door(n, s, u);                                       // somebody wants to come in
    together();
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
    if check::is_open() { check::frame(dt); gfx::frame_end(); hear(true); return; }
    ui::camera(u, view); player::draw(p, s, view, u);
    // Nothing of the land is calculated while nobody sees it, or while its shaders are still being made: it would be work in every picture, 69 MB, and taps lost while the first picture waits.
    frames += 1;
    if LAND && render::care_broken(r) { other_step(false); }                  // a shader or an image that this driver cannot make
    let ready = LAND && r.care.level < 2 && made() && app::in_world(g);           // (asked on the start page too: it begins to make them)
    // Without a graphics chip the first picture of the land holds everything up for seconds. So there a page keeps what was behind it before.
    let covered = away || app::shown(g) != app::Page.None && render::by_processor();
    if !w.ready { world::create(w, w.style, w.seed); }        // as prepare_frame does it: whoever asks for places in the world gets an answer, also before the first picture
    w.anchor = view.anchor;
    if LAND && asked && render::make_more(r) { var line: u8[>..] = []; format(line, "land: the last shaders are made, ", round((host::now_ms() - began_at) / 100.0) / 10.0, " s after the program began"); host::log(1, line); }
    if asks_at == 0.0 && r.care.crashed && app::in_world(g) { asks_at = host::now_ms() + 9000.0; }          // the start before was cut off in its first picture: its log is still here
    if early() {
        let had = r.early.whole;
        if render::early_work(r, r.early, w, view, m.now, if had { 8.0 } else { 60.0 }) && !had { var line: u8[>..] = []; format(line, "land: first drawn by the processor, ", round(host::now_ms() - opened_at), " ms after Start, ", r.early.rays, " rays"); host::log(1, line); }
        if ready && shows_enough() && !away { begun(); world::prepare_frame(w, view, player::hidden(p, s)); }           // the land near the eye is made, in small pieces, while the coarse one is seen
        render::early_show(r.early, if r.care.level == 2 { 0.0 } else { (line_at() + 70.0) / max(host::screen().h, 1.0) });
    }
    else if ready && !covered && !rests() {
        drew_at = host::now_ms();
        begun();
        how_long(); session::show_own(s, w); world::prepare_frame(w, view, player::hidden(p, s)); show_people();
        picture = render::frame(r, w, m, c, view, dt);
        if asks_at == 0.0 && r.weak.report > 0.0 { asks_at = host::now_ms() + 1000.0 * r.weak.report; }
        if render::care_warm(r, world::known(w), host::now_ms()) { var line: u8[>..] = []; format(line, "land: warm, ", round((host::now_ms() - began_at) / 100.0) / 10.0, " s after the program began"); if r.care.cold > 0 { format(line, "; ", r.care.cold, " of ", r.care.pictures, " pictures before that were slow, ", r.care.longest, " one after the other, up to ", round(r.care.slowest), " ms: they do not count"); } host::log(1, line); }
        if r.weak.report > 0.0 { var line: u8[>..] = []; if render::care_pace(r, pace, host::now_ms(), line) { host::log(1, line); } }
        match render::care_picture(r, r.care.took) { 1 => note_step(false), 2 => other_step(false), _ => {} }
    }
    else if !ready || !render::again(r) { check::behind(dt, app::room(g)); }
    ui::draw(u); gfx::frame_end();
    hear(false); lists.signals.clear();
    net::flush(n, s, host::now_ms());
    keep();
    if mods::poll() { reload_all(); }                         // files saved, switches used, builds finished
}
export fn agon_close() { in_peace(); net::leave(n, s); if app::in_world(g) { session::save(s, w, m, c); } app::close(g, filled); host::close_app(); }

fn reload_all() {
    matter::reload(m, d); logic::reload(c, d); world::reload(w, d); session::reload(s, d); player::reload(p, d);
    ui::reload(u, d); build::reload(b, d); if LAND { render::reload(r, d); render::dress(r, w, m, d); } audio::reload(a, d); app::reload(g, d);
}
// A world is open, no page lies over it, and the shaders of its picture are still being made: the first time that takes seconds on a fast phone and may
// take minutes on a slow one. So the processor draws the land until then (src/render/early.goose), and a line says what is going on. Never a black screen.
fn early() -> bool { return LAND && app::in_world(g) && app::shown(g) == app::Page.None && !(r.care.level < 2 && made() && shows_enough() && world::known(w)); }
fn shows_enough() -> bool { return r.frame > 0 || render::early_seen(r.early); }
// The shaders of the first real picture are made. Nobody asks for the big ones of the world before something stands on the screen: with a chip that is the start page. A driver without a chip
// may do nothing else while it makes one (that of the virtual phone: 3 s for each of the two), so there it is the land that the processor has drawn.
fn made() -> bool {
    if !asked { asked = if render::by_processor() { r.early.shows > 1 } else { frames > 4 }; }
    return asked && world::warm() && render::warm(r);
}
// Without a graphics chip a picture of the land takes a second of all cores, and the world stands still in it. So the world gets twice that time before the next one, and the last picture is shown
// again: without that a guest falls behind the host and never catches up (tests/mods/whole_together). With a chip nothing rests.
fn rests() -> bool { return render::by_processor() && r.frame > 0 && host::now_ms() < drew_at + min(3.0 * picture.gpu_ms, 4000.0); }
var drew_at = 0.0;                var asked = false;                var frames: i64 = 0;              var entered = false;              var began_at = 0.0;               var opened_at = 0.0;              var drawn: i64 = 0;                var waited = false;               var counted: i64 = -1;
fn wait_begins() { opened_at = host::now_ms();  entered = false;  drawn = 0;  counted = -1;  waited = false;  if LAND { render::early_again(r.early); } }
fn line_at() -> f32 { return host::safe_insets().y + (if g.note.len > 80 { 128.0 } else if g.note.len > 0 { 108.0 } else { 12.0 }); }      // a note of `app` stands above: the line goes below it
fn say_wait() {
    if r.care.level == 2 { return; }                          // this picture stays
    let all = host::screen(); let made, many = render::made(r); let seconds = floor((host::now_ms() - opened_at) / 1000.0) as! i64;
    if made != counted { counted = made; var line: u8[>..] = []; format(line, "land: ", made, " of ", many, " shaders after ", seconds, " s"); host::log(1, line); }
    if seconds < 1 && made == many { return; }                // a phone that has them all needs no text. Else it stands in the first picture already: some drivers show no second one before all is made
    waited = true;
    var text: u8[..200] = if r.plain.on { "The land is loading\n" } else { "The light is loading\n" }; format(text, made, " of ", many, " parts ready, ", seconds, " s. This can take minutes.");
    let wide = min(440.0, all.w - 24.0);
    if ui::card(u, core::Rect { x: (all.w - wide) * 0.5, y: line_at(), w: wide, h: 82.0 }, "") { ui::label(u, text); ui::card_end(u); }       // no title, so no cross: it is no page and holds nobody up
}
// How long a player waits for the land: in the log, and once on the screen if it was long.
fn how_long() {
    if opened_at <= 0.0 { return; }
    drawn += 1;
    let seconds = (host::now_ms() - opened_at) / 1000.0;
    if drawn == 3 && waited && seconds > 30.0 { var note: u8[>..] = []; format(note, if r.plain.on { "The land" } else { "The light" }, " is ready\nIt took ", round(seconds) as! i64, " seconds."); app::tell(g, note); }
    if drawn > 64 { opened_at = 0.0; waited = false; return; }
    if drawn & (drawn - 1) != 0 { return; }                   // the pictures 1, 2, 4, 8 … 64
    var text: u8[>..] = "land: picture ";  format(text, drawn, " begins ", round(seconds * 10.0) / 10.0, " s after Start");
    host::log(1, text);
}
fn show_people() {                                            // the bodies of the others, until they are pieces of the world
    r.people.many[0] = 0;
    let high = session::rule(s, "height") as f32;
    for &x in session::people(s) {
        if x.who.slot == s.me.slot || x.who.slot > 15 { continue; }
        let walks = x.stance == player::WALKS || x.stance == player::RUNS;                 // two steps for every 2.8 metres of the way
        let step = if walks { sin(((x.at.cell.x + x.at.cell.z) % 45) as f32 / 45.0 * 6.2831853) } else { 0.0 };
        render::add_person(r.people, core::metres(x.at, view.anchor), x.look[0] as f32 / 65536.0 * 6.2831853, if high > 0.0 { high } else { 1.8 }, step, x.who.slot);
    }
}
fn hear(alone: bool) {                                        // alone: the page Check this phone, behind which the world stands still
    a.volume, a.effects = app::volume(g);
    for &e in lists.events { match e { PointerDown d => { audio::wake(a); }, _ => {} } }
    let tapped, ended = check::sounds();
    if app::clicked(g) || tapped { audio::touch(a, "tap"); }
    if ended { audio::touch(a, "chime"); audio::touch(a, "chime", 1.0, 1.26, 0.16); audio::touch(a, "chime", 1.0, 1.498, 0.32); }
    if alone { audio::frame(a, view, [], [], dt); } else { audio::frame(a, view, session::events(s), lists.signals, dt); }
}
fn together() {                                               // what the page Play together asks for
    session::settings(s, d);                                  // a name that was just typed
    if net::closed(n) { if net::to_world(n) { g.pages.clear(); } else { app::back(g); } }      // arrived, or gone to somebody: the world, without any page
    var line: u8[>..] = [];
    if net::news(n, line) { app::tell(g, line); }
    if net::home(n) && app::in_world(g) { open_world(false); }                 // the visit is over: the own world again, as it was saved before
}
fn follow() {                                                 // what the player asked for
    if wish == app::Wish.ResetView { view = core::View { anchor: view.anchor, .. }; return; }
    if app::in_world(g) { session::save(s, w, m, c); }        // also before another world is opened
    if wish == app::Wish.Leave { host::leave(); }
    if wish != app::Wish.OpenWorld && wish != app::Wish.NewWorld { return; }
    wait_begins();
    let choice = app::fresh(g); if wish == app::Wish.NewWorld && choice.seed != 0 { session::new_world(s, choice.seed, 0); }
    let begins = wish == app::Wish.NewWorld || never_saved();
    let worked = open_world(begins);
    app::opened(g, worked); born = worked && begins;
}
// Agon was ended before the first tick of a new world: its file is only a head of 16 bytes. Nothing is in it, so the world begins again.
fn never_saved() -> bool {
    var file: u8[>..] = []; var found = session::About { .. };
    if !file_of(file) || session::about(file, found) { return false; }
    var name: u8[>..] = []; app::world_file(g, name); var bytes: u8[>..] = [];
    return host::storage_read(name, bytes) && bytes.len <= 16 && host::storage_remove(name);
}
fn file_of(out: u8[>..]&) -> bool { var name: u8[>..] = []; app::world_file(g, name); return host::storage_path(name, out); }     // the session opens it itself
fn open_world(fresh: bool) -> bool { audio::hush(a); var file: u8[>..] = []; return file_of(file) && session::open(s, w, m, c, d, file, fresh); }
var born = false;                                             // a new world is saved after its first tick, so that it is there after a crash too
fn keep() {
    if born && session::tick(s) > 1 {
        session::save(s, w, m, c); var file: u8[>..] = []; var found = session::About { .. };
        born = file_of(file) && !session::about(file, found);
    }
    session::autosave(s, w, m, c, host::now_ms());
}
// The graphics driver gave up, and gfx opened the chip again (§5.1). Handles still work, but what shaders had calculated is
// gone: every package makes it again in `reload`, and the world goes on from its last saved state.
var renewals: u32 = 0;
fn again() {
    check::renewed();
    if asks_at >= 0.0 { asks_at = host::now_ms() + 9000.0; }  // the note of this comes first
    let drawing = LAND && app::in_world(g) && !check::is_open() && (r.frame > 0 || r.care.pictures > 0);         // the land's picture was at work: less of it from now on
    if drawing { render::care_lost(r); }
    if LAND { other_step(true); }
    reload_all();
    if app::in_world(g) { open_world(false); wait_begins(); }
    if !drawing { app::tell(g, "The graphics driver gave up\nAgon goes on from where the world was saved last."); }
}
// The log of this start and of the one before, for whoever repairs the game. Offered when the chip gave up, or as `report` in light/weak.json says; the cross ends it for this start.
var pace = render::Pace { .. };
var asks_at = 0.0;                                            // when; 0: nothing to send, below 0: answered
fn say_report() {
    if asks_at <= 0.0 || host::now_ms() < asks_at || app::shown(g) != app::Page.None || early() && r.care.level < 2 { return; }
    let all = host::screen();  let wide = min(400.0, all.w - 24.0);
    if !ui::card(u, core::Rect { x: (all.w - wide) * 0.5, y: line_at(), w: wide, h: 206.0 }, "Send the log?") { asks_at = -1.0; return; }
    ui::label(u, "It says what your graphics chip can do\nand what it was busy with when something failed.");
    if ui::button(u, "Download") {
        let worked = download_log();
        app::tell(g, if worked { "The log is saved\nIt is in the Downloads folder: agon-log, with the date and time." } else { "The log could not be saved\nTry the button Share." });
        if worked { asks_at = if r.weak.report > 0.0 { host::now_ms() + 180000.0 } else { -1.0 }; }              // a test build asks again: later the log knows more
    }
    if ui::button(u, "Share") { write_log();  host::share_file("agon-report.txt", "text/plain"); }
    ui::card_end(u);
}
fn write_log() {                                              // both logs, one behind the other
    var both: u8[>..] = [];  var now: u8[>..] = [];
    if host::storage_read("log-before.txt", both) { format(both, "\n── this start ──\n"); }
    host::storage_read("log.txt", now);  both.append(now);
    host::storage_write("agon-report.txt", both);
}
fn download_log() -> bool {                                   // "agon-log 2026-12-24 11-40.txt"
    write_log();
    var name: u8[>..] = "agon-log ";  host::date(host::clock(), name);
    for i in 0..name.len { if name[i] == ':' { name[i] = '-'; } }
    format(name, ".txt");
    let worked = host::download("agon-report.txt", name, "text/plain");
    var line: u8[>..] = if worked { "the log is in the Downloads folder: " } else { "no copy of the log in the Downloads folder: " };  line.append(name);  host::log(if worked { 1 } else { 2 }, line);
    return worked;
}
// The light goes one step down (src/render/weak.goose): said in plain words, noted for the next start, and all that lies on the chip is made anew in the sizes of this step.
fn say_step() { var line: u8[>..] = []; render::care_say(r, line); host::log(1, line); }
var noted: i64 = -1;                                          // if a first picture takes the whole game with it, the next start knows
fn begun() { if noted != r.care.level && !r.care.held { noted = r.care.level;  note_step(true); } }
// A phone shows another app. The game runs on, so that nobody loses the host, but nothing of the land is drawn: nobody sees it, and a picture begun now would stand in the notes
// as one that took the game with it, because Android may end Agon at any moment without a word.
var away = false;
fn leaves() {
    for &e in lists.events { match e { Focus f => if !host::is_pc() { away = !f.focused; if away { in_peace(); }  r.care.ready_at = 0.0;  r.care.warm = false; }, _ => {}, } }
}
fn in_peace() {                                               // Agon is left or closed: what is noted about a begun picture is no crash
    if !LAND || noted < 0 { return; }
    host::storage_write("cache/light.txt", render::care_left(r));
    noted = -1;                                               // the next picture notes its beginning again
}
fn note_step(begun: bool) { host::storage_write("cache/light.txt", render::care_notes(r, begun)); }
fn other_step(lost: bool) {
    let before = said;  said = r.care.level;
    world::limits(render::care_limits(r));
    render::make_again(r);
    say_step();
    if said == before { return; }
    note_step(false);
    app::tell(g, if said == 2 { if lost { "Simplest picture now\nThe graphics chip cannot do more: rough land, no shadows. Your world is as last saved." } else { "Simplest picture now\nThe graphics chip cannot do more: rough land, flat light, no shadows." } }
        else if lost { "The picture is simpler now\nThe graphics driver gave up. Less detail, no mirrors. Your world is as last saved." }
        else { "The picture is simpler now\nThis graphics chip is weak. Less detail, no mirrors, no light lines under water." });
}
var said: i64 = 0;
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
    format(name, " ");  format_uint(name, (host::clock() / 1000000000 % 60) as! u64, 10, 2, '0');  format(name, ".png");
    if host::png_write(name, pixels, shot_w as! i32, shot_h as! i32) { host::log(1, name); }
}
fn main() {}
