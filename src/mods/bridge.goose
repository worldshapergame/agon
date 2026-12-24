// src/mods/bridge.goose (WS2): the 52 functions that mods may call: each one reads the engine or becomes a command. Which handler is called when
// is in turns.goose. Contract: docs/plans/contract-mod-api-v1.md, "What stands behind each call". Plan: docs/plans/ws2-manager-packs-and-bridge.md §2.7.
// The two programs never call each other directly, C stands between them (docs/MODDING.md §22); so these functions find the engine in `reach`.
import std;
import vec;
import audio;
import build;
import core;
import data;
import host;
import logic;
import matter;
import render;
import session;
import ui;
import world;
import .shapes;
import .library;
import .order;
import .packs;
import .search;
import .code;
import .live;
import .memory;
import .turns;
import .mods;
namespace mods;

// ── numbers between the two sides ───────────────────────────────────────────────────────

let SHAPE: i64 = 1;    let PART: i64 = 2;    let PIECE: i64 = 4;  // the upper half of an id that a mod keeps
let WORLD = core::PlayerId { slot: 255 };
let ALL_PLAYERS = core::PlayerId { slot: 254 };
let NOTHING: u32 = 0xffffffff;                                    // no such material: calls with it do nothing

fn pos_of(p: core::FinePos) -> agon::Pos { return agon::Pos { x: metres(p.cell.x, p.sub[0]), y: metres(p.cell.y, p.sub[1]), z: metres(p.cell.z, p.sub[2]) }; }
fn middle(p: core::CellPos) -> agon::Pos { return pos_of(core::FinePos { cell: p, sub: [16384; 3] }); }              // of a cell
fn metres(cell: i64, sub: i16) -> f64 { return (cell + sub / 32768.0) * 0.0625; }
fn fine_of(p: agon::Pos) -> core::FinePos {
    let x = core::whole(p.x * 524288.0, 4.0e18);   let y = core::whole(p.y * 524288.0, 4.0e18);   let z = core::whole(p.z * 524288.0, 4.0e18);     // 16 cells × 32768
    return core::FinePos { cell: core::CellPos { x: x >> 15, y: y >> 15, z: z >> 15 }, sub: [(x & 32767) as! i16, (y & 32767) as! i16, (z & 32767) as! i16] };
}
fn dir_of(v: float3) -> agon::Dir { return agon::Dir { x: v.x, y: v.y, z: v.z }; }
fn from_anchor(v: const core::View&, p: float3) -> agon::Pos { return agon::Pos { x: v.anchor.x * 0.0625 + p.x, y: v.anchor.y * 0.0625 + p.y, z: v.anchor.z * 0.0625 + p.z }; }
fn to_anchor(v: const core::View&, p: agon::Pos) -> float3 { return float3 { (p.x - v.anchor.x * 0.0625) as f32, (p.y - v.anchor.y * 0.0625) as f32, (p.z - v.anchor.z * 0.0625) as f32 }; }
fn unit_vector(d: agon::Dir, other: float3) -> float3 {           // of length 1; other: when d has no direction
    let x = d.x as f64;   let y = d.y as f64;   let z = d.z as f64;
    let l = sqrt(x * x + y * y + z * z);
    return if l > 1.0e-12 && l < 1.0e30 { float3 { (x / l) as f32, (y / l) as f32, (z / l) as f32 } } else { other };
}

// The size of cells an action works on: about 1/16 of what it touches (docs/ARCHITECTURE.md §4.7), so a radius has 8 to 16 cells.
fn level_of(size: f64) -> i8 {
    var cells = size * 16.0;
    var level: i8 = 0;
    while cells > 16.0 && level < 40 { cells *= 0.5; level += 1; }
    while cells <= 8.0 && level > -12 { cells *= 2.0; level -= 1; }
    return level;
}
fn cell_size(level: i8) -> f64 { var s = 0.0625; for _ in level { s *= 2.0; } for _ in -level { s *= 0.5; } return s; }
fn cells_of(size: f64, level: i8) -> i32 { return parts_of(max(size, 0.0), 65536.0 / cell_size(level)); }
fn metres_of(cells: i64, level: i8) -> f64 { return cells / 65536.0 * cell_size(level); }
fn parts_of(v: f64, per_one: f64) -> i32 { return core::whole(v * per_one, 2147483000.0) as! i32; }

