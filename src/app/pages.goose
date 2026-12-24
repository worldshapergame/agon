// src/app/pages.goose (WS1): the pages of the shell, drawn with the widgets of `ui`. Content: docs/UI_SPEC.md §11.
// The texts here are English and at the same time the keys for `ui::tr`.
import std;
import core;
import host;
import data;
import ui;
namespace app;

let ROW: f32 = 56.0;                                             // a button with the space below it
let TITLE: f32 = 56.0;
let END: f32 = 8.0;                                              // below the last button of a sheet
let LINE: f32 = 23.0;                                            // of a text to read, with the space below it

// What the settings show of each kind: only the fields they need. The whole structs belong to the owners of the kinds.
struct Quality { size: f32 = 0.5, rays: f32 = 0.25, rate: f32 = 60.0, show_speed: bool = false }                   // light/quality
struct Layout { left_handed: bool = false, one_hand: bool = false, invert_orbit: bool = false, haptics: bool = true, gyro: bool = true }     // ui/layout
struct Volume { all: f32 = 1.0, effects: f32 = 1.0 }             // sounds/volume
struct Style { name: u8[..48] = "" }                             // terrain/*
struct Line { from: i64 = 0, to: i64 = 0 }                       // of `App.text`
struct Item { text: u8[..200] = "", page: Page = Page.None, wish: Wish = Wish.Stay }
struct Colour { name: u8[..12], value: u32 }                     // alpha, blue, green, red
let COLOURS: Colour[] = [
    Colour { name: "Blue", value: 0xffe58a2e }, Colour { name: "Orange", value: 0xff4a9cff }, Colour { name: "Green", value: 0xff7adc8f }, Colour { name: "Red", value: 0xff5a5cff },
    Colour { name: "Yellow", value: 0xff4fd8f5 }, Colour { name: "Violet", value: 0xffe27ab0 }, Colour { name: "Turquoise", value: 0xffc8d24a }, Colour { name: "White", value: 0xfff4f1ee },
];

fn page(a: App&, u: ui::Ui&, d: data::Store&) -> Wish {
    return match shown(a) {
        Start => start_page(a, u), Quick => quick_page(a, u), Worlds => worlds_page(a, u), World => world_page(a, u), NewWorld => new_page(a, u, d),
        Rename => rename_page(a, u), Delete => delete_page(a, u), Trash => trash_page(a, u), Settings => settings_page(a, u),
        Graphics => graphics_page(a, u, d), Controls => controls_page(a, u, d), Audio => audio_page(a, u, d), Others => others_page(a, u, d),
        About => about_page(a, u), Texts => texts_page(a, u), Text => text_page(a, u),
        _ => Wish.Stay,
    };
}

// ── What all pages share ────────────────────────────────────────────────────────────────

// Where a page stands: in a wide window at the right edge, else at the bottom. The world stays visible beside it.
fn sheet(a: App&, tall: f32) -> core::Rect {
    let all = space();
    let screen = host::screen();
    let wide = screen.w > screen.h;
    let w = min(if wide { 420.0 } else { 560.0 }, all.w);
    let h = min(tall, if wide { all.h } else { max(all.h * 0.78, 300.0) });
    let r = core::Rect { x: if wide { all.x + all.w - w } else { all.x + (all.w - w) * 0.5 }, y: all.y + all.h - h, w: w, h: h };
    a.covered = r;
    return r;
}
fn tick(a: App&) { a.clicked = true; if a.layout.haptics { host::haptic(0.3, 10.0); } }
fn menu(a: App&, u: ui::Ui&, id: const u8[:], items: const Item[:]) -> Wish {        // a list of buttons, each opens a page or is a wish
    var chosen = -1;
    let first, last = ui::list(u, id, items.len as! i32, ROW);
    for i in first..last + 1 { if ui::button(u, items[i].text) { chosen = i; } }
    if chosen < 0 { return Wish.Stay; }
    tick(a);
    show(a, items[chosen].page);
    return items[chosen].wish;
}
fn enter(a: App&, wish: Wish) -> Wish { tick(a); a.pages.clear(); return wish; }     // all pages close, the world is in front

