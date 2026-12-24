// src/app/app.goose (WS1): everything around the world: start screen, world list, settings, About, Check this phone.
// Contract: docs/ARCHITECTURE.md §10.6. Content of the pages: docs/UI_SPEC.md §11. Plan: docs/plans/ws1-shell.md.
// This file: what is open, and what the player asked for. pages.goose draws; worlds.goose keeps files.
import std;
import vec;
import core;
import host;
import data;
import net;
import ui;
import render;
import pages;
import worlds;
namespace app;

// Pages that other packages draw. A row for one appears as soon as there is a page behind it.
let HAS_MODS = true;                                             // mods::frame (WS2)
let HAS_NET = false;                                             // net::frame (WS8). True together with docs/status/ws8-for-ws1.patch: without it the page never closes
let HAS_DATA = true;                                             // data::choose keeps settings (WS2)

root struct App {                                                // private
    page: i32 = 0,                                               // how many were opened so far
    pages: Page[..12] = [],                                      // open pages, the last one is on top; none: only the world
    inside: bool = false,                                        // a world is open, also behind the start screen
    name: u8[..120] = "",                                        // the world that is open, or is to be opened
    fresh: Fresh = Fresh { .. },
    first: bool = false,                                         // Agon was started for the first time
    wish: Wish = Wish.Stay,                                      // of a page, for the next frame
    worlds: Saved[>..] = [], trash: Saved[>..] = [],             // as of the last look into the folders, newest first
    chosen: Saved = Saved { .. },                                // the one whose page is open
    copying: u8[..120] = "", copy_in: i32 = 0,                   // a world to copy, and after how many frames: an open one is saved first
    field: u8[..120] = "", seed: u8[..120] = "", style: i64 = 0, styles: u8[..48][>..] = [],       // what stands in the fields of a page
    quality: Quality = Quality { .. }, layout: Layout = Layout { .. }, volume: Volume = Volume { .. }, profile: core::Profile = core::Profile { .. },
    texts: u8[..120][>..] = [], text: u8[>..] = [], lines: Line[>..] = [], heading: u8[..120] = "",       // reading documents
    device: Device = Device { .. }, chip: u8[>..] = [], kept: u64 = 0,
    note: u8[..120] = "", note_end: f64 = 0.0,
    finger: i32 = -1, pressed_on: i64 = 0, tapped: i32 = -1,     // a tap beside a page
    clicked: bool = false,                                       // a button was used in this picture
    covered: core::Rect = core::Rect { .. },                     // the part of the screen that pages hide
    day: u8[..10] = "", yesterday: u8[..10] = "",
}
enum Wish { Stay, OpenWorld, NewWorld, CloseWorld, Quit, Save, ResetView, Leave }
enum Page {
    None, Start, Quick, Worlds, World, NewWorld, Rename, Delete, Trash, Settings, Graphics, Controls, Audio, Others, About, Texts, Text,
    Check, Mods, Together,                                       // drawn by the root program, by mods and by net
}
struct Fresh { seed: u64 = 0, style: u8[..48] = "" }             // for a new world: its number, and the item of `terrain`

fn open(a: App&) -> Wish {                                       // start screen, with the last world behind it
    read_device(a);
    look(a);
    empty_trash(a);
    a.pages.clear();
    a.pages.push(Page.Start);
    a.first = a.worlds.len == 0;
    if a.first {
        unique(a, "World 1", a.name);
        a.fresh = Fresh { seed: any_seed(), .. };
        return Wish.NewWorld;
    }
    var last = 0;
    for i in 0..a.worlds.len { if a.worlds[i].name == a.device.world { last = i; } }
    a.name = a.worlds[last].name;
    return Wish.OpenWorld;
}
fn opened(a: App&, worked: bool) {                               // what became of OpenWorld or NewWorld
    a.inside = worked;
    if worked { a.device.world = a.name; keep_device(a); return; }
    var text: u8[>..] = [];
    format(text, a.name, " cannot be opened");
    tell(a, text);
    a.pages.clear();
    a.pages.push(Page.Start);
}
fn reload(a: App&, d: const data::Store&) { read_settings(a, d); }

