# Contract: mod API version 1 (first draft)

Owner: WS2. Consumers: every mod, `mods/agon.base`, and the engine side in `src/mods/` that has to
provide the `mx_*` functions. Guide and rules: `docs/MODDING.md`.

This is the exact text that was type-checked with the pinned Goose v2026.6 during planning, together
with all examples in `docs/MODDING.md`. WS2 copies it to `mods/sdk/agon.goose`, adds doc comments and
freezes it in the contract sprint. Until API 1 is published with the first release, WS2 may still
change it; after that only additions are allowed (`docs/MODDING.md` §14).

How to read it:

- `mx_*` functions are implemented by the engine as `export fn` in `src/mods/bridge.goose`. The mod
  unit binds to them as `extern fn`. They only run while the engine program is at rest
  (`docs/ARCHITECTURE.md` §5.3).
- Mods never see `mx_*`; the loader rejects them, like any other `extern`, in mod source.
- Functions with a type parameter (`<F>`, `<A, B>`) are plain Goose generics: `each_player() { p => … }`
  and `label("Count: ", n)` cost nothing at run time.
- Functions that change the world turn into session commands (`docs/MULTIPLAYER.md` §4). In
  `screen.goose` the loader does not offer them.
- The table after the code says which engine function stands behind each call. During planning all of them
  were written once as a throwaway test against the contracts of `docs/ARCHITECTURE.md` §10 and
  type-checked: nothing is missing for this API.

