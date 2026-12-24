// scripts/standin/ui.goose (WS1): a plain, working stand-in for `ui`, only as long as WS7 has no src/ui/ui.goose.
// It keeps the contract of docs/ARCHITECTURE.md §10.5, so that pages of `app`, `mods` and `net` can be seen, used and tested
// today: cards, buttons, switches, sliders, text fields, lists that scroll. Pies, pictures and marks in the world do nothing.
// How it reads the contract stands in docs/plans/ws1-shell.md §2.
import vec;
import std;
import core;
import host;
import data;
import gfx;
import gfx.check;
namespace ui;

let WHITE: u32 = 0xfff4f1ee;   let GREY: u32 = 0xffb0a69c;   let BLUE: u32 = 0xffe58a2e;   let PRESSED: u32 = 0xffb06a1c;    // alpha, blue, green, red
let PANEL: u32 = 0xec140f0b;   let PLAIN: u32 = 0xe03a312a;  let DARK: u32 = 0xff241c16;
let PAD: f32 = 16.0;           // from the edge of a card to its widgets
let GAP: f32 = 8.0;            // between two widgets
let ROW: f32 = 48.0;           // height of a button
let TITLE: f32 = 56.0;
let FAR: f32 = 1.0e6;

struct Scroll { id: u64 = 0, at: f32 = 0.0, speed: f32 = 0.0, end: f32 = 0.0, below: f32 = 0.0, most: f32 = 0.0, room: f32 = 0.0 }      // below: height of what stands under the list; most: how far it can go; room: its height in the picture before
root struct Ui {
    scale: f32 = 1.0,
    letters: gfx::CheckLetters = gfx::CheckLetters { .. },
    marks: gfx::CheckMark[>..] = [], parts: gfx::CheckPart[>..] = [], clip: float4 = float4 { -1.0e6, -1.0e6, 1.0e6, 1.0e6 }, begun: i64 = 0,
    // the finger, or the left mouse button, that touches the pages
    finger: i32 = -1, mine: bool = false, x: f32 = 0.0, y: f32 = 0.0, from_x: f32 = 0.0, from_y: f32 = 0.0, moved: f32 = 0.0,
    began: bool = false, ended: bool = false, drags: bool = false, hit: u32 = 0, mouse_x: f32 = -1.0, mouse_y: f32 = -1.0, wheel: f32 = 0.0,
    // the card that is being filled
    cards: core::Rect[>..] = [], before: core::Rect[>..] = [], number: i64 = 0, card: core::Rect = core::Rect { .. }, titled: bool = false, inset: f32 = 0.0,
    cursor: f32 = 0.0, count: u32 = 0, main: i64 = -1, asks: bool = false, closing: u64 = 0,
    // the list that is being filled
    scrolls: Scroll[>..] = [], list: i64 = -1, in_list: bool = false, rows: i32 = 0, row: i32 = 0, row_y: f32 = 0.0, row_height: f32 = 0.0, id: u32 = 0,
    // the text field that has the keyboard
    focus: u32 = 0, focus_seen: bool = false, start: bool = false, focus_list: u64 = 0, focus_row: i32 = 0, follow: bool = false,      // follow: bring it back into sight
    slide: i64 = -1, card_name: u64 = 0, fit: core::Rect = core::Rect { .. },                          // a card that is lower than what stands in it: its place in `scrolls`, and the part that moves
    after: i64 = -1, main_end: i64 = -1, unsure: bool = false,                    // first mark below the list; end of the main button; first frame of a page
    said: u64 = 0, saying: u8[>..] = [],                                         // the widgets of this frame as text, for tools
    short: u8[>..] = [], was_short: u64 = 0,                                     // texts of this frame that end with dots
    view: core::View = core::View { .. }, screen: core::Rect = core::Rect { .. },     // for names over heads
}
struct Slice { icon: u8[..24] = "", text: u8[..32] = "", color: u32 = 0, on: bool = true }

