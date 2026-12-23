// tests/mods/unit/engine.goose (WS2): a stand-in for the engine, for tests/mods/unit_test.py. It offers everything that native/mod/mod.c asks
// of the engine, follows a script, and prints what mods do to it. The script and the expected lines are in unit_test.py.
import std;
import os;
import core from "./core";        import host from "./host";        import data from "./data";       // the test copies them here from src/
import .shapes;                                                   // src/mods/shapes.goose
namespace engine;

struct Call { event: i32 = 0, mod: i32 = 0, what: i32 = 0, value: u8[240] = [0; 240] }
enum Phase { Input, World, Screen, Start, Stop }
let TICK: i32 = 14; let FRAME: i32 = 15; let KEEP: i32 = 16; let RESTORE: i32 = 17; let ROWS: i32 = 18; let NEWS: i32 = 19;
let EVERYONE: i32 = -1;

struct Mod { id: u8[..48] = "", calls: u32 = 0, keeps: bool[3] = [false; 3], begun: bool = false, faults: i32 = 0 }
struct List { mod: i32 = 0, folder: u8[..64] = "" }
struct Saved { id: u8[..48] = "", what: i32 = 0, at: i64 = 0, len: i64 = 0 }

var script: u8[>..] = [];     var line = 0;                       // what the test wants
var unit: u8[>..] = [];       var ready = 0;                      // 0 nothing new, 1 a unit, 2 no code any more
var waiting = false;
var mods: Mod[>..] = [];      var lists: List[>..] = [];          // of the unit that runs
var next_mods: Mod[>..] = []; var next_lists: List[>..] = [];
var saved: Saved[>..] = [];   var bytes: u8[>..] = [];
var queue: Call[>..] = [];    var filled = false;                 var at = 0;
var extra: Call[>..] = [];                                        // actions, messages and so on of the next frame
var answer: u8[>..] = [];
var number: i64 = 0;
var turn: i32 = -1;           var turns = 0;

fn call<T>(event: i32, mod: i32, v: T) -> Call {
    var c = Call { event: event, mod: mod };
    var b: u8[>..] = [];
    data::raw(v, b);
    for i in b.len { c.value[i] = b[i]; }
    return c;
}
fn value<T>(c: const Call&) -> T {
    var a: T[>..] = [];
    let plain = default<T>();
    var size: u8[>..] = [];
    data::raw(plain, size);
    if !data::unraw(c.value[..size.len], a) { print("BAD VALUE for event ", c.event); return plain; }
    return a[0];
}
fn mod_named(id: const u8[:]) -> i32 { for i in mods.len { if mods[i].id == id { return i as! i32; } } return -2; }
fn find(id: const u8[:], what: i32) -> i64 { for i in saved.len { if saved[i].id == id && saved[i].what == what { return i; } } return -1; }

// ── the script ──────────────────────────────────────────────────────────────────────────