// ── Which page is open ──────────────────────────────────────────────────────────────────

fn shown(a: const App&) -> Page { return if a.pages.len > 0 { a.pages[a.pages.len - 1] } else { Page.None }; }
fn show(a: App&, page: Page) {                                   // opens a page on top of the others
    if page == Page.None || shown(a) == page { return; }
    for i in 0..a.pages.len {                                    // open already, further below: back to it
        if a.pages[i] == page { while a.pages.len > i + 1 { a.pages.pop(); } return; }
    }
    if a.pages.len == 12 { a.pages.pop(); }
    a.pages.push(page);
    a.page += 1;
    if page == Page.Worlds || page == Page.Trash || page == Page.NewWorld { look(a); }
    if page == Page.NewWorld { suggest(a); }                     // a name that no world has
    if page == Page.Rename { a.field = a.chosen.name; }
}
fn back(a: App&) -> Wish {                                       // one step: Back, Esc, the cross, a tap beside the page
    let top = shown(a);
    if top == Page.None { show(a, Page.Quick); return Wish.Stay; }
    if top == Page.Start { return Wish.Quit; }
    a.pages.pop();
    if top == Page.Text { a.text.clear(); a.lines.clear(); }
    return Wish.Stay;
}
fn events(a: App&, events: const host::Event[:]) -> Wish {       // back, focus, links and files
    var wish = a.wish;
    a.wish = Wish.Stay;
    a.tapped = -1;
    let own = shown(a) != Page.Check;                            // that page reads keys and taps itself
    for &e in events { match e {
        Back => if own {
            // From the menu of the world Back leads out of the game, which stays where it is (UI_SPEC.md §4.5).
            if shown(a) == Page.Quick { a.pages.clear(); wish = Wish.Leave; } else { let w = back(a); if w != Wish.Stay { wish = w; } }
        },
        Key k => if own && k.down && !k.repeat {
            if k.name == "esc" { let w = back(a); if w != Wish.Stay { wish = w; } }
            if k.name == "s" && k.held & host::CTRL != 0 && a.inside { wish = Wish.Save; }
        },
        Focus f => if !f.focused && wish == Wish.Stay && a.inside { wish = Wish.Save; },        // Android may end a game that is not in front
        File f => {
            var path: u8[>..] = [];
            host::event_text(f.text, path);
            if take_world(a, path) { wish = Wish.OpenWorld; }
        },
        PointerDown d => if own && a.finger < 0 { a.finger = d.p.id; a.pressed_on = a.pages.len; },
        PointerUp p => if p.p.id == a.finger { a.finger = -1; if !p.cancelled && a.pressed_on == a.pages.len { a.tapped = p.p.id; } },
        _ => {},
    } }
    return wish;
}
fn frame(a: App&, u: ui::Ui&, d: data::Store&, picture: const render::Stats&, link: const net::Status&) -> Wish {
    a.covered = core::Rect { .. };
    today(a);
    if a.copy_in > 0 { a.copy_in -= 1; if a.copy_in == 0 { let name = a.copying; copy_world(a, name); } }
    let before = a.pages.len;
    var wish = page(a, u, d);
    if a.tapped >= 0 && before == a.pages.len && before > 0 && !ui::taken(u, a.tapped) {        // beside the page: a step back, at the start: into the world
        if shown(a) == Page.Start { a.pages.clear(); } else { wish = back(a); }
    }
    draw_note(a, u);
    return wish;
}
fn world_file(a: const App&, out: u8[>..]&) { format(out, "worlds/", a.name, ".agon"); }         // the file to open for OpenWorld
fn fresh(a: const App&) -> Fresh { return a.fresh; }             // for NewWorld
fn in_world(a: const App&) -> bool { return a.inside; }          // a world is open, also behind the start screen
fn clicked(a: App&) -> bool { let was = a.clicked; a.clicked = false; return was; }              // a button was used: the root program lets it be heard
fn volume(a: const App&) -> f32, f32 { return a.volume.all, a.volume.effects; }
fn room(a: const App&) -> core::Rect {                           // the part of the screen that no page hides
    let all = host::screen();
    if a.covered.w <= 0.0 { return all; }
    if all.w > all.h { return core::Rect { x: 0.0, y: 0.0, w: max(a.covered.x, 1.0), h: all.h }; }
    return core::Rect { x: 0.0, y: 0.0, w: all.w, h: max(a.covered.y, 1.0) };
}

