// mods/sdk/agon.goose: everything a mod can ask of Agon and everything it can do, version 1. docs/MODDING.md is the guide.
// Nothing to import and nothing to register: write a function with a known name (on_tick, on_ui, …) into world.goose or screen.goose and
// the game calls it. Places are in metres, temperatures in kelvin, speeds in metres per second, volumes in litres.
// The lines with mx_ are the way into the engine. Mods use the functions below them.
namespace agon;

// ── Places ──────────────────────────────────────────────────────────────────────────────
struct Pos { x: f64 = 0.0, y: f64 = 0.0, z: f64 = 0.0 }   // metres; works anywhere in the endless world
struct Dir { x: f32 = 0.0, y: f32 = 0.0, z: f32 = 0.0 }   // a direction, a size, or a speed in m/s
fn pos(x: f64, y: f64, z: f64) -> Pos { return Pos { x: x, y: y, z: z }; }
fn dir(x: f32, y: f32, z: f32) -> Dir { return Dir { x: x, y: y, z: z }; }
fn above(p: Pos, metres: f64) -> Pos { return Pos { x: p.x, y: p.y + metres, z: p.z }; }
fn moved(p: Pos, by: Dir) -> Pos { return Pos { x: p.x + by.x, y: p.y + by.y, z: p.z + by.z }; }

// ── Reading the world (world.goose and screen.goose) ────────────────────────────────────
// A material by number. material("water") gives it; its values are read with value().
struct Material { id: u32 = 0 }
// What is at one place: look() gives it. fill is 0 to 1; solid is true for everything that does not flow.
struct Cell { material: Material, temperature: f32, voltage: f32, fill: f32, pressure: f32, solid: bool, speed: Dir }
// What a ray met: ray() fills it in.
struct Hit { at: Pos = Pos { .. }, normal: Dir = Dir { .. }, distance: f32 = 0.0, material: Material = Material { .. } }
// One player. host is true for the one whose device calculates the world.
struct Player { id: i32 = 0, name: u8[..24] = "", at: Pos = Pos { .. }, looking: Dir = Dir { .. }, host: bool = false }
// An electric or logic part. kind is its name in parts/, up the direction its top points to.
struct Part { id: i64 = 0, kind: u8[..48] = "", at: Pos = Pos { .. }, up: Dir = Dir { .. } }
extern fn mx_material(name: const u8[:]) -> u32;
extern fn mx_value(m: u32, field: const u8[:]) -> f64;
extern fn mx_look(at: Pos) -> Cell;
extern fn mx_surface(at: Pos) -> f32;
extern fn mx_ray(from: Pos, along: Dir, reach: f32, hit: Hit&) -> bool;
extern fn mx_rule(name: const u8[:]) -> f64;
extern fn mx_setting(name: const u8[:]) -> f64;
extern fn mx_player_count() -> i32;
extern fn mx_player(index: i32, out: Player&);
extern fn mx_part_count(kind: const u8[:]) -> i32;
extern fn mx_part(kind: const u8[:], index: i32, out: Part&);
extern fn mx_log(text: const u8[:]);
// The number of a material: material("honey"). A short name means your own mod first, then the base game.
fn material(name: const u8[:]) -> Material { return Material { id: mx_material(name) }; }
// Any field of a material as a number, in SI units: value(material("water"), "viscosity").
fn value(m: Material, field: const u8[:]) -> f64 { return mx_value(m.id, field); }
// What is at a place: material, temperature, voltage and so on. Four ticks old (67 ms), because the graphics chip calculates it.
fn look(at: Pos) -> Cell { return mx_look(at); }
// Metres to the nearest solid surface. Negative: the place is inside something solid.
fn surface(at: Pos) -> f32 { return mx_surface(at); }
// Looks from a place along a direction, at most `reach` metres far. True: `hit` says what is there.
// var hit = agon::Hit { .. };  if agon::ray(p.at, p.looking, 50.0, hit) { … }
fn ray(from: Pos, along: Dir, reach: f32, hit: Hit&) -> bool { return mx_ray(from, along, reach, hit); }
// A rule of the world: rule("gravity"), rule("air_temperature").
fn rule(name: const u8[:]) -> f64 { return mx_rule(name); }
// A setting of this mod from mod.json. A switch is 1 or 0, a choice the number of the chosen word, from 0.
fn setting(name: const u8[:]) -> f64 { return mx_setting(name); }
// Every player: agon::each_player() { p => agon::tell(p.id, "Hello ", p.name); }
fn each_player<F>() { for i in mx_player_count() { var p = Player { .. }; mx_player(i as i32, p); F(p); } }
// Every part of a kind that is near a player: agon::each_part("lamp") { p => … }
fn each_part<F>(kind: const u8[:]) { for i in mx_part_count(kind) { var p = Part { .. }; mx_part(kind, i as i32, p); F(p); } }
// Writes a line into the mod log (Mods → Make → Log). print() does the same.
fn log<A>(a: A) { var t: u8[>..] = []; format(t, a); mx_log(t); }
fn log<A, B>(a: A, b: B) { var t: u8[>..] = []; format(t, a, b); mx_log(t); }
// Kelvin to degrees Celsius: 293.15 → 20.
fn celsius(kelvin: f32) -> f32 { return kelvin - 273.15; }
// To the nearest whole number.
fn round(v: f32) -> i32 { return (v + (if v < 0.0 { -0.5 } else { 0.5 })) as i32; }