// A turn as the exact side keeps it: four numbers in 1/16384.
fn turn_from(x: f64, y: f64, z: f64, w: f64) -> core::Turn {
    let l = sqrt(x * x + y * y + z * z + w * w);
    if !(l > 1.0e-9) { return core::Turn { .. }; }
    let k = 16384.0 / l;
    return core::Turn { q: [core::whole(x * k, 16384.0) as! i16, core::whole(y * k, 16384.0) as! i16, core::whole(z * k, 16384.0) as! i16, core::whole(w * k, 16384.0) as! i16] };
}
fn turn_up(up: agon::Dir) -> core::Turn {                         // the shortest turn that brings upward to `up`
    let u = unit_vector(up, float3 { 0.0, 1.0, 0.0 });
    return if u.y < -0.999999 { turn_from(1.0, 0.0, 0.0, 0.0) } else { turn_from(u.z, 0.0, -u.x, 1.0 + u.y) };
}
fn turned(t: core::Turn, v: agon::Pos) -> agon::Pos {
    let x = t.q[0] / 16384.0;   let y = t.q[1] / 16384.0;   let z = t.q[2] / 16384.0;   let w = t.q[3] / 16384.0;
    let k = 2.0 / max(x * x + y * y + z * z + w * w, 1.0e-9);     // rounded numbers are not exactly of length 1
    let a = k * (y * v.z - z * v.y);   let b = k * (z * v.x - x * v.z);   let c = k * (x * v.y - y * v.x);
    return agon::Pos { x: v.x + w * a + y * c - z * b, y: v.y + w * b + z * a - x * c, z: v.z + w * c + x * b - y * a };
}
fn in_world(all: Reach&, on: core::PieceId, at: core::FinePos) -> agon::Pos {      // what sits on a piece is told in the frame of that piece
    let p = pos_of(at);
    if on.id == 0 { return p; }
    let piece, there = world::piece(all.w, on);
    if !there { return p; }
    let o = pos_of(piece.at);
    let s = piece.scale / 65536.0;
    let v = turned(piece.turn, agon::Pos { x: p.x * s, y: p.y * s, z: p.z * s });
    return agon::Pos { x: o.x + v.x, y: o.y + v.y, z: o.z + v.z };
}
fn from_world(all: Reach&, on: core::PieceId, at: agon::Pos) -> core::FinePos {    // the other way
    if on.id == 0 { return fine_of(at); }
    let piece, there = world::piece(all.w, on);
    if !there { return fine_of(at); }
    let o = pos_of(piece.at);
    let s = max(piece.scale / 65536.0, 1.0e-6);
    let q = piece.turn.q;
    let v = turned(core::Turn { q: [-q[0], -q[1], -q[2], q[3]] }, agon::Pos { x: at.x - o.x, y: at.y - o.y, z: at.z - o.z });
    return fine_of(agon::Pos { x: v.x / s, y: v.y / s, z: v.z / s });
}
fn part_of(all: Reach&, id: u32) -> agon::Part, bool {
    var p = agon::Part { id: PART << 32 | id };
    let kind, part, there = find_part(all, id);
    if !there { return p, false; }
    data::say(p.kind, logic::kind_name(all.c, kind));
    p.at = in_world(all, part.on, part.at);
    var up = turned(part.turn, agon::Pos { x: 0.0, y: 1.0, z: 0.0 });
    if part.on.id != 0 { let piece, ok = world::piece(all.w, part.on); if ok { up = turned(piece.turn, up); } }
    p.up = agon::Dir { x: up.x as f32, y: up.y as f32, z: up.z as f32 };
    return p, true;
}

// ── names ───────────────────────────────────────────────────────────────────────────────

var said_names: u64[>..] = [];                                    // so that each wrong name is told once and not sixty times a second
fn me_now() -> const u8[:] { return if turn >= 0 { coded[turn].id[..] } else { "mods" }; }
fn unknown(what: const u8[:], name: const u8[:]) {
    let h = core::hash_of(str(me_now(), " ", what, " ", name));
    var n: u64 = 0;
    for i in 8 { n = n << 8 | h.bytes[i]; }
    for s in said_names { if s == n { return; } }
    if said_names.len < 4096 { said_names.push(n); }
    note_line(str("there is no ", what, " called ", name));
}
fn full_name(name: const u8[:]) -> u8[..96] {                     // "honey" → "philipi.honey:honey"
    var t: u8[..96] = [];
    if find(name, ":") < 0 && turn >= 0 { data::say(t, coded[turn].id, ":"); }
    data::say(t, name);
    return t;
}

