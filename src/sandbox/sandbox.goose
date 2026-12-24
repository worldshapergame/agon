// src/sandbox/sandbox.goose (sandbox): the matter sandbox: a tray with real matter, a finger, and as little else as possible. src/main/sandbox.goose is the program around it.
// Plan and measurements: docs/plans/matter-sandbox.md. The matter itself is src/matter, unchanged: this package only says what lies in the tray, what the finger does, and how it looks.
import std;
import vec;
import binary;
import core;
import host;
import gfx;
import gfx.check;
import data;
import world;
import solid;
import matter;
import .scene;
import .record;
import .picture;
import .panel;
import .touch;
namespace sandbox;

let MOST_MATTER: i64 = 26000;                  // particles; more only if somebody changes this number: then a tick takes too long on every phone
let ALWAYS: i64 = 8000;                        // so many may always be painted, however slow the phone is
let TICKS: f64 = 60.0;                         // in a second: as fast as nature
let SLOWEST: f64 = 12.0;
let AGAIN: f64 = 120.0;                        // ticks: the end of the recorded beginning that is shown again and again when a driver takes longer than that
let TAP: i64 = 6;                              // a tap works for so many ticks, even if the finger was gone before the first of them
let NOTE = "cache/sandbox.txt";                // how much of the scene this phone can move smoothly: 0, 1 or 2

var table = data::Store { .. };   var land = world::World { .. } /* there is none: the tray is all the ground */;   var stuff = matter::Matter { .. };   var acts = matter::Acts { .. };
var pic = Picture { .. };         var rec = Record { .. };
root struct Sandbox {
    eye: Eye = Eye { .. }, sees: Sight = Sight { .. },
    began: f64 = 0.0, awake: bool = false /* the solver is there */, lives: bool = false, small: i64 = 0, tick: i64 = 0, renewals: u32 = 0,
    shows: f64 = 0.0 /* the recorded beginning: how many ticks of it were shown */, hands_at: f64 = 0.0 /* when the solver takes over */, first: bool = true, hints: bool = true, settled: bool = false,
    // time
    due: f64 = 0.0, rate: f64 = TICKS, ran: i64 = 0, paused: bool = false, one: bool = false, floats: bool = false,
    last_ms: f64 = 0.0, frame_ms: f64 = 16.7, late_for: f64 = 0.0, good_for: f64 = 0.0, wait: f64 = 1.0, raised: f64 = 100.0 /* s since time was last made faster */, since: f64 = 0.0 /* s since the scene began */, plain: bool = false /* pictures were late: the blobs are drawn in a cheaper way */, away: bool = false, frames: i64 = 0,
    // how many places of the solver's list have to be looked at
    poured: i64[8] = [0; 8], poured_at: i64[8] = [0; 8] /* in which tick */, tops: Asked[>..] = [], top_ticks: i64[>..] = [], top: i64 = 0, top_tick: i64 = -1,
    // fingers and buttons
    fingers: Finger[>..] = [], asked: Asked[>..] = [], found: Found = Found { .. }, answers: i64 = 0, work: Work = Work { .. }, worker: i32 = -1,
    panel: Panel = Panel { .. }, buttons: Button[>..] = [], chips: Chip[>..] = [], swatches: u32[>..] = [], paint: i64 = 0, tool: Act = Act.None, size: i64 = 1, down: Act = Act.None, full: f64 = 0.0,
    picked: gfx::Handle = gfx::Handle { .. }, pick: gfx::Handle[2] = [gfx::Handle { .. }; 2],
    said: f64 = 0.0, line: u8[..96] = "",
}

