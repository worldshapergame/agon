// src/render/weak.goose (WS6): a picture on every chip. Three steps: 0 the whole light, 1 the same light with less of everything, 2 no light from the graphics
// chip at all, only the land that the processor draws (early.goose). A chip that gives up, has little memory, or cannot make a shader goes one step down and
// the game goes on. The numbers are in mods/agon.base/light/weak.json.
import std;
import data;
import core;
import gfx;
import world;
import .light;
import .early;
namespace render;

struct Weak {                                          // light/: `weak`
    memory: i32 = 1024,                                // MB: a chip that has less begins with the light of `low`
    free: i32 = 384,                                   // MB: the same, if the driver says that it would give less than this now
    first_pictures: i32 = 90,                          // so many pictures are handed to the chip pass by pass, so that no piece of work is long
    piece_ms: f32 = 8.0,                               // and later as many passes together as took this long in the pictures before
    good_pictures: i32 = 60,                           // after so many pictures it is noted that this chip can do it
    good_ms: f32 = 1500.0,                             // or after so many milliseconds of its work, but not before the 6th picture: a slow chip is not a bad one
    slow_ms: f32 = 150.0,                              // a chip that needs longer than this for a picture
    slow_pictures: i32 = 30,                           // so many times one after the other goes over to `low`; 0: never
    bricks: i32 = 16384, lists: i32 = 1024,            // the land near the eye, with `low`: ready pieces, and lists of them
    pages: i32 = 250, blocks: i32 = 64,                // and so much of it is made in a picture
    settle: f32 = 10.0,                                // slow pictures count only so many seconds after the last shader was made and the land near the eye was looked at
    software: i32 = 0,                                 // 1: a driver without a graphics chip is judged by its speed too; for tests, it is always slow
    plain: i32 = 0,                                    // 1: the plain picture instead of the light (plain.goose); counts from the next start of Agon on
    report: f32 = 0.0,                                 // so many seconds after the first real picture a card offers to send the log; 0: only if the chip gave up
}
fn describe(s: const Weak&, name: const u8[:]) -> data::Field {
    if name == "memory" { return many(64.0, 1048576.0, "Weak chips", "A chip with less memory than this, in MB, begins with the light of `low`"); }
    if name == "free" { return many(16.0, 1048576.0, "Weak chips", "The same if the driver has less than this left, in MB"); }
    if name == "first_pictures" { return field(data::Unit.None, 0.0, 100000.0, "Weak chips", "So many pictures at the beginning are handed to the chip in small pieces"); }
    if name == "piece_ms" { return field(data::Unit.None, 0.0, 1000.0, "Weak chips", "Later the passes of a picture go to the chip together until they take so many milliseconds"); }
    if name == "good_pictures" { return many(1.0, 100000.0, "Weak chips", "After so many pictures the game remembers that the chip can do it"); }
    if name == "good_ms" { return many(1.0, 1000000.0, "Weak chips", "Or after so many milliseconds of the chip's work for real pictures"); }
    if name == "slow_ms" { return many(1.0, 100000.0, "Weak chips", "A chip that needs more milliseconds than this for a picture is slow"); }
    if name == "slow_pictures" { return field(data::Unit.None, 0.0, 100000.0, "Weak chips", "So many slow pictures one after the other go over to the light of `low`; 0: never"); }
    if name == "bricks" { return many(2048.0, 262144.0, "Weak chips", "So many pieces of the land near the eye are kept ready with `low`"); }
    if name == "lists" { return many(256.0, 16384.0, "Weak chips", "So many lists of them"); }
    if name == "pages" { return many(16.0, 16000.0, "Weak chips", "So many pieces are made in a picture with `low`"); }
    if name == "report" { return field(data::Unit.Second, 0.0, 100000.0, "Weak chips", "So long after the first real picture a card offers to send the log; 0: only if the chip gave up"); }
    if name == "settle" { return field(data::Unit.Second, 0.0, 100000.0, "Weak chips", "Slow pictures count only so long after all shaders are made: a cold start is slow on every chip"); }
    if name == "software" { return field(data::Unit.None, 0.0, 1.0, "Weak chips", "1: a driver without a graphics chip is judged by its speed too; for tests"); }
    if name == "plain" { return field(data::Unit.None, 0.0, 1.0, "Weak chips", "1: a plain picture without any followed light, from the next start of Agon on"); }
    if name == "blocks" { return many(8.0, 4000.0, "Weak chips", "So many lists are made in a picture with `low`"); }
    return data::Field { .. };
}

