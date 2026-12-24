// tests/world/clear_test.goose (WS3): rays that go on through clear matter. A page keeps the distance to water, to glass and to what light does
// not go through apart, or a ray in the water could not tell where the stone begins. Balls and blocks of five materials, holes and paint lie over
// each other; then every pixel's ray is followed through all of them (world/check/clear.comp), and compared with what the shapes themselves
// say. docs/plans/ws3-pages.md §4.
//
// How two rays are compared: along the way up to the first thing light does not go through, both say at every metre what is there. The length on
// which they disagree may be a few pixels (surfaces that are met flat, thin edges); a ray counts as wrong only if it disagrees with all nine
// exact rays around it, up to 2.5 pixels away: the cells of a page are up to two pixels wide, and an edge is rounded by about one of them.
import binary;
import std;
import vec;
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import world from "../../src/world";
import setting from "./setting";

let WIDE: i32 = 240;
let HIGH: i32 = 144;
let WAYS: i64 = 12;                            // as in clear.comp
let WATER: u32 = 14;  let GLASS: u32 = 17;  let ICE: u32 = 11;  let STONE: u32 = 1;  let CLAY: u32 = 8;      // blue, green, ice, granite, clay

struct Thing { square: bool = false, at: f64[3] = [0.0; 3], half: f64[3] = [0.0; 3], turn: f64 = 0.0, op: world::EditOp = world::EditOp.Add, recipe: u32 = 0 }  // metres; half[0]: the radius of a ball; turn: radians around the vertical axis
let BARE: u32 = 1000;                          // the ground where no paint lies: a world without a style has no recipe for it, so it says 0
root struct Scene { ground: f64 = 0.0, things: Thing[>..] = [] }
struct Way { from: f64 = 0.0, recipe: u32 = 0 }                        // from here on there is this
root struct Ways { of: Way[>..] = [] }

