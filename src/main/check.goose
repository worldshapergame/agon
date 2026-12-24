// src/main/check.goose (WS1): the page "Check this phone": one tap, about a minute, a report that can be shared.
// Plan: docs/plans/ws1-check-this-phone.md. It lies beside the root program because `app` may not use `gfx` (§1). As long as
// there is no UI toolkit it draws itself with the simple letters of gfx.check.
import core;
import host;
import gfx;
import gfx.check;
import audio;
import matter;
import matter.chip;
import vec;
import std;
namespace check;

// The tests in their order; each has a row on the page.
let IDLE: i64 = -1;    let EXACT: i64 = 0;   let ORDER: i64 = 1;    let FORMATS: i64 = 2;    let FILES: i64 = 3;
let WORLD: i64 = 4;    let MATTER: i64 = 5;  let SPEED: i64 = 6;    let WORK: i64 = 7;       let MEMORY: i64 = 8;   let PICTURES: i64 = 9;   let DONE: i64 = 10;
let TICKS: i32 = 180;
let SPEED_SECONDS: i64 = 20;
let MEMORY_SECONDS: i64 = 2;

// What a device needs for 60 pictures per second (docs/PLAN.md §5). The plan gives matter 1.5 ms for 60,000 steps of a
// particle; this scene has 25,536 particles and six steps, 2.55 times as many.
let GOAL_PICTURE: f32 = 16.7;                  // milliseconds
let GOAL_TICK: f32 = 3.8;                      // milliseconds
let GOAL_MATTER: f32 = 1.5;                    // milliseconds for a tick of everything that is awake (docs/ARCHITECTURE.md §12)
let GOAL_MEMORY: f32 = 13.0;                   // gigabytes per second

let WAITS: u8 = 0;   let RUNS: u8 = 1;   let FINE: u8 = 2;   let WRONG: u8 = 3;   let SLOW: u8 = 4;      // slow: right, but not good enough
struct Row { name: u8[..24] = "", state: u8 = 0, text: u8[..40] = "" }
struct Asked { ticket: u32, tick: i32 }
struct Button { place: core::Rect, what: u8 }
let START: u8 = 1;   let STOP: u8 = 2;   let SHARE: u8 = 3;   let CROSS: u8 = 4;

var shown = false;
var step: i64 = -1;
var rows: Row[..12] = [];
var scene = gfx::CheckScene { .. };
var screen = gfx::CheckScreen { .. };
var memory = gfx::CheckMemory { .. };
var marks: gfx::CheckMark[>..] = [];
var details: u8[>..] = [];                     // lines of the report that have no place on the page
var asked: Asked[..8] = [];                    // states of the world that are on their way back
var pictures: f32[>..] = [];                   // milliseconds of each picture while the world test ran
var curve: f32[>..] = [];                      // the same in their order, for drawing
var seconds: f32[>..] = [];                    // full speed: milliseconds per tick in each second
var buttons: Button[..3] = [];
var pressed: u8 = 0;
var frames = 0;                                // since this test began
var begun: f64 = 0.0;                          // host::now_ms when this second of the test began
var count = 0;                                 // work in this second
var repeat: i32 = 1;                           // pieces of work in one picture
var gpu: f32 = 0.0;                            // milliseconds the chip needed for `gpu_count` pieces
var gpu_count = 0;
var timed = false;                             // this chip tells how long its work takes
var last: f64 = 0.0;                           // host::now_ms of the picture before this one
var age: f32 = 0.0;
var owed: f32 = 0.0;                           // steps of 1/360 s that the scene is behind the clock
var saved: f32 = 0.0;                          // milliseconds that the pictures before this one left over for the next step
var way_ms: f32[gfx::CHECK_WAYS] = [0.0; gfx::CHECK_WAYS];                 // what one step costs in each way to calculate it (gfx.check), on this chip
var way_seen: i64[gfx::CHECK_WAYS] = [0; gfx::CHECK_WAYS];                 // how often that was measured
var look_ms: f32 = 0.0;                        // what the picture of the scene costs
var look_seen = 0;
var trial: i64 = 0;                            // full speed: the way that is measured; CHECK_WAYS: the first arrangement, for comparison; then the best one
var trials: f32[>..] = [];                     // milliseconds per tick of each
var old = gfx::CheckOld { .. };
var making = false;                            // the shaders are being compiled
var ready = false;                             // scene and screen are there
var finished = false;                          // since the page was opened
var crossed = false;                           // the player tapped the cross

