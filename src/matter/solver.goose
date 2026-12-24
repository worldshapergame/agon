// src/matter/solver.goose (WS4): the matter solver on the graphics chip: its buffers, regions, and the passes of a tick.
// Plan: docs/plans/ws4-exact-solver-and-levels.md. Sizes and places are those of shaders/matter/layout.glsl.
import binary;
import core;
import gfx;
import world;
namespace matter;

let MOST: i32 = 65536;                         // particles
let POOL: i32 = 65536;                         // mirror images and shares of one step
let BRICKS: i32 = 2048;
let TABLE: i32 = 8192;
let USED: i32 = 32768;
let REGIONS: i32 = 256;
let RESTS: i32 = 1024;
let WORDS: i32 = 28;                           // of one particle on the graphics chip: struct Particle and one more
let ONE: i32 = 4194304;                        // a shape or volume of 1
let CELL_UNITS: i32 = 1048576;

let W_COUNT: i32 = 0;   let W_FAULT: i32 = 2;   let W_BORN: i32 = 11;   let W_FREE: i32 = 6;   let W_WISH: i32 = 8;   let W_ASKED: i32 = 13;   let W_USED: i32 = 16;   let W_POOL: i32 = 24;   let W_BLOCK: i32 = 32;   let W_NODES: i32 = 40;
let W_ARGS: u64 = 48;   let W_ARGS_SPREAD: u64 = 51;   let W_ARGS_READY: u64 = 54;   let W_ARGS_BORN: u64 = 57;   let W_ARGS_EDGE: u64 = 60;   let W_ARGS_CELLS: u64 = 64;   let W_ARGS_NODES: u64 = 84;
let W_BLOCKS: i32 = 128 + 3 * 32768;
let W_LIVES: i32 = W_BLOCKS + 32 * 2048;
let W_FREES: i32 = W_LIVES + 2 * 2048;
let W_TABLE: i32 = W_FREES + 2048;
let W_REST: i32 = W_TABLE + 6 * 8192;
let W_AIR: i32 = W_REST + 1024 * 24;           // mass that became air, per recipe and level
let W_SEA: i32 = W_AIR + 1024 * 24;            // the account of the sea: four words per level
let W_WINDOW: i32 = W_SEA + 24 * 4;            // the cells of its windows
let WINDOW_CELLS: i32 = 65536;
let W_STIR: i32 = W_WINDOW + WINDOW_CELLS + 64;        // between them: what each open side holds too much
let BEDS: i32 = 2048;                          // sleeping bricks: shaders/matter/rest.glsl
let W_SLEEP: i32 = W_STIR + 8192 * 4;
let W_SLOTS: i32 = W_SLEEP + 32;
let W_BED_FREE: i32 = W_SLOTS + 2 * 65536;
let W_TOOK: i32 = W_BED_FREE + 2048 + 5 * 2048 + 3 * 8192 + 2 * 256;      // mass that brushes took away: two words per recipe and level
let W_WORDS: i32 = W_TOOK + 2 * 1024 * 24;     // so much of it is saved. Behind that, new in every tick, for solids that touch:
let PAIRS: i32 = 16384;                        // nodes at which two of them have a motion of their own
let W_PIECE: i32 = W_WORDS;                    // which pieces are in a brick
let W_PAIR: i32 = W_PIECE + 4 * 8192;          // per step: such nodes
let W_ARGS_PAIR: u64 = W_PAIR as u64 + 6;
let W_ARGS_BOTH: u64 = W_ARGS_PAIR + 18;
let W_HAND: i32 = W_PAIR + 27 + 2 * PAIRS;     // hands: hands.goose
let W_ALL: i32 = W_HAND + 4 + 32 * 40;
let LAND_ROWS: u64 = 333;                      // per brick, behind the walls: the ground of the world at the corners of its cells (land.comp)
let W_ARGS_LOAD: u64 = 104;   let W_ARGS_BACK: u64 = 107;   let W_ARGS_AGAIN: u64 = 110;   let W_ARGS_BEDS: u64 = 113;   let W_ARGS_KEYS: u64 = 116;
let F_WANT: i32 = 4;  let F_LESS: i32 = 5;  let F_LEVELS: i32 = 8;  let F_FAST: i32 = 32;  let F_NEED: i32 = 64;  let F_DOWN: i32 = 320;  let F_AWAKE: i32 = 576;  let F_HELD: i32 = 600;  let F_ASLEEP: i32 = 624;  let F_WORDS: i32 = 632 + 32 * 24;        // behind 632: loose pieces (loose.goose)
let R_REGIONS: i32 = 256;
let R_SEA: i32 = 3328;                         // 256 + 12 for each region
let R_STIRS: i32 = 3392;                       // eight windows of the sea, 8 each
let R_ASKS: i32 = 3408;                        // eight boxes in which everything wakes, 2 each
let R_RECIPES: i32 = 3424;                     // eight boxes in which the ground of the world changed, 2 each

let GOING_ON: i32 = 16;                        // ticks whose results may still be on their way