struct LogLine { id: u8[..48] = "", tick: i64 = 0, text: u8[..200] = "" }
var log_lines: LogLine[>..] = [];                                 // the mod log: the newest 400, in a ring
var log_next = 0;                 var log_second: i64 = 0;        var log_count = 0;
fn note_line(text: const u8[:]) {
    var l = LogLine { tick: tick_number };
    data::say(l.id, me_now());
    data::say(l.text, trim(text));
    if log_lines.len < 400 { log_lines.push(l); } else { log_lines[log_next] = l; log_next = (log_next + 1) % 400; }
    let second = (host::now_ms() / 1000.0) as! i64;
    if second != log_second { log_second = second; log_count = 0; }
    log_count += 1;
    if log_count <= 50 { host::log(1, str(me_now(), ": ", trim(text))); }          // a mod that writes in every tick must not fill the file
}

// ── the 52 functions: reading ───────────────────────────────────────────────────────────

fn engine() -> Reach& { let all = reach; guard all else { abort("mods: the bridge is used before the game started"); } return all; }

export "mx_material" fn api_material(name: const u8[:]) -> u32 {
    let all .= engine();
    let own, mine = matter::find(all.m, full_name(name));
    if mine { return own; }
    let id, there = matter::find(all.m, name);
    if there { return id; }
    unknown("material", name);
    return NOTHING;
}
export "mx_value" fn api_value(m: u32, field: const u8[:]) -> f64 {
    let all .= engine();
    let n, ok = data::field_of<matter::MaterialRecipe>(field);
    if !ok { unknown("value of a material", field); }
    return if ok && m != NOTHING { data::get(matter::recipe(all.m, m), n) } else { 0.0 };
}
export "mx_look" fn api_look(at: agon::Pos) -> agon::Cell {
    let all .= engine();
    let s = matter::probe(all.m, all.w, fine_of(at).cell);
    return agon::Cell { material: agon::Material { id: s.recipe }, temperature: s.temperature, voltage: s.potential, fill: s.fill, pressure: s.pressure, solid: s.solid, speed: dir_of(s.speed) };
}
export "mx_surface" fn api_surface(at: agon::Pos) -> f32 { let all .= engine(); return (world::distance(all.w, fine_of(at)) / 65536.0 * 0.0625) as f32; }
export "mx_ray" fn api_ray(from: agon::Pos, along: agon::Dir, far: f32, hit: agon::Hit&) -> bool {
    let all .= engine();
    let none = float3 { 0.0, 0.0, 0.0 };
    let d = unit_vector(along, none);
    if d == none { return false; }
    let r, met = world::ray_from(all.w, fine_of(from), d, far);
    if met { hit = agon::Hit { at: agon::Pos { x: from.x + r.p.x, y: from.y + r.p.y, z: from.z + r.p.z }, normal: dir_of(r.n), distance: r.t, material: agon::Material { id: r.recipe } }; }
    return met;
}
export "mx_rule" fn api_rule(name: const u8[:]) -> f64 {
    let all .= engine();
    let _, there = session::rule_number(all.s, name);
    if !there { unknown("rule", name); }
    return if there { session::rule(all.s, name) } else { 0.0 };
}
export "mx_setting" fn api_setting(name: const u8[:]) -> f64 {
    let all .= engine();
    if turn < 0 { return 0.0; }
    let v, there = data::setting(all.d, coded[turn].source, name);
    if !there && coded[turn].source >= 0 { unknown("setting", name); }
    return v;
}
export "mx_player_count" fn api_player_count() -> i32 { let all .= engine(); return session::people(all.s).len as! i32; }
export "mx_player" fn api_player(index: i32, out: agon::Player&) {
    let all .= engine();
    let list = session::people(all.s);
    if index < 0 || index >= list.len { return; }
    let p .= list[index];
    let side = p.look[0] * 9.587379924285257e-5;                  // 1/32768 of half a turn, first around the upright axis, then up and down
    let up = p.look[1] * 9.587379924285257e-5;
    let flat = core::exact_cos(up);
    out = agon::Player { id: p.who.slot, name: p.name, at: pos_of(p.at),
                         looking: agon::Dir { x: (core::exact_sin(side) * flat) as f32, y: core::exact_sin(up) as f32, z: (-core::exact_cos(side) * flat) as f32 }, host: p.hosting };
}
var found: core::PartId[>..] = [];   var found_kind: u8[..96] = "";   var found_tick: i64 = -1;                      // the last answer of each_part
fn find_near(all: Reach&, kind: const u8[:]) {
    if found_kind == kind && found_tick == tick_number && phase == Phase.World { return; }
    found.clear();
    found_kind.clear();
    data::say(found_kind, kind);
    found_tick = tick_number;
    let k, there = kind_named(all, kind);
    if !there { return; }
    for &id in logic::parts(all.c, k) { let p, ok = part_of(all, id.id); if ok && near_somebody(all, p.at) { found.push(id); } }
}
export "mx_part_count" fn api_part_count(kind: const u8[:]) -> i32 { let all .= engine(); find_near(all, kind); return found.len as! i32; }
export "mx_part" fn api_part(kind: const u8[:], index: i32, out: agon::Part&) {
    let all .= engine();
    find_near(all, kind);                                         // one each_part inside another one: the list may be the other one's now
    if index >= 0 && index < found.len { let p, _ = part_of(all, found[index].id); out = p; }
}
export "mx_log" fn api_log(text: const u8[:]) { for line in split(trim(text), '\n') { note_line(line); } }