// One line after the other. 0 end, 1 attach, 2 one frame, 3 detach, 4 wait for the unit.
export "engine_step" fn step() -> i32 {
    if script.len == 0 { read_file(args()[1], script); }
    let lines = split(script[..], '\n');
    while line < lines.len {
        let l = trim(lines[line]);
        line += 1;
        let word, rest, _ = split_once(l, ' ');
        if word == "attach" { return 1; }
        if word == "frame" { return 2; }
        if word == "detach" { next_mods = []; return 3; }           // nobody stays
        if word == "wait" { return 4; }
        if word == "say" { print(rest); }
        if word == "unit" { unit = []; ready = 1; waiting = true; if !read_file(rest, unit) { print("BAD: no file ", rest); } }
        if word == "none" { ready = 2; waiting = true; }           // no mod has code any more
        if word == "action" { extra.push(call(2, EVERYONE, agon::Action { player: 7, doing: agon::Doing.Pour, at: agon::Pos { x: num(rest), y: 2.5, z: -3.25 }, radius: 0.5, amount: 0.75, material: agon::Material { id: 9 }, tool: "ice_brush" })); }
        if word == "fire" { event(agon::Event.CaughtFire { at: agon::Pos { x: 1.0, y: 2.0, z: 3.0 }, material: agon::Material { id: 5 } }); }
        if word == "broke" { event(agon::Event.Broke { at: agon::Pos { x: 1.5, y: 2.5, z: 3.5 }, material: agon::Material { id: 6 }, size: 12.5 }); }
        if word == "part" { extra.push(call(4, mod_named(rest), agon::Part { id: 77, kind: "philipi.fireworks:rocket", at: agon::Pos { x: 4.0, y: 5.0, z: 6.0 }, up: agon::Dir { x: 0.0, y: 1.0, z: 0.0 } })); }
        if word == "message" || word == "note" {
            let to, name, _ = split_once(rest, ' ');
            var m = agon::Message { from: 3, value: 1.5, at: agon::Pos { x: 7.0, y: 8.0, z: 9.0 }, text: "hello" };
            data::say(m.name, name);
            extra.push(call(if word == "message" { 5 } else { 13 }, mod_named(to), m));
        }
        if word == "key" { var i = agon::Input { gesture: agon::Gesture.KeyDown, fingers: 0, x: 0.25, y: 0.75, amount: 2.0 }; data::say(i.key, rest); extra.push(call(10, EVERYONE, i)); }
        if word == "tool" { extra.push(call(11, mod_named(rest), agon::Stroke { tool: "honey_brush", step: agon::StrokeStep.Move, at: agon::Pos { x: 1.0, y: 1.0, z: 1.0 }, normal: agon::Dir { x: 0.0, y: 1.0, z: 0.0 }, radius: 0.3, pressure: 0.6 })); }
    }
    return 0;
}
fn event(e: agon::Event) { extra.push(call(3, EVERYONE, e)); }        // of its own, because a case alone has another type than its enum
fn num(text: const u8[:]) -> f64 { let v, ok = parse_flt(text); return if ok { v } else { 0.0 }; }
export "engine_waiting" fn is_waiting() -> bool { return waiting; }

// ── what mod.c asks ─────────────────────────────────────────────────────────────────────

