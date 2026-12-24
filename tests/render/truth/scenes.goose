// The scenes the truth is drawn of. Metres, y up.
namespace scenes;

import std;
import math;
import vec;
import tables;
import air;
import matter;
import shapes;
import light;
import os;

struct Eye { at: double3, to: double3, tall: f64 }     // `tall`: degrees from the picture's top to its bottom

var eye = Eye { double3 { 0.0, 1.6, 5.0 }, double3 { 0.0, 0.5, 0.0 }, 40.0 };

var water_waves = false;           // there is water with waves in it

// Only the sun's place is set, and its light not worked out: enough for writing a scene down
var only_places = false;

fn sun_at(degrees_up: f64, degrees_around: f64) {
    let up = radians(degrees_up);
    let turn = radians(degrees_around);
    let way = double3 { cos(up) * cos(turn), sin(up), cos(up) * sin(turn) };
    if only_places { air::sun_way = way; } else { air::prepare(way, true); }
}

fn ground(matter: i32) {
    shapes::half(double3 { 0.0, 1.0, 0.0 }, double3 { 0.0, 0.0, 0.0 });
    shapes::body(matter, double3 { 0.0, 0.0, 0.0 }, -1.0);
}

// A prism with three equal sides, held square to the sunlight so that light of this index is bent the least it can be:
// that spreads the colours cleanly. `side` 1 or -1: to which side the light is bent.
fn add_prism(matter: i32, at: double3, wide: f64, long: f64, index: f64, side: f64) -> i32 {
    let s = air::sun_way;
    let along = normalize(double3 { 0.0, 1.0, 0.0 } - s * s.y);
    let c = cross(along, s) * side;
    let within = wide / (2.0 * sqrt(3.0));
    for i in 3 {
        let a = asin(index / 2.0) + TAU * i / 3.0;
        let way = s * cos(a) + c * sin(a);
        shapes::half(way, at + way * within);
    }
    shapes::half(along, at + along * (long / 2.0));
    shapes::half(-along, at - along * (long / 2.0));
    return shapes::body(matter, at, sqrt(long * long / 4.0 + 4.0 * within * within));
}

// A gem of eight sides around, cut above and below its belt
fn add_gem(matter: i32, at: double3, wide: f64) -> i32 {
    let up = double3 { 0.0, 1.0, 0.0 };
    shapes::half(up, at + up * (wide * 0.17));
    for i in 8 {
        let a = TAU * (i + 0.2) / 8.0;
        let way = double3 { cos(a), 0.0, sin(a) };
        let high = radians(34.0);
        let low = radians(41.0);
        shapes::half(way * sin(high) + up * cos(high), at + way * (wide / 2.0));
        shapes::half(way * sin(low) - up * cos(low), at + way * (wide / 2.0));
    }
    return shapes::body(matter, at - up * (wide * 0.13), wide * 0.62);
}

// Everything first light is about, in one place: clear glass, a prism, a gem, metals and matt things on pale stone
fn things() {
    ground(matter::matt(0.46, 0.43, 0.38));
    let crown = matter::clear(tables::CROWN_N, tables::CROWN_TAKES);
    let flint = matter::clear(tables::FLINT_N, tables::FLINT_TAKES);
    let diamond = matter::clear(tables::DIAMOND_N, tables::DIAMOND_TAKES);
    shapes::add_ball(crown, double3 { 0.0, 0.4001, 0.0 }, 0.4);
    add_prism(flint, double3 { 1.2, 0.36, -0.5 }, 0.2, 0.7, 1.78472, -1.0);
    add_gem(diamond, double3 { -0.68, 0.1905, 0.95 }, 0.42);
    shapes::add_ball(matter::metal(tables::GOLD_N, tables::GOLD_K, 0.0), double3 { -1.15, 0.33, -0.25 }, 0.33);
    shapes::add_ball(matter::metal(tables::COPPER_N, tables::COPPER_K, 0.22), double3 { -0.1, 0.22, 1.35 }, 0.22);
    shapes::add_box(matter::matt(0.62, 0.045, 0.035), double3 { -0.45, 0.45, -1.35 }, double3 { 0.7, 0.9, 0.5 }, radians(18.0));
    shapes::add_box(matter::matt(0.05, 0.16, 0.50), double3 { 1.9, 0.3, -1.2 }, double3 { 0.6, 0.6, 0.6 }, radians(-25.0));
    shapes::add_ball(matter::matt(0.80, 0.80, 0.78), double3 { -1.5, 0.16, 0.8 }, 0.16);
    eye = Eye { double3 { 0.55, 1.75, 4.6 }, double3 { 0.12, 0.32, 0.0 }, 33.0 };
}

// The same in a clear morning's sun
fn optics() {
    sun_at(33.0, 215.0);
    things();
}

// The sky over open ground, with pillars and a ball to throw shadows, looking `away` degrees from the sun
fn open_ground(up: f64, away: f64) {
    sun_at(up, 0.0);
    ground(matter::matt(0.20, 0.19, 0.12));
    let stone = matter::matt(0.52, 0.50, 0.46);
    let look = double3 { cos(radians(away)), 0.0, sin(radians(away)) };
    let side = double3 { -look.z, 0.0, look.x };
    for i in 6 {
        let far = 6.0 + 7.0 * (i / 2);
        let at = look * far + side * (if i % 2 == 0 { -2.6 } else { 2.6 });
        shapes::add_box(stone, at + double3 { 0.0, 2.0, 0.0 }, double3 { 0.7, 4.0, 0.7 }, radians(20.0));
    }
    shapes::add_ball(matter::metal(tables::SILVER_N, tables::SILVER_K, 0.0), look * 7.5 + double3 { 0.0, 1.0, 0.0 }, 1.0);
    let at = double3 { 0.0, 1.7, 0.0 };
    eye = Eye { at, at + look * 10.0 + double3 { 0.0, 1.9, 0.0 }, 58.0 };
}