fn clear_one(r: u32) -> bool { return r == WATER || r == GLASS || r == ICE; }
fn put_all(w: world::World&, s: const Scene&) {
    for i in 0..s.things.len {
        let t .= s.things[i];
        let size = t.half[0] + t.half[1] + t.half[2];
        var level: i64 = 0;
        while setting::power(level) * 40.0 < size * 16.0 { level += 1; }
        while setting::power(level) * 2.5 > size * 16.0 && level > -15 { level -= 1; }
        let per = 16.0 / setting::power(level);
        let half = [setting::fixed(t.half[0] * per), setting::fixed(t.half[1] * per), setting::fixed(t.half[2] * per)];
        var e = world::Edit { op: t.op, shape: if t.square { world::EditShape.Block { half: half, r: 0 } } else { world::EditShape.Ball { r: half[0] } }, level: level as i8, at: setting::place(t.at[0], t.at[1], t.at[2]), recipe: t.recipe, .. };
        e.turn.q = [0, (core::exact_sin(t.turn * 0.5) * 16384.0) as! i16, 0, (core::exact_cos(t.turn * 0.5) * 16384.0) as! i16];
        world::add(w, core::EditId { id: (i + 1) as u32 }, e);
    }
}
// Between which two places along the ray does it lie in this thing?
fn between_of(t: const Thing&, o: const f64[3]&, d: const f64[3]&) -> f64, f64 {
    let p = [o[0] - t.at[0], o[1] - t.at[1], o[2] - t.at[2]];
    if !t.square {
        let b = p[0] * d[0] + p[1] * d[1] + p[2] * d[2];
        let c = p[0] * p[0] + p[1] * p[1] + p[2] * p[2] - t.half[0] * t.half[0];
        let r = b * b - c;
        if r <= 0.0 { return 1.0, 0.0; }
        let s = sqrt(r);
        return -b - s, -b + s;
    }
    let sa = core::exact_sin(t.turn);
    let ca = core::exact_cos(t.turn);
    let q = [p[0] * ca - p[2] * sa, p[1], p[0] * sa + p[2] * ca];
    let v = [d[0] * ca - d[2] * sa, d[1], d[0] * sa + d[2] * ca];
    var from = -1.0e30;
    var to = 1.0e30;
    for k in 0..3 {
        let one = (-t.half[k] - q[k]) / (if v[k] == 0.0 { 1.0e-12 } else { v[k] });
        let two = (t.half[k] - q[k]) / (if v[k] == 0.0 { 1.0e-12 } else { v[k] });
        let lo = if one < two { one } else { two };
        let hi = if one < two { two } else { one };
        if lo > from { from = lo; }
        if hi < to { to = hi; }
    }
    return from, to;
}
fn exact_ways(s: const Scene&, o: const f64[3]&, d: const f64[3]&, out: Ways&) {
    out.of.clear();
    var from: f64[..65] = [];
    var to: f64[..65] = [];
    var cuts: f64[..132] = [0.0];
    for &t in s.things {
        let a, b = between_of(t, o, d);
        from.push(a);
        to.push(b);
        if a < b { if a > 0.0 { cuts.push(a); } if b > 0.0 { cuts.push(b); } }
    }
    let down = if d[1] < 0.0 { (s.ground - o[1]) / d[1] } else { 1.0e30 };
    if down < 1.0e29 { cuts.push(down); }
    for i in 1..cuts.len { var k = i; while k > 0 && cuts[k - 1] > cuts[k] { let c = cuts[k]; cuts[k] = cuts[k - 1]; cuts[k - 1] = c; k -= 1; } }
    var last: u32 = 4294967295;
    for i in 0..cuts.len {
        let m = if i + 1 < cuts.len { (cuts[i] + cuts[i + 1]) * 0.5 } else { cuts[i] + 1.0 };
        var is: u32 = if m > down { BARE } else { 0 };
        for k in 0..s.things.len {
            if m < from[k] || m > to[k] { continue; }
            let t .= s.things[k];
            if t.op == world::EditOp.Remove { is = 0; } else if t.op == world::EditOp.Add || is != 0 { is = t.recipe; }
        }
        if is == last { continue; }
        out.of.push(Way { from: cuts[i], recipe: if is == BARE { 0 } else { is } });
        last = is;
        if is != 0 && !clear_one(is) { break; }                        // no farther
    }
}
fn at_way(w: const Ways&, t: f64, sorts: bool) -> u32 {              // sorts: stone and clay are different things
    var r: u32 = 0;
    for &q in w.of { if q.from <= t { r = q.recipe; } }
    return if !sorts && r == CLAY { STONE } else { r };
}
// On what length do they disagree? Up to where the exact one ends, or `far`.
fn apart(a: const Ways&, b: const Ways&, far: f64, sorts: bool) -> f64 {
    var cuts: f64[..64] = [0.0, far];
    for &q in a.of { if q.from > 0.0 && q.from < far && cuts.len < 64 { cuts.push(q.from); } }
    for &q in b.of { if q.from > 0.0 && q.from < far && cuts.len < 64 { cuts.push(q.from); } }
    for i in 1..cuts.len { var k = i; while k > 0 && cuts[k - 1] > cuts[k] { let c = cuts[k]; cuts[k] = cuts[k - 1]; cuts[k - 1] = c; k -= 1; } }
    var sum = 0.0;
    for i in 1..cuts.len { let m = (cuts[i - 1] + cuts[i]) * 0.5; if at_way(a, m, sorts) != at_way(b, m, sorts) { sum += cuts[i] - cuts[i - 1]; } }
    return sum;
}

var all_wrong = 0;
var shader: gfx::Handle = gfx::Handle { .. };
var bound = false;
var eye_at: gfx::Handle = gfx::Handle { .. };
var to_picture: gfx::Handle = gfx::Handle { .. };
var to_hits: gfx::Handle = gfx::Handle { .. };
struct Push { thick: f32 = 0.5 }

let KIND: u32 = 805306368;  let HERE: u32 = 805306368;  let NUMBER: u32 = 16777215;  let BRICK: u32 = 262143;             // as in shaders/world/pages.glsl
fn word(bytes: const u8[:], i: i64) -> u32 { return binary::u32le(bytes, i * 4); }
// Does every page still own its bricks? Its first brick and those of its clear matter have to say that they belong to it, and no brick may
// belong to two. If one is given to another page too early, rays see a piece of that page here.
fn look_at_bricks(ticket: u32) -> i64, i64 {     // how many are wrong; how many bricks of clear matter there are
    var bytes: u8[>..] = [];
    assert(gfx::read(ticket, bytes, true));
    let bricks = word(bytes, 1) as i64;
    let lists = word(bytes, 2) as i64;
    let records = word(bytes, 3) as i64;
    let owners = word(bytes, 4) as i64;
    var taken: u8[>..] = [];
    taken.resize(bricks, 0);
    var wrong: i64 = 0;  var clears: i64 = 0;
    for l in 0..lists {
        let whose = word(bytes, owners + l * 2) as i64;
        if whose < 3072 || whose >= world::P_AT_LISTS || word(bytes, whose) & KIND != HERE || word(bytes, whose) & NUMBER != l as u32 { continue; }
        for i in 0..512 {
            let at = world::P_AT_LISTS + l * 1024 + i * 2;
            if word(bytes, at) & KIND != HERE { continue; }
            let b = word(bytes, at) & BRICK;
            let r = records + b as i64 * 64;
            if b as i64 >= bricks || word(bytes, r + 4) as i64 != at || taken[b] != 0 { wrong += 1; continue; }
            taken[b] = 1;
            for k in 0..((word(bytes, at) >> 24) & 3) as i64 {
                let more = word(bytes, r + 6 + k);
                let c = more & BRICK;
                if more & KIND != HERE || c as i64 >= bricks || word(bytes, records + c as i64 * 64 + 4) as i64 != r + 6 + k || taken[c] != 0 { wrong += 1; continue; }
                taken[c] = 1;
                clears += 1;
            }
        }
    }
    return wrong, clears;
}