fn asked(mod: Mod, event: i32) -> bool { return (mod.calls >> event) & 1 != 0; }
fn plain(event: i32, mod: i64, what: i32) -> Call { return Call { event: event, mod: mod as! i32, what: what }; }
fn fill(phase: Phase) {
    match phase {
        Input => { take_extra(10, 10); },
        World => {
            number += 1;
            queue.push(call(TICK, EVERYONE, agon::Tick { number: number, seconds: number / 60.0, step: 1.0 / 60.0 }));
            for i in mods.len { if !mods[i].begun { mods[i].begun = true; if asked(mods[i], 0) { queue.push(plain(0, i, 0)); } } }
            take_extra(2, 5);
            queue.push(call(1, EVERYONE, agon::Tick { number: number, seconds: number / 60.0, step: 1.0 / 60.0 }));
            for i in mods.len { if mods[i].keeps[1] { queue.push(plain(NEWS, i, 1)); } }
        },
        Screen => {
            let f = agon::Frame { seconds: number / 60.0, step: 0.0166, me: 3, mode: agon::Mode.Paint, pointing: true, pointer: agon::Pos { x: 10.0, y: 1.0, z: 20.0 }, width: 800.0, height: 360.0 };
            queue.push(call(FRAME, EVERYONE, f));
            queue.push(call(12, EVERYONE, agon::Camera { at: agon::Pos { x: 0.0, y: 1.7, z: 0.0 }, looking: agon::Dir { x: 0.0, y: 0.0, z: 1.0 }, up: agon::Dir { x: 0.0, y: 1.0, z: 0.0 }, view_angle: 60.0 }));
            take_extra(11, 11);
            queue.push(call(8, EVERYONE, f));
            queue.push(call(9, EVERYONE, agon::Ui { row: 0 }));
            take_extra(13, 13);
        },
        Start => {
            for i in mods.len { for w in 3 { if mods[i].keeps[w] && find(mods[i].id, w as! i32) >= 0 { queue.push(plain(RESTORE, i, w as! i32)); } } }
            for i in lists.len { queue.push(plain(ROWS, lists[i].mod, i as! i32)); }
        },
        Stop => {
            for i in mods.len { if asked(mods[i], 6) && !stays(mods[i].id) { queue.push(plain(6, i, 0)); } }
            for i in mods.len { for w in 3 { if mods[i].keeps[w] && mods[i].faults == 0 { queue.push(plain(KEEP, i, w as! i32)); } } }
        },
    }
}
fn stays(id: const u8[:]) -> bool { for m in next_mods { if m.id == id { return true; } } return false; }
fn take_extra(from: i32, to: i32) {
    var rest: Call[>..] = [];
    for c in extra { if c.event >= from && c.event <= to { queue.push(c); } else { rest.push(c); } }
    extra = [];
    extra.append(rest);
}
export "mods_next" fn next_call(phase: i32, c: Call&) -> bool {
    if !filled { filled = true; queue = []; at = 0; fill(match phase { 0 => Phase.Input, 1 => Phase.World, 2 => Phase.Screen, 3 => Phase.Start, _ => Phase.Stop }); }
    if at >= queue.len { filled = false; return false; }
    c = queue[at];
    at += 1;
    return true;
}
export "mods_answer" fn answered(c: Call&, yes: bool) {
    if c.event == 2 { let a = value<agon::Action>(c); print("action: ", yes, " x=", a.at.x, " radius=", a.radius, " doing=", a.doing, " tool=", a.tool); }
    if c.event == 10 { print("input used: ", yes); }
    if c.event == 12 { let a = value<agon::Camera>(c); if a.view_angle != 60.0 { print("camera: ", a.view_angle, " y=", a.at.y); } }
}
export "mods_turn" fn whose_turn(mod: i32) { turn = mod; turns += 1; }
export "mods_fault" fn fault(mod: i32, event: i32, text: const u8[:]) {
    print("FAULT ", if mod >= 0 && mod < mods.len { mods[mod].id[..] } else if mod >= 0 && mod < next_mods.len { next_mods[mod].id[..] } else { "-" }, " event ", event, ": ", trim(text));
    if mod >= 0 && mod < mods.len { mods[mod].faults += 1; }
}
export "mods_kept" fn kept(what: i32, mod: i32, from: const u8[:]) {
    var s: u8[>..] = [];
    if !data::save_state(from, s) { print("BAD: State of ", mods[mod].id, " cannot be saved"); return; }
    if what == 1 && turn == -1 && filled && queue[at - 1].event == NEWS { print("shared of ", mods[mod].id, " changed"); return; }
    let i = find(mods[mod].id, what);
    let new = Saved { id: mods[mod].id, what: what, at: bytes.len, len: s.len };
    bytes.append(s);
    if i >= 0 { saved[i] = new; } else { saved.push(new); }
}
export "mods_restored" fn restored(what: i32, mod: i32, empty: const u8[:]) -> const u8[:] {
    answer = [];
    let i = find(mods[mod].id, what);
    if i >= 0 && !data::load_state(bytes[saved[i].at..saved[i].at + saved[i].len], empty, answer) { print("BAD: State of ", mods[mod].id, " cannot be loaded"); }
    return answer[..];
}
export "mods_rows" fn rows(list: i32, shape: const u8[:]) -> const u8[:] {      // two fish: a new one, and one called eel
    var from: i64 = 0;
    let form = data::next_chunk(shape, from);
    data::next_chunk(shape, from);
    let row = data::next_chunk(shape, from);
    print("rows for ", lists[list].folder, " of ", mods[lists[list].mod].id, ": ", form.len, " bytes of form, ", row.len, " a row");
    answer = [];
    answer.append(row);
    answer.append(row);
    for i in 4 { answer[row.len + i] = "\x03eel"[i]; }           // a text is its length and its letters
    return answer[..];
}
export "mods_unit" fn new_unit() -> const u8[:] {
    let r = ready;
    ready = 0;
    if r == 2 { return "-"; }
    return if r == 1 { unit[..] } else { unit[..0] };
}
export "mods_built" fn built(about: const u8[:], problem: const u8[:]) {
    if problem.len > 0 { print("BAD UNIT: ", trim(problem)); waiting = false; }
    next_mods = [];
    next_lists = [];
    for l in split(about, '\n') {
        let word, rest, _ = split_once(l, ' ');
        let a, b, _ = split_once(rest, ' ');
        let n = num(a) as! i64;
        if word == "mod" { while next_mods.len <= n { next_mods.push(Mod { .. }); } data::say(next_mods[n].id, b); for m in mods { if m.id == b { next_mods[n].begun = m.begun; } } }
        if word == "keeps" { next_mods[n].keeps[num(b) as! i64] = true; }
        if word == "calls" { next_mods[n].calls |= 1 as u32 << num(b) as! i64; }
        if word == "list" { let mod, folder, _ = split_once(b, ' '); var x = List { mod: num(mod) as! i32 }; data::say(x.folder, folder); next_lists.push(x); }
    }
}
export "mods_closed" fn closed() {}                                // the game was closed: no crash (src/mods/live.goose)
export "mods_attached" fn attached(on: bool) {
    print(if on { "attached" } else { "nothing attached" });
    mods = [];
    lists = [];
    if on { mods.append(next_mods); lists.append(next_lists); }
    waiting = false;
}