// ── changing the world ──────────────────────────────────────────────────────────────────

fn order(c: session::Command) {                                   // only in the world's turn; agonc refuses the calls elsewhere, this is the second wall
    let all .= engine();
    if turn < 0 { return; }
    if phase == Phase.World { session::submit_world(all.s, c, place_now()); } else if phase == Phase.Stop && parting.len < 256 { parting.push(c); }
}
fn may_order() -> bool { return turn >= 0 && (phase == Phase.World || phase == Phase.Stop); }
fn place_now() -> u16 { return if turn >= 0 && coded[turn].place >= 0 { coded[turn].place as! u16 } else { 0xfffe }; }
fn brush(kind: matter::BrushKind, at: agon::Pos, radius: f32) -> matter::Brush {
    let level = level_of(radius);
    return matter::Brush { kind: kind, at: fine_of(at), radius: cells_of(radius, level), level: level, amount: 65536 };
}
fn steps_of(speed: agon::Dir, level: i8) -> i32[3] {              // cells per step of 1/360 s, in 1/2^24: the unit of all motion (docs/ARCHITECTURE.md §2.3)
    let k = 16777216.0 / 360.0 / cell_size(level);
    return [parts_of(speed.x, k), parts_of(speed.y, k), parts_of(speed.z, k)];
}
fn heat_of(kelvin: f32) -> i32 { return parts_of(kelvin, 256.0); }
fn use_brush(b: matter::Brush) { order(session::Command.Matter { brush: b }); }
export "mx_pour" fn api_pour(at: agon::Pos, radius: f32, m: u32, kelvin: f32, speed: agon::Dir) {
    if m == NOTHING { return; }
    var b = brush(matter::BrushKind.Pour, at, radius);
    b.recipe = m;
    b.heat = heat_of(kelvin);
    b.move = steps_of(speed, b.level);
    use_brush(b);
}
export "mx_take" fn api_take(at: agon::Pos, radius: f32) { use_brush(brush(matter::BrushKind.Take, at, radius)); }
export "mx_turn" fn api_turn(at: agon::Pos, radius: f32, m: u32) { if m != NOTHING { var b = brush(matter::BrushKind.Turn, at, radius); b.recipe = m; use_brush(b); } }
export "mx_heat" fn api_heat(at: agon::Pos, radius: f32, kelvin: f32) { var b = brush(matter::BrushKind.Heat, at, radius); b.heat = heat_of(kelvin); use_brush(b); }
export "mx_charge" fn api_charge(at: agon::Pos, radius: f32, volts: f32) { var b = brush(matter::BrushKind.Charge, at, radius); b.charge = parts_of(volts, 1000.0); use_brush(b); }
export "mx_push" fn api_push(at: agon::Pos, radius: f32, speed: agon::Dir) { var b = brush(matter::BrushKind.Push, at, radius); b.move = steps_of(speed, b.level); use_brush(b); }
export "mx_set_value" fn api_set_value(m: u32, field: const u8[:], v: f64) {
    let n, ok = data::field_of<matter::MaterialRecipe>(field);
    if !ok { unknown("value of a material", field); return; }
    if m != NOTHING { order(session::Command.MaterialValue { recipe: m, field: n, value: v }); }
}
export "mx_set_rule" fn api_set_rule(name: const u8[:], v: f64) {
    let all .= engine();
    let n, there = session::rule_number(all.s, name);
    if there { order(session::Command.Rule { rule: n, value: v }); } else { unknown("rule", name); }
}