fn create(u: Ui&) -> bool { gfx::check_letters_open(u.letters); return true; }
fn reload(u: Ui&, d: const data::Store&) { }                     // ui/, text/
fn begin(u: Ui&, events: const host::Event[:], screen: core::Rect, insets: float4, scale: f32) {
    u.scale = scale;
    u.screen = screen;
    u.marks.clear();
    u.parts.clear();
    u.begun = 0;
    u.clip = float4 { -FAR, -FAR, FAR, FAR };
    u.before.clear();
    u.before.append(u.cards);
    u.cards.clear();
    if u.focus != 0 && !u.focus_seen { u.focus = 0; host::keyboard(false); }     // its page is gone
    u.focus_seen = false;
    let again = u.unsure && u.began && u.hit == 0;               // the first picture of a page with a list had its buttons in the wrong place: a press that hit nothing there counts now
    u.unsure = false;
    if !again {
        if u.ended { u.finger = -1; u.mine = false; u.hit = 0; u.drags = false; }
        u.began = false;
        u.ended = false;
    }
    u.moved = 0.0;
    u.wheel = 0.0;
    for &e in events { match e {
        PointerDown d => if u.finger < 0 {
            u.finger = d.p.id;
            u.x = d.p.x;  u.y = d.p.y;  u.from_x = d.p.x;  u.from_y = d.p.y;
            u.began = true;
            for c in u.before { u.mine = u.mine || core::inside(c, u.x, u.y); }
        },
        PointerMove m => if m.p.id == u.finger {
            u.moved += m.p.y - u.y;
            u.x = m.p.x;  u.y = m.p.y;
            if abs(u.y - u.from_y) > 8.0 && abs(u.y - u.from_y) > abs(u.x - u.from_x) { u.drags = true; }
        },
        PointerUp p => if p.p.id == u.finger {
            u.ended = true;
            if p.cancelled { u.hit = 0; u.began = false; } else { u.x = p.p.x; u.y = p.p.y; }
        },
        Mouse m => { u.mouse_x = m.x; u.mouse_y = m.y; u.wheel += m.wheel; },
        Key k => if k.down && k.name == "enter" { u.focus = 0; host::keyboard(false); },
        _ => {},
    } }
}
fn taken(u: const Ui&, pointer: i32) -> bool { return pointer == u.finger && u.mine; }      // the UI has this finger, the world must not use it

// ── What everything else is made of ─────────────────────────────────────────────────────

// Letters that the simple font does not have become similar ones.
fn plain(text: const u8[:], out: u8[>..]&) {
    let like = ["– -", "— -", "→ ->", "← <-", "↔ <->", "· -", "× x", "≤ <=", "≥ >=", "“ \"", "” \"", "„ \"", "’ '", "… ...", "• -", "° '", "§ #", "ä ae", "ö oe", "ü ue",
        "Ä Ae", "Ö Oe", "Ü Ue", "ß ss", "é e", "è e", "² 2", "³ 3", "√ sqrt ", "± +-", "µ u", "− -", "≈ ~", "∞ inf", "✕ x", "✓ ok"];
    var i = 0;
    while i < text.len {
        let c = text[i];
        if c < 128 { out.push(c); i += 1; continue; }
        let size = if c >= 0xf0 { 4 } else if c >= 0xe0 { 3 } else { 2 };
        var found = "?"[..];
        for l in like { if l.len > size && l[..size] == text[i..min(i + size, text.len)] { found = l[size + 1..]; } }
        out.append(found);
        i += size;
    }
}
// Every text on every page goes through here, and none runs off the screen: it goes on in the next line while there is room for lines, then its
// letters get smaller, and only then it ends with three dots, and the log names it (AGON_DETAILS=1). So nobody takes half a sentence for all of it.
let SMALLEST: f32 = 6.0;                                          // height of the capitals: smaller ones cannot be read
fn write_text(u: Ui&, x: f32, y: f32, height: f32, colour: u32, text: const u8[:], bold: bool, most: f32, room: f32 = 0.0) -> bool {      // y: middle of all lines; room: for lines, 0: one line. False: with dots
    var simple: u8[>..] = [];
    plain(text, simple);
    var ends: i64[>..] = [];
    var size = height;
    break_lines(simple, size, most, ends);
    while size > SMALLEST && ends.len > 1 && ends.len * size * 2.1 > room { size = max(size - 0.5, SMALLEST); break_lines(simple, size, most, ends); }
    let lines = clamp((room / (size * 2.1)) as! i64, 1, ends.len);
    var from = 0;
    for i in 0..lines {
        let top = y + (i - (lines - 1) * 0.5) as! f32 * size * 2.1 - size * 0.5;
        if i == lines - 1 && lines < ends.len {
            var end = simple.len;
            while end > from && gfx::check_width(size, simple[from..end]) + gfx::check_width(size, "...") > most { end -= 1; }
            let dots = gfx::check_text(u.marks, x, top, size, colour, simple[from..end], bold);
            gfx::check_text(u.marks, dots, top, size, colour, "...", bold);
        } else { gfx::check_text(u.marks, x, top, size, colour, simple[from..ends[i]], bold); }
        from = ends[i];
        while from < simple.len && (simple[from] == ' ' || simple[from] == '\n') { from += 1; }
    }
    if lines < ends.len { format(u.short, simple, "\n"); }
    return lines == ends.len;
}
fn break_lines(text: const u8[:], size: f32, most: f32, ends: i64[>..]&) {        // where each line ends: at a space, or inside of a word that is longer than a line
    ends.clear();
    var from = 0;
    while from < text.len {
        var to = from;
        var good = -1;
        var wide: f32 = 0.0;
        while to < text.len && text[to] != '\n' {
            wide += gfx::check_width(size, text[to..to + 1]);
            if wide > most && to > from { break; }
            to += 1;
            if to < text.len && text[to] == ' ' { good = to; }
        }
        let end = if to == text.len || text[to] == '\n' || good < 0 { to } else { good };
        ends.push(end);
        from = end;
        while from < text.len && (text[from] == ' ' || text[from] == '\n') { from += 1; }
    }
    if ends.len == 0 { ends.push(text.len); }
}
fn small(u: const Ui&) -> f32 { return if u.scale < 2.0 { 8.0 } else { 7.5 }; }      // heights of the capitals: a coarse display needs larger ones
fn normal(u: const Ui&) -> f32 { return if u.scale < 2.0 { 9.5 } else { 9.0 }; }

