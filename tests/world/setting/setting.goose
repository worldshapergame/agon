// tests/world/setting/setting.goose (WS3): what the tests of the world share: a reader for the style files of mods/agon.base/terrain/
// (as long as `data` cannot read them), and pictures straight from the exact world.
import core;
import host;
import gfx;
import data;
import world;
import json;
import os;
import std;
import vec;
import .halves;
import .land;
import .moving;
import .random;
import .rays;
import .sharp;
import .through;
namespace setting;

// ── Style files ─────────────────────────────────────────────────────────────────────────

// JSON with // comments and commas before a closing bracket, as docs/MODDING.md §4 allows.
fn plain_json(text: const u8[:], out: u8[>..]&) {
    var i = 0;
    var quoted = false;
    while i < text.len {
        let c = text[i];
        if quoted {
            out.push(c);
            if c == '\\' { i += 1; out.push(text[i]); } else if c == '"' { quoted = false; }
        } else if c == '"' { quoted = true; out.push(c); }
        else if c == '/' && i + 1 < text.len && text[i + 1] == '/' { while i < text.len && text[i] != '\n' { i += 1; } continue; }
        else if c == ',' {
            var k = i + 1;
            while k < text.len && (text[k] <= ' ') { k += 1; }
            if text[k] != '}' && text[k] != ']' { out.push(c); }
        } else { out.push(c); }
        i += 1;
    }
}
// "800 m", "40 cm", "-2.5 km", "30 %", 0.5: metres or a plain number.
fn amount(v: json::Node?, other: f32) -> f32 {
    let n, is_number = json::as_f64(v);
    if is_number { return n as f32; }
    let s, is_text = json::as_string(v);
    if !is_text { return other; }
    var i = 0;
    let x = number(s, i);
    while i < s.len && s[i] == ' ' { i += 1; }
    let unit = s[i..];
    let by = if unit == "km" { 1000.0 } else if unit == "cm" { 0.01 } else if unit == "mm" { 0.001 } else if unit == "%" { 0.01 } else { 1.0 };
    return (x * by) as f32;
}
fn number(s: const u8[:], i: i64&) -> f64 {
    var sign = 1.0;
    if i < s.len && s[i] == '-' { sign = -1.0; i += 1; }
    var x = 0.0;
    while i < s.len && s[i] >= '0' && s[i] <= '9' { x = x * 10.0 + (s[i] - '0'); i += 1; }
    if i < s.len && s[i] == '.' {
        i += 1;
        var part = 0.1;
        while i < s.len && s[i] >= '0' && s[i] <= '9' { x = x + part * (s[i] - '0'); part = part * 0.1; i += 1; }
    }
    return sign * x;
}

// A small calculator for `where`: + - * / < > ( ), numbers, slope, height, min, max, clamp.
struct Reader { at: i64 = 0, slope: f64 = 0.0, height: f64 = 0.0 }
fn gap(s: const u8[:], r: Reader&) { while r.at < s.len && s[r.at] == ' ' { r.at += 1; } }
fn eat(s: const u8[:], r: Reader&, c: u8) -> bool { gap(s, r); if r.at < s.len && s[r.at] == c { r.at += 1; return true; } return false; }
recursive fn compared(s: const u8[:], r: Reader&) -> f64 {
    let a = summed(s, r);
    if eat(s, r, '<') { let b = summed(s, r); return if a < b { 1.0 } else { 0.0 }; }
    if eat(s, r, '>') { let b = summed(s, r); return if a > b { 1.0 } else { 0.0 }; }
    return a;
}
recursive fn summed(s: const u8[:], r: Reader&) -> f64 {
    var a = product(s, r);
    while true {
        if eat(s, r, '+') { a = a + product(s, r); } else if eat(s, r, '-') { a = a - product(s, r); } else { return a; }
    }
    return a;
}
recursive fn product(s: const u8[:], r: Reader&) -> f64 {
    var a = single(s, r);
    while true {
        if eat(s, r, '*') { a = a * single(s, r); } else if eat(s, r, '/') { a = a / single(s, r); } else { return a; }
    }
    return a;
}
recursive fn single(s: const u8[:], r: Reader&) -> f64 {
    if eat(s, r, '-') { return -single(s, r); }
    if eat(s, r, '(') { let v = compared(s, r); assert(eat(s, r, ')')); return v; }
    gap(s, r);
    if s[r.at] >= '0' && s[r.at] <= '9' { return number(s, r.at); }
    let from = r.at;
    while r.at < s.len && s[r.at] >= 'a' && s[r.at] <= 'z' { r.at += 1; }
    let word = s[from..r.at];
    if word == "slope" { return r.slope; }
    if word == "height" { return r.height; }
    assert(eat(s, r, '('));
    var a = compared(s, r);
    var low = word != "min";                   // clamp(x, lo, hi): first not below, then not above
    while eat(s, r, ',') {
        let b = compared(s, r);
        if low == (b > a) { a = b; }
        if word == "clamp" { low = false; }
    }
    assert(eat(s, r, ')'));
    return a;
}