fn open(s: Sandbox&) -> bool {
    s.began = host::now_ms();
    s.renewals = gfx::renewals();
    picture_open(pic);
    let base = data::Source { id: "agon.base", version: "", dir: "assets/base" };
    if !data::open(table, [base], "") { host::log(3, "sandbox: the materials cannot be read");  return false; }
    matter::reload(stuff, table);
    dress(s);
    var note: u8[>..] = [];
    if host::storage_read(NOTE, note) && note.len > 0 && note[0] >= '0' && note[0] <= '2' { s.small = note[0] - '0'; }
    record_open(rec);
    say(s, "open");
    return true;
}
// Everything of the solver. Only after the first pictures were handed over: from here on the driver is busy with shaders, and some drivers let everybody else wait for that
fn wake(s: Sandbox&) {
    stuff.lean = true;  stuff.listens = false;  stuff.tells = false;
    matter::create(stuff, 0);
    s.pick[0] = gfx::compute("sandbox/pick.comp STAGE=0", 48);  s.pick[1] = gfx::compute("sandbox/pick.comp STAGE=1", 48);
    s.picked = gfx::buffer(48);
    begin(s);
    s.awake = true;
}
fn say(s: const Sandbox&, what: const u8[:]) { var t: u8[>..] = "sandbox: ";  format(t, what, ", ", round(host::now_ms() - s.began), " ms");  host::log(1, t); }
fn dress(s: Sandbox&) {
    picture_dress(pic, stuff);
    s.swatches.clear();
    for &p in PAINTS {
        let r = matter::recipe(stuff, recipe_of(stuff, p.recipe));
        var c = colour_of(r.color);
        if p.name == "Water" { c = 0xffc9803a; }  if p.name == "Rubber" { c = 0xff5a3ce0; }  if p.way == Way.Fire || p.name == "Lava" { c = 0xff2a7bff; }  if p.name == "Ember" { c = 0xff2b45c8; }  if p.name == "Smoke" { c = 0xff6e6a66; }
        s.swatches.push(c);
    }
}
fn close(s: Sandbox&) { host::storage_write(NOTE, [s.small as! u8 + '0']); }

// The tray as it is at the beginning. empty: without anything in it.
fn begin(s: Sandbox&, empty: bool = false) {
    let m .= stuff;
    matter::solver_empty(m);
    m.now = 0;  m.begun = false;  m.pieces = 0;  m.strokes.clear();  m.hands.clear();  m.budget = 1.0;
    m.recipes_new = true;  m.areas_new = true;  m.ground_new = true;
    scene_tray(m);
    if !empty { scene_fill(m, s.small); }
    s.tick = 0;  s.due = 1.0 /* the first tick comes with the same picture: before it there is nothing to see */;  s.since = 0.0;  s.top = 0;  s.top_tick = -1;  s.tops.clear();  s.top_ticks.clear();  s.poured = [0; 8];  s.poured_at = [0; 8];
    s.poured[7] = m.births.len / matter::WORDS;    // until the solver itself says how many there are, four ticks later
    s.work = Work { .. };  s.asked.clear();  s.plain = false;
    if s.floats { float(s); }
}
fn float(s: Sandbox&) { var r = stuff.rules;  r.gravity = if s.floats { 0.0 } else { 9.81 };  matter::set_rules(stuff, r); }

// ── A picture ──────────────────────────────────────────────────────────────────────