// ── Changing the world (world.goose only) ───────────────────────────────────────────────
// What build, start and put give back. Keep it in State: it stays valid in saves and when another player becomes the host.
struct ShapeId { id: i64 = 0 }
struct EffectId { id: i64 = 0 }
struct PieceId { id: i64 = 0 }
// Sizes in metres. `round` rounds the edges of a block. There is no smallest and no largest size.
// agon::build(agon::Shape.Ball { radius: 2.0 }, at, "glass")
enum Shape { Ball { radius: f32 }, Block { size: Dir, round: f32 }, Tube { radius: f32, length: f32 }, Ring { radius: f32, thickness: f32 } }
// An effect that lasts until stop(). Better than calling heat() sixty times a second: it is sent to the other players once.
// agon::start(agon::Effect.Heat { radius: 1.0, kelvin_per_second: 50.0 }, at)
enum Effect {
    Heat { radius: f32, kelvin_per_second: f32 },
    Wind { radius: f32, speed: Dir },
    Pull { radius: f32, strength: f32 },
    Spring { radius: f32, material: Material, litres_per_second: f32, kelvin: f32 },
    Drain { radius: f32, litres_per_second: f32 },
}
extern fn mx_pour(at: Pos, radius: f32, m: u32, kelvin: f32, speed: Dir);
extern fn mx_take(at: Pos, radius: f32);
extern fn mx_turn(at: Pos, radius: f32, m: u32);
extern fn mx_heat(at: Pos, radius: f32, kelvin: f32);
extern fn mx_charge(at: Pos, radius: f32, volts: f32);
extern fn mx_push(at: Pos, radius: f32, speed: Dir);
extern fn mx_set_value(m: u32, field: const u8[:], v: f64);
extern fn mx_set_rule(name: const u8[:], v: f64);
extern fn mx_build(s: Shape, at: Pos, m: u32) -> i64;
extern fn mx_carve(s: Shape, at: Pos) -> i64;
extern fn mx_remove(id: i64);
extern fn mx_start(e: Effect, at: Pos) -> i64;
extern fn mx_stop(id: i64);
extern fn mx_place(kind: const u8[:], at: Pos, up: Dir) -> i64;
extern fn mx_put(name: const u8[:], at: Pos, degrees: f64) -> i64;
extern fn mx_pause(on: bool);
extern fn mx_volts(part: i64, pin: const u8[:]) -> f32;
extern fn mx_set_volts(part: i64, pin: const u8[:], v: f32);
extern fn mx_knob(part: i64, name: const u8[:]) -> f32;
extern fn mx_set_knob(part: i64, name: const u8[:], v: f32);
extern fn mx_wire(a: i64, pin_a: const u8[:], b: i64, pin_b: const u8[:]);
extern fn mx_tell(player: i32, text: const u8[:]);
extern fn mx_move_player(player: i32, to: Pos);
extern fn mx_note(player: i32, name: const u8[:], v: f64, at: Pos, text: const u8[:]);
extern fn mx_random() -> f64;
extern fn mx_save_point(name: const u8[:]);
extern fn mx_go_back(name: const u8[:]) -> bool;
extern fn mx_sound(name: const u8[:], at: Pos, volume: f32);
// Every player, for tell() and note().
let ALL: i32 = -1;
// Puts matter into a ball. kelvin is its temperature (293 is a warm room), speed how it flies off.
fn pour(at: Pos, radius: f32, name: const u8[:], kelvin: f32 = 293.0, speed: Dir = Dir { .. }) { mx_pour(at, radius, mx_material(name), kelvin, speed); }
// Takes away everything loose inside a ball.
fn take(at: Pos, radius: f32) { mx_take(at, radius); }
// Turns everything inside a ball into another material.
fn turn(at: Pos, radius: f32, name: const u8[:]) { mx_turn(at, radius, mx_material(name)); }
// Makes everything inside a ball so many kelvin warmer. Negative cools.
fn heat(at: Pos, radius: f32, kelvin: f32) { mx_heat(at, radius, kelvin); }
// Puts everything inside a ball under a voltage.
fn charge(at: Pos, radius: f32, volts: f32) { mx_charge(at, radius, volts); }
// Adds a speed to everything inside a ball.
fn push(at: Pos, radius: f32, speed: Dir) { mx_push(at, radius, speed); }
// Changes a field of a material for everyone, from now on: set_value(material("water"), "viscosity", 0.01).
fn set_value(m: Material, field: const u8[:], v: f64) { mx_set_value(m.id, field, v); }
// Changes a rule of the world: set_rule("gravity", 1.62).
fn set_rule(name: const u8[:], v: f64) { mx_set_rule(name, v); }
// Adds a solid shape to the world.
fn build(s: Shape, at: Pos, name: const u8[:]) -> ShapeId { return ShapeId { id: mx_build(s, at, mx_material(name)) }; }
// Cuts a shape out of the world. A radius of 2 km digs a valley and costs no more than one of 2 cm.
fn carve(s: Shape, at: Pos) -> ShapeId { return ShapeId { id: mx_carve(s, at) }; }
// Takes back what build() or carve() did.
fn remove(s: ShapeId) { mx_remove(s.id); }
// Starts an effect that lasts.
fn start(e: Effect, at: Pos) -> EffectId { return EffectId { id: mx_start(e, at) }; }
// Ends it.
fn stop(e: EffectId) { mx_stop(e.id); }
// Places a part from parts/ and gives it back: let lamp = agon::place("lamp", at);
fn place(kind: const u8[:], at: Pos, up: Dir = Dir { x: 0.0, y: 1.0, z: 0.0 }) -> Part { return Part { id: mx_place(kind, at, up), at: at, up: up }; }
// Takes a part away.
fn remove(p: Part) { mx_remove(p.id); }
fn put(name: const u8[:], at: Pos, degrees: f64 = 0.0) -> PieceId { return PieceId { id: mx_put(name, at, degrees) }; }   // a saved piece from builds/
fn remove(p: PieceId) { mx_remove(p.id); }
fn pause(on: bool) { mx_pause(on); }                                  // matter and circuits stand still, building goes on
// The voltage of a pin of a part: volts(p, "power").
fn volts(p: Part, pin: const u8[:]) -> f32 { return mx_volts(p.id, pin); }
// Drives a pin with a voltage, like a source that is connected to it.
fn set_volts(p: Part, pin: const u8[:], v: f32) { mx_set_volts(p.id, pin, v); }
// The position of a knob of a part.
fn knob(p: Part, name: const u8[:]) -> f32 { return mx_knob(p.id, name); }
// Turns a knob.
fn set_knob(p: Part, name: const u8[:], v: f32) { mx_set_knob(p.id, name, v); }
// Connects two pins with a wire: wire(battery, "plus", lamp, "power").
fn wire(a: Part, pin_a: const u8[:], b: Part, pin_b: const u8[:]) { mx_wire(a.id, pin_a, b.id, pin_b); }
// Shows a line of text to a player, or to agon::ALL.
fn tell<A>(player: i32, a: A) { var t: u8[>..] = []; format(t, a); mx_tell(player, t); }
fn tell<A, B>(player: i32, a: A, b: B) { var t: u8[>..] = []; format(t, a, b); mx_tell(player, t); }
fn tell<A, B, C>(player: i32, a: A, b: B, c: C) { var t: u8[>..] = []; format(t, a, b, c); mx_tell(player, t); }
// Puts a player somewhere else.
fn move_player(player: i32, to: Pos) { mx_move_player(player, to); }
// A message from the world to the screens: on_note() in screen.goose of this mod gets it.
fn note(player: i32, name: const u8[:], v: f64 = 0.0, at: Pos = Pos { .. }, text: const u8[:] = "") { mx_note(player, name, v, at, text); }
// A random number. The same on every device and in every replay.
fn random(lo: f64 = 0.0, hi: f64 = 1.0) -> f64 { return lo + (hi - lo) * mx_random(); }
// Remembers the world as it is now, under a name.
fn save_point(name: const u8[:]) { mx_save_point(name); }
// Makes the world as it was at that save point, after this tick. False: there is no such save point.
fn go_back(name: const u8[:]) -> bool { return mx_go_back(name); }
// A sound from sounds/ at a place. Every player near it hears it.
fn sound(name: const u8[:], at: Pos, volume: f32 = 1.0) { mx_sound(name, at, volume); }