// ── Around the world ────────────────────────────────────────────────────────────────────

fn start_page(a: App&, u: ui::Ui&) -> Wish {
    let all = space();
    var head: u8[>..] = "Agon\n";
    core::version(head);
    // A message stands in the same place and goes first.
    if a.note.len == 0 && ui::card(u, core::Rect { x: all.x + 8.0, y: all.y + 4.0, w: min(260.0, all.w - 8.0), h: 60.0 }, "") { ui::label(u, head); ui::card_end(u); }
    var items: Item[..8] = [];
    if a.inside { items.push(Item { text: ui::tr(u, "New world"), page: Page.NewWorld, .. }); }
    items.push(Item { text: ui::tr(u, "Worlds"), page: Page.Worlds, .. });
    if HAS_NET { items.push(Item { text: ui::tr(u, "Join"), page: Page.Together, .. }); }
    if HAS_MODS { items.push(Item { text: ui::tr(u, "Mods"), page: Page.Mods, .. }); }
    if !a.device.checked { items.push(Item { text: check_text(u), page: Page.Check, .. }); }
    var wish = Wish.Stay;
    if ui::card(u, sheet(a, ROW + 8.0 + items.len * ROW), "") {
        var text: u8[>..] = [];
        if !a.inside { format(text, ui::tr(u, "New world")); }   // the last one could not be opened
        else if a.first { format(text, ui::tr(u, "Start"), "\n", ui::tr(u, "A new world")); }
        else {
            format(text, ui::tr(u, "Continue"), "\n", a.name);
            for w in a.worlds { if w.name == a.name { format(text, ", "); when(a, w.time, text); } }
        }
        let go = ui::button(u, text);
        wish = menu(a, u, "start", items);
        if go && a.inside { wish = enter(a, Wish.Stay); }
        if go && !a.inside { tick(a); show(a, Page.NewWorld); }
        ui::card_end(u);
    }
    return wish;
}
fn check_text(u: const ui::Ui&) -> u8[..200] {
    var text: u8[..200] = "";
    format(text, ui::tr(u, if host::is_pc() { "Check this computer" } else { "Check this phone" }), "\n", ui::tr(u, "One minute: exact, and fast enough?"));
    return text;
}
fn quick_page(a: App&, u: ui::Ui&) -> Wish {
    var items: Item[..8] = [];
    if HAS_NET { items.push(Item { text: ui::tr(u, "Play together"), page: Page.Together, .. }); }
    if HAS_MODS { items.push(Item { text: ui::tr(u, "Mods"), page: Page.Mods, .. }); }
    items.push(Item { text: ui::tr(u, "Worlds"), page: Page.Worlds, .. });
    items.push(Item { text: ui::tr(u, "Settings"), page: Page.Settings, .. });
    items.push(Item { text: ui::tr(u, "Save now"), wish: Wish.Save, .. });
    items.push(Item { text: ui::tr(u, "Reset view"), wish: Wish.ResetView, .. });
    items.push(Item { text: ui::tr(u, "About"), page: Page.About, .. });
    if !ui::card(u, sheet(a, TITLE + items.len * ROW + END), a.name) { return back(a); }
    let wish = menu(a, u, "quick", items);
    ui::card_end(u);
    if wish == Wish.Save { var text: u8[>..] = []; format(text, a.name, ": ", ui::tr(u, "saving")); tell(a, text); }
    if wish != Wish.Stay { a.pages.clear(); }
    return wish;
}

// ── Worlds ──────────────────────────────────────────────────────────────────────────────