fn frame_begin(s: Sandbox&) {
    if gfx::renewals() != s.renewals {         // the driver gave up and was opened again: everything on the chip is gone, so the scene begins again
        s.renewals = gfx::renewals();
        host::log(2, "sandbox: the graphics driver gave up; the scene begins again");
        gfx::write_buffer(pic.looks, 0, [0]);
        dress(s);
        if s.awake { begin(s); }
    }
    let now = host::now_ms();
    let ms = clamp(now - s.last_ms, 1.0, 200.0);
    s.last_ms = now;  s.frames += 1;  s.ran = 0;
    if !s.awake {
        if s.frames < 3 { return; }
        say(s, "the first pictures are on their way");
        wake(s);
    }
    if s.away { return; }
    pace(s, ms);
    if !s.lives { rises(s, ms); }
    else if !s.paused {
        let even = s.rate > 59.0 && abs(s.frame_ms - 1000.0 / 60.0) < 1.0 && ms < 25.0;                      // a display with 60 pictures in a second: each one gets its tick, whatever the clock says about single pictures
        s.due = min(s.due + (if even { 1.0 } else { ms / 1000.0 * s.rate }), 2.0);
        if !s.settled && all_made() { s.settled = true;  s.since = 0.0;  quiet(s); }
        if s.settled { s.since += ms / 1000.0; }
    } else if s.worker >= 0 { if s.work.known { s.due = min(s.due + ms / 1000.0 * SLOWEST, 1.0); } }         // while time stands still, it runs slowly for as long as a finger works: else nothing would happen under it
    else { s.due = 0.0; }                      // and stops with the finger, also when the chip was late with the last tick
}
// The first pictures: the recorded beginning, until the solver's shaders are made.
fn rises(s: Sandbox&, ms: f64) {
    let made, many = matter::solver_made(stuff);
    let ready = made == many;
    if s.shows > 0.0 || host::now_ms() - s.began > 700.0 { if rec.pictures > 0 { s.shows += ms * 0.06; } }       // with stored shaders everything is there before this
    if !ready { return; }
    if s.shows == 0.0 || s.small > 0 { lives(s, "live from its first tick");  return; }                          // it shows the whole scene: who has less of it begins anew
    // From the next state that was kept
    if s.hands_at == 0.0 {
        let long = record_length(rec);
        s.hands_at = if s.shows <= long { ceil(s.shows / rec.apart) * rec.apart } else { long + ceil((s.shows - long) / AGAIN) * AGAIN };
    }
    if s.shows < s.hands_at { return; }
    let state = clamp((s.hands_at / rec.apart) as! i64, 1, rec.states) - 1;
    stuff.births.clear();
    record_give(rec, stuff, state);
    stuff.pieces = 6;                            // the solids of scene_fill have the numbers 2 to 6
    s.poured[7] = stuff.births.len / matter::WORDS;
    lives(s, "live after the recorded beginning");
}
// Which moment of the recording is shown. A driver that needs longer than it lasts: its last two seconds again and again, with the fire and the water in motion
fn moment(shows: f64, long: f64) -> f64 { return if shows <= long { shows } else { long - AGAIN + (shows - long) % AGAIN }; }
fn lives(s: Sandbox&, how: const u8[:]) { s.lives = true;  s.due = 1.0;  record_close(rec);  say(s, how); }

// Pictures come first. When they are late, time runs slower: fewer ticks in a second, and the motion between two ticks is drawn on. When all is well for a moment it runs faster again;
// when that was too much, the next try comes later.
fn pace(s: Sandbox&, ms: f64) {
    s.frame_ms += (ms - s.frame_ms) * 0.06;
    if !s.lives || s.paused { s.late_for = 0.0;  s.good_for = 0.0;  return; }
    let t = ms / 1000.0;
    let wants = 1000.0 / clamp(host::refresh_hz() as f64, 30.0, 60.0);        // 60 pictures in a second are enough: a display that shows 90 or 120 is no reason to slow time down
    s.raised += t;
    let least = wants * (if s.rate > 0.55 * TICKS { 1.18 } else { 1.6 });                                    // 50 pictures in a second, or, before time gets slower than half as fast as nature, 38
    if s.frame_ms > least { s.late_for += t;  s.good_for = 0.0; } else { s.late_for = 0.0;  if s.frame_ms < wants * 1.08 { s.good_for += t; } }
    if s.late_for > 0.35 && (!s.plain || s.rate > SLOWEST) {
        if s.plain { s.rate = max(SLOWEST, s.rate * 0.82); }                                                // first the blobs lose their soft edges; only when that is not enough, time runs slower
        s.plain = true;  s.late_for = 0.0;
        if s.raised < 4.0 { s.wait = min(s.wait * 2.0, 30.0); }
        s.raised = 100.0;
    }
    if s.good_for > s.wait && s.rate < TICKS { s.rate = min(TICKS, s.rate * 1.25);  s.good_for = 0.0;  s.raised = 0.0; }
    else if s.good_for > 3.0 * s.wait && s.plain { s.plain = false;  s.good_for = 0.0;  s.raised = 0.0; }
    // The scene as it begins is too much for this phone: next time there is less of it
    if s.since > 9.0 && s.since < 11.0 && s.first && s.small < 2 && s.rate < 0.7 * TICKS && !host::is_pc() { s.small += 1;  s.first = false;  host::storage_write(NOTE, [s.small as! u8 + '0']);  say(s, "the scene is made smaller from the next beginning on"); }
}
// From now on the driver makes no more shaders, which takes time from everything: what was learned about this phone before that is forgotten.
fn quiet(s: Sandbox&) { s.rate = TICKS;  s.plain = false;  s.frame_ms = 16.7;  s.late_for = 0.0;  s.good_for = 0.0;  s.wait = 1.0;  s.raised = 100.0; }