fn edit_of(s: agon::Shape, at: agon::Pos) -> world::Edit {
    let size: f64 = match s {
        Ball b => b.radius, Block b => max(b.size.x, max(b.size.y, b.size.z)) * 0.5, Tube b => max(b.radius, b.length * 0.5), Ring b => b.radius as f64 + b.thickness,
    };
    let l = level_of(size);
    return world::Edit {
        shape: match s {
            Ball b => world::EditShape.Ball { r: cells_of(b.radius, l) },
            Block b => world::EditShape.Block { half: [cells_of(b.size.x * 0.5, l), cells_of(b.size.y * 0.5, l), cells_of(b.size.z * 0.5, l)], r: cells_of(b.round, l) },
            Tube b => world::EditShape.Tube { r: cells_of(b.radius, l), half_len: cells_of(b.length * 0.5, l) },
            Ring b => world::EditShape.Ring { r: cells_of(b.radius, l), t: cells_of(b.thickness, l) },
        },
        level: l, at: fine_of(at), by: WORLD,
    };
}
fn add_shape(e: world::Edit) -> i64 {
    let all .= engine();
    if !may_order() { return 0; }
    let id = session::reserve(all.s);
    order(session::Command.AddShape { id: core::EditId { id: id }, edit: e });
    return SHAPE << 32 | id;
}
export "mx_build" fn api_build(s: agon::Shape, at: agon::Pos, m: u32) -> i64 { if m == NOTHING { return 0; } var e = edit_of(s, at); e.recipe = m; return add_shape(e); }
export "mx_carve" fn api_carve(s: agon::Shape, at: agon::Pos) -> i64 { var e = edit_of(s, at); e.op = world::EditOp.Remove; return add_shape(e); }
export "mx_remove" fn api_remove(id: i64) {
    let n = (id & 0xffffffff) as! u32;
    if id >> 32 == SHAPE { order(session::Command.RemoveShape { id: core::EditId { id: n } }); }
    if id >> 32 == PART { order(session::Command.RemovePart { id: core::PartId { id: n } }); }
    if id >> 32 == PIECE { order(session::Command.RemovePiece { id: core::PieceId { id: n } }); }
}
export "mx_put" fn api_put(name: const u8[:], at: agon::Pos, degrees: f64) -> i64 {                                  // builds/<name>.agonpiece of this mod, or of the game
    let all .= engine();
    if !may_order() { return 0; }
    var file: u8[>..] = [];
    let own = data::source(all.d, coded[turn].source);
    let mine = own.dir.len > 0 && host::storage_read(str(own.dir, "/builds/", name, ".agonpiece"), file);
    if !mine && !host::storage_read(str(base_dir, "/builds/", name, ".agonpiece"), file) { unknown("piece", name); return 0; }
    let known = session::learn(all.s, file);
    let id = session::reserve(all.s);
    let half = degrees * 0.008726646259971648;
    let to = world::Piece { at: fine_of(at), turn: turn_from(0.0, core::exact_sin(half), 0.0, core::exact_cos(half)), by: WORLD };
    order(session::Command.PlacePiece { id: core::PieceId { id: id }, file: known, to: to });
    return PIECE << 32 | id;
}
export "mx_pause" fn api_pause(on: bool) { order(session::Command.Run { how: if on { session::Running.Off } else { session::Running.On } }); }

// ── parts ───────────────────────────────────────────────────────────────────────────────