fn part(u: Ui&, clip: float4) {                                  // what follows is cut at these edges
    if u.marks.len > u.begun { u.parts.push(gfx::CheckPart { clip: u.clip, first: u.begun as! u32, count: (u.marks.len - u.begun) as! u32 }); }
    u.begun = u.marks.len;
    u.clip = clip;
}
fn place(u: Ui&, height: f32) -> core::Rect {                    // where the next widget stands, and its number
    if u.rows > 0 {                                              // one row of the list
        let r = core::Rect { x: u.card.x + u.inset, y: u.row_y, w: u.card.w - 2.0 * u.inset, h: u.row_height - GAP };
        u.id = (u.number * 100000 + 50000 + u.row % 50000) as! u32;
        u.in_list = true;
        u.rows -= 1;
        u.row += 1;
        u.row_y += u.row_height;
        return r;
    }
    if u.in_list { u.in_list = false; part(u, float4 { -FAR, -FAR, FAR, FAR }); }    // the list is over
    if u.list >= 0 && u.after < 0 { u.after = u.marks.len; }
    let r = core::Rect { x: u.card.x + u.inset, y: u.cursor, w: u.card.w - 2.0 * u.inset, h: height };
    u.count += 1;
    u.id = (u.number * 100000) as! u32 + u.count;
    u.cursor += height + GAP;
    return r;
}
fn touch(u: Ui&, r: core::Rect, text: const u8[:]) -> bool {     // whether the widget that was placed last was tapped just now
    let on = core::inside(r, u.x, u.y) && u.y >= u.clip.y && u.y <= u.clip.w;
    if r.y + r.h * 0.5 > u.clip.y && r.y + r.h * 0.5 < u.clip.w {
        format(u.saying, text, " \t", (r.x + r.w * 0.5) as! i32, " ", (r.y + r.h * 0.5) as! i32, "\n");
    }
    if u.began && u.mine && on { u.hit = u.id; }
    if u.hit != u.id { return false; }
    if u.drags && (u.in_list || u.slide >= 0) { u.hit = 0; return false; }         // a finger that scrolls presses nothing
    return u.ended && on;
}
fn box(u: Ui&, r: core::Rect, radius: f32, colour: u32) { gfx::check_box(u.marks, r.x, r.y, r.w, r.h, radius, colour); }

// ── The widgets of the contract ─────────────────────────────────────────────────────────