fn is_open() -> bool { return shown; }
fn open() {
    if shown { return; }
    shown = true;
    finished = false;
    if noted_last > 0.0 { note(true); }
    noted_last = 0.0;                          // while this page is open nothing stands behind it
    step = IDLE;
    buttons.clear();
    pressed = 0;
    crossed = false;
    prepare(true);
    begin();                                   // who opens this page has already said yes
}
// The scene, as soon as its shaders are compiled. That may take a second on a phone that starts this version for the first time.
fn prepare(wait: bool) -> bool {
    if !making {
        making = true;
        gfx::check_scene_shaders(scene);
        gfx::check_screen_open(screen);
    }
    if !ready && (wait || (gfx::check_scene_ready(scene) && gfx::check_screen_ready(screen, false))) {
        ready = true;
        gfx::check_scene_begin(scene);
    }
    return ready;
}
fn outcome() -> bool, bool {                   // the tests ran to their end; this device makes the same world as all others
    var fine = gfx::is_exact();                // right numbers today are not enough: the driver has to promise them (§5.1)
    for i in 0..rows.len { if i != FILES && rows[i].state == WRONG { fine = false; } }
    return finished, fine;
}
fn renewed() {                                 // the graphics driver gave up and the chip was opened again: what lay on it is gone, also of the scene behind the pages
    if ready { gfx::check_scene_begin(scene); }
    if !shown { return; }
    asked.clear();
    if step == IDLE || step == DONE { return; }
    rows[step].text.clear();
    format(rows[step].text, "the driver gave up");
    format(details, "The graphics driver gave up in the middle of: ", rows[step].name, "\n");
    if step == WORLD { rows[PICTURES].text.clear(); format(rows[PICTURES].text, "not measured"); }
    seconds.clear();
    trials.clear();
    gfx::check_memory_close(memory);
    gfx::check_old_close(old);
    matter::solver_close(stuff);
    result(false);
    if step == DONE { finish(); }
}
fn close() {                                   // the scene stays: it stands behind the other pages (`behind`)
    shown = false;
    gfx::check_memory_close(memory);
    gfx::check_old_close(old);
    matter::solver_close(stuff);
}
// As long as `render` draws nothing, the scene stands behind the pages of `app`, in the part of the screen that they leave free.
// It is only decoration there, so it lives on what a picture has to spare: on a slow chip it runs in slow motion, the pages never wait.
fn spare(part: f32) -> f32 { return max(1000.0 / clamp(host::refresh_hz(), 30.0, 240.0), 8.0) * part; }      // milliseconds: a part of the time between two pictures
let FOR_MATTER: f32 = 0.3;                     // for calculating it
let FOR_LOOK: f32 = 0.25;                      // for showing it; a slow chip gets a coarser picture
fn behind(dt: f32, room: core::Rect) {
    let there = prepare(false);                // until then only what stands behind it: the page does not wait
    note();
    marks.clear();
    if !there && !gfx::check_screen_ready(screen, true) { gfx::screen_begin(); return; }
    age += dt;
    if there { gfx::check_scene_use(scene); play(dt); }
    let all = host::screen();
    let point = min(room.w / 39.0, room.h / 27.0);
    gfx::pass("picture");
    gfx::check_view(screen, scene, float2 { (room.x + room.w * 0.5) / max(all.w, 1.0), (room.y + room.h * 0.5) / max(all.h, 1.0) },
        0.75 + 0.35 * sin(age * 0.15), min(all.w, all.h) / max(point, 0.1), !there);
    gfx::check_show(screen, marks);
}
var noted: f32[>..] = [];                      // milliseconds of each picture since the last line in the log
var noted_from: f64 = 0.0;
var noted_last: f64 = 0.0;
var pages: u8[..240] = "";                     // the last of these lines, for the report: what the player felt before the check
fn note(now_please: bool = false) {            // every five seconds one line for whoever measures: AGON_DETAILS=1, or a phone on a cable
    let now = host::now_ms();
    if noted_last == 0.0 || now - noted_last > 2000.0 { noted.clear(); noted_from = now; } else { noted.push((now - noted_last) as f32); }
    noted_last = now;
    if (now - noted_from < 5000.0 && !now_please) || noted.len < 10 { return; }
    noted.sort();
    var text: u8[>..] = [];
    format(text, noted.len, " pictures in ");
    format_flt(text, ((now - noted_from) / 1000.0) as f32, 1);
    format(text, " s, half ");
    format_flt(text, noted[noted.len / 2], 1);
    format(text, ", 99 of 100 ");
    format_flt(text, noted[(noted.len - 1) * 99 / 100], 1);
    format(text, ", longest ");
    format_flt(text, noted[noted.len - 1], 1);
    format(text, " ms; the chip: one step ");
    format_flt(text, way_ms[scene.way], 2);
    format(text, " (", gfx::CHECK_WAY_NAMES[scene.way], "), scene ");
    format_flt(text, look_ms, 2);
    var passes: gfx::PassTime[>..] = [];
    gfx::times(passes);
    for p in passes { if p.name == "screen" { format(text, ", screen "); format_flt(text, p.ms, 2); } }
    format(text, " ms; coarse ", screen.coarse);
    var line: u8[>..] = [];
    format(line, "speed of the pages: ", text);
    host::log(0, line);
    pages.clear();
    pages.append(text[..min(text.len, 240)]);
    noted.clear();
    noted_from = now;
}
fn play(dt: f32) {                             // in its true speed if the chip can, again and again
    learn();
    owed = min(owed + dt * 360.0, 12.0);
    scene.way = best_way();
    let known = way_seen[scene.way] > 2;                                        // the first times may hold a wait for the driver: soon once more, and the lower one counts
    let cost = clamp(way_ms[scene.way], 0.05, if known { 1.0e6 } else { spare(FOR_MATTER) * 10.0 });
    saved = min(saved + spare(FOR_MATTER), max(cost, spare(FOR_MATTER)));               // one step may need what several pictures have to spare
    let steps = if way_seen[scene.way] == 0 { 1 } else { min(saved / cost, owed) as! i64 };
    if steps < 1 { return; }
    saved = max(saved - steps * cost, 0.0);
    owed = max(owed - steps, 0.0);
    matter(steps);
}
fn matter(steps: i64) {                        // the name of the pass says what was calculated, so `learn` knows what its time means
    var name: u8[..24] = "";
    format(name, "matter ", scene.way, " ", steps);
    gfx::pass(name);
    for i in 0..steps {
        if scene.tick >= 600 { gfx::check_scene_begin(scene); }
        gfx::check_scene_step(scene, false, i == steps - 1);
    }
}
fn best_way() -> i64 {                         // each one a few times, then the fastest
    var best = 0;
    for w in 0..gfx::check_ways() {
        if !gfx::check_way_ready(scene, w) { continue; }
        if way_seen[w] < 12 { return w; }
        if way_ms[w] < way_ms[best] { best = w; }
    }
    return best;
}
fn learn() {                                   // from the times of a picture before this one
    var passes: gfx::PassTime[>..] = [];
    gfx::times(passes);
    for p in passes {
        if p.name.len > 9 && p.name[..7] == "matter " {
            let way = (p.name[7] - '0') as i64;
            var steps: i64 = 0;
            for c in p.name[9..] { steps = steps * 10 + (c - '0') as i64; }
            if way >= gfx::check_ways() || steps == 0 { continue; }
            let one = p.ms / steps;
            way_ms[way] = if way_seen[way] == 0 || one < way_ms[way] { one } else { way_ms[way] + (one - way_ms[way]) * 0.1 };      // the first time may hold a wait
            way_seen[way] += 1;
        }
        if p.name == "picture" {
            look_ms = if look_seen == 0 { p.ms } else { look_ms + (p.ms - look_ms) * 0.1 };
            look_seen += 1;
            if look_seen > 40 && look_ms > spare(FOR_LOOK) && screen.coarse < 3 { screen.coarse += 1; look_seen = 0; }
        }
    }
}