// All shaders of the solver are made, also those that a scene needs only later. Before that the driver takes time from everything, and nothing should be measured.
fn all_made() -> bool { let made, many = matter::solver_made(stuff, true);  return made == many; }
fn count(s: const Sandbox&) -> i64 {           // about so many particles: those of the last tick that is known, and what came since
    var n: i64 = stuff.last.particles;
    for i in 0..8 { if s.poured_at[i] > stuff.last.tick { n += s.poured[i]; } }
    return n;
}

// ── A tick ────────────────────────────────────────────────────────────────────────

fn tick_open(s: Sandbox&) -> bool {
    if !s.lives || s.away || s.ran > 0 || (s.due < 1.0 && !(s.paused && s.one)) { return false; }
    var late = matter::Late { .. };
    return matter::late(stuff, s.tick, late);    // false: the chip is not done with an earlier one; the picture does not wait for it
}
fn tick_run(s: Sandbox&) {
    let n = count(s);
    let room = n < ALWAYS || (n < MOST_MATTER && s.rate > 20.0);
    if s.worker >= 0 && work_tick(stuff, s.work, s.tool, s.paint, s.size, room, acts) { s.full = 1.5; }
    matter::step(stuff, land, s.tick, acts, [], 0);
    var guess: i64 = 0;
    for &b in acts.brushes { if b.kind == matter::BrushKind.Pour { let r = b.radius / 65536.0;  guess += (33.6 * r * r * r * (b.amount / 65536.0)) as! i64 + 8; } }
    s.poured[s.tick % 8] = guess;  s.poured_at[s.tick % 8] = s.tick;
    acts.brushes.clear();  acts.joints.clear();
    s.tops.push(Asked { ticket: gfx::read_later(stuff.gpu.work, (matter::W_SLEEP as u64 + 1) * 4, 4) });  s.top_ticks.push(s.tick);
    s.tick += 1;  s.ran += 1;
    s.due = max(0.0, s.due - 1.0);  s.one = false;
    if s.worker >= 0 {                         // a finger that is gone already: a short tap still does something
        for i in 0..s.fingers.len {
            let f = s.fingers[i];
            if f.id == s.worker && f.gone && (s.work.ticks >= TAP || s.tool == Act.Grab) { s.fingers.remove_at(i);  let_work_go(s);  break; }
        }
    }
}

// ── Drawing ──────────────────────────────────────────────────────────────────────