// ── What handlers receive ───────────────────────────────────────────────────────────────
// The time in the world. number counts the ticks, seconds is their time.
struct Tick { number: i64 = 0, seconds: f64 = 0.0, step: f64 = 0.0 }           // step is 1/60 s
// What a player is about to do, in on_action().
enum Doing {
    Add, Remove, Smooth, Sharpen, Flatten, Grab, Paint, Pour, Take, Heat, Charge, Push,   // strokes: asked again for every point
    Change, Move, Copy, PlacePiece, PlacePart, RemovePart, Wire, TurnKnob, NewMaterial, EditMaterial, EditRule, Undo, Redo, Pause, Use,
}
// One thing a player is about to do. Change it, or answer false to refuse it.
struct Action { player: i32 = 0, doing: Doing = Doing.Use, at: Pos = Pos { .. }, radius: f32 = 0.0, amount: f32 = 0.0, material: Material = Material { .. }, tool: u8[..48] = "" }
enum Phase { Solid, Liquid, Gas, Plasma }
// What happened in the world, in on_event(). Four ticks old.
enum Event {
    PhaseChanged { at: Pos, material: Material, was: Phase, now: Phase },
    CaughtFire { at: Pos, material: Material },
    Hit { at: Pos, material: Material, force: f32 },
    Broke { at: Pos, material: Material, size: f32 },   // metres: a snapped twig, a collapsing hillside
    PinChanged { part: i64, volts: f32 },
    PlayerJoined { player: i32 },
    PlayerLeft { player: i32 },
}
// Between screen and world, in on_message() and on_note(). `from` is the player.
struct Message { from: i32 = 0, name: u8[..24] = "", value: f64 = 0.0, at: Pos = Pos { .. }, text: u8[..120] = "" }