struct Placed { id: u32 = 0, part: logic::Part = logic::Part { .. } }
var placed: Placed[>..] = [];                                     // in the open tick: logic knows them only after it
fn kind_named(all: Reach&, name: const u8[:]) -> u32, bool {
    let own, mine = logic::kind(all.c, full_name(name));
    if mine { return own, true; }
    let kind, there = logic::kind(all.c, name);
    if !there { unknown("part", name); }
    return kind, there;
}
fn find_part(all: Reach&, id: u32) -> u32, logic::Part, bool {
    for &p in placed { if p.id == id { return p.part.kind, p.part, true; } }
    let part, there = logic::part(all.c, core::PartId { id: id });
    return part.kind, part, there;
}
fn add_part(part: logic::Part) -> i64 {
    let all .= engine();
    if !may_order() { return 0; }
    let id = session::reserve(all.s);
    placed.push(Placed { id: id, part: part });
    order(session::Command.PlacePart { id: core::PartId { id: id }, part: part });
    return PART << 32 | id;
}
fn turn_knob(all: Reach&, part: logic::Part&, name: const u8[:], value: f32) {      // of a part that is not placed yet
    let k, ok = logic::knob(all.c, part.kind, name);
    if ok && k < 8 { part.knobs[k] = logic::knob_number(all.c, part.kind, k, value); } else { unknown("knob", name); }
}
export "mx_place" fn api_place(kind: const u8[:], at: agon::Pos, up: agon::Dir) -> i64 {
    let all .= engine();
    let k, there = kind_named(all, kind);
    return if there { add_part(logic::Part { kind: k, at: fine_of(at), turn: turn_up(up), by: WORLD }) } else { 0 };
}
export "mx_start" fn api_start(e: agon::Effect, at: agon::Pos) -> i64 {            // an effect that lasts is a part without a shape
    let all .= engine();
    let name = match e { Heat _ => "effect_heat", Wind _ => "effect_wind", Pull _ => "effect_pull", Spring _ => "effect_spring", Drain _ => "effect_drain" };
    let k, there = logic::kind(all.c, name);
    if !there { unknown("part", name); return 0; }
    var p = logic::Part { kind: k, at: fine_of(at), by: WORLD };
    match e {
        Heat h => { turn_knob(all, p, "radius", h.radius); turn_knob(all, p, "kelvin_per_second", h.kelvin_per_second); },
        Wind w => {
            p.turn = turn_up(w.speed);                            // it blows along its own upward direction
            let x = w.speed.x as f64;   let y = w.speed.y as f64;   let z = w.speed.z as f64;
            turn_knob(all, p, "radius", w.radius);
            turn_knob(all, p, "speed", sqrt(x * x + y * y + z * z) as f32);
        },
        Pull b => { turn_knob(all, p, "radius", b.radius); turn_knob(all, p, "strength", b.strength); },
        Spring s => {
            if s.material.id == NOTHING { return 0; }
            turn_knob(all, p, "radius", s.radius);
            turn_knob(all, p, "material", s.material.id);
            turn_knob(all, p, "litres_per_second", s.litres_per_second);
            turn_knob(all, p, "kelvin", s.kelvin);
        },
        Drain b => { turn_knob(all, p, "radius", b.radius); turn_knob(all, p, "litres_per_second", b.litres_per_second); },
    }
    return add_part(p);
}
export "mx_stop" fn api_stop(id: i64) { if id >> 32 == PART { api_remove(id); } }
fn pin_of(all: Reach&, part: i64, name: const u8[:]) -> logic::Pin, bool {
    let id = (part & 0xffffffff) as! u32;
    let kind, _, there = find_part(all, id);
    if part >> 32 != PART || !there { return logic::Pin { .. }, false; }              // taken away meanwhile: nothing wrong with the mod
    let pin, ok = logic::pin(all.c, kind, name);
    if !ok { unknown(str("pin of ", logic::kind_name(all.c, kind)), name); }
    return logic::Pin { part: core::PartId { id: id }, pin: pin }, ok;
}
fn knob_of(all: Reach&, part: i64, name: const u8[:]) -> u32, u8, i32, bool {      // kind, number of the knob, how it stands
    let kind, p, there = find_part(all, (part & 0xffffffff) as! u32);
    if part >> 32 != PART || !there { return 0, 0, 0, false; }
    let knob, ok = logic::knob(all.c, kind, name);
    if !ok || knob > 7 { unknown(str("knob of ", logic::kind_name(all.c, kind)), name); return kind, 0, 0, false; }
    return kind, knob, p.knobs[knob], true;
}
export "mx_volts" fn api_volts(part: i64, pin: const u8[:]) -> f32 { let all .= engine(); let p, ok = pin_of(all, part, pin); return if ok { logic::volts(all.c, p) } else { 0.0 }; }
export "mx_set_volts" fn api_set_volts(part: i64, pin: const u8[:], v: f32) {
    let all .= engine();
    let p, ok = pin_of(all, part, pin);
    if ok { order(session::Command.Drive { pin: p, millivolts: parts_of(v, 1000.0), on: true }); }
}
export "mx_knob" fn api_knob(part: i64, name: const u8[:]) -> f32 {
    let all .= engine();
    let kind, knob, at, ok = knob_of(all, part, name);
    return if ok { logic::knob_value(all.c, kind, knob, at) } else { 0.0 };
}
export "mx_set_knob" fn api_set_knob(part: i64, name: const u8[:], v: f32) {
    let all .= engine();
    let kind, knob, _, ok = knob_of(all, part, name);
    if !ok { return; }
    let id = (part & 0xffffffff) as! u32;
    let to = logic::knob_number(all.c, kind, knob, v);
    for &p in placed { if p.id == id { p.part.knobs[knob] = to; } }
    order(session::Command.Knob { part: core::PartId { id: id }, knob: knob, value: to });
}
export "mx_wire" fn api_wire(a: i64, pin_a: const u8[:], b: i64, pin_b: const u8[:]) {
    let all .= engine();
    let one, first = pin_of(all, a, pin_a);
    let two, second = pin_of(all, b, pin_b);
    if first && second { order(session::Command.Wire { a: one, b: two, on: true }); }
}

// ── players, time, sound ────────────────────────────────────────────────────────────────