fn card(u: Ui&, rect: core::Rect, title: const u8[:]) -> bool {  // false once: the player closed it with the cross
    u.cards.push(rect);
    u.card = rect;
    if u.began && core::inside(rect, u.from_x, u.from_y) { u.mine = true; }       // also a page that is drawn for the first time: it was not among the cards of the picture before
    u.number = 1;                                                // from its title and column, not from how many came before: those come and go while a finger is down. Its height changes too
    for c in title { u.number = (u.number * 31 + c) % 40009; }
    for v in [rect.x, rect.w] { u.number = (u.number * 31 + abs(v) as! i64) % 40009; }
    u.titled = title.len > 0;
    u.inset = if u.titled { PAD } else { 0.0 };
    u.count = 0;
    u.main = -1;
    u.asks = false;
    u.list = -1;
    u.after = -1;
    u.in_list = false;
    u.slide = -1;
    u.rows = 0;
    u.cursor = rect.y;
    if !u.titled { return true; }
    box(u, rect, 20.0, PANEL);
    let high = min(rect.h, TITLE);
    let cross = core::Rect { x: rect.x + rect.w - 52.0, y: rect.y + high * 0.5 - 24.0, w: 48.0, h: 48.0 };
    u.id = (u.number * 100000 + 99999) as! u32;
    let closed = touch(u, cross, "x");
    write_text(u, rect.x + PAD + 4.0, rect.y + high * 0.5, if high < TITLE { small(u) } else { normal(u) + 1.5 }, WHITE, title, high >= TITLE, rect.w - PAD - 60.0, high - 8.0);
    let colour = if u.hit == u.id { WHITE } else { GREY };
    write_text(u, cross.x + 19.0, cross.y + 24.0, normal(u) + 3.0, colour, "x", false, 40.0);
    u.cursor = rect.y + high;
    u.fit = core::Rect { x: rect.x, y: u.cursor, w: rect.w, h: max(rect.h - high - 4.0, 0.0) };
    u.card_name = hash(title);
    let name = u.card_name + 1;                                  // too much for this card, as the picture before has shown: it scrolls (card_end)
    for i in 0..u.scrolls.len { if u.scrolls[i].id == name && u.scrolls[i].most > 0.0 { u.slide = i; } }
    if u.slide >= 0 {
        let at = scroll(u, u.slide, u.fit, u.scrolls[u.slide].most, ROW);
        if u.scrolls[u.slide].room != u.fit.h { u.follow = true; }
        bar(u, u.fit, at, u.scrolls[u.slide].most);
        part(u, float4 { u.fit.x, u.fit.y, u.fit.x + u.fit.w, u.fit.y + u.fit.h });
        u.cursor -= at;
    }
    return !closed;
}
// What a finger or the wheel does to something that scrolls: where it stands now.
fn scroll(u: Ui&, which: i64, area: core::Rect, most: f32, step: f32) -> f32 {
    var at = u.scrolls[which].at;
    var speed = u.scrolls[which].speed;
    if u.mine && u.finger >= 0 && core::inside(area, u.from_x, u.from_y) {
        if u.drags { at -= u.moved; speed = -u.moved; }
        if u.began { speed = 0.0; }
    } else { at += speed; speed *= 0.93; if abs(speed) < 0.2 { speed = 0.0; } }
    if core::inside(area, u.mouse_x, u.mouse_y) { at -= u.wheel * step; }
    at = clamp(at, 0.0, most);
    u.scrolls[which].at = at;
    u.scrolls[which].speed = speed;
    return at;
}
fn bar(u: Ui&, area: core::Rect, at: f32, most: f32) {
    if most > 0.0 { gfx::check_box(u.marks, area.x + area.w - 7.0, area.y + at / (most + area.h) * area.h, 3.0, area.h / (most + area.h) * area.h, 1.5, 0x80ffffff); }
}
fn card_end(u: Ui&) {
    if u.in_list || u.rows > 0 { u.rows = 0; u.in_list = false; part(u, float4 { -FAR, -FAR, FAR, FAR }); }
    if u.slide >= 0 { part(u, float4 { -FAR, -FAR, FAR, FAR }); }
    if u.titled && u.list < 0 && u.fit.h > 0.0 {
        let moves = u.slide >= 0;
        let over = u.cursor + (if u.slide >= 0 { u.scrolls[u.slide].at } else { 0.0 }) - GAP - (u.fit.y + u.fit.h);
        if over > 1.0 && u.slide < 0 {                           // it does not fit: from the next picture on it scrolls
            let name = u.card_name + 1;
            for i in 0..u.scrolls.len { if u.scrolls[i].id == name { u.slide = i; } }
            if u.slide < 0 { u.slide = u.scrolls.len; u.scrolls.push(Scroll { id: name, .. }); }
            u.unsure = true;
        }
        if u.slide >= 0 { u.scrolls[u.slide].most = if over > 1.0 { over + GAP } else { 0.0 }; u.scrolls[u.slide].room = if moves { u.fit.h } else { -1.0 }; }
    }
    u.slide = -1;
    if u.list >= 0 {
        let below = u.cursor - u.scrolls[u.list].end;
        let more = below - u.scrolls[u.list].below;
        if more != 0.0 {                                         // the first frame of this page: the list left too little space, so everything below it moves up
            u.scrolls[u.list].below = below;
            u.unsure = true;
            if u.after >= 0 { for i in u.after..u.marks.len { u.marks[i].at.y -= more; } }
            for &p in u.parts { if p.clip.w == u.scrolls[u.list].end - GAP { p.clip.w -= more; } }
        }
    }
    if u.main >= 0 && (u.asks || !u.titled) && u.marks[u.main].colour == PLAIN {     // the main button of the page
        u.marks[u.main].colour = BLUE;
        for i in u.main + 1..u.main_end { if u.marks[i].colour == GREY { u.marks[i].colour = WHITE; } }
    }
}
fn label(u: Ui&, text: const u8[:]) {
    if !u.titled && u.count == 0 && !u.in_list {                 // alone on the world: a headline
        let title, below, two = split_once(text, '\n');
        let r = place(u, 40.0);
        gfx::check_text(u.marks, r.x, r.y + 4.0, 24.0, WHITE, title, true);
        if two { write_text(u, r.x + 1.0, r.y + 46.0, small(u), GREY, below, false, r.w); }
        return;
    }
    var simple: u8[>..] = [];
    plain(text, simple);
    if u.rows > 0 {                                              // a row of a list: all of it in there
        let r = place(u, 0.0);
        write_text(u, r.x + 4.0, r.y + r.h * 0.5, small(u), WHITE, simple, false, r.w - 8.0, r.h);
        return;
    }
    let height = small(u);
    for row in split(simple, '\n') {
        var ends: i64[>..] = [];
        break_lines(row, height, u.card.w - 2.0 * u.inset - 8.0, ends);
        var from = 0;
        for end in ends {
            let r = place(u, height * 2.4 - GAP);
            write_text(u, r.x + 4.0, r.y + r.h * 0.5, height, GREY, row[from..end], false, FAR);
            from = end;
            while from < row.len && row[from] == ' ' { from += 1; }
        }
    }
    u.cursor += 4.0;
}
fn button(u: Ui&, text: const u8[:]) -> bool {                   // what stands after a line break is a second, smaller line
    let title, below, two = split_once(text, '\n');
    let list = u.rows > 0;
    let r = place(u, if two { ROW + 8.0 } else { ROW });
    let tapped = touch(u, r, title);
    let main = !list && (u.titled || u.main < 0);
    if main { u.main = u.marks.len; }
    box(u, r, 14.0, if u.hit == u.id { PRESSED } else { PLAIN });
    let left = list || two;
    let y = r.y + r.h * 0.5;
    let wide = gfx::check_width(normal(u), title);
    write_text(u, if left { r.x + 16.0 } else { r.x + max((r.w - wide) * 0.5, 12.0) }, if two { y - 9.0 } else { y }, normal(u), WHITE, title, !list, if left { r.w - 32.0 } else { r.w - 24.0 }, if two { 20.0 } else { r.h });
    if two { write_text(u, r.x + 16.0, y + 10.0, small(u) - 0.5, if u.hit == u.id { WHITE } else { GREY }, below, false, r.w - 32.0); }
    if main { u.main_end = u.marks.len; }
    return tapped;
}
fn toggle(u: Ui&, text: const u8[:], on: bool&) -> bool {
    let r = place(u, ROW);
    let tapped = touch(u, r, text);
    if tapped { on = !on; }
    let y = r.y + r.h * 0.5;
    if u.hit == u.id { box(u, r, 14.0, PLAIN); }
    write_text(u, r.x + 4.0, y, normal(u), WHITE, text, false, r.w - 72.0, r.h);
    gfx::check_box(u.marks, r.x + r.w - 52.0, y - 14.0, 48.0, 28.0, 14.0, if on { BLUE } else { PLAIN });
    gfx::check_box(u.marks, r.x + r.w - (if on { 28.0 } else { 48.0 }), y - 10.0, 20.0, 20.0, 10.0, if on { WHITE } else { GREY });
    return tapped;
}
fn slider(u: Ui&, text: const u8[:], value: f32&, lo: f32, hi: f32) -> bool {
    let r = place(u, ROW);
    touch(u, r, text);
    let before = value;
    let left = r.x + 14.0;
    let width = r.w - 28.0;
    if u.hit == u.id && !u.drags { value = lo + (hi - lo) * clamp((u.x - left) / width, 0.0, 1.0); }
    var number: u8[..24] = "";
    format_flt(number, value, if hi - lo > 20.0 { 0 } else if hi - lo > 2.0 { 1 } else { 2 });
    let y = r.y + 12.0;
    write_text(u, r.x + 4.0, y, normal(u), WHITE, text, false, r.w - 72.0);
    write_text(u, r.x + r.w - 4.0 - gfx::check_width(normal(u), number), y, normal(u), WHITE, number, false, 68.0);
    let at = left + width * clamp((value - lo) / max(hi - lo, 0.0001), 0.0, 1.0);
    gfx::check_box(u.marks, left, r.y + 33.0, width, 4.0, 2.0, PLAIN);
    gfx::check_box(u.marks, left, r.y + 33.0, at - left, 4.0, 2.0, BLUE);
    gfx::check_box(u.marks, at - 9.0, r.y + 26.0, 18.0, 18.0, 9.0, WHITE);
    return value != before;
}
fn field(u: Ui&, text: const u8[:], value: u8[..120]&) -> bool { // opens the keyboard
    let r = place(u, ROW + 14.0);
    u.asks = true;
    var changed = false;
    if u.focus == u.id {                                         // first what was typed: a tap on a field that already has the keyboard would bring the old text back
        var all: u8[>..] = [];
        if host::typed(all) {
            value.clear();
            for c in all { if c >= 32 && value.len < 100 { value.push(c); } }
            changed = true;
        }
    }
    if touch(u, r, text) { u.focus = u.id; host::keyboard(true, value); u.follow = true; }
    let writes = u.focus == u.id;
    let lower = if u.in_list { 14.0 } else { 18.0 };              // in a list it has to be as high as every other row
    let high = r.h - lower;
    if writes {
        u.focus_seen = true;
        u.focus_list = if u.in_list { u.scrolls[u.list].id } else { 0 };
        u.focus_row = u.row - 1;
        if u.follow && u.slide >= 0 {                            // the keyboard came, or the finger chose this one: all of it has to be seen
            u.scrolls[u.slide].at = max(u.scrolls[u.slide].at + max(r.y + r.h + 4.0 - u.fit.y - u.fit.h, 0.0) - max(u.fit.y - r.y, 0.0), 0.0);
            u.scrolls[u.slide].speed = 0.0;
        }
        u.follow = false;
    }
    write_text(u, r.x + 4.0, r.y + 6.0, small(u) - 0.5, GREY, text, false, r.w - 8.0);
    let y = r.y + lower;
    if writes { gfx::check_box(u.marks, r.x - 1.5, y - 1.5, r.w + 3.0, high + 3.0, 13.0, BLUE); }
    gfx::check_box(u.marks, r.x, y, r.w, high, 12.0, DARK);
    var from = 0;                                                // what is being typed: its end has to be seen
    if writes { while from < value.len && gfx::check_width(normal(u), value[from..]) > r.w - 32.0 { from += 1; } }
    write_text(u, r.x + 14.0, y + high * 0.5, normal(u), WHITE, value[from..], false, r.w - 32.0);
    if writes && host::now_ms() as! i64 / 500 % 2 == 0 {
        var simple: u8[>..] = [];
        plain(value, simple);
        gfx::check_box(u.marks, r.x + 14.0 + min(gfx::check_width(normal(u), simple), r.w - 32.0), y + high * 0.5 - 10.0, 1.5, 20.0, 0.0, WHITE);
    }
    return changed;
}
fn list(u: Ui&, id: const u8[:], rows: i32, row_height: f32) -> i32, i32 {   // first and last visible row; then one widget for each of them
    let name = hash(id);
    u.list = -1;
    for i in 0..u.scrolls.len { if u.scrolls[i].id == name { u.list = i; } }
    if u.list < 0 { u.list = u.scrolls.len; u.scrolls.push(Scroll { id: name, .. }); }
    u.asks = true;
    let top = u.cursor;
    let room = max(u.card.y + u.card.h - (if u.titled { PAD - GAP } else { 0.0 }) - u.scrolls[u.list].below - top, row_height);
    let area = core::Rect { x: u.card.x, y: top, w: u.card.w, h: room };
    let most = max(rows * row_height - GAP - room, 0.0);
    if u.focus != 0 && u.focus_list == name && u.scrolls[u.list].room != room {      // the keyboard came: what is typed stays in sight
        u.scrolls[u.list].at = clamp(u.scrolls[u.list].at, (u.focus_row + 1) * row_height - room, max(u.focus_row * row_height, (u.focus_row + 1) * row_height - room));
        u.scrolls[u.list].speed = 0.0;
    }
    u.scrolls[u.list].room = room;
    let at = scroll(u, u.list, area, most, row_height);
    u.scrolls[u.list].end = top + room + GAP;
    u.cursor = top + room + GAP;
    if rows <= 0 { return 0, -1; }
    let first = (at / row_height) as! i32;
    let last = min(rows - 1, ((at + room) / row_height) as! i32);
    bar(u, area, at, most);
    part(u, float4 { u.card.x, top, u.card.x + u.card.w, top + room });
    u.rows = last - first + 1;
    u.row = first;
    u.row_y = top + first * row_height - at;
    u.row_height = row_height;
    return first, last;
}
fn pie(u: Ui&, center: float2, radius: f32, items: const Slice[:]) -> i32, bool { return 0, false; }
fn image(u: Ui&, picture: gfx::Handle, rect: core::Rect) { }
fn camera(u: Ui&, view: const core::View&) { u.view = view; }                   // for the marks below, which lie in the world
fn line(u: Ui&, a: float3, b: float3, color: u32) { }
fn ring(u: Ui&, at: float3, normal: float3, radius: f32, color: u32) { }
fn text_at(u: Ui&, at: float3, text: const u8[:]) {              // a name over a head: always readable, never on top of a card
    let v .= u.view;
    let d = at - v.position;
    let right = normalize(cross(v.forward, v.up));
    let deep = dot(d, v.forward);
    if deep < 0.2 { return; }
    let k = u.screen.h * 0.5 / tan(v.fov_y_rad * 0.5) / deep;
    let wide = gfx::check_width(normal(u), text);
    let x = u.screen.x + u.screen.w * 0.5 + dot(d, right) * k - wide * 0.5;
    let y = u.screen.y + u.screen.h * 0.5 - dot(d, cross(right, v.forward)) * k;
    if x < u.screen.x || y < u.screen.y + 14.0 || x + wide > u.screen.x + u.screen.w || y > u.screen.y + u.screen.h - 14.0 { return; }
    for c in u.cards { if x < c.x + c.w && x + wide > c.x && y + 14.0 > c.y && y - 14.0 < c.y + c.h { return; } }
    gfx::check_box(u.marks, x - 10.0, y - 14.0, wide + 20.0, 28.0, 14.0, DARK);
    write_text(u, x, y, normal(u), WHITE, text, true, wide + 1.0);
}
fn tr(u: const Ui&, key: const u8[:]) -> const u8[:] { return key; }         // text in the player's language; without one: the key itself
fn draw(u: Ui&) {                                                // into the screen pass, at native resolution
    part(u, float4 { -FAR, -FAR, FAR, FAR });
    if u.marks.len > 0 { gfx::check_letters_draw(u.letters, u.marks, u.parts); }
    let words = hash(u.saying[..]);
    if !u.unsure && words != u.said {                     // tools find a button by its text (AGON_DETAILS=1)
        host::log(0, "buttons:");
        for one in split(u.saying, '\n') { if one.len > 0 { host::log(0, one); } }
    }
    let short = hash(u.short[..]);
    if !u.unsure && short != u.was_short { u.was_short = short; for one in split(u.short, '\n') { if one.len > 0 { host::log(0, str("ends with dots: ", one)); } } }
    u.short.clear();
    if !u.unsure { u.said = words; }
    u.saying.clear();
}