struct Solver {                                // handles; all other state of a tick is made new on the graphics chip
    open: bool = false,
    state: gfx::Handle = gfx::Handle { .. }, entries: gfx::Handle = gfx::Handle { .. }, lists: gfx::Handle = gfx::Handle { .. },
    sums: gfx::Handle = gfx::Handle { .. }, nodes: gfx::Handle = gfx::Handle { .. }, bricks: gfx::Handle = gfx::Handle { .. },
    walls: gfx::Handle = gfx::Handle { .. }, work: gfx::Handle = gfx::Handle { .. }, rules: gfx::Handle = gfx::Handle { .. },
    places: gfx::Handle = gfx::Handle { .. }, links: gfx::Handle = gfx::Handle { .. }, found: gfx::Handle = gfx::Handle { .. },
    begin: gfx::Handle[4] = [gfx::Handle { .. }; 4], finish: gfx::Handle = gfx::Handle { .. },
    brick: gfx::Handle[5] = [gfx::Handle { .. }; 5], rest: gfx::Handle[4] = [gfx::Handle { .. }; 4], change: gfx::Handle[7] = [gfx::Handle { .. }; 7],
    step: gfx::Handle[16] = [gfx::Handle { .. }; 16],              // 2 x pass + 1 when it carries heat; 8 and 9: pass 3 near the sea; 10: pass 0, 11 to 14: 6 to 9, for particles near a coarser level
    sea: gfx::Handle[3] = [gfx::Handle { .. }; 3], tie: gfx::Handle[4] = [gfx::Handle { .. }; 4], brush: gfx::Handle[3] = [gfx::Handle { .. }; 3], hand: gfx::Handle[3] = [gfx::Handle { .. }; 3], feel: gfx::Handle[6] = [gfx::Handle { .. }; 6], light: gfx::Handle[6] = [gfx::Handle { .. }; 6],
    recipes_most: i32 = 0,
    land: gfx::Handle = gfx::Handle { .. }, land_made: bool = false,                       // land.comp: only when there is a world
}
struct Push { tick: i32 = 0, step: i32 = 0, run: i32 = 0, flag: i32 = 0 }
struct Area { key: core::RegionKey = core::RegionKey { .. }, last: i64 = -1 }          // a region with awake matter; last: tick it was needed, -1: free
struct Eye { at: core::CellPos = core::CellPos { .. }, look: f32[3] = [0.0, 0.0, -1.0] }          // cells of level 0
struct Source { at: core::CellPos = core::CellPos { .. }, size: f32 = 0.0 }            // something large happens here: cells of this size, in cells of level 0
struct Late1 { tick: i64 = -1, found: u32 = 0, work: u32 = 0, hash: bool = false, still: bool = false, from: i64 = -1, felt: u32 = 0, events: u32 = 0, senses: i32 = 0, told: u32 = 0, told_most: i32 = 0 }      // results on their way; still: nothing was awake, so nothing was calculated; from: they lie in Matter.came, from a saved world
struct Need { tick: i64 = 0, area: i32 = 0, near: u32 = 0, down: u32 = 0 }             // what a tick said about the regions around one of them
struct Stir { lo: f64[3] = [0.0; 3], hi: f64[3] = [0.0; 3] }   // a box in which something was changed: what rests there wakes. Cells of level 0
struct Work {                                  // what one tick cost, exact
    tick: i64 = -1, particles: i32 = 0, steps: i32 = 0, slots: i32 = 0, bricks: i32 = 0, cells: i32 = 0, blocks: i32 = 0, nodes: i32 = 0, images: i32 = 0, born: i32 = 0, faults: u32 = 0,
    level: i32[24] = [0; 24], fast: f32[24] = [0.0; 24], hash: u64 = 0,
    // Of the particles so many are awake, stand still but carry others, and sleep: these cost nothing. steps: only of those that are awake
    awake: i32 = 0, held: i32 = 0, asleep: i32 = 0, held_steps: i32 = 0, hashed: bool = false,
}

struct Load { tick: i64 = -1, share: i32 = 0 /* of what may be used, 1024: all of it */, less: i32 = 0 /* the same with a smaller budget number */, particles: i32 = 0, awake: i32 = -1, asleep: i32 = -1, hash: u64 = 0 }

fn solver_open(m: Matter&) {
    let g .= m.gpu;
    let sizes: u64[12] = [
        MOST as u64 * 2 * 112, (MOST + 3 * POOL) as u64 * 80, BRICKS as u64 * 512 * 12, USED as u64 * 54 * 16, (BRICKS * 640 + PAIRS) as u64 * 16, BRICKS as u64 * 160,
        BRICKS as u64 * (512 * 32 + LAND_ROWS * 16), W_ALL as u64 * 4, 0, MOST as u64 * 16, L_WORDS as u64 * 16, F_WORDS as u64 * 4,
    ];
    g.state = gfx::buffer(sizes[0]);   g.entries = gfx::buffer(sizes[1]);   g.lists = gfx::buffer(sizes[2]);    g.sums = gfx::buffer(sizes[3]);
    g.nodes = gfx::buffer(sizes[4]);   g.bricks = gfx::buffer(sizes[5]);    g.walls = gfx::buffer(sizes[6]);    g.work = gfx::buffer(sizes[7]);
    g.places = gfx::buffer(sizes[9]);  g.links = gfx::buffer(sizes[10]);    g.found = gfx::buffer(sizes[11]);
    g.recipes_most = 0;
    let push: u32 = 16;
    if m.lean { solver_lean(g, push);  solver_empty(m);  g.open = true;  return; }
    g.begin[0] = gfx::compute("matter/begin.comp PASS=0", push);
    g.begin[1] = gfx::compute("matter/begin.comp PASS=1", push);
    g.begin[2] = gfx::compute("matter/begin.comp PASS=2", push);
    g.begin[3] = gfx::compute("matter/begin.comp PASS=3", push);
    g.finish = gfx::compute("matter/end.comp", push);
    g.brick[0] = gfx::compute("matter/bricks.comp PASS=0", push);
    g.brick[1] = gfx::compute("matter/bricks.comp PASS=1", push);
    g.brick[2] = gfx::compute("matter/bricks.comp PASS=2", push);
    g.brick[3] = gfx::compute("matter/bricks.comp PASS=3", push);
    g.brick[4] = gfx::compute("matter/bricks.comp PASS=4", push);
    g.rest[0] = gfx::compute("matter/rest.comp PASS=0", push);
    g.rest[1] = gfx::compute("matter/rest.comp PASS=1", push);
    g.rest[2] = gfx::compute("matter/rest.comp PASS=2", push);
    g.rest[3] = gfx::compute("matter/rest.comp PASS=3", push);
    g.change[0] = gfx::compute("matter/change.comp PASS=0", push);
    g.change[1] = gfx::compute("matter/change.comp PASS=1", push);
    g.change[2] = gfx::compute("matter/change.comp PASS=2", push);
    g.change[3] = gfx::compute("matter/change.comp PASS=3", push);
    g.change[4] = gfx::compute("matter/change.comp PASS=4", push);
    g.change[5] = gfx::compute("matter/change.comp PASS=5", push);
    g.change[6] = gfx::compute("matter/change.comp PASS=6", push);
    g.step[1] = gfx::compute("matter/step.comp PASS=0 HEAT=1 SEA=0 EDGE=0", push);
    g.step[2] = gfx::compute("matter/step.comp PASS=1 HEAT=0 SEA=0 EDGE=0", push);
    g.step[3] = gfx::compute("matter/step.comp PASS=4 HEAT=0 SEA=0 EDGE=0", push);
    g.step[4] = gfx::compute("matter/step.comp PASS=2 HEAT=0 SEA=0 EDGE=0", push);
    g.step[5] = gfx::compute("matter/step.comp PASS=2 HEAT=1 SEA=0 EDGE=0", push);
    g.step[6] = gfx::compute("matter/step.comp PASS=3 HEAT=0 SEA=0 EDGE=0", push);
    g.step[7] = gfx::compute("matter/step.comp PASS=3 HEAT=1 SEA=0 EDGE=0", push);
    g.step[8] = gfx::compute("matter/step.comp PASS=3 HEAT=0 SEA=1 EDGE=0", push);
    g.step[9] = gfx::compute("matter/step.comp PASS=3 HEAT=1 SEA=1 EDGE=0", push);
    g.step[10] = gfx::compute("matter/step.comp PASS=0 HEAT=1 SEA=0 EDGE=1", push);
    g.step[11] = gfx::compute("matter/step.comp PASS=3 HEAT=0 SEA=0 EDGE=1", push);
    g.step[12] = gfx::compute("matter/step.comp PASS=3 HEAT=1 SEA=0 EDGE=1", push);
    g.step[13] = gfx::compute("matter/step.comp PASS=3 HEAT=0 SEA=1 EDGE=1", push);
    g.step[14] = gfx::compute("matter/step.comp PASS=3 HEAT=1 SEA=1 EDGE=1", push);
    g.step[15] = gfx::compute("matter/step.comp PASS=5 HEAT=0 SEA=0 EDGE=0", push);
    g.tie[0] = gfx::compute("matter/ties.comp PASS=0", push);
    g.tie[1] = gfx::compute("matter/ties.comp PASS=1", push);
    g.tie[2] = gfx::compute("matter/ties.comp PASS=2", push);
    g.tie[3] = gfx::compute("matter/ties.comp PASS=3", push);
    g.sea[0] = gfx::compute("matter/sea.comp PASS=0", push);
    g.sea[1] = gfx::compute("matter/sea.comp PASS=1", push);
    g.sea[2] = gfx::compute("matter/sea.comp PASS=2", push);
    g.brush[0] = gfx::compute("matter/brush.comp PASS=0", push);
    g.brush[1] = gfx::compute("matter/brush.comp PASS=1", push);
    g.brush[2] = gfx::compute("matter/brush.comp PASS=2", push);
    g.hand[0] = gfx::compute("matter/hand.comp PASS=0", push);
    g.hand[1] = gfx::compute("matter/hand.comp PASS=1", push);
    g.hand[2] = gfx::compute("matter/hand.comp PASS=2", push);
    g.feel[0] = gfx::compute("matter/feel.comp PASS=0", push);
    g.feel[1] = gfx::compute("matter/feel.comp PASS=1", push);
    g.feel[2] = gfx::compute("matter/feel.comp PASS=2", push);
    g.feel[3] = gfx::compute("matter/feel.comp PASS=3", push);
    g.feel[4] = gfx::compute("matter/feel.comp PASS=4", push);
    g.feel[5] = gfx::compute("matter/feel.comp PASS=5", push);
    g.light[0] = gfx::compute("matter/light.comp PASS=0", push);
    g.light[1] = gfx::compute("matter/light.comp PASS=1", push);
    g.light[2] = gfx::compute("matter/light.comp PASS=2", push);
    g.light[3] = gfx::compute("matter/light.comp PASS=3", push);
    g.light[4] = gfx::compute("matter/light.comp PASS=4", push);
    g.light[5] = gfx::compute("matter/light.comp PASS=5", push);
    solver_empty(m);
    g.open = true;
}
// Only what a scene of its own needs: one size of cells, no sea, no light sensors, no news for sounds and probes (the matter sandbox: src/main/sandbox.goose). Same shaders, same
// results; the others are not even made, because a phone's driver takes seconds for them the first time. The ones that take longest come first, so that three threads end together.
let LEAN: u8[..48][] = ["matter/step.comp PASS=3 HEAT=0 SEA=0 EDGE=1", "matter/step.comp PASS=3 HEAT=1 SEA=0 EDGE=1", "matter/step.comp PASS=3 HEAT=1 SEA=0 EDGE=0", "matter/bricks.comp PASS=2",
    "matter/step.comp PASS=3 HEAT=0 SEA=0 EDGE=0", "matter/step.comp PASS=2 HEAT=1 SEA=0 EDGE=0", "matter/step.comp PASS=5 HEAT=0 SEA=0 EDGE=0", "matter/step.comp PASS=0 HEAT=1 SEA=0 EDGE=0"];