fn bounds(s: Sandbox&) -> u32, u32 {           // so many places of the list and behind it can hold something. Too many costs little, too few would hide matter
    var bytes: u8[>..] = [];
    while s.tops.len > 0 {
        bytes.clear();
        if !gfx::read(s.tops[0].ticket, bytes, false) { if s.tick - s.top_ticks[0] > 30 { s.tops.remove_at(0);  s.top_ticks.remove_at(0);  continue; }  break; }
        s.top = record_word(bytes, 0);  s.top_tick = s.top_ticks[0];
        s.tops.remove_at(0);  s.top_ticks.remove_at(0);
    }
    var awake: i64 = stuff.last.slots as i64 + 1024;
    for x in s.poured { awake += x; }
    if s.top > 0 { awake += stuff.last.asleep; }                                                                 // all of them may wake at once
    var beds = s.top;
    for t in s.top_tick + 1..s.tick { if t % matter::BED_TIME == matter::BED_TIME - 1 { beds = s.top + stuff.last.slots;  break; } }
    return min(awake, matter::MOST) as! u32, min(beds, matter::MOST) as! u32;
}
fn draw(s: Sandbox&) {
    let awake, beds = bounds(s);
    gfx::put(AT_LOOKS, pic.looks);
    gfx::put(AT_PICKED, if s.awake { s.picked } else { pic.looks });
    if s.awake { matter::solver_use(stuff); } else { gfx::put(gfx::AT_MATTER, pic.looks);  gfx::put(gfx::AT_MATTER + 7, pic.looks); }
    gfx::put(AT_RECORD, if rec.pictures > 0 { rec.buffer } else { pic.looks });                                // every number that a shader names must hold something
    if stuff.gpu.rules.index == 0 { gfx::put(gfx::AT_MATTER + 8, pic.looks); }                                 // the solver makes it with its first tick
    if s.lives { ask(s, awake + beds); }
    gfx::put(AT_GRID, pic.grid);  gfx::put(AT_FIELD, pic.field);
    let sees = s.sees;
    if s.lives {
        var g = grain_of(sees, TRAY);
        if s.plain { g.soft = 2; }
        let steps = if s.paused || s.rate > 58.0 { 0.0 } else { min(s.due, 1.0) * matter::STEPS };
        g.eye[3] = steps as f32;
        field_make(pic, sees, TRAY, steps, awake + beds);
        gfx::screen_begin();
        blobs(g, awake, beds);
        tray_draw(pic, sees);
        g.soft |= 1;
        blobs(g, awake, beds);
    } else if rec.pictures > 0 {
        let first, many = record_picture(rec, clamp((moment(s.shows, record_length(rec)) / rec.every) as! i64, 0, rec.pictures - 1));
        var g = grain_of(sees, RECORD_BASE);
        g.kind = RECORDED;  g.first = first as! i32;
        field_make(pic, sees, RECORD_BASE, 0.0, many, g.first);
        gfx::screen_begin();
        blobs(g, many);
        tray_draw(pic, sees);
        g.soft |= 1;
        blobs(g, many);
    } else {
        gfx::screen_begin();
        tray_draw(pic, sees);
    }
    marks(s);
}
fn blobs(g: const Grain&, many: u32, beds: u32 = 0) {
    let with = if (g.soft & 1) == 1 { pic.soft } else { pic.grain };
    gfx::draw(with, gfx::flat(g), 6, many);
    if beds > 0 { var b = g;  b.kind = ASLEEP;  gfx::draw(with, gfx::flat(b), 6, beds); }
}
fn marks(s: Sandbox&) {
    pic.marks.clear();
    let now = Shown { paint: s.paint, tool: s.tool, paused: s.paused, floats: s.floats, size: s.size, down: s.down };
    panel_draw(s.panel, s.buttons, s.chips, s.swatches, now, pic.marks);
    let all = host::screen();
    let y = s.panel.top + 10.0;
    if !s.lives {                              // only at the first start
        let made, many = matter::solver_made(stuff);
        let w: f32 = min(all.w * 0.5, 220.0);
        if s.shows > 0.0 {
            gfx::check_box(pic.marks, (all.w - w) * 0.5, y + 8.0, w, 6.0, 3.0, 0x50ffffff);
            gfx::check_box(pic.marks, (all.w - w) * 0.5, y + 8.0, max(6.0, w * made / many), 6.0, 3.0, LIGHT);
        }
    } else {
        if host::now_ms() - s.said > 500.0 {
            s.said = host::now_ms();  s.line = "";
            format(s.line, round(1000.0 / s.frame_ms) as! i64, " fps   ", count(s), " particles");
            if s.rate < 58.0 { format(s.line, "   time x", round(s.rate / 6.0) / 10.0); }
        }
        gfx::check_text(pic.marks, s.buttons[0].at.x + 4.0, y, 8.0, 0xb0ffffff, s.line);
        if s.full > 0.0 { s.full -= s.frame_ms / 1000.0;  gfx::check_text(pic.marks, s.buttons[0].at.x + 4.0, y + 20.0, 11.0, LIGHT, "Full. Erase some.", true); }
    }
    if s.lives && s.hints {                    // until the first finger does something
        let one = "Drag on the tray to pour";  let two = "Drag beside it to turn, pinch to zoom";
        gfx::check_text(pic.marks, (all.w - gfx::check_width(11.0, one)) * 0.5, s.panel.bottom - 46.0, 11.0, LIGHT, one, true);
        gfx::check_text(pic.marks, (all.w - gfx::check_width(11.0, two)) * 0.5, s.panel.bottom - 26.0, 11.0, DIM, two);
    }
    gfx::check_letters_draw(pic.letters, pic.marks, [gfx::CheckPart { count: pic.marks.len as! u32 }]);
}