fn worlds_page(a: App&, u: ui::Ui&) -> Wish {
    let rows = a.worlds.len + (if a.trash.len > 0 { 1 } else { 0 });
    if !ui::card(u, sheet(a, TITLE + max(rows, 1) * ROW + ROW + END), ui::tr(u, "Worlds")) { return back(a); }
    var next = Page.None;
    if rows == 0 { ui::label(u, ui::tr(u, "No world is saved yet.")); }
    let first, last = ui::list(u, "worlds", rows as! i32, ROW);
    for i in first..last + 1 {
        var text: u8[>..] = [];
        if i < a.worlds.len {
            format(text, a.worlds[i].name, "\n");
            if a.inside && a.worlds[i].name == a.name { format(text, ui::tr(u, "open now")); } else { when(a, a.worlds[i].time, text); }
            if ui::button(u, text) { a.chosen = a.worlds[i]; next = Page.World; }
        } else {
            format(text, ui::tr(u, "Trash"), "\n", a.trash.len, " ", ui::tr(u, if a.trash.len == 1 { "world" } else { "worlds" }));
            if ui::button(u, text) { next = Page.Trash; }
        }
    }
    if ui::button(u, ui::tr(u, "New world")) { next = Page.NewWorld; }
    ui::card_end(u);
    if next != Page.None { tick(a); show(a, next); }
    return Wish.Stay;
}
fn world_page(a: App&, u: ui::Ui&) -> Wish {
    let here = a.inside && a.chosen.name == a.name;              // renaming and deleting the open one would pull the file from under it
    var items: Item[..8] = [];
    items.push(Item { text: ui::tr(u, if host::is_pc() { "Show the file" } else { "Share" }), .. });
    items.push(Item { text: ui::tr(u, "Copy"), .. });
    if !here {
        items.push(Item { text: ui::tr(u, "Rename"), page: Page.Rename, .. });
        items.push(Item { text: ui::tr(u, "Delete"), page: Page.Delete, .. });
    }
    if !ui::card(u, sheet(a, TITLE + 34.0 + items.len * ROW + ROW + END), a.chosen.name) { return back(a); }
    var text: u8[>..] = [];
    if here { format(text, ui::tr(u, "This world is open now.")); } else { format(text, ui::tr(u, "Last played"), " "); when(a, a.chosen.time, text); }
    ui::label(u, text);
    let before = a.pages.len;
    var chosen = -1;
    let first, last = ui::list(u, "world", items.len as! i32, ROW);
    for i in first..last + 1 { if ui::button(u, items[i].text) { chosen = i; } }
    let go = ui::button(u, ui::tr(u, if here { "Continue" } else { "Open" }));
    ui::card_end(u);
    if chosen == 0 {
        tick(a);
        var path: u8[>..] = [];
        world_path(a.chosen.name, path);
        host::share_file(path, "application/octet-stream");
    }
    if chosen == 1 {
        tick(a);
        a.copying = a.chosen.name;
        a.copy_in = 2;
        return if here { Wish.Save } else { Wish.Stay };
    }
    if chosen > 1 { tick(a); show(a, items[chosen].page); }
    if !go { return Wish.Stay; }
    if here { return enter(a, Wish.Stay); }
    a.name = a.chosen.name;
    return enter(a, Wish.OpenWorld);
}
fn new_page(a: App&, u: ui::Ui&, d: data::Store&) -> Wish {
    if a.styles.len == 0 {
        var rows: data::Row<Style>[>..] = [];
        if data::table<Style>(d, "terrain", rows) { for r in rows { a.styles.push(r.name); } }
    }
    let more = if a.styles.len > 0 { ROW + 8.0 } else { 0.0 };
    if !ui::card(u, sheet(a, TITLE + 2.0 * 70.0 + more + 2.0 * ROW + END), ui::tr(u, "New world")) { return back(a); }
    ui::field(u, ui::tr(u, "Name"), a.field);
    ui::field(u, ui::tr(u, "Seed: a number or any word"), a.seed);
    if a.styles.len > 0 {
        var text: u8[>..] = [];
        format(text, ui::tr(u, "Landscape"), "\n", a.styles[a.style % a.styles.len]);
        if ui::button(u, text) { tick(a); a.style += 1; }
    }
    if ui::button(u, ui::tr(u, "Other seed")) { tick(a); a.seed.clear(); format(a.seed, any_seed()); }
    let go = ui::button(u, ui::tr(u, "Create"));
    ui::card_end(u);
    if !go { return Wish.Stay; }
    look(a);                                                     // a new world never takes the place of one that is there
    unique(a, a.field, a.name);
    a.fresh = Fresh { seed: seed_of(a.seed), .. };
    if a.styles.len > 0 { a.fresh.style = a.styles[a.style % a.styles.len]; }
    a.first = false;
    return enter(a, Wish.NewWorld);
}
fn rename_page(a: App&, u: ui::Ui&) -> Wish {
    if !ui::card(u, sheet(a, TITLE + 70.0 + ROW + END), ui::tr(u, "Rename")) { return back(a); }
    ui::field(u, ui::tr(u, "Name"), a.field);
    let go = ui::button(u, ui::tr(u, "Rename"));
    ui::card_end(u);
    if go {
        tick(a);
        if !rename(a, a.chosen.name, a.field) { tell(a, ui::tr(u, "The file cannot be renamed.")); }
        a.pages.pop();
    }
    return Wish.Stay;
}
fn delete_page(a: App&, u: ui::Ui&) -> Wish {
    var text: u8[>..] = [];
    format(text, ui::tr(u, "Delete"), " ", a.chosen.name, "?");
    if !ui::card(u, sheet(a, TITLE + 34.0 + 2.0 * ROW + END), text) { return back(a); }
    ui::label(u, ui::tr(u, "It stays in the trash for 7 days."));
    let go = ui::button(u, ui::tr(u, "Delete"));
    let keep = ui::button(u, ui::tr(u, "Keep it"));
    ui::card_end(u);
    if keep { tick(a); a.pages.pop(); }
    if go {
        tick(a);
        if !throw_away(a, a.chosen.name) { tell(a, ui::tr(u, "The file cannot be moved.")); }
        a.pages.pop();
        if shown(a) == Page.World { a.pages.pop(); }
    }
    return Wish.Stay;
}
fn trash_page(a: App&, u: ui::Ui&) -> Wish {
    if !ui::card(u, sheet(a, TITLE + 34.0 + max(a.trash.len, 1) * ROW + END), ui::tr(u, "Trash")) { return back(a); }
    ui::label(u, ui::tr(u, if a.trash.len > 0 { "A tap brings a world back. After 7 days it is gone." } else { "The trash is empty." }));
    let now = host::clock() / DAY;
    var chosen = -1;
    let first, last = ui::list(u, "trash", a.trash.len as! i32, ROW);
    for i in first..last + 1 {
        let day, name, two = split_once(a.trash[i].name, ' ');
        let left = max(TRASH_DAYS - (now - a.trash[i].day), 0);
        var text: u8[>..] = [];
        format(text, if two { name } else { day }, "\n", left, " ", ui::tr(u, if left == 1 { "day left" } else { "days left" }));
        if ui::button(u, text) { chosen = i; }
    }
    ui::card_end(u);
    if chosen >= 0 {
        tick(a);
        let day, name, two = split_once(a.trash[chosen].name, ' ');
        var text: u8[>..] = [];
        format(text, if two { name } else { day }, " ", ui::tr(u, "is back"));
        if bring_back(a, a.trash[chosen].name) { tell(a, text); } else { tell(a, ui::tr(u, "The file cannot be moved.")); }
    }
    return Wish.Stay;
}

