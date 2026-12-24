// src/world/pages.goose (WS3): pages: ready distances for the picture, fine near the eye and coarse far away. The chip does all the
// work (shaders/world/plan, windows, sweep, blocks, bake.comp); here is what it is told: where the eye is, and what edits changed.
// Rays use them through shaders/world/trace.glsl. Plan: docs/plans/ws3-pages.md.
import binary;
import vec;
import core;
import gfx;
import .memory;
import .number;
import .index;
import .question;
import .shape;
namespace world;

struct Limits {                                // these are the numbers of a phone; a PC takes four times as much
    bricks: i32 = 32768, lists: i32 = 2048,    // ready pages (2 KB each), and lists of the pages of a block (4 KB each)
    pages: i32 = 1000, blocks: i32 = 256,      // so much is made in a frame; what does not fit waits, and the picture is coarser there meanwhile
}

// The same numbers as in shaders/world/pages.glsl.
let P_LEVELS: i64 = 32;                        // level 0 here: cells of 15 micrometres, the exact world's level -12
let P_TO_WORLD: i32 = -12;
let P_QUEUES: i64 = 32;   let P_SWEEP: i64 = 72;   let P_SWEEP_ONCE: i64 = 75;   let P_SPARE: i64 = 80;   let P_COUNTS: i64 = 100;
let P_LEVEL: i64 = 256;   let P_AT_ONCE_IN: i64 = 768;   let P_CLEAR: i64 = 1024;   let P_AT_LISTS: i64 = 1051648;
let Q_BLOCKS: u32 = 0;   let Q_PAGES: u32 = 1;   let Q_BLOCKS_NOW: u32 = 2;   let Q_PAGES_NOW: u32 = 3;
let RINGS: i64[4] = [4096, 16384, 2048, 8192];
let SPARE: i64[2] = [4096, 1024];              // so many free bricks and lists are kept ready

struct Touched { lo: Spot = Spot { .. }, hi: Spot = Spot { .. }, coarsest: i32 = 0 }   // a box in which something changed, and up to which level it counts
struct Window { lowest: i64[3] = [0; 3], known: bool = false }         // its lowest block, counted in the world; known: its words belong there

root struct Pages {
    ready: bool = false, made: bool = false, limits: Limits = Limits { .. },
    memory: gfx::Handle = gfx::Handle { .. }, pool: gfx::Handle = gfx::Handle { .. },
    plan: gfx::Handle = gfx::Handle { .. }, come: gfx::Handle = gfx::Handle { .. }, touch: gfx::Handle = gfx::Handle { .. }, near: gfx::Handle = gfx::Handle { .. },
    sweep: gfx::Handle[3] = [gfx::Handle { .. }; 3],
    blocks: gfx::Handle = gfx::Handle { .. }, bake: gfx::Handle = gfx::Handle { .. }, ask: gfx::Handle = gfx::Handle { .. },
    frame: u32 = 0, world: u32 = 0, version: u32 = 0, renewed: u32 = 0, clears: i64 = -1,       // renewed: for which opening of the chip the pages were made
    sharp: f32 = 2.0, finest_sharp: f32 = 1.4, swept: u32[2] = [0; 2],       // sharp: P_SHARP in pages.glsl; it changes by itself, see `listen`; swept: how many bricks and lists were seen lately when they were last counted
    windows: Window[32] = [Window { .. }; 32],
    looks: i64 = 0, looked: u32 = 0, at_leisure: bool = false, pieces: i64 = 1, together: i64 = 1, given: i64[3] = [0; 3], share: i32 = 4,       // (WS6) the first look, see look_around
    tickets: u32[..8] = [], counts: u32[8] = [0; 8], done: Statistics = Statistics { .. },
}
var pages = Pages { .. };

fn limits(l: Limits) {                         // before the first frame, or it begins anew
    if pages.ready { gfx::destroy(pages.memory); gfx::destroy(pages.pool); }
    pages.ready = false;
    pages.looked = 0;
    pages.limits = l;
}

// ── What edits tell ─────────────────────────────────────────────────────────────────────