fn follow(name: const u8[:], s: const Scene&, at: f64[3], turn: f64, tilt: f64, thick: f32, fly: f64, file: const u8[:]) {                // fly: before that the eye comes from so many metres away, once around everything
    var w = world::World { .. };
    world::create(w, 0, 1);
    world::clear_recipes(w, [WATER, GLASS, ICE]);
    put_all(w, s);
    let c = setting::eye(setting::place(at[0], at[1], at[2]), turn, tilt, 60.0, WIDE, HIGH);
    let pixels = WIDE as i64 * HIGH;
    if !bound {
        bound = true;
        shader = gfx::compute("world/check/clear.comp", 4);
        eye_at = gfx::buffer(512);
        to_picture = gfx::buffer((pixels * 4) as u64);
        to_hits = gfx::buffer((pixels * WAYS * 8) as u64);
    }
    var one: u32 = 0;
    var two: u32 = 0;
    let push = Push { thick: thick };
    var looks: u32[..4] = [];  var bad_ones: i64 = 0;  var most_clear: i64 = 0;
    let frames = if fly > 0.0 { 130 } else { 14 };
    for i in 0..frames {
        // It ends where the picture is compared, and stands still there for the last 14 frames.
        let left = if i < frames - 14 && fly > 0.0 { 1.0 - i as f64 / (frames - 14) } else { 0.0 };
        let from = [at[0] + core::exact_sin(left * 6.2831853) * fly, at[1] + left * fly, at[2] - (1.0 - core::exact_cos(left * 6.2831853)) * fly * 0.5];
        let now = setting::eye(setting::place(from[0], from[1], from[2]), turn + left * 360.0, tilt, 60.0, WIDE, HIGH);
        let cameras = [now];
        gfx::frame_begin();
        let v = setting::view_of(setting::place(from[0], from[1], from[2]), now, 700);
        world::prepare_frame(w, v, core::PieceId { .. });
        gfx::put(gfx::AT_WORLD + 12, eye_at);
        gfx::put(gfx::AT_WORLD + 13, to_picture);
        gfx::put(gfx::AT_WORLD + 14, to_hits);
        gfx::write_buffer(eye_at, 0, bytes_of(cameras));
        gfx::barrier();
        gfx::run(shader, gfx::flat(push), (WIDE / 8) as u32, (HIGH / 8) as u32);
        gfx::barrier();
        if fly > 0.0 && i % 13 == 12 { looks.push(gfx::read_later(world::pages.memory, 0, (((world::P_AT_LISTS + 1024 * 1026 + 63) / 64 * 64 + 1536 * 64) * 4) as u64)); }
        if i == frames - 1 { one = gfx::read_later(to_picture, 0, (pixels * 4) as u64);  two = gfx::read_later(to_hits, 0, (pixels * WAYS * 8) as u64); }
        gfx::frame_end();
        if looks.len > 0 { let bad, more = look_at_bricks(looks[0]);  all_wrong += bad as! i32;  bad_ones += bad;  most_clear = if more > most_clear { more } else { most_clear };  looks.clear(); }
    }
    if fly > 0.0 { print("  on the way: ", bad_ones, " bricks that belong to the wrong page; up to ", most_clear, " bricks of clear matter at a time"); }
    var rgba: u8[>..] = [];
    assert(gfx::read(one, rgba, true));
    if file.len > 0 { assert(host::png_write(file, rgba, WIDE, HIGH)); }
    var bytes: u8[>..] = [];
    assert(gfx::read(two, bytes, true));
    // The processor.
    let wide = if world::pages.sharp > 2.0 { (world::pages.sharp * 0.5) as f64 } else { 1.0 };         // when bricks run short all cells are wider
    var asked = 0;  var wrong = 0;  var surfaces = 0;  var most = 0;  var sum = 0.0;  var clears = 0;  var borders = 0;
    var seen = Ways { .. };
    var exact = Ways { .. };
    for y in 0..HIGH / 3 { for x in 0..WIDE / 3 {
        let px = x * 3 + 1;
        let py = y * 3 + 1;
        seen.of.clear();
        seen.of.push(Way { from: 0.0, recipe: 0 });
        let i = (py as i64 * WIDE + px) * WAYS;
        for k in 0..WAYS {
            let far = binary::f32_of_bits(binary::u32le(bytes, (i + k) * 8));
            if far < 0.0 { break; }
            seen.of.push(Way { from: far, recipe: binary::f32_of_bits(binary::u32le(bytes, (i + k) * 8 + 4)) as! u32 });
        }
        let ends = seen.of[seen.of.len - 1];
        var best = 1.0e30;  var plain = 1.0e30;                        // plain: if stone and clay were the same
        var allowed = 0.0;
        var straight: f64[3] = [0.0; 3];
        var ways: f64[3][9] = [[0.0; 3]; 9];
        var near = 1.0e30;  var far_end = 0.0;                         // between which distances the nine rays end in what this one ends in
        for n in 0..9 {
            let a = ((px + 0.5 + [0.0, -1.5, 1.5, -1.5, 1.5, -2.5, 2.5, 0.0, 0.0][n] * wide - WIDE * 0.5) * c.angle) as f64;
            let b = ((py + 0.5 + [0.0, -1.5, -1.5, 1.5, 1.5, 0.0, 0.0, -2.5, 2.5][n] * wide - HIGH * 0.5) * c.angle) as f64;
            for k in 0..3 { ways[n][k] = c.ahead[k] + c.right[k] * a - c.up[k] * b; }
            let long = sqrt(ways[n][0] * ways[n][0] + ways[n][1] * ways[n][1] + ways[n][2] * ways[n][2]);
            for k in 0..3 { ways[n][k] = ways[n][k] / long; }
            exact_ways(s, at, ways[n], exact);
            let end = exact.of[exact.of.len - 1];
            if end.recipe != ends.recipe { continue; }
            if end.from < near { near = end.from; }
            if end.from > far_end { far_end = end.from; }
        }
        for n in 0..9 {
            exact_ways(s, at, ways[n], exact);
            if n == 0 { straight = ways[0];  if exact.of[0].recipe != 0 { seen.of[0].recipe = exact.of[0].recipe; } }            // the eye itself lies in water
            let end = exact.of[exact.of.len - 1];
            // Up to a little behind the first thing that is not clear; if there is none, up to a little behind the last surface.
            let far = end.from + 6.0 * c.angle * end.from + 0.02;
            if n == 0 { surfaces += exact.of.len - 1;  if exact.of.len > most { most = exact.of.len; }  if exact.of.len > 2 { clears += 1; }  allowed = 14.0 * wide * c.angle * end.from; }
            // Ground that is met flat lies much farther away a pixel higher up. So any distance between those of the nine rays is right.
            let last = exact.of.len - 1;
            if end.recipe == ends.recipe && ends.from >= near && ends.from <= far_end && (last == 0 || ends.from > exact.of[last - 1].from) { exact.of[last].from = ends.from; }
            let off = apart(seen, exact, far, true);
            if off < best { best = off; }
            let same = apart(seen, exact, far, false);
            if same < plain { plain = same; }
        }
        asked += 1;
        sum += best;
        if best > allowed && plain <= allowed { borders += 1; } else if best > allowed {
            wrong += 1;
            if wrong <= 5 {
                print("      wrong at ", px, " ", py, ": ", best, " m apart, allowed ", allowed);
                for &q in seen.of { print("        seen from ", q.from, " m: ", q.recipe); }
                exact_ways(s, at, straight, exact);
                for &q in exact.of { print("        exact from ", q.from, " m: ", q.recipe); }
            }
        }
    } }
    print("  ", name, ": ", asked, " rays, ", clears, " through clear matter, ", surfaces, " surfaces, up to ", most, " on one ray; ", wrong, " rays wrong, ", borders, " beside a border between stone and clay, ", sum / asked * 1000.0, " mm apart on average; sharpness ", world::pages.sharp);
    all_wrong += wrong + (if borders > asked / 1000 { borders } else { 0 });               // where two materials meet a page may be off by a cell; see world/pages
    all_wrong += setting::check_pages(w, setting::next(), 400, false);
}