fn text_of(v: json::Node?, out: u8[..48]&) { let s, ok = json::as_string(v); if ok { out = ""; out.append(s); } }

// All styles of a file, and the text of every formula in the order of the tables that world::compile makes.
struct Named { key: u8[..48] = "", style: world::Style = world::Style { .. }, formulas: u8[..96][..24] = [] }
fn read_styles(file: const u8[:], out: Named[>..]&) {
    var text: u8[>..] = [];
    if !read_file(file, text) { print("no file ", file); assert(false); }
    var clean: u8[>..] = [];
    plain_json(text, clean);
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, problem = json::parse(clean, nodes, decoded);
    if problem.len > 0 { print(file, ": ", problem); assert(false); }
    let add = json::member(root, "add");
    guard add else { print(file, " has no add"); assert(false); return; }
    json::each(add) { one =>
        var n = Named { .. };
        n.key.append(one.key);
        let like, is_like = json::as_string(json::member(one, "like"));
        if is_like { for &o in out { if o.key == like { n.style = o.style; n.formulas = o.formulas; } } }
        text_of(json::member(one, "name"), n.style.name);
        text_of(json::member(one, "material"), n.style.material);
        text_of(json::member(one, "water"), n.style.water);
        n.style.water_level = amount(json::member(one, "water_level"), n.style.water_level);
        let layers = json::member(one, "layers");
        if layers {
            n.style.layers.clear();
            n.formulas.clear();
            json::each(layers) { row =>
                var l = world::LayerData { .. };
                let kind, has = json::as_string(json::member(row, "noise"));
                if has { l.noise = ""; l.noise.append(kind); }
                l.size = amount(json::member(row, "size"), l.size);
                l.height = amount(json::member(row, "height"), l.height);
                l.width = amount(json::member(row, "width"), l.width);
                l.patch = amount(json::member(row, "patch"), l.patch);
                l.share = amount(json::member(row, "share"), l.share);
                text_of(json::member(row, "material"), l.material);
                let how, limited = json::as_string(json::member(row, "where"));
                var f: u8[..96] = "";
                if limited { l.where.code.push(1); f.append(how[1..]); }
                n.formulas.push(f);
                n.style.layers.push(l);
            }
        }
        let covers = json::member(one, "covers");
        if covers {
            n.style.covers.clear();
            json::each(covers) { row =>
                var c = world::CoverData { .. };
                text_of(json::member(row, "material"), c.material);
                c.depth = amount(json::member(row, "depth"), c.depth);
                c.above = amount(json::member(row, "above"), c.above);
                c.below = amount(json::member(row, "below"), c.below);
                c.flatter = amount(json::member(row, "flatter"), c.flatter);
                c.steeper = amount(json::member(row, "steeper"), c.steeper);
                c.band = amount(json::member(row, "band"), c.band);
                c.share = amount(json::member(row, "share"), c.share);
                n.style.covers.push(c);
            }
        }
        let caves = json::member(one, "caves");
        if caves {
            n.style.caves.clear();
            json::each(caves) { row =>
                var c = world::CaveData { .. };
                c.size = amount(json::member(row, "size"), c.size);
                c.radius = amount(json::member(row, "radius"), c.radius);
                c.above = amount(json::member(row, "above"), c.above);
                c.below = amount(json::member(row, "below"), c.below);
                c.patch = amount(json::member(row, "patch"), c.patch);
                c.share = amount(json::member(row, "share"), c.share);
                n.style.caves.push(c);
            }
        }
        out.push(n);
    }
}