fn player_of(id: i32) -> core::PlayerId { return if id == EVERYONE { ALL_PLAYERS } else { core::PlayerId { slot: clamp(id, 0, 15) as! u8 } }; }
fn say_order(what: session::Talk, to: core::PlayerId, name: const u8[:], value: f64, at: agon::Pos, text: const u8[:]) -> session::Command {
    var n: u8[..24] = [];
    var t: u8[..120] = [];
    data::say(n, if name.starts_with("#") { name[1..] } else { name });               // names with # belong to the game, see together.goose
    var end = min(text.len, t.cap);
    if end < text.len { while end > 0 && text[end] & 0xc0 == 0x80 { end -= 1; } }      // never half a letter
    data::say(t, text[..end]);
    return session::Command.Say { what: what, to: to, mod: place_now(), name: n, value: value, at: fine_of(at), text: t };
}
export "mx_tell" fn api_tell(player: i32, text: const u8[:]) { order(say_order(session::Talk.Tell, player_of(player), "", 0.0, agon::Pos { .. }, text)); }
export "mx_note" fn api_note(player: i32, name: const u8[:], v: f64, at: agon::Pos, text: const u8[:]) { order(say_order(session::Talk.Note, player_of(player), name, v, at, text)); }
fn sound_name(all: Reach&, name: const u8[:]) -> u8[..96] {
    let own = full_name(name);
    if data::has(all.d, "sounds", own) { return own; }
    if !data::has(all.d, "sounds", name) { unknown("sound", name); }
    var t: u8[..96] = [];
    data::say(t, name);
    return t;
}
export "mx_sound" fn api_sound(name: const u8[:], at: agon::Pos, volume: f32) { let all .= engine(); order(say_order(session::Talk.Sound, ALL_PLAYERS, "", volume, at, sound_name(all, name))); }
export "mx_move_player" fn api_move_player(player: i32, to: agon::Pos) {
    let all .= engine();
    for &p in session::people(all.s) { if player == EVERYONE || p.who.slot == player { order(session::Command.MovePlayer { who: p.who, to: fine_of(to) }); } }
}
var random_count: u32 = 0;                                        // in this tick
export "mx_random" fn api_random() -> f64 {                       // from seed and tick, so a replay gives the same
    let all .= engine();
    random_count += 1;
    return session::random(all.s, core::calm(core::stir(core::stir(0x4d6f6473, place_now()), random_count))) / 4294967296.0;
}
export "mx_save_point" fn api_save_point(name: const u8[:]) { let all .= engine(); if may_order() { session::save_point(all.s, name); } }
export "mx_go_back" fn api_go_back(name: const u8[:]) -> bool { let all .= engine(); return may_order() && session::go_back(all.s, name); }

// ── the screen ──────────────────────────────────────────────────────────────────────────