// ── Taps and keys ───────────────────────────────────────────────────────────────────────

fn under(x: f32, y: f32) -> u8 {
    for b in buttons { if core::inside(b.place, x, y) { return b.what; } }
    return 0;
}
var clicked = false;                           // a button was used
var ended = false;                             // the tests are done
fn sounds() -> bool, bool { let c = clicked; let e = ended; clicked = false; ended = false; return c, e; }       // for the root program, which has the loudspeaker
fn events(list: const host::Event[:]) -> bool { // true: the player leaves
    for &e in list {
        match e {
            PointerDown d => { pressed = under(d.p.x, d.p.y); },
            PointerUp u => {
                if !u.cancelled && pressed != 0 && under(u.p.x, u.p.y) == pressed { act(pressed); }
                pressed = 0;
            },
            Key k => {
                if k.down && !k.repeat && k.name == "enter" && buttons.len > 0 { act(buttons[0].what); }
                if k.down && !k.repeat && k.name == "esc" && leave() { return true; }
            },
            Back => { if leave() { return true; } },
            _ => {},
        }
    }
    return crossed;
}
fn leave() -> bool {                           // while it runs, going back only stops it
    if step == IDLE || step == DONE { return true; }
    step = IDLE;
    return false;
}
fn act(what: u8) {
    host::haptic(0.3, 10.0);
    clicked = true;
    if what == START { begin(); }
    if what == STOP { step = IDLE; }
    if what == SHARE { host::share_file("check.txt", "text/plain"); }
    if what == CROSS { crossed = true; }
}

// ── The tests, one short piece of work per picture ──────────────────────────────────────

fn begin() {
    rows.clear();
    for name in ["Exact numbers", "Order of work", "Image formats", "Files", "Same world", "Same matter", "Full speed", "Water, fire, solids", "Memory", "Pictures"] {
        rows.push(Row { name: name });
    }
    details.clear();
    asked.clear();
    pictures.clear();
    curve.clear();
    seconds.clear();
    trials.clear();
    trial = 0;
    gfx::check_old_close(old);                 // if the last check was stopped in the middle
    matter::solver_close(stuff);
    reference = 0;
    large = false;
    host::log(1, "the check begins");
    start(EXACT);
}
fn start(next: i64) {
    step = next;
    frames = 0;
    count = 0;
    repeat = 1;
    gpu = 0.0;
    gpu_count = 0;
    ran = 0;
    got = 0;
    if step < DONE { rows[step].state = RUNS; }
}
fn result(fine: bool) {                        // what this test found, then the next one
    rows[step].state = if fine { FINE } else { WRONG };
    if rows[step].text.len == 0 { format(rows[step].text, if fine { "ok" } else { "WRONG" }); }
    start(step + 1);
}

fn work() {
    frames += 1;
    if frames < 3 && step != WORLD { return; }  // first show what will run: the short tests hold the picture for a moment
    if step == EXACT {
        let wrong = gfx::check_exact();
        if wrong > 0 { format(rows[EXACT].text, wrong, " numbers WRONG"); }
        else if !gfx::is_exact() { format(rows[EXACT].text, "ok, but not promised"); }
        result(wrong == 0);
        if wrong == 0 && !gfx::is_exact() { rows[EXACT].state = SLOW; }
    } else if step == ORDER {
        result(gfx::check_order());
    } else if step == FORMATS {
        var codes: i32[>..] = [];
        gfx::check_formats(codes);
        var missing = 0;
        var wrong = 0;
        for c in codes { if c == 1 { missing += 1; } if c > 1 { wrong += 1; } }
        format(details, "Image formats, flat and deep: ", codes, "\n");
        if wrong > 0 { format(rows[FORMATS].text, wrong, " of 18 WRONG"); }
        else if missing > 0 { format(rows[FORMATS].text, missing, " of 18 MISSING"); }
        result(wrong + missing == 0);
    } else if step == FILES {
        result(files());
    } else if step == WORLD { same_world(); }
    else if step == MATTER { same_matter(); }
    else if step == SPEED { full_speed(); }
    else if step == WORK { matter_at_work(); }
    else if step == MEMORY { memory_speed(); }
}