struct Care {
    level: i64 = 0,
    why: u8[..160] = "",                               // in plain words, for the player and the log
    shown: i64 = 0, waiting: f32 = 0.0,                // real pictures since the chip was opened; milliseconds of work that were recorded and not handed over yet
    pictures: i64 = 0, slow: i64 = 0,                  // real pictures at this step, and how many of the last ones were slow
    ready_at: f64 = 0.0, warm: bool = false,           // when nothing was left to make, in milliseconds; 0: not yet. warm: `settle` seconds after that
    cold: i64 = 0, row: i64 = 0, longest: i64 = 0, slowest: f32 = 0.0,          // the slow pictures before that, which do not count: how many, one after the other, at most, and the slowest in milliseconds
    took: f32 = 0.0,                                   // milliseconds of the chip for the last real picture
    worked: f32 = 0.0,                                 // milliseconds of the chip for them
    held: bool = false,                                // this chip has drawn enough of them
    crashed: bool = false,                             // the last start of Agon ended in the middle of its first real picture
    driver: u8[..200] = "",                            // whose notes these are: another driver begins anew, and another Agon too
    before: u8[..240] = "",                            // the note as it was before this start, or the last one with a result: what is left when somebody leaves too early to know more
}

fn quality_of(r: const Renderer&) -> Quality { return if r.care.level > 0 { r.low } else { r.quality }; }
// The work of a picture never goes to the chip as one piece: the driver of a phone gives up on a piece that takes about two seconds, and after a loss it is too late.
// The first pictures go pass by pass. Then it is known what each pass takes, and short ones go together
fn hand_over(r: Renderer&, pass: i64 = -1) {
    if pass >= 0 { r.care.waiting += r.passes[pass].ms; }
    if r.care.shown >= r.weak.first_pictures && pass >= 0 && r.care.waiting < r.weak.piece_ms { return; }
    gfx::flush();
    r.care.waiting = 0.0;
}

fn step_down(r: Renderer&, to: i64, why: const u8[:]) {
    if to <= r.care.level { return; }
    r.care.level = min(to, 2);
    r.care.why.clear();
    for c in why { if r.care.why.len < 160 { r.care.why.push(c); } }
    r.care.pictures = 0;  r.care.slow = 0;  r.care.worked = 0.0;  r.care.held = false;
}

// Before `create`: what this chip has, and what was noted when Agon ran here before. `notes`: see care_notes
fn care_begin(r: Renderer&, d: const data::Store&, notes: const u8[:]) {
    read_light(d, "weak", r.weak);
    read_light(d, "low", r.low);
    let chip = gfx::device_info();
    var driver: u8[>..] = "Agon ";
    core::version(driver);
    if r.weak.plain > 0 { format(driver, " plain"); }                 // what is known about the plain picture says nothing about the light
    format(driver, "; ", chip.name, "; ");
    gfx::driver(driver);
    r.care.driver.clear();
    for c in driver { if r.care.driver.len < 200 { r.care.driver.push(c); } }
    let mb = (chip.memory / 1048576) as i64;
    let free = (chip.free / 1048576) as i64;
    if mb > 0 && mb < r.weak.memory { step_down(r, 1, "This graphics chip has little memory."); }
    if free > 0 && free < r.weak.free { step_down(r, 1, "Little graphics memory is free."); }
    let head, whose, more = split_once(notes, '\n');
    if !more || whose != r.care.driver || head.len < 3 { return; }
    let level = (head[0] - '0') as i64;
    if level < 0 || level > 2 { return; }
    for c in notes { if r.care.before.len < 240 { r.care.before.push(c); } }
    // A first real picture was begun and nothing after it was noted: it took the whole program with it
    if head[2..] == "begun" { step_down(r, min(level + 1, 2), "The last start ended in the middle of the first picture.");  r.care.crashed = true; }
    else if level > 0 { step_down(r, level, "This graphics chip gave up on more light before.");  r.care.held = true; }
}
fn care_notes(r: Renderer&, begun: bool) -> u8[>..] {
    var out: u8[>..] = [];
    format(out, r.care.level, if begun { " begun\n" } else { " held\n" }, r.care.driver);
    if !begun { r.care.before.clear(); for c in out { if r.care.before.len < 240 { r.care.before.push(c); } } }
    return out;
}
// Somebody leaves Agon, and Android may end it now: no crash. After some real pictures this chip is known to be good. Before that there is no result, and the note is what it
// was before: the next start tries the same light again
fn care_left(r: Renderer&) -> u8[>..] {
    if r.care.held || r.care.pictures > 5 { return care_notes(r, false); }
    var out: u8[>..] = [];
    out.append(r.care.before);
    return out;
}