```goose
// mods/sdk/agon.goose
namespace agon;

// ── Places ──────────────────────────────────────────────────────────────────────────────
struct Pos { x: f64 = 0.0, y: f64 = 0.0, z: f64 = 0.0 }   // metres; works anywhere in the endless world
struct Dir { x: f32 = 0.0, y: f32 = 0.0, z: f32 = 0.0 }   // a direction, a size, or a speed in m/s
fn pos(x: f64, y: f64, z: f64) -> Pos { return Pos { x: x, y: y, z: z }; }
fn dir(x: f32, y: f32, z: f32) -> Dir { return Dir { x: x, y: y, z: z }; }
fn above(p: Pos, metres: f64) -> Pos { return Pos { x: p.x, y: p.y + metres, z: p.z }; }
fn moved(p: Pos, by: Dir) -> Pos { return Pos { x: p.x + by.x, y: p.y + by.y, z: p.z + by.z }; }

// ── Reading the world (world.goose and screen.goose) ────────────────────────────────────
struct Material { id: u32 = 0 }
struct Cell { material: Material, temperature: f32, voltage: f32, fill: f32, pressure: f32, solid: bool, speed: Dir }
struct Hit { at: Pos = Pos { .. }, normal: Dir = Dir { .. }, distance: f32 = 0.0, material: Material = Material { .. } }
struct Player { id: i32 = 0, name: u8[..24] = "", at: Pos = Pos { .. }, looking: Dir = Dir { .. }, host: bool = false }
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
fn material(name: const u8[:]) -> Material { return Material { id: mx_material(name) }; }
fn value(m: Material, field: const u8[:]) -> f64 { return mx_value(m.id, field); }
fn look(at: Pos) -> Cell { return mx_look(at); }
fn surface(at: Pos) -> f32 { return mx_surface(at); }
fn ray(from: Pos, along: Dir, reach: f32, hit: Hit&) -> bool { return mx_ray(from, along, reach, hit); }
fn rule(name: const u8[:]) -> f64 { return mx_rule(name); }
fn setting(name: const u8[:]) -> f64 { return mx_setting(name); }
fn each_player<F>() { for i in mx_player_count() { var p = Player { .. }; mx_player(i as i32, p); F(p); } }
fn each_part<F>(kind: const u8[:]) { for i in mx_part_count(kind) { var p = Part { .. }; mx_part(kind, i as i32, p); F(p); } }
fn log<A>(a: A) { var t: u8[>..] = []; format(t, a); mx_log(t); }
fn log<A, B>(a: A, b: B) { var t: u8[>..] = []; format(t, a, b); mx_log(t); }
fn celsius(kelvin: f32) -> f32 { return kelvin - 273.15; }
fn round(v: f32) -> i32 { return (v + (if v < 0.0 { -0.5 } else { 0.5 })) as i32; }

// ── Changing the world (world.goose only) ───────────────────────────────────────────────
struct ShapeId { id: i64 = 0 }
struct EffectId { id: i64 = 0 }
struct PieceId { id: i64 = 0 }
enum Shape { Ball { radius: f32 }, Block { size: Dir, round: f32 }, Tube { radius: f32, length: f32 }, Ring { radius: f32, thickness: f32 } }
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
let ALL: i32 = -1;
fn pour(at: Pos, radius: f32, name: const u8[:], kelvin: f32 = 293.0, speed: Dir = Dir { .. }) { mx_pour(at, radius, mx_material(name), kelvin, speed); }
fn take(at: Pos, radius: f32) { mx_take(at, radius); }
fn turn(at: Pos, radius: f32, name: const u8[:]) { mx_turn(at, radius, mx_material(name)); }
fn heat(at: Pos, radius: f32, kelvin: f32) { mx_heat(at, radius, kelvin); }
fn charge(at: Pos, radius: f32, volts: f32) { mx_charge(at, radius, volts); }
fn push(at: Pos, radius: f32, speed: Dir) { mx_push(at, radius, speed); }
fn set_value(m: Material, field: const u8[:], v: f64) { mx_set_value(m.id, field, v); }
fn set_rule(name: const u8[:], v: f64) { mx_set_rule(name, v); }
fn build(s: Shape, at: Pos, name: const u8[:]) -> ShapeId { return ShapeId { id: mx_build(s, at, mx_material(name)) }; }
fn carve(s: Shape, at: Pos) -> ShapeId { return ShapeId { id: mx_carve(s, at) }; }
fn remove(s: ShapeId) { mx_remove(s.id); }
fn start(e: Effect, at: Pos) -> EffectId { return EffectId { id: mx_start(e, at) }; }
fn stop(e: EffectId) { mx_stop(e.id); }
fn place(kind: const u8[:], at: Pos, up: Dir = Dir { x: 0.0, y: 1.0, z: 0.0 }) -> Part { return Part { id: mx_place(kind, at, up), at: at, up: up }; }
fn remove(p: Part) { mx_remove(p.id); }
fn put(name: const u8[:], at: Pos, degrees: f64 = 0.0) -> PieceId { return PieceId { id: mx_put(name, at, degrees) }; }   // a saved piece from builds/
fn remove(p: PieceId) { mx_remove(p.id); }
fn pause(on: bool) { mx_pause(on); }                                  // matter and circuits stand still, building goes on
fn volts(p: Part, pin: const u8[:]) -> f32 { return mx_volts(p.id, pin); }
fn set_volts(p: Part, pin: const u8[:], v: f32) { mx_set_volts(p.id, pin, v); }
fn knob(p: Part, name: const u8[:]) -> f32 { return mx_knob(p.id, name); }
fn set_knob(p: Part, name: const u8[:], v: f32) { mx_set_knob(p.id, name, v); }
fn wire(a: Part, pin_a: const u8[:], b: Part, pin_b: const u8[:]) { mx_wire(a.id, pin_a, b.id, pin_b); }
fn tell<A>(player: i32, a: A) { var t: u8[>..] = []; format(t, a); mx_tell(player, t); }
fn tell<A, B>(player: i32, a: A, b: B) { var t: u8[>..] = []; format(t, a, b); mx_tell(player, t); }
fn tell<A, B, C>(player: i32, a: A, b: B, c: C) { var t: u8[>..] = []; format(t, a, b, c); mx_tell(player, t); }
fn move_player(player: i32, to: Pos) { mx_move_player(player, to); }
fn note(player: i32, name: const u8[:], v: f64 = 0.0, at: Pos = Pos { .. }, text: const u8[:] = "") { mx_note(player, name, v, at, text); }
fn random(lo: f64 = 0.0, hi: f64 = 1.0) -> f64 { return lo + (hi - lo) * mx_random(); }
fn save_point(name: const u8[:]) { mx_save_point(name); }
fn go_back(name: const u8[:]) -> bool { return mx_go_back(name); }
fn sound(name: const u8[:], at: Pos, volume: f32 = 1.0) { mx_sound(name, at, volume); }

// ── What handlers receive ───────────────────────────────────────────────────────────────
struct Tick { number: i64 = 0, seconds: f64 = 0.0, step: f64 = 0.0 }           // step is 1/60 s
enum Doing {
    Add, Remove, Smooth, Sharpen, Flatten, Grab, Paint, Pour, Take, Heat, Charge, Push,   // strokes: asked again for every point
    Change, Move, Copy, PlacePiece, PlacePart, RemovePart, Wire, TurnKnob, NewMaterial, EditMaterial, EditRule, Undo, Redo, Pause, Use,
}
struct Action { player: i32 = 0, doing: Doing = Doing.Use, at: Pos = Pos { .. }, radius: f32 = 0.0, amount: f32 = 0.0, material: Material = Material { .. }, tool: u8[..48] = "" }
enum Phase { Solid, Liquid, Gas, Plasma }
enum Event {
    PhaseChanged { at: Pos, material: Material, was: Phase, now: Phase },
    CaughtFire { at: Pos, material: Material },
    Hit { at: Pos, material: Material, force: f32 },
    Broke { at: Pos, material: Material, size: f32 },   // metres: a snapped twig, a collapsing hillside
    PinChanged { part: i64, volts: f32 },
    PlayerJoined { player: i32 },
    PlayerLeft { player: i32 },
}
struct Message { from: i32 = 0, name: u8[..24] = "", value: f64 = 0.0, at: Pos = Pos { .. }, text: u8[..120] = "" }

// ── The screen (screen.goose only) ──────────────────────────────────────────────────────
enum Mode { Build, Paint, Logic, Play }
struct Frame { seconds: f64 = 0.0, step: f32 = 0.0, me: i32 = 0, mode: Mode = Mode.Build, pointing: bool = false, pointer: Pos = Pos { .. }, width: f32 = 0.0, height: f32 = 0.0 }
struct Ui { row: i32 = 0 }
struct Camera { at: Pos = Pos { .. }, looking: Dir = Dir { .. }, up: Dir = Dir { .. }, view_angle: f32 = 60.0 }
enum Gesture { Tap, Hold, Drag, Pinch, Twist, KeyDown, KeyUp, Wheel }
struct Input { gesture: Gesture = Gesture.Tap, fingers: i32 = 1, x: f32 = 0.0, y: f32 = 0.0, amount: f32 = 0.0, key: u8[..16] = "" }
enum StrokeStep { Start, Move, End }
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
fn card<F>(ui: Ui&, title: const u8[:]) { if mx_ui_card(title) { F(); mx_ui_end(); } }
fn label<A>(ui: Ui&, a: A) { var t: u8[>..] = []; format(t, a); ui.row += 1; mx_ui_label(t); }
fn label<A, B>(ui: Ui&, a: A, b: B) { var t: u8[>..] = []; format(t, a, b); ui.row += 1; mx_ui_label(t); }
fn label<A, B, C>(ui: Ui&, a: A, b: B, c: C) { var t: u8[>..] = []; format(t, a, b, c); ui.row += 1; mx_ui_label(t); }
fn button(ui: Ui&, text: const u8[:]) -> bool { ui.row += 1; return mx_ui_button(text); }
fn toggle(ui: Ui&, text: const u8[:], on: bool&) -> bool { ui.row += 1; return mx_ui_toggle(text, on); }
fn slider(ui: Ui&, text: const u8[:], v: f32&, lo: f32, hi: f32) -> bool { ui.row += 1; return mx_ui_slider(text, v, lo, hi); }
fn line(a: Pos, b: Pos, color: u32) { mx_line(a, b, color); }
fn ring(at: Pos, normal: Dir, radius: f32, color: u32) { mx_ring(at, normal, radius, color); }
fn text_at(at: Pos, text: const u8[:]) { mx_text_at(at, text); }
fn light(at: Pos, color: u32, lumens: f32) { mx_light(at, color, lumens); }
fn play(name: const u8[:], at: Pos, volume: f32 = 1.0) { mx_play(name, at, volume); }
fn send(name: const u8[:], v: f64 = 0.0, at: Pos = Pos { .. }, text: const u8[:] = "") { mx_send(name, v, at, text); }
```