fn files() -> bool {
    var text: u8[>..] = [];
    var back: u8[>..] = [];
    for i in 0..20000 { format(text, i * i % 1000, " "); }
    let start = host::now_ms();
    var fine = host::storage_write("check/from/one.txt", text) && host::storage_write("check/from/two/three.txt", "3");
    fine = host::zip_make("check/from", "check/both.zip") && host::zip_open("check/both.zip", "check/to", 1000000, 10) && fine;
    fine = host::storage_read("check/to/one.txt", back) && back == text && fine;
    fine = host::storage_time("check/to/two/three.txt") != 0 && host::storage_remove("check") && fine;
    format(details, "Files: ");
    format_flt(details, host::now_ms() - start, 1);
    format(details, " ms\n");
    back.clear();
    return host::storage_read("assets/docs/version.txt", back) && back.len > 0 && fine;      // what comes with the game
}

// Every way to calculate it must give the same world, so the first 60 ticks take turns; the pictures after them show how fast the best one is.
fn same_world() {
    if frames == 1 { gfx::check_scene_begin(scene); }
    let now = host::now_ms();                  // the frame time of the game stops at 100 ms
    if scene.tick > 62 { pictures.push((now - last) as f32); }
    last = now;
    learn();
    if scene.tick < TICKS {
        scene.way = if scene.tick < 60 { scene.tick as i64 % gfx::check_ways() } else { best_way() };
        if scene.tick < TICKS - 8 { matter(6); } else { gfx::check_scene_tick(scene, true); }        // the last ones: each pass on its own
        if gfx::check_scene_known(scene.tick) != 0 { asked.push(Asked { ticket: gfx::check_scene_ask(scene), tick: scene.tick }); }
    }
    var i = 0;
    while i < asked.len {
        var bytes: u8[>..] = [];
        if gfx::read(asked[i].ticket, bytes, false) {
            let hash = gfx::check_scene_hash(bytes);
            let fine = hash == gfx::check_scene_known(asked[i].tick);
            format(details, "Tick ", asked[i].tick, ": ");
            format_uint(details, hash, 16, 16, '0');
            format(details, if fine { " ok\n" } else { " WRONG\n" });
            if !fine && rows[WORLD].text.len == 0 { format(rows[WORLD].text, "WRONG at tick ", asked[i].tick); }
            remove_at(asked, i);
        } else { i += 1; }
    }
    if scene.tick < TICKS || asked.len > 0 { return; }
    let fine = rows[WORLD].text.len == 0;
    var passes: gfx::PassTime[>..] = [];
    gfx::times(passes);
    if passes.len > 0 {
        format(details, "Milliseconds of the chip in one picture:");
        for p in passes { format(details, " ", p.name, " "); format_flt(details, p.ms, 2); }
        format(details, "\n");
    }
    curve.append(pictures);
    pictures.sort();
    if pictures.len > 0 {
        let half = share(0.5);
        let slowest = share(0.99);
        speed(rows[PICTURES], half, " ms", half <= GOAL_PICTURE * 1.05 && slowest <= GOAL_PICTURE * 1.6, GOAL_PICTURE);
        if rows[PICTURES].state == FINE {
            format(rows[PICTURES].text, ", slowest ");
            format_flt(rows[PICTURES].text, slowest, 1);
        }
        format(details, "Pictures, milliseconds: shortest ");
        format_flt(details, share(0.0), 1);
        format(details, ", half ");
        format_flt(details, share(0.5), 1);
        format(details, ", 99 of 100 ");
        format_flt(details, share(0.99), 1);
        format(details, ", longest ");
        format_flt(details, share(1.0), 1);
        format(details, "\n");
    }
    result(fine);
}
// A number with its verdict: "78.0 ms, should be 3.8" or only the number.
fn speed(r: Row&, value: f32, unit: const u8[:], fine: bool, goal: f32) {
    r.text.clear();
    format_flt(r.text, value, 1);
    format(r.text, unit);
    r.state = if fine { FINE } else { SLOW };
    if !fine { format(r.text, ", should be "); format_flt(r.text, goal, if goal < 10.0 || goal > floor(goal) { 1 } else { 0 }); }
}
fn share(part: f32) -> f32 { return pictures[((pictures.len - 1) * part) as! i64]; }

