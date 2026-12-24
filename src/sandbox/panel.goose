// src/sandbox/panel.goose (sandbox): the buttons at the edges and the strip with materials. Few words, everything at least 44 points high, nothing over the tray.
import std;
import vec;
import core;
import host;
import gfx;
import gfx.check;
import matter;
namespace sandbox;

enum Act { None, Pause, Step, Reset, Clear, Weight, Erase, Grab, Hot, Cold, Size }
struct Button { act: Act = Act.None, at: core::Rect = core::Rect { .. } }
struct Chip { paint: i64 = 0, at: core::Rect = core::Rect { .. } }
let CHIP_W: f32 = 56.0;   let CHIP_H: f32 = 60.0;   let HIGH: f32 = 46.0;   let GAP: f32 = 6.0;

struct Panel { top: f32 = 0.0, bottom: f32 = 0.0, strip: core::Rect = core::Rect { .. }, scroll: f32 = 0.0, runs: f32 = 0.0, most: f32 = 0.0 }     // top, bottom: between these heights nothing covers the scene

fn row(x: f32, y: f32, w: f32, i: i64, n: i64) -> core::Rect {
    let one = (w - GAP * (n - 1)) / n;
    return core::Rect { x: x + (one + GAP) * i, y: y, w: one, h: HIGH };
}
fn panel_place(p: Panel&, buttons: Button[>..]&, chips: Chip[>..]&) {
    let all = host::screen();  let safe = host::safe_insets();
    let x = safe.x + 8.0;  let w = min(all.w - safe.x - safe.z - 16.0, 620.0);
    let left = x + (all.w - safe.x - safe.z - 16.0 - w) * 0.5;
    buttons.clear();  chips.clear();
    let top = safe.y + 8.0;
    let up: Act[5] = [Act.Pause, Act.Step, Act.Reset, Act.Clear, Act.Weight];
    for i in 0..5 { buttons.push(Button { act: up[i], at: row(left, top, w, i, 5) }); }
    let rows: f32 = if all.h > 560.0 { 2.0 } else { 1.0 };     // a low screen has one row of materials
    let end = all.h - max(safe.w, 6.0) - 6.0;
    p.strip = core::Rect { x: 0.0, y: end - CHIP_H * rows, w: all.w, h: CHIP_H * rows };
    let low: Act[5] = [Act.Erase, Act.Grab, Act.Hot, Act.Cold, Act.Size];
    for i in 0..5 { buttons.push(Button { act: low[i], at: row(left, p.strip.y - HIGH - 8.0, w, i, 5) }); }
    let per = rows as! i64;
    let columns = (PAINTS.len + per - 1) / per;
    p.most = max(0.0, columns * CHIP_W + 12.0 - all.w);
    p.scroll = clamp(p.scroll, 0.0, p.most);
    let begin = if p.most > 0.0 { 6.0 } else { (all.w - columns * CHIP_W) * 0.5 };
    for i in 0..PAINTS.len {
        chips.push(Chip { paint: i, at: core::Rect { x: begin + (i / per) * CHIP_W - p.scroll, y: p.strip.y + (i % per) * CHIP_H, w: CHIP_W, h: CHIP_H } });
    }
    p.top = top + HIGH;  p.bottom = p.strip.y - HIGH - 8.0;
}

let DARK: u32 = 0xd8201a16;   let LIGHT: u32 = 0xfff4f1ec;   let DIM: u32 = 0xffb9b0a6;   let PICKED: u32 = 0xfff4f1ec;   let INK: u32 = 0xff1f1a16;
fn words(marks: gfx::CheckMark[>..]&, r: core::Rect, y: f32, high: f32, colour: u32, text: const u8[:], bold: bool = false) {
    gfx::check_text(marks, r.x + (r.w - gfx::check_width(high, text)) * 0.5, y, high, colour, text, bold);
}
fn name_of(a: Act, paused: bool, floats: bool) -> const u8[:] {
    return match a { Pause => if paused { "Play" } else { "Pause" }, Step => "Step", Reset => "Reset", Clear => "Clear", Weight => if floats { "Fall" } else { "Float" }, Erase => "Erase", Grab => "Grab", Hot => "Heat", Cold => "Cool", _ => "" };
}
struct Shown { paint: i64, tool: Act, paused: bool, floats: bool, size: i64, down: Act }      // what is chosen
fn panel_draw(p: const Panel&, buttons: const Button[:], chips: const Chip[:], looks: const u32[:], now: Shown, marks: gfx::CheckMark[>..]&) {
    for &b in buttons {
        let on = b.act == now.tool || (b.act == Act.Pause && now.paused) || (b.act == Act.Weight && now.floats);
        let r = b.at;
        gfx::check_box(marks, r.x, r.y, r.w, r.h, 12.0, if b.act == now.down && !on { 0xe85a5048 } else if on { PICKED } else { DARK });
        let ink = if on { INK } else { LIGHT };
        if b.act == Act.Size {                 // the brush as large as it is
            let d: f32 = [9.0 as f32, 17.0, 27.0][now.size];
            gfx::check_box(marks, r.x + (r.w - 34.0) * 0.5, r.y + (r.h - 34.0) * 0.5, 34.0, 34.0, 17.0, 0x30ffffff);
            gfx::check_box(marks, r.x + (r.w - d) * 0.5, r.y + (r.h - d) * 0.5, d, d, d * 0.5, LIGHT);
            continue;
        }
        words(marks, r, r.y + (r.h - 11.0) * 0.5, 11.0, ink, name_of(b.act, now.paused, now.floats), true);
    }
    gfx::check_box(marks, -20.0, p.strip.y - 3.0, p.strip.w + 40.0, 400.0, 0.0, 0xd8201a16);
    for &c in chips {
        let r = c.at;
        if r.x > p.strip.w || r.x + r.w < 0.0 { continue; }
        let on = now.tool == Act.None && now.paint == c.paint;
        let s: f32 = 34.0;
        if on { gfx::check_box(marks, r.x + 3.0, r.y + 2.0, r.w - 6.0, r.h - 4.0, 12.0, PICKED); }
        gfx::check_box(marks, r.x + (r.w - s) * 0.5, r.y + 6.0, s, s, 9.0, looks[c.paint]);
        words(marks, r, r.y + 45.0, 7.5, if on { INK } else { DIM }, PAINTS[c.paint].name, on);
    }
}