## What stands behind each call

`r` is `mods::Reach` (`docs/ARCHITECTURE.md` §10.9). Places are converted with `Pos` → `core::FinePos`
(metres × 16, whole cell and 1/32768 parts), never through the camera. Sizes in metres become a level and a
number of cells of that level, so there is no largest or smallest size.

| Mod API | Engine |
| --- | --- |
| `material`, `value`, `set_value` | `matter::find`; `matter::recipe` with `data::get`; `Command.MaterialValue` with `data::field_of` |
| `look` | `matter::probe` |
| `surface`, `ray` | `world::distance`; `world::ray_from` |
| `rule`, `set_rule` | `session::rule`; `Command.Rule` with `session::rule_number` |
| `setting` | settings of the calling mod in `src/mods` |
| `each_player` | `session::people` |
| `each_part`, `volts`, `knob` | `logic::kind`, `parts`, `part`, `kind_name`; `pin`, `volts`; `knob`, `knob_value` |
| `pour`, `take`, `turn`, `heat`, `charge`, `push` | `Command.Matter` with a `matter::Brush` |
| `build`, `carve`, `remove` | `Command.AddShape`, `RemoveShape`, `RemovePart`, `RemovePiece` |
| `put`, `pause` | `Command.PlacePiece` with `session::learn`; `Command.Run` |
| `start`, `stop` | `Command.PlacePart`, `RemovePart`: a lasting effect is a part without a shape, of the kinds `effect_heat`, `effect_wind`, `effect_pull`, `effect_spring`, `effect_drain` in the base game's `parts/` |
| `place`, `wire`, `set_knob`, `set_volts` | `Command.PlacePart`, `Wire`, `Knob` with `logic::knob_number`, `Drive` |
| `tell`, `note`, `sound`, `send` | `Command.Say` with `Talk.Tell`, `Note`, `Sound`, `Message` |
| `move_player` | `Command.MovePlayer` |
| `random`, `save_point`, `go_back` | functions of `session` with the same meaning; `go_back` takes effect after the tick |
| `log` | mod log in `src/mods`, `host::log` |
| `ui.*`, `line`, `ring`, `text_at` | `ui` functions with the same names; the bridge lays out cards |
| `light`, `play` | `render::lamp`, `audio::play` |