// The scene as text, for the game's own renderer to show the same (tests/render/scene.goose reads it)
fn write_down(out: u8[>..]&) {
    fn row(out: u8[>..]&, i: i32) { for nm in [417.5, 437.0, 463.5, 500.5, 542.5, 586.5, 620.0, 660.0] { format(out, " ", matter::row(i, nm)); } }
    let s = air::sun_way;
    format(out, "eye ", eye.at.x, " ", eye.at.y, " ", eye.at.z, " ", eye.to.x, " ", eye.to.y, " ", eye.to.z, " ", eye.tall, "\n");
    format(out, "sun ", s.x, " ", s.y, " ", s.z, "\n");
    for m in matter::matters {
        if m.kind == matter::MATT { format(out, "matt ", m.color.x, " ", m.color.y, " ", m.color.z); }
        else {
            if m.kind == matter::METAL { format(out, "metal ", m.rough); } else { format(out, "clear"); }
            row(out, m.first);
            row(out, m.first + 1);
        }
        format(out, "\n");
    }
    for b in shapes::bodies {
        for i in b.first..b.first + b.count {
            let p = shapes::parts[i];
            if p.kind == shapes::HALF { format(out, "half ", p.way.x, " ", p.way.y, " ", p.way.z, " "); }
            else { format(out, if p.kind == shapes::BALL { "ball " } else { "bar " }); }
            format(out, p.at.x, " ", p.at.y, " ", p.at.z);
            if p.kind == shapes::BAR { format(out, " ", p.way.x, " ", p.way.y, " ", p.way.z); }
            if p.kind != shapes::HALF { format(out, " ", p.r); }
            format(out, "\n");
        }
        format(out, "body ", b.matter, " ", b.middle.x, " ", b.middle.y, " ", b.middle.z, " ", b.reach, "\n");
    }
}

// A scene that was written down, as tests/render/scene.goose reads it into the game. The eight numbers of glass and metal
// say which of the measured ones it is; what is none of them goes straight from each number to the next.
fn read(path: const u8[:]) -> bool {
    var text: u8[>..] = [];
    guard read_file(path, text) else { return false; }
    let NM = [417.5, 437.0, 463.5, 500.5, 542.5, 586.5, 620.0, 660.0];
    fn table(eight: const f64[:], NM: const f64[8]&) -> f64[tables::COUNT] {
        for t in [tables::CROWN_N, tables::CROWN_TAKES, tables::FLINT_N, tables::FLINT_TAKES, tables::DIAMOND_N, tables::DIAMOND_TAKES,
                  tables::GOLD_N, tables::GOLD_K, tables::COPPER_N, tables::COPPER_K, tables::SILVER_N, tables::SILVER_K] {
            var off = 0.0;
            for i in 8 { off = max(off, abs(air::at(t, NM[i]) - eight[i])); }
            if off < 1.0e-5 { return t; }
        }
        var t = [0.0; tables::COUNT];
        for i in tables::COUNT {
            let nm = clamp(tables::FIRST + tables::STEP * i, NM[0], NM[7]);
            var k = 0;
            while k < 6 && NM[k + 1] < nm { k++; }
            t[i] = eight[k] + (eight[k + 1] - eight[k]) * (nm - NM[k]) / (NM[k + 1] - NM[k]);
        }
        return t;
    }
    for line in split(text, '\n') {
        let words = split(line, ' ');
        if words.len < 2 || words[0] == "//" { continue; }
        var v: f64[..24] = [];
        for i in 1..words.len { let x, good = parse_flt(words[i]); guard good else { print("not a number: ", line); return false; } v.push(x); }
        fn at(v: const f64[:], i: i64) -> double3 { return double3 { v[i], v[i + 1], v[i + 2] }; }
        let what = words[0];
        if what == "eye" { eye = Eye { at(v, 0), at(v, 3), v[6] }; }
        else if what == "sun" { let way = normalize(at(v, 0)); if only_places { air::sun_way = way; } else { air::prepare(way, true); } }
        else if what == "matt" { matter::matt(v[0], v[1], v[2]); }
        else if what == "metal" { matter::metal(table(v[1..9], NM), table(v[9..17], NM), v[0]); }
        else if what == "clear" { matter::clear(table(v[0..8], NM), table(v[8..16], NM)); }
        else if what == "water" { matter::clear(tables::WATER_N, tables::WATER_TAKES); }
        else if what == "half" { shapes::half(at(v, 0), at(v, 3)); }
        else if what == "ball" { shapes::ball(at(v, 0), v[3]); }
        else if what == "bar" { shapes::bar(at(v, 0), at(v, 3), v[6]); }
        else if what == "body" {
            shapes::body(v[0] as! i32, at(v, 1), v[4]);
            let b = shapes::bodies[shapes::bodies.len - 1];
            if v.len > 5 { water_waves = true; shapes::parts[b.first] = shapes::Part { shapes::WAVY, shapes::parts[b.first].r, shapes::parts[b.first].at, shapes::parts[b.first].way }; }
        }
        else { print("not known: ", line); return false; }
    }
    return true;
}

fn build(name: const u8[:]) -> bool {
    if ends_with(name, ".scene") { return read(name); }
    if name == "optics" { optics(); return true; }
    if name == "noon" { open_ground(55.0, 110.0); return true; }
    if name == "evening" { open_ground(6.0, 28.0); return true; }
    return false;
}