// Pieces of work as fast as the chip can. True once per second, with the milliseconds that one piece took.
fn measure(name: const u8[:], enough: f32, long: f64 = 1000.0) -> bool, f32 {        // long: milliseconds
    let now = host::now_ms();
    if frames == 3 { begun = now; count = 0; gpu = 0.0; gpu_count = 0; }
    // On a slow chip a second may be too short to hear about its work; then it lasts longer.
    if now - begun < long || count == 0 || (timed && gpu_count == 0 && now - begun < 3000.0) {
        var passes: gfx::PassTime[>..] = [];
        gfx::times(passes);                    // of a picture before this one: right as long as `repeat` stays the same
        timed = timed || passes.len > 0;
        if count > repeat * 4 { for p in passes { if p.name == name { gpu += p.ms; gpu_count += repeat; } } }
        count += repeat;
        return false, 0.0;
    }
    let one = if gpu_count > 0 && gpu > 0.0 { gpu / gpu_count } else { ((now - begun) / count) as f32 };
    repeat = clamp((enough / max(one, 0.01)) as! i32, 1, 64);        // long enough that the chip never waits for the display
    begun = now;
    count = 0;
    gpu = 0.0;
    gpu_count = 0;
    return true, one;
}
// First every way for a second, also the first arrangement of the scene, then the best one until the chip is warm.
fn full_speed() {
    if trials.len == 0 { scene.way = 0; }
    let done, one = measure("matter", 35.0);
    if done && trial <= gfx::check_ways() {
        trials.push(one);
        trial += 1;
        repeat = 1;
        frames = 2;                            // `measure` begins again
        if trial < gfx::check_ways() { scene.way = trial; }
        else if trial == gfx::check_ways() {     // from where the scene is now: the same work for both
            var state: u8[>..] = [];
            gfx::read(gfx::check_scene_ask(scene), state, true);
            gfx::check_old_open(old, state);
        }
        else {
            gfx::check_old_close(old);
            scene.way = 0;
            for w in 0..gfx::check_ways() { if trials[w] < trials[scene.way] { scene.way = w; } }
            for w in 0..gfx::check_ways() { way_ms[w] = trials[w] / 6.0; way_seen[w] = 12; }
            format(details, "Ways to calculate it, milliseconds per tick:");
            for w in 0..gfx::check_ways() { format(details, " ", gfx::CHECK_WAY_NAMES[w], " "); format_flt(details, trials[w], 2); format(details, ","); }
            format(details, " first arrangement ");
            format_flt(details, trials[gfx::check_ways()], 2);
            format(details, "; best: ", gfx::CHECK_WAY_NAMES[scene.way], "\n");
        }
    } else if done { seconds.push(one); }
    // Heat needs time to show. A chip that is far too slow anyway has another problem, so it may stop early.
    let slow = seconds.len >= 4 && seconds[seconds.len - 1] > 40.0;
    if seconds.len < SPEED_SECONDS && !slow {
        gfx::pass("matter");
        if trial == gfx::check_ways() { gfx::check_old_use(old); for i in 0..repeat { gfx::check_old_tick(old); } }
        else { for i in 0..repeat { gfx::check_scene_tick(scene); } }
        rows[SPEED].text.clear();
        if trial <= gfx::check_ways() { format(rows[SPEED].text, "way ", trial + 1, " of ", gfx::check_ways() + 1); }
        else { format(rows[SPEED].text, seconds.len, " of ", SPEED_SECONDS, " s"); }
        return;
    }
    format(details, "Full speed, milliseconds per tick in each second:");
    for s in seconds { format(details, " "); format_flt(details, s, 2); }
    format(details, "\n");
    let warm = seconds[seconds.len - 1];       // what counts is a device that has been playing for a while
    speed(rows[SPEED], warm, " ms", warm <= GOAL_TICK, GOAL_TICK);
    format(details, "25536 particles, 6 steps in each tick. The plan has 3.8 ms for them, of the 16.7 ms of a picture\n");
    seconds.clear();
    start(WORK);
}

// ── The solver of `matter` (WS4), which the game will use ────────────────────────────────
// Its three reference scenes must give the same numbers on every device, and its scene with water, fire and solids at once tells what
// matter costs here. It runs as in the game: some ticks in each picture, and what they found out is fetched a few ticks later.
var stuff = matter::Matter { .. };             // only there while these two tests run
var reference: i32 = 0;                        // the scene that runs now
let REFERENCE_TICKS: i64 = 40;                 // after them everybody has the numbers of matter::check_known
let WORK_FROM: i64 = 8;                        // before that the scene gets ready
let WORK_TICKS: i64 = 72;
var ran: i64 = 0;                              // ticks of this scene
var got: i64 = 0;                              // and those whose results are here
var seen = matter::Work { .. };                // the last of them
var faults: u32 = 0;
var early: u64[2] = [0; 2];                     // the sums after 1 and after 10 ticks: do they differ at once, or only later?
var large = false;                             // the scene at work: first about 3,800 particles, as many as surely fit into 1.5 ms, then the goal of 15,500
var small_ms: f32 = 0.0;
var work_ms: f32[3] = [0.0; 3];                // of the chip, for each part of a tick
let WORK_PARTS: const u8[:][3] = ["matter: ready", "matter: steps", "matter: end"];