fn solver_lean(g: Solver&, push: u32) {
    g.step[11] = gfx::compute(LEAN[0], push);  g.step[12] = gfx::compute(LEAN[1], push);  g.step[7] = gfx::compute(LEAN[2], push);  g.brick[2] = gfx::compute(LEAN[3], push);
    g.step[6] = gfx::compute(LEAN[4], push);  g.step[5] = gfx::compute(LEAN[5], push);  g.step[15] = gfx::compute(LEAN[6], push);  g.step[1] = gfx::compute(LEAN[7], push);
    g.brick[0] = gfx::compute("matter/bricks.comp PASS=0", push);
    g.step[4] = gfx::compute("matter/step.comp PASS=2 HEAT=0 SEA=0 EDGE=0", push);
    g.change[2] = gfx::compute("matter/change.comp PASS=2", push);
    g.step[2] = gfx::compute("matter/step.comp PASS=1 HEAT=0 SEA=0 EDGE=0", push);
    g.step[3] = gfx::compute("matter/step.comp PASS=4 HEAT=0 SEA=0 EDGE=0", push);
    for i in 0..4 { var name: u8[..48] = "";  format(name, "matter/begin.comp PASS=", i);  g.begin[i] = gfx::compute(name, push); }
    for i in [0, 1, 3, 4, 5, 6] { var name: u8[..48] = "";  format(name, "matter/change.comp PASS=", i);  g.change[i] = gfx::compute(name, push); }
    g.brick[1] = gfx::compute("matter/bricks.comp PASS=1", push);
    g.brick[3] = gfx::compute("matter/bricks.comp PASS=3", push);
    g.finish = gfx::compute("matter/end.comp", push);
    // From here on what a scene needs only later: when somebody acts, when matter falls asleep, when there is cloth
    for i in 0..3 { var name: u8[..48] = "";  format(name, "matter/brush.comp PASS=", i);  g.brush[i] = gfx::compute(name, push); }
    for i in 0..4 { var name: u8[..48] = "";  format(name, "matter/rest.comp PASS=", i);  g.rest[i] = gfx::compute(name, push); }
    g.brick[4] = gfx::compute("matter/bricks.comp PASS=4", push);
    for i in 0..3 { var name: u8[..48] = "";  format(name, "matter/hand.comp PASS=", i);  g.hand[i] = gfx::compute(name, push); }
    for i in 0..4 { var name: u8[..48] = "";  format(name, "matter/ties.comp PASS=", i);  g.tie[i] = gfx::compute(name, push); }
}
// How many of the shaders of a lean solver are made that a scene needs from its first tick on, and how many there are. later: those too that it needs only when somebody acts or something rests.
fn solver_made(m: const Matter&, later: bool = false) -> i64, i64 {
    let g .= m.gpu;
    if !g.open { return 0, 1; }
    var made: i64 = 0;
    let all = [g.step[1], g.step[2], g.step[3], g.step[4], g.step[5], g.step[6], g.step[7], g.step[11], g.step[12], g.step[15], g.begin[0], g.begin[1], g.begin[2], g.begin[3], g.change[0], g.change[1], g.change[2], g.change[3],
        g.change[4], g.change[5], g.change[6], g.brick[0], g.brick[1], g.brick[2], g.brick[3], g.finish];
    for h in all { let done, worked = gfx::is_ready(h);  if done { made += 1; } }
    if !later { return made, all.len; }
    let more = [g.brush[0], g.brush[1], g.brush[2], g.rest[0], g.rest[1], g.rest[2], g.rest[3], g.brick[4], g.hand[0], g.hand[1], g.hand[2], g.tie[0], g.tie[1], g.tie[2], g.tie[3]];
    for h in more { let done, worked = gfx::is_ready(h);  if done { made += 1; } }
    return made, all.len + more.len;
}
fn solver_empty(m: Matter&) {                  // no matter at all; every brick is free
    var words: u32[>..] = [];
    for i in 0..128 { words.push(0); }
    words[W_FREE] = BRICKS as u32 - 1;
    gfx::write_buffer(m.gpu.work, 0, bytes_of(words));
    words.clear();
    for i in W_BLOCKS..W_FREES { words.push(0); }                  // blocks, their steps, the bricks of the last ticks
    for i in 0..BRICKS { words.push(if i < BRICKS - 1 { i as u32 + 1 } else { 0 }); }
    for i in W_TABLE..W_SLEEP { words.push(0); }                   // both tables, mass that joining left over
    for i in 0..32 { words.push(if i == 0 { MOST as u32 } else if i == 2 { BEDS as u32 } else { 0 }); }       // nobody sleeps
    for i in 0..MOST { words.push((MOST - 1 - i) as u32); }        // free places: the first one is given away first
    for i in 0..MOST { words.push(0); }
    for i in 0..BEDS { words.push(i as u32); }
    for i in W_BED_FREE + BEDS..W_ALL { words.push(0); }
    gfx::write_buffer(m.gpu.work, W_BLOCKS as u64 * 4, bytes_of(words));
    m.areas.clear();  m.needs.clear();  m.steady = false;
    m.areas_new = true;
    m.births.clear();
    m.ties.clear();  m.ties_sent = 0;
    m.windows.clear();
    m.stirs.clear();
    m.changed = -1;  m.quiet = -1;  m.began = -1;
    mirror_clear(m);
    m.last = Work { .. };
    for i in 0..GOING_ON { m.going_on[i] = Late1 { .. };  m.loads[i] = Load { .. }; }
}
fn solver_close(m: Matter&) {
    if !m.gpu.open { return; }
    let g .= m.gpu;
    for h in [g.state, g.entries, g.lists, g.sums, g.nodes, g.bricks, g.walls, g.work, g.rules, g.places, g.links, g.found, g.finish] { gfx::destroy(h); }
    for h in g.brick { gfx::destroy(h); }
    for h in g.change { gfx::destroy(h); }
    for h in g.begin { gfx::destroy(h); }
    for h in g.rest { gfx::destroy(h); }
    for h in g.sea { gfx::destroy(h); }
    for h in g.tie { gfx::destroy(h); }
    for h in g.brush { gfx::destroy(h); }
    for h in g.hand { gfx::destroy(h); }
    for h in g.feel { gfx::destroy(h); }
    for h in g.light { gfx::destroy(h); }
    for h in g.step { gfx::destroy(h); }
    if g.land_made { gfx::destroy(g.land); }
    m.gpu = Solver { .. };
}
fn solver_use(m: const Matter&) {              // the numbers shaders find the buffers under: AT_MATTER + 0 to 11
    let g .= m.gpu;
    let all = [g.state, g.entries, g.lists, g.sums, g.nodes, g.bricks, g.walls, g.work, g.rules, g.places, g.links, g.found];
    for i in 0..12 { gfx::put(gfx::AT_MATTER + i as u32, all[i]); }
}