| Handler | Fed from |
| --- | --- |
| `on_action` | `session::orders`; for points of a stroke `session::stroke`; the answer goes into the order or `refused` |
| `on_event` | `session::events`, the list `signals`, orders `Join` and `Leave` |
| `on_part` | `logic::parts` for the kinds of this mod, `session::people` |
| `on_message`, `on_note` | `session::talk` and the orders of the open tick |
| `on_input` | `build::gestures`; the answer goes into `used` |
| `on_tool` | `build::strokes`, `build::tool_name` |
| `on_frame`, `on_ui`, `on_camera` | `host`, `build::pointer`, `Builder.mode`, `session::me`; `Reach.view` |

Rules for the bridge:

- **Whose turn it is.** Before each handler the dispatcher calls `mx_begin(mod)`, which the loader generates
  and mods never see. From it come the mod's own settings, short names, log, cost, and the sender of its
  commands and messages. A message or note only reaches the same mod. To use another mod, call its
  functions.
- **Ids are real at once.** Shapes, parts, pieces and effects made by world code get their id from
  `session::reserve`. It stays valid in `State`, in saves and after another player took over as host. The
  upper 32 bits of a mod's id say what it is (1 shape, 2 part or effect, 4 piece), so that `remove` knows
  what to do.
- The bridge remembers the kinds of parts placed in the open tick, so that `wire` and `set_knob` work directly
  after `place`.
- An unknown name never stops a mod: the call does nothing and the mod log says once which name was wrong.