fn stuff_there() -> bool {                     // false: its shaders are still being compiled
    matter::create(stuff, 10000);
    let g .= stuff.gpu;
    return gfx::check_ready(g.begin) && gfx::check_ready(g.brick) && gfx::check_ready(g.change) && gfx::check_ready(g.step[1..16]) && gfx::check_ready([g.finish])
        && gfx::check_ready(g.rest) && gfx::check_ready(g.sea) && gfx::check_ready(g.tie) && gfx::check_ready(g.brush) && gfx::check_ready(g.feel);      // also what these tests do not use: compiling it would take time away from them
}
fn stuff_new() {                               // as matter::check_in begins
    matter::solver_empty(stuff);
    stuff.recipes.clear();  stuff.shapes.clear();  stuff.eyes.clear();  stuff.sources.clear();
    stuff.recipes_new = true;  stuff.ground_new = true;
    stuff.finest = 1.0;  stuff.budget = 1.0;  stuff.rules = matter::Rules { .. };  stuff.now = 0;
    ran = 0;
    got = 0;
    faults = 0;
}
fn stuff_ticks(many: i64, hash_at: i64) {
    for i in 0..many { stuff.now = ran;  matter::tick_run(stuff, ran, ran == hash_at || (step == MATTER && (ran == 0 || ran == 9)));  ran += 1; }
}
fn stuff_fetch(must: i64) {                    // in their order; waits only for ticks before `must`
    while got < ran && matter::tick_result(stuff, got, got < must, seen) {
        faults = faults | seen.faults;
        if step == MATTER && got == 0 { early[0] = seen.hash; }
        if step == MATTER && got == 9 { early[1] = seen.hash; }
        got += 1;
    }
}
fn same_matter() {
    if !stuff_there() { rows[MATTER].text = "getting ready"; return; }
    if ran == 0 { stuff_new(); matter::scene_build(stuff, reference); }
    stuff_fetch(ran - 4);                      // never further behind than in the game
    stuff_ticks(min(2, REFERENCE_TICKS - ran), REFERENCE_TICKS - 1);
    rows[MATTER].text.clear();
    format(rows[MATTER].text, reference + 1, " of ", matter::SCENES);
    if got < REFERENCE_TICKS { return; }
    let fine = seen.hash == matter::check_known(reference) && faults == 0;
    format(details, "Matter, ", matter::scene_name(reference), ": ");
    format_uint(details, seen.hash, 16, 16, '0');
    if faults != 0 { format(details, ", faults ", faults); }
    format(details, if fine { " ok\n" } else { " WRONG\n" });
    format(details, "  after 1 tick ");  format_uint(details, early[0], 16, 16, '0');
    format(details, ", after 10 ");       format_uint(details, early[1], 16, 16, '0');
    format(details, ", ", seen.particles, " particles\n");
    if !fine { count += 1; }
    ran = 0;
    reference += 1;
    if reference < matter::SCENES { return; }
    rows[MATTER].text.clear();
    var short: u8[>..] = [];
    let same = matter::chip_told(details, short);                                    // which single operation this chip does differently, in plain words
    if !same { format(rows[MATTER].text, "WRONG: ", short); }                         // 27 letters at most
    else if count > 0 { format(rows[MATTER].text, "WRONG in ", count, " of ", matter::SCENES); }
    result(same && count == 0);
}
fn matter_at_work() {
    if !stuff_there() { return; }
    if ran == 0 { stuff_new(); matter::cost_build(stuff, true, true, true, !large); seconds.clear(); work_ms = [0.0; 3]; begun = 0.0; }
    let many = ran - got;
    stuff_fetch(ran);                          // waits until the chip has done what it was asked for: from here on it is measured
    let now = host::now_ms();
    if got > WORK_FROM {
        var passes: gfx::PassTime[>..] = [];
        gfx::times(passes);
        var sum: f32 = 0.0;
        for p in passes { for name, i in WORK_PARTS { if p.name == name { sum += p.ms;  work_ms[i] += p.ms / (WORK_TICKS - WORK_FROM); } } }
        if sum == 0.0 { sum = (now - begun) as f32; }                            // this chip does not tell its times
        seconds.push(sum / many);
    }
    begun = now;
    if ran < WORK_TICKS {
        stuff_ticks(if ran < WORK_FROM { 2 } else { 8 }, -1);
        rows[WORK].text.clear();
        format(rows[WORK].text, ran, " of ", WORK_TICKS);
        return;
    }
    var mean: f32 = 0.0;
    format(details, "Water, fire and solids at once, ", seen.particles, " particles, milliseconds per tick:");
    for s in seconds { mean += s / seconds.len;  format(details, " "); format_flt(details, s, 2); }
    format(details, "; getting ready ");  format_flt(details, work_ms[0], 2);
    format(details, ", steps ");          format_flt(details, work_ms[1], 2);
    format(details, ", end ");            format_flt(details, work_ms[2], 2);
    format(details, if faults != 0 { "; FAULTS\n" } else { "\n" });
    if !large { small_ms = mean;  large = true;  ran = 0;  got = 0;  return; }
    large = false;
    rows[WORK].text.clear();
    speed(rows[WORK], small_ms, " ms", small_ms <= GOAL_MATTER, GOAL_MATTER);
    matter::solver_close(stuff);
    seconds.clear();
    start(MEMORY);
}