// ── Regions ─────────────────────────────────────────────────────────────────────────────
// The processor makes them, because their names are 64-bit numbers. It learns from every tick which ones matter could
// reach before the next news arrive. A region that nothing needed for a second is given back.

fn same_region(a: core::RegionKey, b: core::RegionKey) -> bool { return a.x == b.x && a.y == b.y && a.z == b.z && a.level == b.level; }
fn area_find(m: const Matter&, key: core::RegionKey) -> i32 {
    for i in 0..m.areas.len { if m.areas[i].last >= 0 && same_region(m.areas[i].key, key) { return i as i32; } }
    return -1;
}
fn area_need(m: Matter&, key: core::RegionKey, tick: i64) -> i32 {
    var i = area_find(m, key);
    if i < 0 {
        m.areas_new = true;
        for k in 0..m.areas.len { if i < 0 && m.areas[k].last < 0 { i = k as i32; } }
        if i < 0 {
            if m.areas.len >= REGIONS { m.fault = m.fault | 16; return 0; }
            i = m.areas.len as i32;
            m.areas.push(Area { .. });
        }
        m.areas[i].key = key;
    }
    if m.areas[i].last < tick { m.areas[i].last = tick; }
    return i;
}
fn area_beside(key: core::RegionKey, x: i64, y: i64, z: i64) -> core::RegionKey { return core::RegionKey { x: key.x + x, y: key.y + y, z: key.z + z, level: key.level }; }
fn area_up(key: core::RegionKey) -> core::RegionKey { return core::RegionKey { x: key.x >> 1, y: key.y >> 1, z: key.z >> 1, level: key.level + 1 }; }
fn area_down(key: core::RegionKey, half: i64) -> core::RegionKey {
    return core::RegionKey { x: key.x * 2 + (half >> 2 & 1), y: key.y * 2 + (half >> 1 & 1), z: key.z * 2 + (half & 1), level: key.level - 1 };
}
// near: 27 bits, the neighbours that are needed; down: 8 bits, the finer regions.
fn area_around(m: Matter&, key: core::RegionKey, near: u32, down: u32, tick: i64) {
    for k in 0..27 { if ((near >> (k as u32)) & 1) != 0 { area_need(m, area_beside(key, k / 9 - 1, k / 3 % 3 - 1, k % 3 - 1), tick); } }
    if key.level < LOWEST + LEVELS - 1 { area_need(m, area_up(key), tick); }
    if key.level > LOWEST { for k in 0..8 { if ((down >> (k as u32)) & 1) != 0 { area_need(m, area_down(key, k), tick); } } }
}
// Results may arrive early on one device and late on another, but a region that is there or not can change what happens. So every device
// follows them at the same time, four ticks later.
fn areas_follow(m: Matter&, tick: i64) {
    if m.needs.len == 0 { return; }
    var later: Need[>..] = [];
    for n in m.needs { if n.tick <= tick - 4 { area_around(m, m.areas[n.area].key, n.near, n.down, n.tick + GOING_ON); } else { later.push(n); } }
    m.needs.clear();
    for n in later { m.needs.push(n); }
}
fn areas_forget(m: Matter&, tick: i64) {
    for &a in m.areas { if a.last >= 0 && a.last < tick - 60 { a.last = -1; m.areas_new = true; } }
}
fn push_real(out: u32[>..]&, x: f32) { out.push(binary::bits_of_f32(x)); }
fn push_long(out: u32[>..]&, x: i64) { out.push(x as! u32); out.push((x >> 32) as! u32); }
fn areas_write(m: Matter&) {
    var words: u32[>..] = [];
    for i in 0..m.areas.len {
        let a = m.areas[i];
        if a.last < 0 { for k in 0..48 { words.push(0xffffffff); } continue; }
        for k in 0..27 { words.push(area_find(m, area_beside(a.key, k / 9 - 1, k / 3 % 3 - 1, k % 3 - 1)) as! u32); }
        words.push(area_find(m, area_up(a.key)) as! u32);
        for k in 0..8 { words.push(area_find(m, area_down(a.key, k)) as! u32); }
        words.push((a.key.level - LOWEST) as u32);
        words.push(((a.key.x & 1) * 4 + (a.key.y & 1) * 2 + (a.key.z & 1)) as u32);
        push_long(words, a.key.z);
        let size = 256.0 * cell_of_level(a.key.level) * 16.0;      // in cells of level 0
        push_real(words, (a.key.x * size - m.origin.x) as f32);
        push_real(words, (a.key.y * size - m.origin.y) as f32);
        push_real(words, (a.key.z * size - m.origin.z) as f32);
        words.push(0);
        push_long(words, a.key.x);
        push_long(words, a.key.y);
    }
    if words.len > 0 { gfx::write_buffer(m.gpu.rules, R_REGIONS as u64 * 16, bytes_of(words)); }
    m.areas_new = false;
}