let MOST_TOUCHED: i64 = 4096;                  // more than that, and everything is looked at again
fn touched(w: World&, lo: Spot, hi: Spot, coarsest: i32) {
    if hi.cell[1] >= w.top { w.top = hi.cell[1] + 1; }
    if w.quiet || w.touched.len > MOST_TOUCHED { return; }
    if w.touched.len > 0 {                     // a value under the finger changes the same place again and again
        let last .= w.touched[w.touched.len - 1];
        if last.coarsest == coarsest && holds(last.lo, last.hi, lo, hi) { return; }
        if last.coarsest == coarsest && holds(lo, hi, last.lo, last.hi) { last.lo = lo; last.hi = hi; return; }
    }
    w.touched.push(Touched { lo: lo, hi: hi, coarsest: coarsest });
}
fn holds(lo: const Spot&, hi: const Spot&, a: const Spot&, b: const Spot&) -> bool {
    for k in 0..3 { if before(a, lo, k) || before(hi, b, k) { return false; } }
    return true;
}
fn before(a: const Spot&, b: const Spot&, k: i64) -> bool { return a.cell[k] < b.cell[k] || a.cell[k] == b.cell[k] && a.sub[k] < b.sub[k]; }

// ── Memory of the chip ──────────────────────────────────────────────────────────────────

// The shaders are made beside the game, one after the other. That takes seconds when a device starts this version for the first time.
fn make_shaders() {
    if pages.made { return; }
    pages.made = true;
    pages.plan = gfx::compute("world/plan.comp");
    pages.come = gfx::compute("world/windows.comp MODE=0", 64);
    pages.touch = gfx::compute("world/windows.comp MODE=1", 64);
    pages.near = gfx::compute("world/near.comp");
    pages.sweep[0] = gfx::compute("world/sweep.comp MODE=0");
    pages.sweep[1] = gfx::compute("world/sweep.comp MODE=1");
    pages.sweep[2] = gfx::compute("world/sweep.comp MODE=2");
    pages.blocks = gfx::compute("world/blocks.comp", 4);
    pages.bake = gfx::compute("world/bake.comp", 4);
    pages.ask = gfx::compute("world/ask.comp", 48);
}
fn shaders_done() -> bool {
    make_shaders();
    for p in [pages.plan, pages.come, pages.touch, pages.near, pages.sweep[0], pages.sweep[1], pages.sweep[2], pages.blocks, pages.bake, pages.ask] {
        let done, worked = gfx::is_ready(p);
        if !done { return false; }
    }
    return true;
}

fn open_pages() {
    let l = pages.limits;
    assert(l.bricks <= 262144);                // P_BRICK in pages.glsl
    var wide: u32 = 1;                         // the pool is 2^wide bricks wide and high
    while (1 as i64 << (3 * wide)) < l.bricks { wide += 1; }
    let side: u32 = 9 << wide;
    let layer = 1 as i64 << (2 * wide);
    let deep = (l.bricks + layer - 1) / layer;
    let owners = P_AT_LISTS + l.lists as i64 * 1024;
    let records = (owners + l.lists as i64 * 2 + 63) / 64 * 64;
    var end = records + l.bricks as i64 * 64;
    var head: u32[>..] = [];
    head.resize(128, 0);
    head[1] = l.bricks as! u32;
    head[2] = l.lists as! u32;
    head[3] = records as u32;
    head[4] = owners as u32;
    head[5] = wide;
    for i in 0..4 {
        let q = P_QUEUES + i * 8;
        head[q + 1] = 1;
        head[q + 2] = 1;
        head[q + 5] = RINGS[i] as u32 - 1;
        head[q + 6] = end as u32;
        head[q + 7] = (if i & 1 == 0 { l.blocks } else { l.pages }) as! u32;
        end += RINGS[i];
    }
    for i in 0..2 {
        let s = P_SPARE + i * 8;
        head[s + 2] = SPARE[i] as u32;
        head[s + 3] = end as u32;
        end += SPARE[i];
    }
    pages.memory = gfx::buffer((end * 4) as u64);
    pages.pool = gfx::texture(gfx::TextureInfo { width: side, height: side, depth: (deep * 9) as u32, format: gfx::Format.R16f });
    gfx::put(gfx::AT_WORLD + 1, pages.memory);
    gfx::put(gfx::AT_WORLD + 2, pages.pool);
    gfx::write_buffer(pages.memory, 0, bytes_of(head));
    make_shaders();
    for i in 0..32 { pages.windows[i].known = false; }
    pages.counts = [0; 8];
    pages.tickets.clear();
    pages.clears = -1;
    pages.ready = true;
}