// ── The screen (screen.goose only) ──────────────────────────────────────────────────────
enum Mode { Build, Paint, Logic, Play }
// One drawn picture: its time, whose screen it is (me), and the place under the finger or mouse, if there is one (pointing).
struct Frame { seconds: f64 = 0.0, step: f32 = 0.0, me: i32 = 0, mode: Mode = Mode.Build, pointing: bool = false, pointer: Pos = Pos { .. }, width: f32 = 0.0, height: f32 = 0.0 }
// Where on_ui() draws. The functions with `ui` as first parameter are written ui.label(…), ui.button(…).
struct Ui { row: i32 = 0 }
// The camera, in on_camera(). Change it as you like.
struct Camera { at: Pos = Pos { .. }, looking: Dir = Dir { .. }, up: Dir = Dir { .. }, view_angle: f32 = 60.0 }
// What fingers, keys and the mouse do, in on_input().
enum Gesture { Tap, Hold, Drag, Pinch, Twist, KeyDown, KeyUp, Wheel }
// x and y go from 0 to 1 across the screen, from the top left. amount: how far a pinch, twist or wheel went.
struct Input { gesture: Gesture = Gesture.Tap, fingers: i32 = 1, x: f32 = 0.0, y: f32 = 0.0, amount: f32 = 0.0, key: u8[..16] = "" }
enum StrokeStep { Start, Move, End }
// A tool of this mod in use, in on_tool().
struct Stroke { tool: u8[..48] = "", step: StrokeStep = StrokeStep.Start, at: Pos = Pos { .. }, normal: Dir = Dir { .. }, radius: f32 = 0.0, pressure: f32 = 1.0 }
extern fn mx_ui_card(title: const u8[:]) -> bool;
extern fn mx_ui_end();
extern fn mx_ui_label(text: const u8[:]);
extern fn mx_ui_button(text: const u8[:]) -> bool;
extern fn mx_ui_toggle(text: const u8[:], on: bool&) -> bool;
extern fn mx_ui_slider(text: const u8[:], v: f32&, lo: f32, hi: f32) -> bool;
extern fn mx_line(a: Pos, b: Pos, color: u32);
extern fn mx_ring(at: Pos, normal: Dir, radius: f32, color: u32);
extern fn mx_text_at(at: Pos, text: const u8[:]);
extern fn mx_light(at: Pos, color: u32, lumens: f32);
extern fn mx_play(name: const u8[:], at: Pos, volume: f32);
extern fn mx_send(name: const u8[:], v: f64, at: Pos, text: const u8[:]);
// A card with a title: ui.card("Honey") { ui.label("sticky"); }
fn card<F>(ui: Ui&, title: const u8[:]) { if mx_ui_card(title) { F(); mx_ui_end(); } }
// A line of text: ui.label("Eruptions: ", count)
fn label<A>(ui: Ui&, a: A) { var t: u8[>..] = []; format(t, a); ui.row += 1; mx_ui_label(t); }
fn label<A, B>(ui: Ui&, a: A, b: B) { var t: u8[>..] = []; format(t, a, b); ui.row += 1; mx_ui_label(t); }
fn label<A, B, C>(ui: Ui&, a: A, b: B, c: C) { var t: u8[>..] = []; format(t, a, b, c); ui.row += 1; mx_ui_label(t); }
// A button. True in the moment it is tapped.
fn button(ui: Ui&, text: const u8[:]) -> bool { ui.row += 1; return mx_ui_button(text); }
// A switch. Changes `on` by itself; true in the moment it is tapped.
fn toggle(ui: Ui&, text: const u8[:], on: bool&) -> bool { ui.row += 1; return mx_ui_toggle(text, on); }
// A slider from lo to hi. Changes `v` by itself; true while it moves.
fn slider(ui: Ui&, text: const u8[:], v: f32&, lo: f32, hi: f32) -> bool { ui.row += 1; return mx_ui_slider(text, v, lo, hi); }
// A line in the world, for this frame. Colours are written 0xRRGGBB, or 0xAARRGGBB with how solid it is.
fn line(a: Pos, b: Pos, color: u32) { mx_line(a, b, color); }
// A ring around a place.
fn ring(at: Pos, normal: Dir, radius: f32, color: u32) { mx_ring(at, normal, radius, color); }
// Text at a place in the world.
fn text_at(at: Pos, text: const u8[:]) { mx_text_at(at, text); }
// A lamp at a place, for this frame. A candle has 12 lumens, a bright bulb 1500.
fn light(at: Pos, color: u32, lumens: f32) { mx_light(at, color, lumens); }
// A sound that only this player hears.
fn play(name: const u8[:], at: Pos, volume: f32 = 1.0) { mx_play(name, at, volume); }
// A message from this screen to the world: on_message() in world.goose of this mod gets it.
fn send(name: const u8[:], v: f64 = 0.0, at: Pos = Pos { .. }, text: const u8[:] = "") { mx_send(name, v, at, text); }