struct Panel { key: u64 = 0, high: f32 = 0.0, folded: bool = false }
var panels: Panel[>..] = [];                                      // how high the rows of each card were in the last frame: a card needs this before its rows
var open_card: u64 = 0;           var card_high: f32 = 0.0;       var card_loose = false;     // loose: made for rows that stand outside a card
var cards_x: f32 = 0.0;           var cards_y: f32 = 0.0;         var cards_top: f32 = 0.0;
let CARD: f32 = 260.0;                                            // how wide, in points
let TITLE: f32 = 56.0;
let ROW: f32 = 56.0;                                              // 48 points for a finger and 8 between two (docs/UI_SPEC.md §5)
var beside = core::Rect { .. };    var beside_known = false;      // the part of the screen that no page hides, see room()
fn is_free(c: core::Rect) -> bool {                               // a page that is open comes first: a panel that would cover it waits
    let p = page_at;
    if c.x < p.x + p.w && c.x + c.w > p.x && c.y < p.y + p.h && c.y + c.h > p.y { return false; }
    let r = beside;
    return !beside_known || c.x >= r.x && c.y >= r.y && c.x + c.w <= r.x + r.w && c.y + c.h <= r.y + r.h;
}
fn on_screen() -> bool { return turn >= 0 && phase == Phase.Screen; }
fn begin_card(all: Reach&, title: const u8[:], loose: bool) -> bool {
    if !on_screen() { return false; }
    end_card(all);
    let h = core::hash_of(str(coded[turn].id, "\n", title));
    var key: u64 = 1;
    for i in 7 { key = key << 8 | h.bytes[i]; }
    let top = if title.len > 0 { TITLE } else { 8.0 as f32 };
    var high = top + ROW + 8.0;
    var folded = false;
    for &p in panels { if p.key == key { folded = p.folded; high = if folded { TITLE } else { top + p.high + 8.0 }; } }
    let area = host::screen();
    if cards_y > cards_top && cards_y + high > area.h { cards_x += CARD + 8.0; cards_y = cards_top; }          // the next column
    if cards_x + CARD > area.w { return false; }
    high = min(high, area.h - cards_y);                           // higher than the screen: its end is cut off
    let place = core::Rect { x: cards_x, y: cards_y, w: CARD, h: high };
    if !is_free(place) { return false; }
    cards_y += high + 8.0;
    if !ui::card(all.u, place, title) { fold(key, !folded); return false; }                                  // its cross: only the title stays, or it opens again
    if folded { ui::card_end(all.u); return false; }
    open_card = key;
    card_high = 0.0;
    card_loose = loose;
    return true;
}
fn panel(key: u64) -> i64 {
    for i in panels.len { if panels[i].key == key { return i; } }
    if panels.len > 200 { panels.clear(); }
    panels.push(Panel { key: key, high: ROW });
    return panels.len - 1;
}
fn fold(key: u64, folded: bool) { let at = panel(key); panels[at].folded = folded; }
fn end_card(all: Reach&) {
    if open_card == 0 { return; }
    ui::card_end(all.u);
    let at = panel(open_card);
    panels[at].high = card_high;
    open_card = 0;
}
fn row(all: Reach&, high: f32) -> bool {
    if !on_screen() || (open_card == 0 && !begin_card(all, "", true)) { return false; }
    card_high += high;
    return true;
}
fn label_high(text: const u8[:]) -> f32 {                         // long lines go on below: about 28 letters fit side by side
    var lines: i64 = 0;
    for line in split(text, '\n') { lines += 1 + max(letters(line) - 1, 0) / 28; }
    return lines as f32 * 32.0 + 4.0;
}
fn letters(text: const u8[:]) -> i64 { var n: i64 = 0; for c in text { if c & 0xc0 != 0x80 { n += 1; } } return n; }
export "mx_ui_card" fn api_card(title: const u8[:]) -> bool { let all .= engine(); return begin_card(all, title, false); }
export "mx_ui_end" fn api_card_end() { let all .= engine(); if !card_loose { end_card(all); } }
export "mx_ui_label" fn api_label(text: const u8[:]) { let all .= engine(); if row(all, label_high(text)) { ui::label(all.u, text); } }
export "mx_ui_button" fn api_button(text: const u8[:]) -> bool { let all .= engine(); return row(all, ROW) && ui::button(all.u, text); }
export "mx_ui_toggle" fn api_toggle(text: const u8[:], on: bool&) -> bool { let all .= engine(); return row(all, ROW) && ui::toggle(all.u, text, on); }
export "mx_ui_slider" fn api_slider(text: const u8[:], v: f32&, lo: f32, hi: f32) -> bool { let all .= engine(); return row(all, ROW + 14.0) && ui::slider(all.u, text, v, lo, hi); }
fn opaque(color: u32) -> u32 { return if color >> 24 == 0 { color | 0xff000000 } else { color }; }                   // 0xRRGGBB, or 0xAARRGGBB
export "mx_line" fn api_line(a: agon::Pos, b: agon::Pos, color: u32) { let all .= engine(); if on_screen() { ui::line(all.u, to_anchor(all.view, a), to_anchor(all.view, b), opaque(color)); } }
export "mx_ring" fn api_ring(at: agon::Pos, normal: agon::Dir, radius: f32, color: u32) {
    let all .= engine();
    if on_screen() { ui::ring(all.u, to_anchor(all.view, at), unit_vector(normal, float3 { 0.0, 1.0, 0.0 }), radius, opaque(color)); }
}
export "mx_text_at" fn api_text_at(at: agon::Pos, text: const u8[:]) { let all .= engine(); if on_screen() { ui::text_at(all.u, to_anchor(all.view, at), text); } }
export "mx_light" fn api_light(at: agon::Pos, color: u32, lumens: f32) { let all .= engine(); if on_screen() { render::lamp(all.r, to_anchor(all.view, at), opaque(color), lumens); } }
export "mx_play" fn api_play(name: const u8[:], at: agon::Pos, volume: f32) { let all .= engine(); if on_screen() { audio::play(all.a, sound_name(all, name), fine_of(at).cell, volume); } }
export "mx_send" fn api_send(name: const u8[:], v: f64, at: agon::Pos, text: const u8[:]) {
    let all .= engine();
    if turn >= 0 && phase != Phase.World { session::submit(all.s, say_order(session::Talk.Message, WORLD, name, v, at, text)); }
}