// The driver gave up while the land was drawn
fn care_lost(r: Renderer&) {
    if r.care.level == 0 { step_down(r, 1, "The graphics chip gave up on the full light."); }
    else { step_down(r, 2, "The graphics chip gave up on the simple light too."); }
}
// A shader that a picture cannot do without was refused, or there was no memory for one of its images. True: one step down
fn care_broken(r: Renderer&) -> bool {
    if r.care.level == 2 || r.passes.len == 0 { return false; }
    for &p in r.passes {
        if p.off { continue; }
        let done, worked = gfx::is_ready(p.pipeline);
        if done && !worked { step_down(r, 2, "The driver cannot make a shader that every picture needs."); return true; }
    }
    let g = &world::pages;
    for p in [g.plan, g.come, g.touch, g.near, g.sweep[0], g.sweep[1], g.sweep[2], g.blocks, g.bake, g.ask] {
        if p.generation == 0 { continue; }
        let done, worked = gfx::is_ready(p);
        if done && !worked { step_down(r, 2, "The driver cannot make a shader of the land."); return true; }
    }
    if !r.short && !(g.ready && (g.memory.generation == 0 || g.pool.generation == 0)) { return false; }
    step_down(r, r.care.level + 1, "There is not enough graphics memory for this light.");
    return true;
}
// Enough real pictures were seen
fn can_do(r: const Renderer&) -> bool { return r.care.pictures >= r.weak.good_pictures || (r.care.pictures > 5 && r.care.worked >= r.weak.good_ms); }
// Is the game warm: no shader is left to make, the land near the eye was looked at for the first time (`known`), and `settle` seconds have passed since. Before that every chip is slow, and
// that says nothing about it. `now`: milliseconds. True once, when it gets warm
fn care_warm(r: Renderer&, known: bool, now: f64) -> bool {
    if !known || r.lean && quality_of(r).extras > 0 || !warm(r) || !world::warm() { r.care.ready_at = 0.0;  r.care.warm = false;  return false; }
    if r.care.ready_at == 0.0 { r.care.ready_at = now; }
    if r.care.warm || now - r.care.ready_at < 1000.0 * r.weak.settle { return false; }
    r.care.warm = true;
    return true;
}
// After each real picture; `ms`: what the chip needed for one. 1: from now on it is known that this chip can do it, 2: it was too slow too often and went one step down
fn care_picture(r: Renderer&, ms: f32) -> i64 {
    r.care.pictures += 1;
    r.care.shown += 1;
    if ms <= r.weak.slow_ms { r.care.slow = 0;  r.care.row = 0; }
    else if r.care.warm { r.care.slow += 1; }
    else { r.care.cold += 1;  r.care.row += 1;  r.care.longest = max(r.care.longest, r.care.row);  r.care.slowest = max(r.care.slowest, ms); }
    if r.care.level == 0 && r.weak.slow_pictures > 0 && r.care.slow >= r.weak.slow_pictures && (r.weak.software > 0 || !by_processor()) { step_down(r, 1, "The full light is too slow on this graphics chip."); return 2; }
    if ms > 0.0 { r.care.worked += ms; }
    if r.care.held || !can_do(r) { return 0; }
    r.care.held = true;
    return 1;
}