// ── Rules: what the processor tells the graphics chip ───────────────────────────────────────

fn rules_write(m: Matter&, tick: i64) {
    let g .= m.gpu;
    let count = m.recipes.len as i32;
    if count > g.recipes_most {                // a larger buffer
        gfx::destroy(g.rules);
        g.recipes_most = if count < 64 { 64 } else { count * 2 };
        g.rules = gfx::buffer((R_RECIPES as u64 + g.recipes_most as u64 * LEVELS as u64 * (LAW / 4) as u64 + 1024) * 16);
        m.recipes_new = true;
        m.areas_new = true;
    }
    if m.recipes_new {
        var rows: u32[>..] = [];
        for level in 0..LEVELS { for r in m.recipes { for x in resolve(m.recipes, r, level + LOWEST, m.rules.heat_speed) { push_real(rows, x); } } }
        gfx::write_buffer(g.rules, R_RECIPES as u64 * 16, bytes_of(rows));
        var walls: u32[>..] = [];
        for s in m.shapes { shape_words(m, s, walls); }
        if walls.len > 0 { gfx::write_buffer(g.rules, (R_RECIPES + LEVELS * count * (LAW / 4)) as u64 * 16, bytes_of(walls)); }
        m.recipes_new = false;
        m.ground_new = true;
    }
    if m.areas_new { areas_write(m); }
    var w: u32[>..] = [];
    push_long(w, tick);
    push_long(w, m.seed as! i64);
    push_real(w, 0.0);  push_real(w, -m.rules.gravity as f32);  push_real(w, 0.0);  push_real(w, 4194304.0);
    push_real(w, 0.0000002384185791015625);  push_real(w, m.budget);  w.push(m.asks.len as u32);  w.push(0);
    w.push(count as u32);  w.push(m.eyes.len as u32);  w.push(m.sources.len as u32);  w.push(m.stirs.len as u32);
    w.push(m.shapes.len as u32);  w.push((R_RECIPES + LEVELS * count * (LAW / 4)) as u32);  push_real(w, m.rules.air_temperature as f32);  w.push(m.windows.len as u32);
    while w.len < 64 { w.push(0); }
    for e in m.eyes {
        push_real(w, e.at.x - m.origin.x);  push_real(w, e.at.y - m.origin.y);  push_real(w, e.at.z - m.origin.z);  push_real(w, m.finest);
        push_real(w, e.look[0]);  push_real(w, e.look[1]);  push_real(w, e.look[2]);  push_real(w, 0.0);
    }
    for s in m.sources {
        push_real(w, s.at.x - m.origin.x);  push_real(w, s.at.y - m.origin.y);  push_real(w, s.at.z - m.origin.z);  push_real(w, s.size);
        for i in 0..4 { w.push(0); }
    }
    while w.len < 640 { w.push(0); }
    for i in 0..LEVELS {
        let level = i + LOWEST;
        let up = speed_of(level) / speed_of(level + 1);
        w.push((STEPS / steps_of(level)) as u32);  push_real(w, cell_of_level(level) as f32);  push_real(w, speed_of(level) as f32);  push_real(w, weight_of(level, m.rules.gravity) as f32);
        push_real(w, up as f32);  push_real(w, (steps_of(level) as f64 / steps_of(level + 1)) as f32);  push_real(w, (1.0 / (up * up)) as f32);  w.push(0);
        for k in 0..8 { w.push(0); }
    }
    gfx::write_buffer(g.rules, 0, bytes_of(w));
    if m.stirs.len > 0 {
        var boxes: u32[>..] = [];
        for s in m.stirs {
            push_real(boxes, (s.lo[0] - m.origin.x) as f32);  push_real(boxes, (s.lo[1] - m.origin.y) as f32);  push_real(boxes, (s.lo[2] - m.origin.z) as f32);  boxes.push(0);
            push_real(boxes, (s.hi[0] - m.origin.x) as f32);  push_real(boxes, (s.hi[1] - m.origin.y) as f32);  push_real(boxes, (s.hi[2] - m.origin.z) as f32);  boxes.push(0);
        }
        gfx::write_buffer(g.rules, R_STIRS as u64 * 16, bytes_of(boxes));
    }
    if m.asks.len > 0 {
        var boxes: u32[>..] = [];
        for b in m.asks {
            for a in 0..3 { push_real(boxes, (b.lo[a] - far_of(m, a)) as f32); }
            boxes.push(0);
            for a in 0..3 { push_real(boxes, (b.hi[a] - b.lo[a]) as f32); }
            boxes.push(0);
        }
        gfx::write_buffer(g.rules, R_ASKS as u64 * 16, bytes_of(boxes));
    }
    if m.windows.len > 0 { sea_write(m, tick); }
}
fn far_of(m: const Matter&, a: i64) -> i64 { return if a == 0 { m.origin.x } else if a == 1 { m.origin.y } else { m.origin.z }; }
fn shape_words(m: const Matter&, e: world::Edit, out: u32[>..]&) {          // shaders/matter/walls.glsl
    let size = cell_of_level(e.level) * 16.0;  // of its cell, in cells of level 0
    let unit = size / 65536.0;
    var kind = 0;
    var half: i32[3] = [0; 3];
    var r = 0;
    match e.shape {
        Ball b => { r = b.r; },
        Block b => { kind = 1; half = b.half; r = b.r; },
        Tube t => { kind = 2; half[1] = t.half_len; r = t.r; },
        _ => {},
    }
    push_real(out, (e.at.cell.x + e.at.sub[0] / 32768.0 - m.origin.x) as f32);
    push_real(out, (e.at.cell.y + e.at.sub[1] / 32768.0 - m.origin.y) as f32);
    push_real(out, (e.at.cell.z + e.at.sub[2] / 32768.0 - m.origin.z) as f32);
    push_real(out, kind);
    for i in 0..3 { push_real(out, (half[i] * unit) as f32); }
    push_real(out, (r * unit) as f32);
    let q = e.turn.q;
    var long: f64 = 0.0;
    for x in q { long += (x as f64) * x; }
    let one = core::exact_rsq(long as f32);
    for x in q { push_real(out, x * one); }
    out.push(if e.op == world::EditOp.Remove { 1 } else { 0 });
    out.push(e.recipe);
    out.push(0);  out.push(0);
}