// ── Settings: fields of the data kinds, written with data::choose (ARCHITECTURE.md §13.1) ──────────────────────────────

fn settings_page(a: App&, u: ui::Ui&) -> Wish {
    var items: Item[..8] = [];
    items.push(Item { text: ui::tr(u, "Graphics"), page: Page.Graphics, .. });
    items.push(Item { text: ui::tr(u, "Controls"), page: Page.Controls, .. });
    items.push(Item { text: ui::tr(u, "Audio"), page: Page.Audio, .. });
    items.push(Item { text: ui::tr(u, "Playing together"), page: Page.Others, .. });
    items.push(Item { text: ui::tr(u, "About"), page: Page.About, .. });
    if !ui::card(u, sheet(a, TITLE + (if HAS_DATA { 0.0 } else { 54.0 }) + items.len * ROW + END), ui::tr(u, "Settings")) { return back(a); }
    if !HAS_DATA { ui::label(u, ui::tr(u, "For now they last until Agon ends: the part of the game that keeps them is still missing.")); }
    let wish = menu(a, u, "settings", items);
    ui::card_end(u);
    return wish;
}
fn read_settings(a: App&, d: const data::Store&) {
    var q: data::Row<Quality>[>..] = [];
    var l: data::Row<Layout>[>..] = [];
    var v: data::Row<Volume>[>..] = [];
    var p: data::Row<core::Profile>[>..] = [];
    if data::table<Quality>(d, "light", "quality", q) { for r in q { if r.name == "quality" { a.quality = r.value; } } }
    if data::table<Layout>(d, "ui", "layout", l) { for r in l { if r.name == "layout" { a.layout = r.value; } } }
    if data::table<Volume>(d, "sounds", "volume", v) { for r in v { if r.name == "volume" { a.volume = r.value; } } }
    if data::table<core::Profile>(d, "profile", "player", p) { for r in p { if r.name == "player" { a.profile = r.value; } } }
    a.styles.clear();
    host::wish_hz(a.quality.rate);
}
fn choose(d: data::Store&, kind: const u8[:], item: const u8[:], field: const u8[:], value: f32) {
    var text: u8[>..] = [];
    format_flt(text, value, 2);
    data::choose(d, kind, item, field, text);
}
fn choose(d: data::Store&, kind: const u8[:], item: const u8[:], field: const u8[:], on: bool) { data::choose(d, kind, item, field, if on { "true" } else { "false" }); }

