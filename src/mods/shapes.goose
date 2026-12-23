// src/mods/shapes.goose (WS2): what crosses between the engine and the code of mods. Both are programs of their own and see the same bytes, so
// every struct and enum here has the same text as in mods/sdk/agon.goose; scripts/check_moddable.py compares them.
namespace agon;

struct Pos { x: f64 = 0.0, y: f64 = 0.0, z: f64 = 0.0 }
struct Dir { x: f32 = 0.0, y: f32 = 0.0, z: f32 = 0.0 }
struct Material { id: u32 = 0 }
struct Cell { material: Material, temperature: f32, voltage: f32, fill: f32, pressure: f32, solid: bool, speed: Dir }
struct Hit { at: Pos = Pos { .. }, normal: Dir = Dir { .. }, distance: f32 = 0.0, material: Material = Material { .. } }
struct Player { id: i32 = 0, name: u8[..24] = "", at: Pos = Pos { .. }, looking: Dir = Dir { .. }, host: bool = false }
struct Part { id: i64 = 0, kind: u8[..48] = "", at: Pos = Pos { .. }, up: Dir = Dir { .. } }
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
struct Tick { number: i64 = 0, seconds: f64 = 0.0, step: f64 = 0.0 }
enum Doing {
    Add, Remove, Smooth, Sharpen, Flatten, Grab, Paint, Pour, Take, Heat, Charge, Push,
    Change, Move, Copy, PlacePiece, PlacePart, RemovePart, Wire, TurnKnob, NewMaterial, EditMaterial, EditRule, Undo, Redo, Pause, Use,
}
struct Action { player: i32 = 0, doing: Doing = Doing.Use, at: Pos = Pos { .. }, radius: f32 = 0.0, amount: f32 = 0.0, material: Material = Material { .. }, tool: u8[..48] = "" }
enum Phase { Solid, Liquid, Gas, Plasma }
enum Event {
    PhaseChanged { at: Pos, material: Material, was: Phase, now: Phase },
    CaughtFire { at: Pos, material: Material },
    Hit { at: Pos, material: Material, force: f32 },
    Broke { at: Pos, material: Material, size: f32 },
    PinChanged { part: i64, volts: f32 },
    PlayerJoined { player: i32 },
    PlayerLeft { player: i32 },
}
struct Message { from: i32 = 0, name: u8[..24] = "", value: f64 = 0.0, at: Pos = Pos { .. }, text: u8[..120] = "" }
enum Mode { Build, Paint, Logic, Play }
struct Frame { seconds: f64 = 0.0, step: f32 = 0.0, me: i32 = 0, mode: Mode = Mode.Build, pointing: bool = false, pointer: Pos = Pos { .. }, width: f32 = 0.0, height: f32 = 0.0 }
struct Ui { row: i32 = 0 }
struct Camera { at: Pos = Pos { .. }, looking: Dir = Dir { .. }, up: Dir = Dir { .. }, view_angle: f32 = 60.0 }
enum Gesture { Tap, Hold, Drag, Pinch, Twist, KeyDown, KeyUp, Wheel }
struct Input { gesture: Gesture = Gesture.Tap, fingers: i32 = 1, x: f32 = 0.0, y: f32 = 0.0, amount: f32 = 0.0, key: u8[..16] = "" }
enum StrokeStep { Start, Move, End }
struct Stroke { tool: u8[..48] = "", step: StrokeStep = StrokeStep.Start, at: Pos = Pos { .. }, normal: Dir = Dir { .. }, radius: f32 = 0.0, pressure: f32 = 1.0 }