// One number for the whole world raises all sizes a little until the work fits (docs/ARCHITECTURE.md §4.7). It follows the
// work of tick - 4, which every device knows exactly, so all of them change it alike. The eye notices least: what is far gets coarse first.
fn budget_follow(m: Matter&, tick: i64) {
    if tick < 4 { return; }
    if m.loads[(tick - 4) % 16].tick != tick - 4 { var work = Work { .. };  tick_result(m, tick - 4, true, work); }     // waits: only on a device that is too slow
    let one = m.loads[(tick - 4) % 16];
    if one.tick != tick - 4 { return; }
    if one.share > 1024 { m.budget = m.budget * (if one.share > 2048 { 1.06 } else { 1.03 }); }
    else if one.less < 920 && m.budget > 1.0 { m.budget = m.budget * 0.99;  if m.budget < 1.0 { m.budget = 1.0; } }
}

// ── One tick ────────────────────────────────────────────────────────────────────────────

// ── Rest: shaders/matter/rest.glsl ──────────────────────────────────────────────────────

let BED_TIME: i64 = 8;                         // in every so many-th tick those who rest may fall asleep
// Something changes in this box from outside: dug away, built, poured, a window of the sea. What rests in it or beside it wakes.
fn stir(m: Matter&, lo: f64[3], hi: f64[3]) {
    if m.stirs.len < 8 { m.stirs.push(Stir { lo: lo, hi: hi });  return; }
    for a in 0..3 { m.stirs[7].lo[a] = least(m.stirs[7].lo[a], lo[a]);  m.stirs[7].hi[a] = most(m.stirs[7].hi[a], hi[a]); }
}
fn stir_all(m: Matter&) { m.stirs.clear();  stir(m, [-1.0e12; 3], [1.0e12; 3]); }
// Did anybody change something since the last tick that matter at rest could feel? true: also where somebody looks from, for the size of cells.
fn rest_follow(m: Matter&, tick: i64) -> bool {
    let r .= m.rules;
    let rules: f64[8] = [r.gravity, r.air_temperature, r.heat_speed, r.sea_level, r.sea_waves, r.sea_wave_length, r.sea_wave_direction, r.sea_temperature];
    if rules != m.rules_were { m.rules_were = rules;  stir_all(m); }                  // that is everybody
    let rough = m.rules.sea_waves > 0.0 || m.swell > 0.02;                           // a swell grows so slowly that water at rest would not notice it
    for w in m.windows { if rough || w.doing != Doing.Open { let h = cell_of_level(w.level) * 16.0;  stir(m, [w.lo[0] * h, w.lo[1] * h, w.lo[2] * h], [(w.lo[0] + w.size[0]) * h, 1.0e12, (w.lo[2] + w.size[2]) * h]); } }
    var looks: f64[>..] = [m.budget, m.finest];
    for e in m.eyes { looks.append([e.at.x, e.at.y, e.at.z, e.look[0], e.look[1], e.look[2]]); }
    for s in m.sources { looks.append([s.at.x, s.at.y, s.at.z, s.size]); }
    let other = looks != m.looked;
    if other { m.looked = copy(looks); }
    if m.stirs.len > 0 || m.births.len > 0 || other || m.recipes_new || m.ground_new || m.ground_near { m.changed = tick; }
    return m.stirs.len > 0 || other;
}
// Nothing was awake in a whole tick that is known, and nothing came since: then this tick changes nothing, and nothing has to be calculated.
fn rest_whole(m: Matter&, tick: i64, hash: bool) -> bool {
    if m.steady && (m.quiet > tick - 5 || m.changed > tick - 4) { return false; }        // on every device from the same tick on, however early it knows
    if !m.rests || !m.sleeps || m.quiet < 0 || m.last.tick <= m.quiet || m.last.tick < m.changed || (hash && !m.last.hashed) { return false; }
    for &a in m.areas { if a.last >= 0 { a.last += 1; } }
    m.going_on[tick % GOING_ON] = Late1 { tick: tick, still: true, senses: m.sense_count };
    if m.sense_count > 0 { solver_use(m);  m.going_on[tick % GOING_ON].felt = senses_run(m, Push { tick: tick as! i32, run: m.runs }, true); }        // sensors notice what sleeps too
    return true;
}
// Can anybody be asleep now? Only if somebody was four ticks ago, or it was time to go to bed since.
fn rest_any(m: Matter&, tick: i64) -> bool {
    for t in tick - 4..tick { if t % BED_TIME == BED_TIME - 1 { return true; } }
    let one = m.loads[(tick + 12) % 16];
    return one.tick != tick - 4 || one.asleep != 0;
}