var rates: f32[>..] = [];                      // milliseconds of one run of each kind of work
var tried = false;                             // this kind has run already, so that `repeat` fits
fn memory_speed() {
    if seconds.len < MEMORY_SECONDS {
        if frames == 3 && seconds.len == 0 { gfx::check_memory_open(memory); rates.clear(); tried = false; }
        let done, one = measure("memory", 30.0);
        if done { seconds.push(one); }
        gfx::pass("memory");
        gfx::check_memory_run(memory, repeat);
        if seconds.len == MEMORY_SECONDS { repeat = 1; frames = 2; }                    // `measure` begins again
        return;
    }
    let done, one = measure("rate", 25.0, if tried { 700.0 } else { 200.0 });
    if done && tried { rates.push(one); repeat = 1; }
    if done { tried = !tried; frames = 2; }
    if rates.len < gfx::CHECK_RATES { gfx::pass("rate"); gfx::check_rate_run(memory, rates.len, repeat); return; }
    gfx::check_memory_close(memory);
    let speed_now = (gfx::CHECK_MEMORY * 32.0 / 1000000.0) as f32 / max(seconds[seconds.len - 1], 0.001);
    speed(rows[MEMORY], speed_now, " GB a second", speed_now >= GOAL_MEMORY, GOAL_MEMORY);
    format(details, "What the chip can do in a second, in billions:");
    let names: const u8[:][5] = [" exact products and sums ", ", the same without exactness ", ", sums in shared memory ", ", reading 16 bytes here and there ", ", one place after the other "];
    for i in 0..gfx::CHECK_RATES { format(details, names[i]); format_flt(details, gfx::CHECK_RATE_STEPS[i] / max(rates[i], 0.0001), 2); }          // millions in a millisecond
    format(details, "\n");
    finish();
}
fn finish() {
    step = DONE;
    ended = true;
    finished = true;
    var text: u8[>..] = [];
    report(text);
    host::storage_write("check.txt", text);
    host::log(1, text);                        // for whoever watches a phone through a cable
    host::log(1, "the check is done: check.txt");
}

fn report(out: u8[>..]&) {
    format(out, "Agon ");
    core::version(out);
    format(out, ", ");
    host::date(host::clock(), out);
    format(out, "\n");
    host::device_name(out);
    format(out, "\n", gfx::device_info().name, ", ");
    gfx::driver(out);
    format(out, "\nMemory of the chip ", gfx::device_info().memory / 1048576, " MB, exact: ", if gfx::is_exact() { "yes" } else { "NO, plays alone" }, "\nScreen ");
    let w, h = host::pixel_size();
    format(out, w, " x ", h, " pixels, ");
    format_flt(out, host::scale(), 2);
    format(out, " per point, ");
    format_flt(out, host::display_hz(), 0);
    format(out, " Hz, ");
    format_flt(out, host::refresh_hz(), 0);
    format(out, " pictures a second\n\n");
    for r in rows { format(out, r.name, ": ", r.text, "\n"); }
    format(out, "\n", details);
    if pages.len > 0 { format(out, "The pages before this check: ", pages, "\n"); }
    format(out, "Sound: ");
    audio::about(out);
    format(out, "\n");
}

// ── The page ────────────────────────────────────────────────────────────────────────────

let WHITE: u32 = 0xfff4f1ee;   let GREY: u32 = 0xffb0a69c;   let GREEN: u32 = 0xff8fdc7a;   let RED: u32 = 0xff5a5cff;
let ORANGE: u32 = 0xff4a9cff;  let BLUE: u32 = 0xffe58a2e;   let DARK: u32 = 0xc8140f0b;    // alpha, blue, green, red
let INSET: f32 = 12.0;                         // of the text in the panel
let CHART: f32 = 44.0;                         // height of the bars

fn letters() -> f32 { return if host::scale() < 2.0 { 9.0 } else { 8.0 }; }     // height of the capitals: a coarse display needs larger ones

fn frame(dt: f32) {                            // one step of the tests and the picture; between frame_begin and frame_end
    age += dt;
    gfx::check_scene_use(scene);
    let live = step == IDLE || step == DONE;
    if live { play(dt); } else { work(); }

    let all = host::screen();
    let edges = host::safe_insets();           // left, top, right, bottom
    let left = max(edges.x, 20.0);
    let right = all.w - max(edges.z, 20.0);
    let top = max(edges.y + 8.0, 20.0);
    let bottom = all.h - max(edges.w + 4.0, 20.0);
    let wide = all.w > all.h;
    let end = if wide { min(right, left + 42.0 * letters()) } else { right };   // where the column with the text ends
    marks.clear();
    buttons.clear();

    // From below: buttons, then the rows, then the scene has the rest.
    let phone = !host::is_pc();
    var y = bottom - 50.0;
    if step == DONE {
        let half = (end - left - 12.0) / 2.0;
        button(core::Rect { x: left, y: y, w: half, h: 50.0 }, SHARE, if phone { "Share" } else { "Show the file" }, true);
        button(core::Rect { x: left + half + 12.0, y: y, w: half, h: 50.0 }, START, "Again", false);
    } else if step == IDLE {
        button(core::Rect { x: left, y: y, w: end - left, h: 50.0 }, START, if phone { "Check this phone" } else { "Check this computer" }, true);
        centred(left, end, y - 14.0 - letters(), letters(), GREY, "One minute. Nothing leaves this device.");
        y -= 22.0 + letters();
    } else { button(core::Rect { x: left, y: y, w: end - left, h: 50.0 }, STOP, "Stop", false); }
    if step != IDLE {                          // one line more than rows: what it all means
        let space = (y - top - 43.0 - 30.0) / (rows.len + 1);
        let line = clamp(space, 13.0, if wide { 23.0 } else { 25.0 });
        let tall = line * (rows.len + 1) + 14.0;
        y -= tall + 12.0;
        gfx::check_box(marks, left, y, end - left, tall, 12.0, DARK);
        verdict(left + INSET, y + 7.0 + line * 0.5 - letters() * 0.5);
        for i in 0..rows.len { row(rows[i], left + INSET, end - INSET, y + 7.0 + line * (i + 1.5) - letters() * 0.5); }
        y -= 12.0;
    }
    heading(left, end, top);
    gfx::check_text(marks, right - 14.0, top + 4.0, 12.0, if pressed == CROSS { WHITE } else { GREY }, "x");
    buttons.push(Button { place: core::Rect { x: right - 36.0, y: top - 16.0, w: 52.0, h: 52.0 }, what: CROSS });
    if curve.len > 0 { chart(if wide { end + 24.0 } else { left }, right, if wide { bottom } else { y }); }
    if wide || curve.len > 0 { y -= CHART + 24.0 + letters(); }                  // in a wide window the scene never jumps

    // The scene stands in the space that is left, as large as it fits.
    let from = if wide { float2 { end, 0.0 } } else { float2 { 0.0, top + 50.0 } };
    let space = if wide { float2 { all.w - end, bottom - CHART - 24.0 } } else { float2 { all.w, max(y - top - 50.0, 40.0) } };
    let point = min(space.x / 39.0, space.y / 27.0);                            // of a cell
    let middle = float2 { (from.x + space.x * 0.5) / all.w, (from.y + space.y * 0.5) / all.h };
    gfx::pass("picture");
    gfx::check_view(screen, scene, middle, 0.75 + 0.35 * sin(age * 0.15), min(all.w, all.h) / max(point, 0.1));
    gfx::check_show(screen, marks);
}