// Makes the world of a style. The tables of the formulas are filled here, because `data` cannot calculate yet.
fn open(w: world::World&, n: const Named&, seed: u64) {
    if w.styles.len == 0 { w.styles.push(data::Row<world::Style> { name: "", from: 0, value: n.style }); } else { w.styles[0].value = n.style; }
    world::create(w, 0, seed);
    for i in 0..w.layers.len {
        if w.layers[i].table < 0 { continue; }
        // Which layer of the file is it? The one with the same size and height.
        for k in 0..n.style.layers.len {
            let l .= n.style.layers[k];
            if l.where.code.len == 0 || world::kind_of(l.noise) != w.layers[i].kind || l.size * 16.0 != w.layers[i].across { continue; }
            for a in 0..17 { for b in 0..17 {
                var r = Reader { slope: if a == 16 { 1.0e6 } else { (a as f64) / (16 - a) }, .. };
                r.height = (w.table_from + (b as f64) / (w.table_by)) / 16.0;
                let v = compared(n.formulas[k], r);
                w.tables[w.layers[i].table + a * 17 + b] = world::clamp01(v as f32);
            } }
        }
    }
    world::store(w);
}

// ── Pictures ────────────────────────────────────────────────────────────────────────────

struct Color { name: u8[..24] = "", rgb: u32 = 0 }
let COLORS: Color[] = [
    Color { name: "granite", rgb: 0x8a8780 }, Color { name: "gravel", rgb: 0x9a9184 }, Color { name: "grass", rgb: 0x5f7f35 }, Color { name: "soil", rgb: 0x6b4f35 },
    Color { name: "sand", rgb: 0xd8c08a }, Color { name: "sandstone", rgb: 0xb98556 }, Color { name: "snow", rgb: 0xf0f4f8 }, Color { name: "clay", rgb: 0xa5674a },
    Color { name: "limestone", rgb: 0xc4bca6 }, Color { name: "basalt", rgb: 0x4c4b4d }, Color { name: "ice", rgb: 0xbfdcec }, Color { name: "moss", rgb: 0x6f8a3a },
    Color { name: "red", rgb: 0xc23b30 }, Color { name: "blue", rgb: 0x2f63b8 }, Color { name: "yellow", rgb: 0xe0b030 }, Color { name: "white", rgb: 0xe6e4de },
    Color { name: "green", rgb: 0x3f9a4c }, Color { name: "wood", rgb: 0x9a6b40 },
];
fn recipe(name: const u8[:]) -> u32 { for i in 0..COLORS.len { if COLORS[i].name == name { return (i + 1) as u32; } } return 0; }
fn name_all(w: world::World&) { for i in 0..COLORS.len { world::material(w, COLORS[i].name, (i + 1) as u32); } }