fn groups_of(count: i32) -> u32 { return (count as u32 + 63) / 64; }
fn tick_run(m: Matter&, tick: i64, hash: bool) {
    if m.began < 0 { m.began = tick; }
    m.begun = true;
    let looks = rest_follow(m, tick);
    swell_follow(m);
    if rest_whole(m, tick, hash) { return; }
    areas_forget(m, tick);
    sea_need(m, tick);
    rules_write(m, tick);
    solver_use(m);
    let g .= m.gpu;
    let came = m.births.len as i32 / WORDS;
    let tells: i32 = if m.steady && m.tells && tick % TELLS == 2 { told_most(m, tick) } else { 0 };
    if came > 0 { gfx::write_buffer(g.links, 0, bytes_of(m.births)); m.births.clear(); }
    ties_send(m);
    if m.brushes > 0 { brushes_send(m, came); }
    if m.hands.len > 0 { gfx::write_buffer(g.work, W_HAND as u64 * 4, bytes_of(m.hands)); }
    let flag: i32 = (if m.ground_new { 1 } else { 0 }) + (if hash { 4 } else { 0 }) + (if m.windows.len > 0 { 8 } else { 0 }) + (if m.pieces > 0 { 256 } else { 0 })
        + (if looks { 16 } else { 0 }) + (if m.rests && m.sleeps && tick % BED_TIME == BED_TIME - 1 { 32 } else { 0 }) + (if m.rests { 128 } else { 0 }) + (if m.land { 512 } else { 0 }) + (if m.ground_near { 1024 } else { 0 });
    let sleepers = rest_any(m, tick);
    m.stirs.clear();  m.asks.clear();
    m.ground_new = false;  m.ground_near = false;
    m.runs += 1;
    var push = Push { tick: tick as i32, step: came, run: m.runs, flag: flag };
    gfx::pass("matter: ready");
    gfx::run(g.begin[0], gfx::flat(push), 1);
    gfx::barrier();
    if came > 0 { gfx::run(g.change[0], gfx::flat(push), groups_of(came)); gfx::barrier(); }
    push.step = 0;
    if sleepers && looks {                     // who sleeps where something was changed comes back first
        gfx::run(g.brick[4], gfx::flat(push), groups_of(BEDS));
        gfx::barrier();
        gfx::run_indirect(g.rest[0], gfx::flat(push), g.work, W_ARGS_LOAD * 4);
        gfx::barrier();
    }
    gfx::run_indirect(g.brick[0], gfx::flat(push), g.work, W_ARGS * 4);
    gfx::barrier();
    gfx::run_indirect(g.brick[1], gfx::flat(push), g.work, W_ARGS_SPREAD * 4);
    gfx::barrier();
    if sleepers {                              // then who sleeps beside somebody awake
        push.flag = flag + 64;
        gfx::run_indirect(g.rest[0], gfx::flat(push), g.work, W_ARGS_LOAD * 4);
        gfx::barrier();
        gfx::run_indirect(g.brick[0], gfx::flat(push), g.work, W_ARGS_BACK * 4);
        gfx::barrier();
        gfx::run_indirect(g.brick[1], gfx::flat(push), g.work, W_ARGS_AGAIN * 4);
        gfx::barrier();
        push.flag = flag;
    }
    if m.land {
        if !g.land_made { g.land = gfx::compute("matter/land.comp", 16);  g.land_made = true; }
        gfx::run_indirect(g.land, gfx::flat(push), g.work, W_ARGS_READY * 4);
        gfx::barrier();
    }
    gfx::run_indirect(g.brick[2], gfx::flat(push), g.work, W_ARGS_READY * 4);
    gfx::run(g.brick[3], gfx::flat(push), TABLE as u32 * 3 / 256);
    gfx::barrier();
    if m.brushes > 0 { brushes_run(m, push); }
    if m.hands.len > 0 { hands_run(m, push); }
    if tick % 16 == 15 {                       // sort by cell, and close the gaps
        gfx::run(g.begin[2], gfx::flat(push), 1);
        gfx::barrier();
        gfx::run_indirect(g.change[4], gfx::flat(push), g.work, W_ARGS * 4);
        gfx::barrier();
        gfx::run_indirect(g.change[5], gfx::flat(push), g.work, W_ARGS_READY * 4);
        gfx::barrier();
        gfx::run_indirect(g.change[6], gfx::flat(push), g.work, W_ARGS * 4);
        gfx::barrier();
        gfx::run(g.begin[3], gfx::flat(push), 1);
        gfx::barrier();
    }
    if tick % 4 == 0 {
        gfx::run_indirect(g.change[1], gfx::flat(push), g.work, W_ARGS * 4);
        gfx::barrier();
        gfx::run_indirect(g.change[2], gfx::flat(push), g.work, W_ARGS * 4);
        gfx::barrier();
    }
    if m.windows.len > 0 { sea_measure(m, push);  gfx::barrier(); }
    events_begin(m, push);
    gfx::pass("matter: steps");
    if m.ties.len > 0 { gfx::run_indirect(g.tie[0], gfx::flat(push), g.work, W_ARGS * 4); }        // who is where, after the sorting
    gfx::run_indirect(g.step[1], gfx::flat(push), g.work, W_ARGS * 4);
    if !m.lean { gfx::run_indirect(g.step[10], gfx::flat(push), g.work, W_ARGS_EDGE * 4); }        // only where two sizes of cells meet
    sea_beside(m, push, 0);
    gfx::barrier();
    let last: i64 = if m.windows.len > 0 { 8 } else { 6 };         // the pass for particles
    for s: i32 in 0..STEPS {
        push.step = s;
        let heat = if s == 0 { 1 } else { 0 };
        gfx::run_indirect(g.step[2], gfx::flat(push), g.work, (W_ARGS_CELLS + s as u64 * 3) * 4);
        if s == 0 { gfx::run_indirect(g.step[3], gfx::flat(push), g.work, (W_ARGS_CELLS + s as u64 * 3) * 4); }
        gfx::barrier();
        gfx::run_indirect(g.step[4 + heat], gfx::flat(push), g.work, (W_ARGS_NODES + s as u64 * 3) * 4);
        gfx::barrier();
        if m.pieces > 0 {                      // where two solids touch. While no solid has a number of its own, that and the wait are left out
            gfx::run_indirect(g.step[15], gfx::flat(push), g.work, (W_ARGS_PAIR + s as u64 * 3) * 4);
            gfx::barrier();
        }
        gfx::run_indirect(g.step[last + heat], gfx::flat(push), g.work, W_ARGS * 4);
        gfx::run_indirect(g.step[last + heat + 5], gfx::flat(push), g.work, W_ARGS_BOTH * 4);
        if s < STEPS - 1 { sea_beside(m, push, s + 1); }
        gfx::barrier();
        if m.ties.len > 0 { ties_pull(m, push); }
    }
    gfx::pass("matter: end");
    push.step = 0;
    let events = events_run(m, push);
    sea_fill(m, push);
    gfx::run_indirect(g.change[3], gfx::flat(push), g.work, W_ARGS_BORN * 4);
    gfx::barrier();
    if (flag & 32) != 0 {
        for k in 1..4 {
            gfx::run_indirect(g.rest[k], gfx::flat(push), g.work, (if k == 1 { W_ARGS } else if k == 2 { W_ARGS_BEDS } else { W_ARGS_KEYS }) * 4);
            gfx::barrier();
        }
    }
    gfx::run(g.begin[1], gfx::flat(push), 1);
    gfx::barrier();
    gfx::run_indirect(g.finish, gfx::flat(push), g.work, W_ARGS * 4);
    m.going_on[tick % GOING_ON] = Late1 { tick: tick, found: gfx::read_later(g.found, 0, F_WORDS as u64 * 4), work: gfx::read_later(g.work, 0, 256), hash: hash, felt: senses_run(m, push, false), events: events, senses: m.sense_count, told: told_run(m, push, tells), told_most: tells };
}
fn word(bytes: const u8[:], i: i64) -> u32 { return bytes[i * 4] | (bytes[i * 4 + 1] as u32) << 8 | (bytes[i * 4 + 2] as u32) << 16 | (bytes[i * 4 + 3] as u32) << 24; }
// The results of an earlier tick. false: still on the way, or never asked for. Those of the ticks before it come first, or what follows from
// them would depend on who asks when.
fn tick_result(m: Matter&, tick: i64, wait: bool, out: Work&) -> bool {
    for t in tick - GOING_ON + 1..tick { if t >= 0 && m.going_on[t % GOING_ON].tick == t && !tick_read(m, t, wait, out) { return false; } }
    return tick_read(m, tick, wait, out);
}
fn tick_read(m: Matter&, tick: i64, wait: bool, out: Work&) -> bool {
    if tick < 0 || m.going_on[tick % GOING_ON].tick != tick { return false; }
    let on = m.going_on[tick % GOING_ON];
    var felt: u8[>..] = [];
    var events: u8[>..] = [];
    var told: u8[>..] = [];
    if on.still {                              // like the tick before it, but it cost nothing
        if on.felt != 0 {                      // sensors notice what sleeps too
            if on.from >= 0 { felt.append(m.came[on.from..on.from + on.senses * 32]); } else if !gfx::read(on.felt, felt, wait) { return false; }
        }
        save_news(m, tick, on, "", "", felt, "", "");
        senses_read(m, tick, felt);
        out = Work { tick: tick, particles: m.last.particles, level: m.last.level, hash: m.last.hash, asleep: m.last.particles, hashed: m.last.hashed };
        m.going_on[tick % GOING_ON].tick = -1;
        m.loads[tick % 16] = Load { tick: tick, share: m.last_share, less: m.last_less, particles: out.particles, awake: 0, asleep: out.asleep, hash: out.hash };
        return true;
    }
    var found: u8[>..] = [];
    var work: u8[>..] = [];
    if on.from >= 0 {                          // it came with a saved world
        let k = F_WORDS as i64 * 4;
        found.append(m.came[on.from..on.from + k]);  work.append(m.came[on.from + k..on.from + k + 256]);
        let first = on.from + k + 256;
        if on.felt != 0 { felt.append(m.came[first..first + on.senses * 32]); }
        let then = first + on.senses * 32;
        if on.events != 0 { events.append(m.came[then..then + (1 + EVENTS) * 16]); }
        let after = then + (if on.events != 0 { (1 + EVENTS) * 16 } else { 0 });
        if on.told != 0 { told.append(m.came[after..after + on.told_most * 16]); }
    }
    else if !gfx::read(on.found, found, wait) || !gfx::read(on.work, work, wait) { return false; }
    if on.from < 0 && ((on.felt != 0 && !gfx::read(on.felt, felt, wait)) || (on.events != 0 && !gfx::read(on.events, events, wait)) || (on.told != 0 && !gfx::read(on.told, told, wait))) { return false; }        // the chip sent them together
    if told.len >= 16 { let have = word(told, 0) as i64 + 1;  while told.len > have * 16 { told.pop(); } }       // only what was used of it
    save_news(m, tick, on, found, work, felt, events, told);
    told_read(m, tick, told);
    senses_read(m, tick, felt);
    events_read(m, tick, events);
    loose_read(m, tick, found);
    m.going_on[tick % GOING_ON].tick = -1;
    out = Work { tick: tick, slots: word(work, W_COUNT) as i32, bricks: BRICKS - 1 - word(work, W_FREE) as i32, born: word(work, W_BORN) as i32, faults: word(work, W_FAULT) };
    m.ground_asked = word(work, W_ASKED) as i32;
    var full: i64 = out.bricks as i64 * 1024 / (BRICKS * 7 / 8);       // the fullest of all lists counts, not only the work
    for s in 0..6 {
        let cells = word(work, W_USED + s) as i32;
        let images = word(work, W_POOL + s) as i32;
        out.cells += cells;
        out.images += images;
        out.blocks += word(work, W_BLOCK + s) as i32;
        out.nodes += word(work, W_NODES + s) as i32;
        full = larger(full, larger(cells as i64 * 1024 / (USED * 7 / 8), images as i64 * 1024 / (POOL * 7 / 8)));
    }
    for i in 0..LEVELS {
        out.level[i] = word(found, F_LEVELS + i) as i32;
        out.fast[i] = word(found, F_FAST + i) / 16777216.0;
        out.particles += out.level[i];
        let awake = word(found, F_AWAKE + i) as i32;
        let held = word(found, F_HELD + i) as i32;
        out.awake += awake;  out.held += held;
        out.steps += awake * steps_of(i + LOWEST);  out.held_steps += held * steps_of(i + LOWEST);
    }
    out.asleep = word(found, F_ASLEEP) as i32;
    out.hashed = on.hash;
    out.hash = word(found, 0) | (word(found, 1) as u64) << 32;
    var less = full;
    if m.limit > 0 { less = larger(full, word(found, F_LESS) as i64 * 2 / m.limit);  full = larger(full, word(found, F_WANT) as i64 * 2 / m.limit); }
    m.loads[tick % 16] = Load { tick: tick, share: full as! i32, less: less as! i32, particles: out.particles, awake: out.awake, asleep: out.asleep, hash: out.hash };
    if tick > m.last.tick {
        if out.awake != 0 { m.quiet = -1; } else if m.quiet < 0 { m.quiet = tick; }
        m.last = out;  m.last_share = full as! i32;  m.last_less = less as! i32;
    }
    m.fault = m.fault | out.faults;
    let now = tick + GOING_ON;                 // regions stay for a second after they were last needed
    let have = m.areas.len;
    for i in 0..have {
        let near = word(found, F_NEED + i);
        let down = word(found, F_DOWN + i);
        if near == 0 && down == 0 { continue; }
        if m.steady { m.needs.push(Need { tick: tick, area: i as! i32, near: near, down: down }); } else { area_around(m, m.areas[i].key, near, down, now); }
    }
    return true;
}