fn graphics_page(a: App&, u: ui::Ui&, d: data::Store&) -> Wish {
    if !ui::card(u, sheet(a, TITLE + 4.0 * ROW + END), ui::tr(u, "Graphics")) { return back(a); }
    let first, last = ui::list(u, "graphics", 4, ROW);
    for i in first..last + 1 { match i {
        0 => {
            var value = a.quality.size * 100.0;
            if ui::slider(u, ui::tr(u, "Picture size in percent"), value, 40.0, 100.0) { a.quality.size = value / 100.0; choose(d, "light", "quality", "size", a.quality.size); }
        },
        1 => {
            var value = a.quality.rays * 100.0;
            if ui::slider(u, ui::tr(u, "Bounced light, percent of the pixels"), value, 25.0, 100.0) { a.quality.rays = value / 100.0; choose(d, "light", "quality", "rays", a.quality.rays); }
        },
        2 => if ui::slider(u, ui::tr(u, "Pictures in a second"), a.quality.rate, 30.0, 120.0) {
            a.quality.rate = round(a.quality.rate / 30.0) * 30.0;
            choose(d, "light", "quality", "rate", a.quality.rate);
            host::wish_hz(a.quality.rate);
        },
        _ => if ui::toggle(u, ui::tr(u, "Show the speed"), a.quality.show_speed) { tick(a); choose(d, "light", "quality", "show_speed", a.quality.show_speed); },
    } }
    ui::card_end(u);
    return Wish.Stay;
}
fn controls_page(a: App&, u: ui::Ui&, d: data::Store&) -> Wish {
    if !ui::card(u, sheet(a, TITLE + 5.0 * ROW + END), ui::tr(u, "Controls")) { return back(a); }
    let first, last = ui::list(u, "controls", 5, ROW);
    for i in first..last + 1 { match i {
        0 => if ui::toggle(u, ui::tr(u, "Left-handed"), a.layout.left_handed) { tick(a); choose(d, "ui", "layout", "left_handed", a.layout.left_handed); },
        1 => if ui::toggle(u, ui::tr(u, "Everything for one hand"), a.layout.one_hand) { tick(a); choose(d, "ui", "layout", "one_hand", a.layout.one_hand); },
        2 => if ui::toggle(u, ui::tr(u, "Turn the view the other way"), a.layout.invert_orbit) { tick(a); choose(d, "ui", "layout", "invert_orbit", a.layout.invert_orbit); },
        3 => if ui::toggle(u, ui::tr(u, "Vibrate"), a.layout.haptics) { tick(a); choose(d, "ui", "layout", "haptics", a.layout.haptics); },
        _ => if ui::toggle(u, ui::tr(u, "Level with the gyroscope"), a.layout.gyro) { tick(a); choose(d, "ui", "layout", "gyro", a.layout.gyro); },
    } }
    ui::card_end(u);
    return Wish.Stay;
}
fn audio_page(a: App&, u: ui::Ui&, d: data::Store&) -> Wish {
    if !ui::card(u, sheet(a, TITLE + 2.0 * ROW + END), ui::tr(u, "Audio")) { return back(a); }
    let first, last = ui::list(u, "audio", 2, ROW);
    for i in first..last + 1 {
        var value = (if i == 0 { a.volume.all } else { a.volume.effects }) * 100.0;
        if !ui::slider(u, ui::tr(u, if i == 0 { "Everything" } else { "Effects" }), value, 0.0, 100.0) { continue; }
        if i == 0 { a.volume.all = value / 100.0; choose(d, "sounds", "volume", "all", a.volume.all); }
        else { a.volume.effects = value / 100.0; choose(d, "sounds", "volume", "effects", a.volume.effects); }
    }
    ui::card_end(u);
    return Wish.Stay;
}
fn others_page(a: App&, u: ui::Ui&, d: data::Store&) -> Wish {
    if !ui::card(u, sheet(a, TITLE + 70.0 + 3.0 * ROW + END), ui::tr(u, "Playing together")) { return back(a); }
    var name: u8[..120] = a.profile.name;
    if ui::field(u, ui::tr(u, "Your name"), name) {
        a.profile.name.clear();
        for c in name { if a.profile.name.len < 24 { a.profile.name.push(c); } }
        while a.profile.name.len == 24 && a.profile.name[23] >= 0x80 { a.profile.name.pop(); }      // never half a letter
        data::choose(d, "profile", "player", "name", a.profile.name);
    }
    let first, last = ui::list(u, "others", 3, ROW);
    for i in first..last + 1 { match i {
        0 => {
            var at = 0;
            for k in 0..COLOURS.len { if COLOURS[k].value == a.profile.color { at = k; } }
            var text: u8[>..] = [];
            format(text, ui::tr(u, "Your colour"), "\n", ui::tr(u, COLOURS[at].name));
            if ui::button(u, text) {
                tick(a);
                a.profile.color = COLOURS[(at + 1) % COLOURS.len].value;
                text.clear();
                format_uint(text, a.profile.color, 16, 8, '0');
                data::choose(d, "profile", "player", "color", text);
            }
        },
        1 => if ui::toggle(u, ui::tr(u, "Ask me before someone joins"), a.profile.ask) { tick(a); choose(d, "profile", "player", "ask", a.profile.ask); },
        _ => if ui::toggle(u, ui::tr(u, "Others may continue without me"), a.profile.keep_open) { tick(a); choose(d, "profile", "player", "keep_open", a.profile.keep_open); },
    } }
    ui::card_end(u);
    return Wish.Stay;
}