struct Camera {                                // the same order as in shaders/world/check/look.comp
    lo: u32[3] = [0; 3], hi: i32[3] = [0; 3], sub: i32[3] = [0; 3], first_row: i32 = 0,
    right: f32[3] = [1.0, 0.0, 0.0], up: f32[3] = [0.0, 1.0, 0.0], ahead: f32[3] = [0.0, 0.0, -1.0], sun: f32[3] = [0.5, 0.62, 0.4],
    angle: f32 = 0.002, width: i32 = 480, height: i32 = 270, finest: i32 = -13,
    haze: f32 = 0.0000025, colors: u32[64] = [0; 64],
}
// An eye at a place that looks into a direction (turn around the vertical axis from north, and up or down, both in degrees).
fn eye(at: core::FinePos, turn: f64, tilt: f64, fov: f64, width: i32, height: i32) -> Camera {
    var c = Camera { width: width, height: height, .. };
    let s = world::spot_of(at);
    for k in 0..3 { c.lo[k] = s.cell[k] as! u32; c.hi[k] = (s.cell[k] >> 32) as! i32; c.sub[k] = s.sub[k]; }
    let a = turn * 0.017453292519943295;
    let b = tilt * 0.017453292519943295;
    let sa = core::exact_sin(a);  let ca = core::exact_cos(a);  let sb = core::exact_sin(b);  let cb = core::exact_cos(b);
    c.ahead = [(sa * cb) as f32, sb as f32, (-ca * cb) as f32];
    c.right = [ca as f32, 0.0, sa as f32];
    c.up = [(-sa * sb) as f32, cb as f32, (ca * sb) as f32];
    let half = fov * 0.008726646259971648;
    c.angle = (2.0 * core::exact_sin(half) / core::exact_cos(half) / height) as f32;
    for i in 0..COLORS.len { let v = COLORS[i].rgb; c.colors[i + 1] = (v >> 16) | (v & 0xff00) | ((v & 255) << 16); }
    return c;
}
// Pictures ask in a new frame for every step of every ray. Preparing the formulas once per frame is made for pages, where 729
// places share it; here it would take nearly all the time. Without it the ground is the same, only less smooth below 1 mm.
fn for_pictures(w: world::World&) {
    for i in 0..w.layers.len { w.layers[i].grid = -99; }
    world::store(w);
}
// Draws into `out` as RGBA. In strips, so that no single piece of work takes long.
fn draw(w: const world::World&, camera: Camera, out: u8[>..]&) {
    var c = camera;
    let bytes = (c.width as i64 * c.height * 4) as u64;
    let from = gfx::buffer(512);
    let to = gfx::buffer(bytes);
    gfx::put(gfx::AT_WORLD + 12, from);
    gfx::put(gfx::AT_WORLD + 13, to);
    let p = gfx::compute("world/check/look.comp");
    var ticket: u32 = 0;
    while c.first_row < c.height {
        gfx::frame_begin();
        world::feed(w);
        let one = [c];
        gfx::write_buffer(from, 0, bytes_of(one));
        gfx::run(p, [], ((c.width + 7) / 8) as u32, 4);
        gfx::barrier();
        c.first_row += 32;
        if c.first_row >= c.height { ticket = gfx::read_later(to, 0, bytes); }
        gfx::frame_end();
    }
    out.clear();
    assert(gfx::read(ticket, out, true));
    gfx::destroy(from);
    gfx::destroy(to);
}
// Height of the ground at a column, without overhangs and stones.
fn ground_at(w: const world::World&, x: i64, z: i64, level: i32) -> f64 {
    let f = world::Frame { at: world::Spot { cell: [x, 0, z], sub: [0, 0, 0] }, level: level, detail: level };
    return world::below(w, f).high;
}
fn place(x: f64, y: f64, z: f64) -> core::FinePos {            // metres from the middle of the world
    let one = core::whole(x * 524288.0, 9.0e18);
    let two = core::whole(y * 524288.0, 9.0e18);
    let three = core::whole(z * 524288.0, 9.0e18);
    return core::FinePos { cell: core::CellPos { x: one >> 15, y: two >> 15, z: three >> 15 }, sub: [(one & 32767) as i16, (two & 32767) as i16, (three & 32767) as i16] };
}