// For the log: which step, how large the picture is, and what it takes
fn care_say(r: const Renderer&, out: u8[>..]&) {
    let outer = r.outer[0] as i64 * r.outer[1];
    let inner = r.inner[0] as i64 * r.inner[1];
    let l = &world::pages.limits;
    format(out, "land: step ", r.care.level, [" (the whole light)", " (less of everything)", " (drawn by the processor)"][r.care.level]);
    if r.care.why.len > 0 { format(out, ": ", r.care.why); }
    if r.plain.on { format(out, " The plain picture, ", r.outer[0], " x ", r.outer[1], ", no light is followed; land: ", l.bricks, " pieces, ", l.pages, " in a picture");  return; }
    format(out, " Picture ", r.outer[0], " x ", r.outer[1], ", light followed for ", r.inner[0], " x ", r.inner[1], ", ", (r.bytes as i64 + outer * 8 + inner * 58) / 1048576, " MB; land: ", l.bricks, " pieces, ", l.pages, " in a picture");
}

// How the game runs, for the log of a test build: each 10 seconds how many pictures, the longest wait for one, and what the chip did for a picture, the longest pieces of work first
struct Pace { since: f64 = 0.0, last: f64 = 0.0, longest: f64 = 0.0, pictures: i64 = 0, parts: gfx::PassTime[..64] = [] }          // parts: milliseconds of all pictures together
fn care_pace(r: const Renderer&, p: Pace&, now: f64, out: u8[>..]&) -> bool {
    if p.since == 0.0 || now - p.last > 5000.0 { p = Pace { since: now, last: now };  return false; }          // the first picture, or nothing was shown for a while
    var times: gfx::PassTime[>..] = [];
    gfx::times(times);
    for &t in times {
        var at: i64 = 0;
        while at < p.parts.len && p.parts[at].name != t.name { at += 1; }
        if at < p.parts.len { p.parts[at].ms += t.ms; } else if at < 64 { p.parts.push(t); }
    }
    p.longest = max(p.longest, now - p.last);
    p.last = now;  p.pictures += 1;
    if now - p.since < 10000.0 { return false; }
    fn tenth(v: f64) -> f64 { return round(v * 10.0) / 10.0; }
    var all: f64 = 0.0;
    for &x in p.parts { all += x.ms; }
    format(out, "pace: ", tenth(p.pictures * 1000.0 / (now - p.since)), " pictures a second, the longest wait ", round(p.longest), " ms; the chip needs ", tenth(all / p.pictures), " ms for one of ", r.outer[0], " x ", r.outer[1], ":");
    for n in 0..8 {
        var most: i64 = -1;
        for &x, i in p.parts { if x.ms >= 0.05 * p.pictures && (most < 0 || x.ms > p.parts[most].ms) { most = i; } }
        if most < 0 { break; }
        format(out, if n > 0 { ", " } else { " " }, p.parts[most].name, " ", tenth(p.parts[most].ms / p.pictures));
        p.parts[most].ms = 0.0;
    }
    p = Pace { since: now, last: now };
    return true;
}

// How much of the land near the eye is kept, for this chip: a brick takes 9 x 9 x 9 cells of 2 bytes in one cube, and 64 words in one buffer beside it
fn care_limits(r: const Renderer&) -> world::Limits {
    var l = world::Limits { .. };
    if r.care.level > 0 { l = world::Limits { bricks: r.weak.bricks, lists: r.weak.lists, pages: r.weak.pages, blocks: r.weak.blocks }; }
    let chip = gfx::device_info();
    let one = min(chip.largest_buffer, chip.largest_piece) as i64;
    if one <= 0 { return l; }                                                  // no chip
    while l.bricks > 2048 {
        var wide: i64 = 1;
        while (1 as i64 << (3 * wide)) < l.bricks { wide += 1; }
        let cube = (9 as i64 << wide) * (9 as i64 << wide) * (l.bricks as i64 / (1 as i64 << (2 * wide)) + 1) * 18;
        let list = (l.bricks as i64 * 64 + l.lists as i64 * 1026 + 600000) * 4;
        if (9 as i64 << wide) <= chip.side_3d && cube <= one && list <= one && (chip.free == 0 || cube + list <= chip.free as i64 / 2) { break; }
        l.bricks /= 2;  l.lists = max(l.lists / 2, 256);
    }
    return l;
}