// ── One frame ───────────────────────────────────────────────────────────────────────────

struct Area { lowest: i32[4] = [0; 4], size: i32[4] = [0; 4], lo: f32[4] = [0.0; 4], hi: f32[4] = [0.0; 4] }           // as in windows.comp

fn groups_for(cells: i32) -> u32 { return ((cells + 3) / 4) as! u32; }
fn run_area(p: gfx::Handle, a: Area) { gfx::run(p, gfx::flat(a), groups_for(a.size[0]), groups_for(a.size[1]), groups_for(a.size[2])); }
fn level_for(metres_: f64) -> i32 {            // the finest level that is used so far away from the eye, as in trace.glsl
    var i: i32 = 0;
    while i < 31 && metres_ * 1024.0 / 15.0 >= (1 << i) { i += 1; }
    return i;
}

fn make_pages(w: World&, view: const core::View&) {
    if gfx::device_info().name.len == 0 { w.touched.clear(); return; }                 // no chip: nobody will look at it
    feed(w);
    if pages.renewed != gfx::renewals() { pages.renewed = gfx::renewals();  limits(pages.limits); }      // the driver gave up: what shaders had calculated is gone, so everything begins anew
    if !pages.ready { open_pages(); }
    pages.frame += 1;
    let eye = spot_of(core::cell_of(view.position, view.anchor));
    let free = far(w, eye) * 0.0625;
    let ball = if free > 0.0 { free * 0.6 } else { 0.0 };
    let first = level_for(ball / 1.7320508);
    var fresh = pages.world != w.number || pages.version != w.version;                 // another world, or another landscape
    if fresh { for i in 0..32 { pages.windows[i].known = false; } }
    pages.world = w.number;
    pages.version = w.version;

    // Words that change in every frame: the head, and where the windows lie.
    var head: u32[14] = [0; 14];
    head[0] = pages.frame;
    gfx::write_buffer(pages.memory, 0, bytes_of(head[0..1]));
    let most: f32 = 15.0;                      // a window reaches 16 blocks from its middle, and the eye is up to half a block beside that
    let top = (w.top - eye.cell[1]) as f64 * 0.0625 + 0.1;
    let facts = [most, 0.0, view.position.x, view.position.y, view.position.z, ball as f32, pages.sharp, top as f32];
    for i in 0..8 { head[6 + i] = binary::bits_of_f32(facts[i]); }
    head[7] = first as! u32;
    gfx::write_buffer(pages.memory, 24, bytes_of(head[6..14]));
    write_clear(w);
    var levels: u32[512] = [0; 512];
    var come: Area[..128] = [];
    var jump = fresh;
    var a: i64[3] = [0; 3];                    // the eye's block: on the chip, blocks count from it
    for i in 0..32 {
        let g = i as i32 + P_TO_WORLD + 6;     // a block is as wide as a cell of the grid g
        let at = i * 16;
        var low: i64[3] = [0; 3];
        for k in 0..3 {
            a[k] = grid_cell(eye, k, g);
            low[k] = wrapping(a[k], (if part_of(eye, k, g) >= 0.5 { 1 } else { 0 }) - 16);
            levels[at + k] = a[k] as! u32;
            levels[at + 8 + k] = (a[k] >> 32) as! u32;
            levels[at + 4 + k] = binary::bits_of_f32((((a[k] & 31) + part_of(eye, k, g)) * 8.0) as f32);
            levels[at + 12 + k] = (wrapping(low[k], -a[k])) as! u32;
        }
        levels[at + 7] = binary::bits_of_f32(power(13 - i as i32));                    // pages per metre
        if i < first { pages.windows[i].known = false; continue; }
        // What came into the window since the last frame is not known yet.
        let old = pages.windows[i];
        pages.windows[i] = Window { lowest: low, known: true };
        var all = !old.known;
        for k in 0..3 { let by = wrapping(low[k], -old.lowest[k]); if by >= 32 || by <= -32 { all = true; } }
        if all && i == first + 3 { jump = true; }
        for k in 0..3 {
            let by = if all { 32 } else { wrapping(low[k], -old.lowest[k]) };
            if by == 0 { continue; }
            var from: i64[3] = low;
            var size: i32[4] = [32, 32, 32, 0];
            if by > 0 { from[k] = low[k] + 32 - by; }
            size[k] = (if by < 0 { -by } else { by }) as i32;
            come.push(Area { lowest: [wrapping(from[0], -a[0]) as! i32, wrapping(from[1], -a[1]) as! i32, wrapping(from[2], -a[2]) as! i32, i as i32], size: size, .. });
            if all { break; }
        }
    }
    gfx::write_buffer(pages.memory, (P_LEVEL * 4) as u64, bytes_of(levels));

    if jump { pages.looks = 0;  pages.pieces = 1;  pages.together = 1;  pages.given = [0; 3];  pages.share = 1;  allow(1); }                          // (WS6)
    gfx::pass("pages");
    gfx::barrier();
    gfx::run(pages.plan, [], 1);
    gfx::barrier();
    for &c in come { run_area(pages.come, c); }
    gfx::barrier();
    tell_edits(w, first, eye);
    gfx::barrier();
    gfx::run(pages.near, [], 32);
    gfx::barrier();
    sweep();
    work();
    if pages.looks < ROUNDS * PIECES { look_around(view, if pages.at_leisure { pages.pieces } else { ROUNDS * PIECES }); }
    if pages.looks == ROUNDS * PIECES { pages.looked = w.number; }
    keep_pace();
    let ticket = gfx::read_later(pages.memory, (P_SPARE * 4) as u64, ((P_COUNTS - P_SPARE + 8) * 4) as u64);
    if pages.tickets.len == 8 { remove_at(pages.tickets, 0); }
    pages.tickets.push(ticket);
    listen();
}
fn sweep() {
    gfx::run_indirect(pages.sweep[0], [], pages.memory, (P_SWEEP * 4) as u64);
    gfx::barrier();
    gfx::run_indirect(pages.sweep[1], [], pages.memory, (P_SWEEP_ONCE * 4) as u64);
    gfx::barrier();
    gfx::run_indirect(pages.sweep[2], [], pages.memory, (P_SWEEP * 4) as u64);
    gfx::barrier();
}
fn work() {
    for q in [Q_BLOCKS_NOW, Q_BLOCKS] { let one = [q]; gfx::run_indirect(pages.blocks, bytes_of(one), pages.memory, ((P_QUEUES + q * 8) * 4) as u64); }
    gfx::barrier();
    for q in [Q_PAGES_NOW, Q_PAGES] { let one = [q]; gfx::run_indirect(pages.bake, bytes_of(one), pages.memory, ((P_QUEUES + q * 8) * 4) as u64); }
    gfx::barrier();
}
// After a jump nothing is known: rays look around and ask, and what they ask for is made, a few times over, before the first picture. (WS6) All of it in one
// piece of work takes a weak chip seconds, and the drivers of phones give up on a piece after about two. So a piece makes a quarter of what a usual frame makes,
// and is handed over by itself. The game sets `at_leisure`: then the pieces are spread over some frames, one in a frame at first. As soon as it is measured what a
// piece takes, a frame gets more of them, and short ones are handed over together. `known` says when it is done. Else, as in tests, all are made before
// `prepare_frame` returns.
struct Glance { right: f32[4] = [0.0; 4], up: f32[4] = [0.0; 4], ahead: f32[4] = [0.0; 4] }
let ROUNDS: i64 = 12;                          // so often the rays ask
let PIECES: i64 = 16;                          // and so many pieces of work follow each time
let LOOK_MS: f32 = 200.0;                      // of the chip's time in a frame, in many short pieces, while only the coarse land and a line of text are seen
let HAND_MS: f32 = 60.0;                       // of it in one hand-over: far below the 2000 of the drivers, even if one takes ten times as long as those before
let PACE_MS: f32 = 10.0;                       // and later: what takes longer makes less in a frame, down to a quarter
fn known(w: const World&) -> bool { return pages.ready && pages.looked == w.number; }
fn looked_share() -> i64, i64 { return pages.looks / PIECES, ROUNDS; }         // for the line that counts what is ready
fn look_around(view: const core::View&, most: i64) {
    let half = sqrt((1.0 - core::exact_cos(view.fov_y_rad)) / (1.0 + core::exact_cos(view.fov_y_rad)));                // tan of half the angle
    let f = view.forward;
    let u = view.up;
    let r: f32[3] = [f.y * u.z - f.z * u.y, f.z * u.x - f.x * u.z, f.x * u.y - f.y * u.x];
    let tall = half as! f32;
    let wide = tall * 2.2;                     // as wide as any screen
    var g = Glance { right: [r[0] * wide, r[1] * wide, r[2] * wide, 0.0], up: [u.x * tall, u.y * tall, u.z * tall, 0.0], ahead: [f.x, f.y, f.z, tall / 270.0] };
    gfx::flush();
    for n in 0..most {
        if pages.looks == ROUNDS * PIECES { break; }
        if pages.looks % PIECES == 0 {
            g.up[3] = pages.looks / PIECES;
            gfx::run(pages.ask, gfx::flat(g), 30, 20);
            gfx::barrier();
        }
        gfx::run(pages.plan, [], 1);
        gfx::barrier();
        sweep();
        work();
        pages.looks += 1;
        if (n + 1) % pages.together == 0 || n + 1 == most { gfx::flush(); }
    }
    if pages.looks == ROUNDS * PIECES && !pages.at_leisure { pages.share = 4;  allow(4); }
}
fn allow(quarters: i32) {                      // so many quarters of the usual work in one go
    for i in 0..4 {
        let usual = if i & 1 == 0 { pages.limits.blocks } else { pages.limits.pages };
        let most = [(if usual * quarters < 4 { 1 } else { usual * quarters / 4 }) as! u32];
        gfx::write_buffer(pages.memory, ((P_QUEUES + i * 8 + 7) * 4) as u64, bytes_of(most));
    }
}
fn fitting(n: f32, now: i64, most: i64) -> i64 {          // not more than four times as many as before
    let up = if n < (now * 4) as f32 { n as! i64 } else { now * 4 };
    return if up < 1 { 1 } else if up > most { most } else { up };
}
fn keep_pace() {                               // how long the chip took, a few frames ago, decides how much it gets now
    if !pages.at_leisure { return; }
    var had = pages.pieces;                    // the times are those of one of the last three frames: the fewest pieces of them
    for n in pages.given { if n < had { had = n; } }
    pages.given = [pages.pieces, pages.given[0], pages.given[1]];
    var times: gfx::PassTime[>..] = [];
    gfx::times(times);
    var ms: f32 = -1.0;
    for &t in times { if t.name == "pages" { ms = t.ms; } }
    if ms < 0.0 { return; }
    if pages.looks < ROUNDS * PIECES {
        if had == 0 { return; }
        let one = (if ms > 0.5 { ms } else { 0.5 }) / had as f32;
        pages.pieces = fitting(LOOK_MS / one, pages.pieces, 96);
        pages.together = fitting(HAND_MS / one, pages.together, 48);
        return;
    }
    let before = pages.share;
    if ms < PACE_MS * 0.4 && pages.share < 4 { pages.share *= 2; }
    if ms > PACE_MS && pages.share > 1 { pages.share /= 2; }
    if pages.share != before { allow(pages.share); }
}
fn tell_edits(w: World&, first: i32, eye: const Spot&) {
    var at_once: u32[256] = [0; 256];          // see P_AT_ONCE_IN in pages.glsl
    for i in 0..32 {                           // the last of the 4 boxes of a level: the 4 x 4 x 4 pages around the eye, as in near.comp
        at_once[i * 8 + 6] = 1 << 24;
        for k in 0..3 {
            let g = i as i32 + P_TO_WORLD + 6;
            let from = floor_of(in_window(eye, k, g, pages.windows[i].lowest[k]) * 8.0 + 0.5) - 2;
            at_once[i * 8 + 6] = at_once[i * 8 + 6] | (clamped(from, 0, 255) << (8 * k)) as! u32;
            at_once[i * 8 + 7] = at_once[i * 8 + 7] | (clamped(from + 3, 0, 255) << (8 * k)) as! u32;
        }
    }
    if w.touched.len == 0 { gfx::write_buffer(pages.memory, (P_AT_ONCE_IN * 4) as u64, bytes_of(at_once)); return; }
    let all = w.touched.len > MOST_TOUCHED;
    let from_level = first as i64;
    var runs: Area[>..] = [];
    for i in from_level..32 {
        let level = i as i32 + P_TO_WORLD;
        let g = level + 6;
        let low = pages.windows[i].lowest;
        var boxes: Area[..9] = [];
        for n in 0..w.touched.len {            // the newest first: that is what a finger draws, and there is room for three boxes at once
            let t .= w.touched[w.touched.len - 1 - n];
            let small = t.coarsest < level && !all;            // too small for this level: rays that leap here still have to know of it
            var one = Area { size: [32, 32, 32, if small { 1 + (if level - t.coarsest < 15 { level - t.coarsest } else { 15 }) } else { 1 }], .. };
            var out = false;
            for k in 0..3 {
                one.lo[k] = in_window(t.lo, k, g, low[k]);
                one.hi[k] = in_window(t.hi, k, g, low[k]);
                if one.hi[k] < -5.0 || one.lo[k] > 37.0 { out = true; }
            }
            if out { continue; }
            // Something new can lie where no ray has needed fine pages so far, in open air or close to the eye. Its few blocks are made at once,
            // from the level on that shows it well up to the coarse ones where rays come from, or it would be seen some frames later.
            if !all && level >= t.coarsest - 3 && in_reach(t, if t.coarsest - 3 - P_TO_WORLD > first { t.coarsest - 3 - P_TO_WORLD } else { first }) { one.lo[3] = 1.0; }
            var same = -1;                     // many at once: one box around the rest
            for j in 0..boxes.len { if (boxes[j].size[3] > 1) == small { same = j; } }
            if boxes.len < 8 || same < 0 && boxes.len < 9 { boxes.push(one); continue; }
            let last .= boxes[if same < 0 { 8 } else { same }];
            if last.size[3] > one.size[3] { last.size[3] = one.size[3]; }
            last.lo[3] = 0.0;                  // too much for one frame
            for k in 0..3 { if one.lo[k] < last.lo[k] { last.lo[k] = one.lo[k]; } if one.hi[k] > last.hi[k] { last.hi[k] = one.hi[k]; } }
        }
        if all { boxes.clear(); boxes.push(Area { size: [32, 32, 32, 0], lo: [-9.0; 4], hi: [41.0; 4], .. }); }
        var n = i * 8;
        for &b in boxes {
            if b.size[3] < 1 || b.size[3] > 1 && b.lo[3] == 0.0 { continue; }
            var one: u32[2] = [1 << 24, 0];
            for k in 0..3 {
                one[0] = one[0] | (clamped(floor_of(b.lo[k] * 8.0 - 0.2), 0, 255) << (8 * k)) as! u32;
                one[1] = one[1] | (clamped(floor_of(b.hi[k] * 8.0 + 0.2), 0, 255) << (8 * k)) as! u32;
            }
            at_once[n] = one[0];
            at_once[n + 1] = one[1];
            n += 2;
            if n == i * 8 + 6 { break; }       // more in one frame: those wait for a ray
        }
        for &b in boxes {
            // Free blocks up to 4 blocks away from it leap less far than before.
            var count = 1.0;
            for k in 0..3 {
                let from = clamped(floor_of(b.lo[k] - 4.5), 0, 32);
                let to = clamped(floor_of(b.hi[k] + 5.5), 0, 32);
                count = count * (b.hi[k] - b.lo[k] + 1.0);
                b.lowest[k] = wrapping(low[k] + from, -grid_cell(eye, k, g)) as! i32;
                b.size[k] = to - from;
                b.lo[k] = b.lo[k] - from;
                b.hi[k] = b.hi[k] - from;
            }
            b.lowest[3] = i as i32;
            if b.size[3] == 1 && count > 200.0 { b.size[3] = 0; }       // larger ones wait until a ray meets them; the old shape is shown until then
            if b.size[0] > 0 && b.size[1] > 0 && b.size[2] > 0 { runs.push(b); }
        }
    }
    gfx::write_buffer(pages.memory, (P_AT_ONCE_IN * 4) as u64, bytes_of(at_once));
    gfx::barrier();
    for &r in runs { run_area(pages.touch, r); }
    w.touched.clear();
}
fn in_reach(t: const Touched&, i: i32) -> bool {                      // does the window of level i hold some of it?
    if i > 31 { return true; }
    let g = i + P_TO_WORLD + 6;
    for k in 0..3 { if in_window(t.hi, k, g, pages.windows[i].lowest[k]) < 0.0 || in_window(t.lo, k, g, pages.windows[i].lowest[k]) > 32.0 { return false; } }
    return true;
}
fn clamped(x: i32, lo: i32, hi: i32) -> i32 { return if x < lo { lo } else if x > hi { hi } else { x }; }
fn in_window(s: const Spot&, k: i64, g: i32, low: i64) -> f32 {        // in blocks from the lowest one of the window
    let far = wrapping(grid_cell(s, k, g), -low);
    if far > 1000 { return 1000.0; }
    if far < -1000 { return -1000.0; }
    return (far + part_of(s, k, g)) as f32;
}
fn write_clear(w: const World&) {              // through which recipes light goes
    if pages.clears == w.clears.len { return; }
    pages.clears = w.clears.len;
    var bits: u32[2048] = [0; 2048];
    for r in w.clears { if r < 65536 { bits[r >> 5] = bits[r >> 5] | (1 as u32 << (r & 31)); } }
    gfx::write_buffer(pages.memory, (P_CLEAR * 4) as u64, bytes_of(bits));
}
fn listen() {                                  // how much was done, a few frames ago
    var bytes: u8[>..] = [];
    while pages.tickets.len > 0 && gfx::read(pages.tickets[0], bytes, false) {
        remove_at(pages.tickets, 0);
        var now: u32[8] = [0; 8];
        for i in 0..8 { now[i] = binary::u32le(bytes, (P_COUNTS - P_SPARE + i) * 4); }
        // As sharp as the bricks and lists allow: coarser at once when they run short, slowly finer again when there is room.
        let missing = now[4] - pages.counts[4] + (now[5] - pages.counts[5]);
        let live = [binary::u32le(bytes, 20), binary::u32le(bytes, 52)];               // bricks and lists seen lately, when they were last counted
        let again = live[0] == pages.swept[0] && live[1] == pages.swept[1];            // not counted since the last frame
        let one = live[0] as f32 / pages.limits.bricks;
        let two = live[1] as f32 / pages.limits.lists;
        let full = if one > two { one } else { two };
        if missing > 0 || full > 0.85 && !again { pages.sharp = pages.sharp * 1.01; }
        else if full < 0.7 || again { pages.sharp = pages.sharp * 0.999; }
        pages.swept = live;
        if pages.sharp < pages.finest_sharp { pages.sharp = pages.finest_sharp; }
        if pages.sharp > 8.0 { pages.sharp = 8.0; }
        pages.done.asked = ((now[0] - pages.counts[0]) + (now[2] - pages.counts[2])) as! i32;
        pages.done.baked = ((now[1] - pages.counts[1]) + (now[3] - pages.counts[3])) as! i32;
        pages.counts = now;
        bytes.clear();
    }
}