// ── Fingers ──────────────────────────────────────────────────────────────────────

struct PickPush { from: f32[4] = [0.0; 4], along: f32[4] = [0.0; 4], top: i32 = 0, slow: f32 = 0.0, spare: i32[2] = [0; 2] }
// Asks the chip what lies under the finger that works, or that may begin to work.
fn ask(s: Sandbox&, places: u32) {
    for &f in s.fingers {
        if (f.role != Role.Asks && f.role != Role.Works) || s.asked.len > 5 { continue; }
        let r = ray_at(s.sees, f.x, f.y);
        var push = PickPush { top: matter::W_SLEEP + 1, slow: if s.tool == Act.None && f.role == Role.Works { 0.045 } else { 1.0 } };       // who pours does not want to pour onto what still falls
        for a in 0..3 { push.from[a] = (r.from[a] + TRAY[a]) as f32;  push.along[a] = r.along[a] as f32; }
        push.along[3] = 0.42;
        let empty: u32[12] = [0xffffffff, 0, 0, 0,  0, 0, 0, 0,  0, 0, 0, 0];
        gfx::write_buffer(s.picked, 0, bytes_of(empty));
        gfx::pass("finger");
        gfx::barrier();
        gfx::run(s.pick[0], gfx::flat(push), (places + 63) / 64);
        gfx::barrier();
        gfx::run(s.pick[1], gfx::flat(push), 1);
        gfx::barrier();
        s.asked.push(Asked { ticket: gfx::read_later(s.picked, 0, 48), ray: r, id: f.id, gone: f.gone });
        return;
    }
}
fn real_word(bytes: const u8[:], i: i64) -> f64 { return binary::f32_of_bits(record_word(bytes, i)); }
fn answers(s: Sandbox&) {
    var bytes: u8[>..] = [];
    while s.asked.len > 0 {
        bytes.clear();
        if !gfx::read(s.asked[0].ticket, bytes, false) { break; }
        let a = s.asked[0];
        s.asked.remove_at(0);
        var f = Found { .. };  var forget: i32 = -1;
        if record_word(bytes, 0) != 0xffffffff {
            f = Found { there: true, far: real_word(bytes, 11), recipe: record_word(bytes, 4) as! i32, piece: record_word(bytes, 5) as! i32, kelvin: record_word(bytes, 6) / 256.0 };
            for i in 0..3 { f.at[i] = real_word(bytes, 8 + i) - TRAY[i]; }
        }
        for &g in s.fingers {
            if g.id != a.id { continue; }
            let floor, hits = floor_at(a.ray);
            if g.role == Role.Asks { if f.there || hits { g.role = Role.Works;  s.worker = g.id;  s.work = Work { .. }; } else { g.role = Role.Turns;  g.gone = false;  if a.gone { forget = g.id; }  continue; } }
            if g.role != Role.Works { continue; }
            if s.tool == Act.Grab {
                if s.work.known { continue; }                                // it keeps what it took
                s.work.known = true;  s.work.piece = if f.there { f.piece } else { 0 };
                s.work.far = if f.there { f.far } else { apart(floor, a.ray.from) };
                s.work.at = on(a.ray, s.work.far);
                if s.work.piece > matter::GRAINS { host::haptic(0.4, 12.0); }
                continue;
            }
            // Outside of the tray a stroke goes on at the edge
            // Lumps stay at the height of the first one: else a finger that stands still would pile them up under itself
            let piles = s.tool == Act.None && s.work.lumps > 0 && PAINTS[s.paint].way == Way.Lump && a.ray.along[1] < -0.02;
            s.work.at = if piles { on(a.ray, (s.work.lump[1] - a.ray.from[1]) / a.ray.along[1]) } else if f.there { f.at } else { floor };
            s.work.known = true;
        }
        if forget >= 0 { for i in 0..s.fingers.len { if s.fingers[i].id == forget { s.fingers.remove_at(i);  break; } } }
    }
}
fn scene_fingers(s: const Sandbox&) -> i64 { var n = 0;  for &f in s.fingers { if f.role == Role.Asks || f.role == Role.Works || f.role == Role.Turns || f.role == Role.Pinches { n += 1; } }  return n; }
fn let_work_go(s: Sandbox&) { s.worker = -1;  s.work = Work { .. }; }
fn input(s: Sandbox&, events: const host::Event[:]) -> bool {      // false: the app is to be left
    panel_place(s.panel, s.buttons, s.chips);
    let all = host::screen();
    s.eye.middle = ((s.panel.top + s.panel.bottom) / max(all.h, 1.0) - 1.0);
    s.sees = sight(s.eye);
    for &e in events { match e {
        PointerDown d => { finger_down(s, d.p); },
        PointerMove v => { finger_move(s, v.p); },
        PointerUp u => { finger_up(s, u.p.id, u.cancelled); },
        Mouse o => { if o.wheel != 0.0 { s.eye.far = clamp(s.eye.far * (if o.wheel > 0.0 { 0.92 } else { 1.087 }), 24.0, 150.0); } },
        Back => { host::leave(); },
        Focus f => { s.away = !f.focused;  if s.away { s.fingers.clear();  let_work_go(s); }  s.last_ms = host::now_ms();  s.frame_ms = 16.7; },
        _ => {},
    } }
    s.sees = sight(s.eye);
    answers(s);
    if s.worker >= 0 && s.tool == Act.Grab && s.work.known {           // what is held follows the finger at once
        for &f in s.fingers { if f.id == s.worker { s.work.at = inside_tray(on(ray_at(s.sees, f.x, f.y), s.work.far)); } }
    }
    var held = false;
    for &f in s.fingers { held = held || f.role == Role.Strip; }
    if !held && abs(s.panel.runs) > 0.3 { s.panel.scroll += s.panel.runs;  s.panel.runs *= 0.94; }
    return true;
}
fn finger_down(s: Sandbox&, p: host::Pointer) {
    for i in 0..s.fingers.len { if s.fingers[i].id == p.id || s.fingers[i].gone { if s.fingers[i].id == s.worker { let_work_go(s); }  s.fingers.remove_at(i);  break; } }
    var f = Finger { id: p.id, x: p.x, y: p.y, from_x: p.x, from_y: p.y, since: host::now_ms() };
    for &b in s.buttons { if core::inside(b.at, p.x, p.y) { f.role = Role.Press;  f.act = b.act; } }
    if f.role == Role.Press { press(s, f.act);  s.fingers.push(f);  return; }
    if p.y >= s.panel.strip.y { f.role = Role.Strip;  s.panel.runs = 0.0;  s.fingers.push(f);  return; }
    if scene_fingers(s) > 0 {                  // the second one: both move the view, and what the first one did ends
        for &g in s.fingers { if g.role == Role.Asks || g.role == Role.Works || g.role == Role.Turns { g.role = Role.Pinches; } }
        let_work_go(s);
        f.role = Role.Pinches;
    } else {
        f.role = if s.lives { Role.Asks } else { Role.Turns };
    }
    if s.lives { s.hints = false; }
    s.fingers.push(f);
}
fn press(s: Sandbox&, a: Act) {
    s.down = a;
    host::haptic(0.25, 8.0);
    match a {
        Pause => { s.paused = !s.paused;  s.due = 0.0; },
        Step => { s.paused = true;  s.one = true; },
        Reset => { if s.lives { begin(s);  s.eye = Eye { .. }; } },
        Clear => { if s.lives { begin(s, true); } },
        Weight => { s.floats = !s.floats;  float(s); },
        Size => { s.size = (s.size + 1) % 3; },
        _ => { s.tool = if s.tool == a { Act.None } else { a }; },
    }
}
fn finger_move(s: Sandbox&, p: host::Pointer) {
    var other = Finger { .. };
    for &g in s.fingers { if g.role == Role.Pinches && g.id != p.id { other = g; } }
    for &f in s.fingers {
        if f.id != p.id { continue; }
        let dx = p.x - f.x;  let dy = p.y - f.y;
        if abs(p.x - f.from_x) + abs(p.y - f.from_y) > 9.0 { f.moved = true; }
        if f.role == Role.Turns { s.eye.yaw -= (dx * 0.0075);  s.eye.pitch = clamp(s.eye.pitch + (dy * 0.006), 0.12, 1.45); }
        if f.role == Role.Strip && f.moved { s.panel.scroll -= dx;  s.panel.runs = -dx; }
        if f.role == Role.Pinches && other.id >= 0 {
            let before = hypot(f.x - other.x, f.y - other.y);  let after = hypot(p.x - other.x, p.y - other.y);
            if before > 8.0 && after > 8.0 { s.eye.far = clamp(s.eye.far * (before / after), 24.0, 150.0); }
            // Both together move the view along the floor
            let all = host::screen();
            let unit = 0.5 * 0.6 * s.eye.far / max(min(all.w, all.h), 1.0);
            let sideways = -dx as f64 * unit;  let forward = dy * unit / max(sin(s.eye.pitch), 0.35);
            s.eye.at[0] = clamp(s.eye.at[0] + cos(s.eye.yaw) * sideways - sin(s.eye.yaw) * forward, 0.0, SIZE[0]);
            s.eye.at[2] = clamp(s.eye.at[2] - sin(s.eye.yaw) * sideways - cos(s.eye.yaw) * forward, 0.0, SIZE[2]);
        }
        f.x = p.x;  f.y = p.y;
    }
}
fn hypot(x: f32, y: f32) -> f32 { return sqrt(x * x + y * y); }
fn finger_up(s: Sandbox&, id: i32, cancelled: bool) {
    for i in 0..s.fingers.len {
        let f = s.fingers[i];
        if f.id != id { continue; }
        // The chip has not said yet what lies under it, or no tick came since: it goes on for a moment
        if !cancelled && s.lives && (f.role == Role.Asks || (f.role == Role.Works && s.work.ticks < TAP && s.tool != Act.Grab)) { s.fingers[i].gone = true;  return; }
        s.fingers.remove_at(i);
        if f.role == Role.Press { s.down = Act.None; }
        if f.role == Role.Strip && !f.moved && !cancelled { for &c in s.chips { if core::inside(c.at, f.x, f.y) { s.paint = c.paint;  s.tool = Act.None;  host::haptic(0.25, 8.0); } } }
        if f.role == Role.Works { let_work_go(s); }
        if f.role == Role.Pinches { for &g in s.fingers { if g.role == Role.Pinches { g.role = Role.Turns; } } }         // the one that stays turns the view, and paints nothing
        break;
    }
}