// ── The page Check this phone, which src/main/check.goose draws, and what this device can do ───────────────────────────

fn chip(a: App&, text: const u8[:]) { a.chip.clear(); a.chip.append(text); }     // graphics chip and driver in words, before `open`
fn untested(a: const App&) -> bool { return !a.device.tested; }  // first start, or another driver: the short test of the exact numbers is due
fn tested(a: App&, exact: bool) {
    a.device.tested = true;
    a.device.exact = exact;
    keep_device(a);
    if !exact { tell(a, "This device plays alone\nIts graphics driver does not promise exact numbers."); }
}
fn wants_check(a: const App&) -> bool { return shown(a) == Page.Check; }
fn leave_check(a: App&, done: bool, exact: bool) {
    if done { a.device.checked = true; a.device.exact = exact; keep_device(a); }
    if shown(a) == Page.Check { a.pages.pop(); }
}
fn close(a: App&, whole_screen: bool) {                          // the program ends
    let s = host::screen();
    if host::is_pc() && !whole_screen && s.w > 0.0 { a.device.width = round(s.w) as! i32; a.device.height = round(s.h) as! i32; }
    keep_device(a);
}

// ── A short message at the top: what happened, what was refused ─────────────────────────

fn tell(a: App&, text: const u8[:]) {                            // what stands after a line break is written smaller below
    a.note.clear();
    for c in text { if a.note.len < 120 { a.note.push(c); } }
    while a.note.len == 120 && a.note[119] >= 0x80 { a.note.pop(); }              // never half a letter
    a.note_end = host::now_ms() + 2500.0 + 50.0 * a.note.len;    // long enough to read it
    host::log(1, text);
}
fn draw_note(a: App&, u: ui::Ui&) {
    if a.note.len == 0 { return; }
    if host::now_ms() > a.note_end { a.note.clear(); return; }
    let all = space();
    let width = min(all.w, 440.0);
    let text = ui::tr(u, a.note);
    var title, rest, two = split_once(text, '\n');
    let fits = max(((width - 80.0) / 9.0) as! i64, 8);           // letters in the first line; a guess, as only `ui` knows their widths
    if !two && text.len > fits {
        let at = rfind(text[..fits], " ");
        if at > 0 { title = text[..at]; rest = text[at + 1..]; }
    }
    let lines = if rest.len > 0 { 1.0 + floor(rest.len / ((width - 40.0) / 6.7)) } else { 0.0 };
    let high = if rest.len > 0 { 62.0 + 19.2 * lines } else { 44.0 };
    if ui::card(u, core::Rect { x: all.x + (all.w - width) * 0.5, y: all.y, w: width, h: high }, title) {
        if rest.len > 0 { ui::label(u, rest); }
        ui::card_end(u);
    } else { a.note.clear(); }
}
fn space() -> core::Rect {                                       // the screen without its edges: 12 points, and what the phone needs itself
    let all = host::screen();
    let edges = host::safe_insets();                             // left, top, right, bottom
    let left = edges.x + 12.0;
    let top = edges.y + 12.0;
    return core::Rect { x: left, y: top, w: all.w - left - edges.z - 12.0, h: all.h - top - edges.w - 12.0 };
}