fn some(s: Scene&, seed: i64, about: f64) {    // 36 things of about this size on ground of clay
    setting::begin(seed as! u32);
    s.things.clear();
    s.things.push(Thing { square: true, at: [0.0, s.ground, 0.0], half: [about * 100.0, about * 3.0, about * 100.0], op: world::EditOp.Paint, recipe: CLAY, .. });
    for i in 0..36 {
        let pick = setting::within(10);
        var t = Thing { square: setting::within(2) == 0, turn: setting::unit() * 6.0, recipe: [WATER, GLASS, ICE, WATER, STONE, CLAY][setting::within(6)], .. };
        t.op = if pick < 7 { world::EditOp.Add } else if pick < 9 { world::EditOp.Remove } else { world::EditOp.Paint };
        t.at = [setting::swing() * about * 2.4, s.ground + about * (0.1 + setting::unit() * 1.6), setting::swing() * about * 2.0];
        t.half = [about * (0.25 + 0.6 * setting::unit()), about * (0.25 + 0.5 * setting::unit()), about * (0.25 + 0.6 * setting::unit())];
        if !t.square { t.half[1] = 0.0; t.half[2] = 0.0; }
        s.things.push(t);
    }
}

fn main() {
    assert(gfx::init(true));
    var only: u8[>..] = [];
    let _ = env("AGON_ONLY", only);            // "tank", "random" or "short": they can run side by side
    var s = Scene { .. };
    {
        // What the ground of a world without a style is.
        var w = world::World { .. };
        world::create(w, 0, 1);
        let h, met = world::ray_from(w, setting::place(0.0, 5.0, 0.0), float3 { 0.0, -1.0, 0.0 }, 100.0);
        assert(met);
        s.ground = 5.0 - h.t;
    }
    if only.len == 0 || only == "tank" {       // a glass tank with water; in it a stone, a ball of glass, a bubble of air and a block of ice that swims
        s.things.clear();
        let g = s.ground;
        s.things.push(Thing { square: true, at: [0.0, g, 0.0], half: [200.0, 2.0, 200.0], op: world::EditOp.Paint, recipe: CLAY, .. });
        s.things.push(Thing { square: true, at: [0.0, g + 1.0, 0.0], half: [2.0, 1.0, 1.2], turn: 0.4, recipe: GLASS, .. });
        s.things.push(Thing { square: true, at: [0.0, g + 1.2, 0.0], half: [1.8, 1.0, 1.0], turn: 0.4, op: world::EditOp.Remove, .. });
        s.things.push(Thing { square: true, at: [0.0, g + 0.9, 0.0], half: [1.8, 0.7, 1.0], turn: 0.4, recipe: WATER, .. });
        s.things.push(Thing { at: [-0.7, g + 0.55, 0.1], half: [0.45, 0.0, 0.0], recipe: STONE, .. });
        s.things.push(Thing { at: [0.5, g + 0.7, 0.3], half: [0.35, 0.0, 0.0], recipe: GLASS, .. });
        s.things.push(Thing { at: [0.0, g + 1.1, -0.4], half: [0.25, 0.0, 0.0], op: world::EditOp.Remove, .. });
        s.things.push(Thing { square: true, at: [1.1, g + 1.55, 0.2], half: [0.35, 0.2, 0.3], turn: 1.1, recipe: ICE, .. });
        follow("a glass tank with water", s, [0.6, g + 2.6, 4.6], -6.0, -22.0, 0.6, 0.0, "tank.png");
        follow("the same from the water", s, [1.3, g + 0.9, 0.6], -70.0, 4.0, 0.6, 0.0, "inside.png");
    }
    if only.len == 0 || only == "random" {     // from things of a centimetre to lakes
        for n in 0..4 {
            let about = [0.02, 0.7, 30.0, 2000.0][n];                  // metres
            some(s, n + 3, about);
            follow(["things of 2 cm", "things of 70 cm", "things of 30 m", "things of 2 km"][n], s, [about * 0.4, s.ground + about * 2.3, about * 5.4], -4.0, -16.0, (0.3 / about) as f32, 0.0, ["small.png", "middle.png", "large.png", "lakes.png"][n]);
        }
    }
    if only.len == 0 || only == "short" {      // far too few bricks: they are taken away and given out again all the time
        world::limits(world::Limits { bricks: 1536, lists: 1024, .. });
        for n in 0..3 {
            some(s, n + 20, 0.7);
            follow("few bricks, after a flight", s, [0.28, s.ground + 1.6, 3.8], -4.0, -16.0, 0.4, 6.0, ["short.png", "", ""][n]);
        }
    }
    print(all_wrong, " wrong");
    assert(all_wrong == 0);
}