// ── About, and everything there is to read ──────────────────────────────────────────────

fn about_page(a: App&, u: ui::Ui&) -> Wish {
    var items: Item[..8] = [];
    items.push(Item { text: check_text(u), page: Page.Check, .. });
    items.push(Item { text: ui::tr(u, "Documents"), page: Page.Texts, .. });
    items.push(Item { text: ui::tr(u, "Licences"), page: Page.Texts, .. });
    if !ui::card(u, sheet(a, TITLE + 72.0 + items.len * ROW + END), ui::tr(u, "About")) { return back(a); }
    var text: u8[>..] = "Agon ";
    core::version(text);
    format(text, "\n");
    host::device_name(text);
    let name, driver, two = split_once(a.chip, "; ");            // only the name of the chip; the report of the check has the rest
    format(text, "\n", name, ", ", ui::tr(u, if a.device.exact { "calculates exactly" } else { "not surely exact: plays alone" }));
    ui::label(u, text);
    var chosen = -1;
    let first, last = ui::list(u, "about", items.len as! i32, ROW);
    for i in first..last + 1 { if ui::button(u, items[i].text) { chosen = i; } }
    ui::card_end(u);
    if chosen < 0 { return Wish.Stay; }
    tick(a);
    if chosen > 0 { a.heading = items[chosen].text; find_texts(a, chosen == 2); }
    show(a, items[chosen].page);
    return Wish.Stay;
}
fn find_texts(a: App&, licences: bool) {                         // what lies in the program: docs/ and the licences of what Agon is made with
    a.texts.clear();
    let folder = if licences { "assets/docs/licenses" } else { "assets/docs" };
    var names: u8[>..] = [];
    host::storage_list(folder, names);
    for line in split(names, '\n') {
        if !ends_with(line, ".md") && !ends_with(line, ".txt") || line.len > 80 { continue; }
        var path: u8[..120] = "";
        format(path, folder, "/", line);
        a.texts.push(path);
    }
    a.texts.sort() { x, y => compare(x, y) < 0 };
}
fn texts_page(a: App&, u: ui::Ui&) -> Wish {
    if !ui::card(u, sheet(a, TITLE + max(a.texts.len, 1) * ROW + END), a.heading) { return back(a); }
    var chosen = -1;
    let first, last = ui::list(u, "texts", a.texts.len as! i32, ROW);
    for i in first..last + 1 {
        let name = a.texts[i][(if starts_with(a.texts[i], "assets/docs/licenses/") { 21 } else { 12 })..];
        if ui::button(u, name[..rfind(name, ".")]) { chosen = i; }
    }
    ui::card_end(u);
    if chosen >= 0 {
        tick(a);
        a.text.clear();
        a.lines.clear();
        if host::storage_read(a.texts[chosen], a.text) {
            if ends_with(a.texts[chosen], ".md") { join_lines(a.text); }
            a.chosen.name = a.texts[chosen];
            show(a, Page.Text);
        }
    }
    return Wish.Stay;
}
fn text_page(a: App&, u: ui::Ui&) -> Wish {
    let r = sheet(a, 4000.0);
    let letters = max(((r.w - 44.0) / 7.2) as! i64, 16);        // in one line; a guess that fits every font that `ui` may have
    if a.lines.len == 0 || a.style != letters { a.style = letters; break_lines(a.text, letters, a.lines); }
    var name = a.chosen.name[..];
    let slash = rfind(name, "/");
    if !ui::card(u, r, name[slash + 1..]) { return back(a); }
    let first, last = ui::list(u, "text", a.lines.len as! i32, LINE);
    for i in first..last + 1 { ui::label(u, a.text[a.lines[i].from..a.lines[i].to]); }
    ui::card_end(u);
    return Wish.Stay;
}
// The lines of a paragraph become one: only an empty line, a heading, a list or a table begins a new one.
fn join_lines(text: u8[:]) {
    var code = false;
    for i in 0..text.len {
        if text[i] != '\n' { continue; }
        let rest = text[i + 1..];
        if starts_with(rest, "```") || starts_with(rest, "  ```") { code = !code; continue; }
        if code || rest.len < 2 || i < 1 || text[i - 1] == '\n' { continue; }
        let c = rest[0];
        let indented = c == ' ' && rest.len > 4 && !contains("-|*0123456789", trim_start(rest)[0]);
        var line = i;
        while line > 0 && text[line - 1] != '\n' { line -= 1; }
        if text[line] == '#' || text[line] == '|' || starts_with(text[line..], "```") { continue; }
        if ascii::is_alpha(c) || c >= 0x80 || c == '`' || c == '(' || c == '"' || indented { text[i] = ' '; }
    }
}
fn break_lines(text: const u8[:], letters: i64, out: Line[>..]&) {        // at a space, or in the middle of a word that is too long
    out.clear();
    var from = 0;
    while from < text.len {
        var to = from;
        var space_at = -1;
        var count = 0;
        while to < text.len && text[to] != '\n' && count < letters {
            if text[to] == ' ' && to > from { space_at = to; }
            if text[to] & 0xc0 != 0x80 { count += 1; }           // letters, not bytes
            to += 1;
        }
        while to < text.len && text[to] & 0xc0 == 0x80 { to += 1; }
        let whole = to >= text.len || text[to] == '\n';
        if !whole && space_at > 0 && text[to] != ' ' { to = space_at; }
        out.push(Line { from: from, to: if to > from && text[to - 1] == '\r' { to - 1 } else { to } });
        from = if to < text.len && (text[to] == '\n' || text[to] == ' ') { to + 1 } else { to };
    }
}