fn heading(left: f32, end: f32, top: f32) {
    var version: u8[>..] = [];
    core::version(version);
    let x = gfx::check_text(marks, left, top, 22.0, WHITE, "Agon", true);
    gfx::check_text(marks, x + 8.0, top + 22.0 - letters(), letters(), GREY, version);
    var name: u8[..64] = "";                   // cut where the line ends
    for c in gfx::device_info().name { if gfx::check_width(letters(), name) < end - left - 12.0 { name.push(c); } }
    gfx::check_text(marks, left, top + 36.0, letters(), GREY, name);
}
fn verdict(x: f32, y: f32) {
    var wrong = false;
    var slow = false;
    for i in 0..rows.len { wrong = wrong || rows[i].state == WRONG; slow = slow || (i != EXACT && rows[i].state == SLOW); }
    let alone = !gfx::is_exact();              // of this device the others do not know whether its world stays the same as theirs
    let colour = if wrong { RED } else if step != DONE { WHITE } else if slow || alone { ORANGE } else { GREEN };
    let text = if wrong { "Something is wrong. Please send this." } else if step != DONE { "Checking ..." }
        else if slow { if alone { "Plays alone, and is not fast enough." } else { "All right, but not fast enough." } }
        else if alone { "Fast enough, but it plays alone." } else { "All right, and fast enough." };
    gfx::check_text(marks, x, y, letters(), colour, text, true);
}
fn centred(left: f32, end: f32, y: f32, height: f32, colour: u32, text: const u8[:], bold: bool = false) {
    gfx::check_text(marks, (left + end - gfx::check_width(height, text)) / 2.0, y, height, colour, text, bold);
}
fn button(place: core::Rect, what: u8, text: const u8[:], strong: bool) {
    let down = pressed == what;
    gfx::check_box(marks, place.x, place.y, place.w, place.h, 14.0, if down { 0xffb06a1c } else if strong { BLUE } else { 0xe03a312a });
    centred(place.x, place.x + place.w, place.y + 20.0, 10.0, WHITE, text, strong);
    buttons.push(Button { place: place, what: what });
}
fn row(r: Row, left: f32, end: f32, y: f32) {
    let colour = if r.state == FINE { GREEN } else if r.state == WRONG { RED } else if r.state == SLOW { ORANGE } else if r.state == RUNS { WHITE } else { GREY };
    let name = gfx::check_text(marks, left, y, letters(), if r.state == WAITS { GREY } else { WHITE }, r.name);
    let text = if r.state == RUNS && r.text.len == 0 { "..." } else { r.text[..] };
    var height = letters();                    // smaller where the line is short
    while height > 5.0 && end - gfx::check_width(height, text) < name + 6.0 { height -= 0.5; }
    gfx::check_text(marks, end - gfx::check_width(height, text), y + (letters() - height) * 0.5, height, colour, text);
}
// How long each picture took while the world test ran, one bar for each. The line is the goal, 60 pictures per second.
fn chart(left: f32, right: f32, bottom: f32) {
    var goal: u8[..16] = "";
    format_flt(goal, GOAL_PICTURE, 1);
    format(goal, " ms");
    let end = right - gfx::check_width(letters(), goal) - 8.0;
    var most = GOAL_PICTURE * 1.5;
    for ms in curve { most = max(most, ms); }
    most = min(most, max(share(0.95) * 1.5, GOAL_PICTURE * 3.0));                // a single long one is cut, else nobody sees the others
    let title = "Time for each picture";
    if gfx::check_width(letters(), title) <= right - left { gfx::check_text(marks, left, bottom - CHART - 12.0 - letters(), letters(), GREY, title); }
    let width = (end - left) / curve.len;
    for i in 0..curve.len {
        let h = clamp(curve[i] / most, 0.02, 1.0) * CHART;
        gfx::check_box(marks, left + width * i, bottom - h, max(width - 0.5, 0.5), h, 0.0, if curve[i] > GOAL_PICTURE * 1.6 { ORANGE } else { 0xffa8c890 });
    }
    let line = bottom - GOAL_PICTURE / most * CHART;
    gfx::check_box(marks, left, line - 0.5, end - left + 4.0, 1.0, 0.0, 0xc0ffffff);
    gfx::check_text(marks, end + 8.0, min(line - letters() * 0.5, bottom - letters()), letters(), WHITE, goal);
}