// ── the 52 functions: they print what arrived ───────────────────────────────────────────

fn who() -> const u8[:] { return if turn >= 0 && turn < mods.len { mods[turn].id[..] } else { "?" }; }
fn p(a: agon::Pos) -> u8[..64] { var t: u8[..64] = []; format(t, a.x, ",", a.y, ",", a.z); return t; }
fn d(a: agon::Dir) -> u8[..64] { var t: u8[..64] = []; format(t, a.x, ",", a.y, ",", a.z); return t; }
fn shape(s: agon::Shape) -> u8[..96] {
    var t: u8[..96] = [];
    match s {
        Ball b => { format(t, "ball ", b.radius); }, Block b => { format(t, "block ", d(b.size), " round ", b.round); },
        Tube b => { format(t, "tube ", b.radius, " ", b.length); }, Ring b => { format(t, "ring ", b.radius, " ", b.thickness); },
    }
    return t;
}
fn effect(e: agon::Effect) -> u8[..96] {
    var t: u8[..96] = [];
    match e {
        Heat h => { format(t, "heat ", h.radius, " ", h.kelvin_per_second); }, Wind w => { format(t, "wind ", w.radius, " ", d(w.speed)); },
        Pull b => { format(t, "pull ", b.radius, " ", b.strength); }, Spring s => { format(t, "spring ", s.radius, " ", s.material.id, " ", s.litres_per_second, " ", s.kelvin); },
        Drain b => { format(t, "drain ", b.radius, " ", b.litres_per_second); },
    }
    return t;
}
export "mx_material" fn material(name: const u8[:]) -> u32 { return if name == "water" { 3 } else if name == "honey" { 21 } else { 40 }; }
export "mx_value" fn value_of(m: u32, field: const u8[:]) -> f64 { print(who(), " value ", m, " ", field); return 0.25; }
export "mx_look" fn look(at: agon::Pos) -> agon::Cell {
    if who() != "philipi.thermometer" { print(who(), " look ", p(at)); }
    return agon::Cell { material: agon::Material { id: 3 }, temperature: 295.4, voltage: 1.5, fill: 0.5, pressure: 101325.0, solid: true, speed: agon::Dir { x: 0.1, y: 0.2, z: 0.3 } };
}
export "mx_surface" fn surface(at: agon::Pos) -> f32 { print(who(), " surface ", p(at)); return -0.75; }
export "mx_ray" fn ray(from: agon::Pos, along: agon::Dir, reach: f32, hit: agon::Hit&) -> bool {
    print(who(), " ray ", p(from), " ", d(along), " ", reach);
    hit = agon::Hit { at: agon::Pos { x: 11.0, y: 12.0, z: 13.0 }, normal: agon::Dir { x: 0.0, y: 1.0, z: 0.0 }, distance: 4.5, material: agon::Material { id: 17 } };
    return true;
}
export "mx_rule" fn rule(name: const u8[:]) -> f64 { print(who(), " rule ", name); return 9.81; }
export "mx_setting" fn setting(name: const u8[:]) -> f64 { return if name == "pause" { 0.05 } else { 1.0 }; }
export "mx_player_count" fn player_count() -> i32 { return 2; }
export "mx_player" fn player(index: i32, out: agon::Player&) {
    out = agon::Player { id: index + 1, name: "Ana", at: agon::Pos { x: index, y: 0.0, z: 0.0 }, looking: agon::Dir { x: 0.0, y: 0.0, z: 1.0 }, host: index == 0 };
}
export "mx_part_count" fn part_count(kind: const u8[:]) -> i32 { print(who(), " parts of ", kind); return 1; }
export "mx_part" fn part(kind: const u8[:], index: i32, out: agon::Part&) { out = agon::Part { id: 500 + index as i64, kind: "lamp", at: agon::Pos { x: 1.0, y: 2.0, z: 3.0 }, up: agon::Dir { x: 1.0, y: 0.0, z: 0.0 } }; }
export "mx_log" fn log(text: const u8[:]) { print(who(), " log ", trim(text)); }
export "mx_pour" fn pour(at: agon::Pos, radius: f32, m: u32, kelvin: f32, speed: agon::Dir) { print(who(), " pour ", p(at), " ", radius, " ", m, " ", kelvin, " ", d(speed)); }
export "mx_take" fn take(at: agon::Pos, radius: f32) { print(who(), " take ", p(at), " ", radius); }
export "mx_turn" fn turn_into(at: agon::Pos, radius: f32, m: u32) { print(who(), " turn ", p(at), " ", radius, " ", m); }
export "mx_heat" fn heat(at: agon::Pos, radius: f32, kelvin: f32) { print(who(), " heat ", p(at), " ", radius, " ", kelvin); }
export "mx_charge" fn charge(at: agon::Pos, radius: f32, volts: f32) { print(who(), " charge ", p(at), " ", radius, " ", volts); }
export "mx_push" fn push(at: agon::Pos, radius: f32, speed: agon::Dir) { print(who(), " push ", p(at), " ", radius, " ", d(speed)); }
export "mx_set_value" fn set_value(m: u32, field: const u8[:], v: f64) { print(who(), " set_value ", m, " ", field, " ", v); }
export "mx_set_rule" fn set_rule(name: const u8[:], v: f64) { print(who(), " set_rule ", name, " ", v); }
export "mx_build" fn build(s: agon::Shape, at: agon::Pos, m: u32) -> i64 { print(who(), " build ", shape(s), " at ", p(at), " ", m); return 4294967301; }
export "mx_carve" fn carve(s: agon::Shape, at: agon::Pos) -> i64 { print(who(), " carve ", shape(s), " at ", p(at)); return 4294967302; }
export "mx_remove" fn remove(id: i64) { print(who(), " remove ", id); }
export "mx_start" fn start(e: agon::Effect, at: agon::Pos) -> i64 { print(who(), " start ", effect(e), " at ", p(at)); return 8589934599; }
export "mx_stop" fn stop(id: i64) { print(who(), " stop ", id); }
export "mx_place" fn place(kind: const u8[:], at: agon::Pos, up: agon::Dir) -> i64 { print(who(), " place ", kind, " ", p(at), " ", d(up)); return 8589934600; }
export "mx_put" fn put(name: const u8[:], at: agon::Pos, degrees: f64) -> i64 { print(who(), " put ", name, " ", p(at), " ", degrees); return 17179869193; }
export "mx_pause" fn pause(on: bool) { print(who(), " pause ", on); }
export "mx_volts" fn volts(part: i64, pin: const u8[:]) -> f32 { return if pin == "power" { 9.5 } else { 0.5 }; }
export "mx_set_volts" fn set_volts(part: i64, pin: const u8[:], v: f32) { print(who(), " set_volts ", part, " ", pin, " ", v); }
export "mx_knob" fn knob(part: i64, name: const u8[:]) -> f32 { print(who(), " knob ", part, " ", name); return 0.125; }
export "mx_set_knob" fn set_knob(part: i64, name: const u8[:], v: f32) { print(who(), " set_knob ", part, " ", name, " ", v); }
export "mx_wire" fn wire(a: i64, pin_a: const u8[:], b: i64, pin_b: const u8[:]) { print(who(), " wire ", a, " ", pin_a, " ", b, " ", pin_b); }
export "mx_tell" fn tell(player: i32, text: const u8[:]) { print(who(), " tell ", player, " ", text); }
export "mx_move_player" fn move_player(player: i32, to: agon::Pos) { print(who(), " move_player ", player, " ", p(to)); }
export "mx_note" fn note(player: i32, name: const u8[:], v: f64, at: agon::Pos, text: const u8[:]) { print(who(), " note ", player, " ", name, " ", v, " ", p(at), " ", text); }
export "mx_random" fn random() -> f64 { return 0.5; }
export "mx_save_point" fn save_point(name: const u8[:]) { print(who(), " save_point ", name); }
export "mx_go_back" fn go_back(name: const u8[:]) -> bool { print(who(), " go_back ", name); return true; }
export "mx_sound" fn sound(name: const u8[:], at: agon::Pos, volume: f32) { print(who(), " sound ", name, " ", p(at), " ", volume); }
export "mx_ui_card" fn ui_card(title: const u8[:]) -> bool { print(who(), " card ", title); return true; }
export "mx_ui_end" fn ui_end() { print(who(), " card ends"); }
export "mx_ui_label" fn ui_label(text: const u8[:]) { print(who(), " label ", text); }
export "mx_ui_button" fn ui_button(text: const u8[:]) -> bool { print(who(), " button ", text); return true; }
export "mx_ui_toggle" fn ui_toggle(text: const u8[:], on: bool&) -> bool { print(who(), " toggle ", text, " ", on); on = !on; return true; }
export "mx_ui_slider" fn ui_slider(text: const u8[:], v: f32&, lo: f32, hi: f32) -> bool { print(who(), " slider ", text, " ", v, " ", lo, " ", hi); v = hi; return true; }
export "mx_line" fn draw_line(a: agon::Pos, b: agon::Pos, color: u32) { print(who(), " line ", p(a), " ", p(b), " ", color); }
export "mx_ring" fn draw_ring(at: agon::Pos, normal: agon::Dir, radius: f32, color: u32) { print(who(), " ring ", p(at), " ", d(normal), " ", radius, " ", color); }
export "mx_text_at" fn text_at(at: agon::Pos, text: const u8[:]) { print(who(), " text_at ", p(at), " ", text); }
export "mx_light" fn light(at: agon::Pos, color: u32, lumens: f32) { print(who(), " light ", p(at), " ", color, " ", lumens); }
export "mx_play" fn play(name: const u8[:], at: agon::Pos, volume: f32) { print(who(), " play ", name, " ", p(at), " ", volume); }
export "mx_send" fn send(name: const u8[:], v: f64, at: agon::Pos, text: const u8[:]) { print(who(), " send ", name, " ", v, " ", p(at), " ", text); }
fn ::main() {}
