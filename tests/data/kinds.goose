// tests/data/kinds.goose (WS2): structs for the kinds of other workstreams, as small as the examples of docs/MODDING.md need them, and
// the stand-in for the base game in tests/data/base/. Only for tests: the real ones belong to the owners of the kinds.
import std;
import vec;
import host;
import data;
import matter;
namespace kinds;

enum Direction { In, Out, Both }
enum Form { Ball { radius: f32 = 0.1 }, Block { size: f32[3] = [0.1; 3] }, Tube { radius: f32 = 0.1, length: f32 = 0.1 } }
struct Piece { form: Form = Form.Ball { .. }, material: u8[..48] = "iron" }
struct Pin { name: u8[..24] = "", way: Direction = Direction.Both }
struct Knob { name: u8[..24] = "", min: f32 = 0.0, max: f32 = 1.0, start: f32 = 0.0, unit: u8[..8] = "" }
enum Doing { Spring { material: u8[..48] = "water", litres_per_second: u8[..96] = "1" }, Heat { kelvin_per_second: u8[..96] = "0" } }
struct Act { does: Doing = Doing.Heat { .. }, at: u8[..24] = "" }
struct Part { name: u8[..32] = "", shape: Piece[..8] = [], pins: Pin[..8] = [], knobs: Knob[..8] = [], draws: f32 = 0.0, does: Act[..8] = [] }

enum Blend { Hard, Smooth }
struct Range { start: f32 = 0.1, min: f32 = 0.01, max: f32 = 10.0 }
struct Tool { name: u8[..32] = "", icon: u8[..24] = "", color: u32 = 0, kelvin_per_second: f32 = 0.0, radius: Range = Range { .. }, blend: Blend = Blend.Hard }

struct WorldRules { gravity: f32 = 9.81, air_temperature: f32 = 293.0, day_length: f32 = 1200.0 }
struct PlayerRules { jump_height: f32 = 1.0, walk_speed: f32 = 1.4 }
struct Sky { haze: f32 = 1.0, sun_size: f32 = 0.53 }
struct Eye { exposure: f32 = 0.0 }
struct Quality { rays: i32 = 1, scale: f32 = 1.0 }

enum Noise { None, White, Pink, Smooth, Ridge }
struct Sound { noise: Noise = Noise.None, low_pass: f32 = 20000.0, attack: f32 = 0.0, decay: f32 = 0.1, pitch: f32[2] = [1.0, 1.0], file: u8[..200] = "" }
struct Voice { name: u8[..48] = "", sound: u8[..48] = "" }
struct Sounds { of: Voice[..64] = [] }

struct Theme { accent: u32 = 0, corner: f32 = 8.0 }
struct Pie { slices: u8[..48][..16] = [] }
enum Widget { Label { text: u8[..48] = "" }, Slider { value: u8[..64] = "" }, Button { text: u8[..48] = "" } }
struct PanelRow { what: Widget = Widget.Label { .. }, sends: u8[..48] = "" }
struct Panel { title: u8[..32] = "", opens_from: u8[..24] = "", rows: PanelRow[..16] = [] }
struct Layer { noise: Noise = Noise.Smooth, size: f32 = 100.0, height: f32 = 1.0, where: u8[..96] = "" }
struct Cover { material: u8[..48] = "", depth: f32 = 1.0, below: f32 = 1.0e9 }
struct Terrain { name: u8[..32] = "", layers: Layer[..8] = [], covers: Cover[..8] = [] }
struct Key { name: u8[..32] = "", key: u8[..16] = "", sends: u8[..48] = "" }
struct Word { text: u8[..120] = "" }
struct Fish { name: u8[..24] = "fish", speed: f32 = 1.5, material: u8[..48] = "water" }
struct Piece_file { file: u8[..200] = "" }

fn metres() -> data::Field { return data::Field { unit: data::Unit.Metre }; }
fn describe<T>(v: const T&, field: const u8[:]) -> data::Field {
    for f in ["form.radius", "shape.form.radius", "shape.form.length", "shape.form.size", "radius.start", "radius.min", "radius.max", "jump_height", "layers.size", "layers.height", "covers.depth", "covers.below"] { if field == f { return metres(); } }
    if field == "draws" { return data::Field { unit: data::Unit.Watt, lo: 0.0 }; }
    if field == "gravity" { return data::Field { unit: data::Unit.MetrePerSecond2, lo: 0.0, hi: 300.0 }; }
    if field == "air_temperature" { return data::Field { unit: data::Unit.Kelvin, lo: 0.0 }; }
    if field == "day_length" || field == "attack" || field == "decay" { return data::Field { unit: data::Unit.Second, lo: 0.0 }; }
    if field == "walk_speed" { return data::Field { unit: data::Unit.MetrePerSecond, lo: 0.0 }; }
    if field == "sun_size" { return data::Field { unit: data::Unit.Degree, lo: 0.0, hi: 90.0 }; }
    return data::Field { .. };
}
fn refers<T>(v: const T&, field: const u8[:]) -> const u8[:] {
    if field == "shape.material" || field == "does.does.material" || field == "covers.material" || field == "of.name" { return "matter"; }
    if field == "of.sound" { return "sounds"; }
    return "?";
}

// Puts the stand-in base into Agon's own folder as "base/".
fn write_base() {
    assert(host::storage_write("base/matter/all.json", embed_file("base/matter.json")));
    assert(host::storage_write("base/parts/all.json", embed_file("base/parts.json")));
    assert(host::storage_write("base/tools/all.json", embed_file("base/tools.json")));
    assert(host::storage_write("base/rules/all.json", embed_file("base/rules.json")));
    assert(host::storage_write("base/light/all.json", embed_file("base/light.json")));
    assert(host::storage_write("base/sounds/all.json", embed_file("base/sounds.json")));
    assert(host::storage_write("base/ui/all.json", embed_file("base/ui.json")));
    assert(host::storage_write("base/terrain/all.json", embed_file("base/terrain.json")));
    assert(host::storage_write("base/controls/all.json", embed_file("base/controls.json")));
    assert(host::storage_write("base/text/en.json", embed_file("base/text_en.json")));
}
fn base() -> data::Source { return data::Source { id: "agon.base", version: "0.0.3", dir: "base" }; }
fn example(id: const u8[:]) -> data::Source {
    var s = data::Source { .. };
    data::say(s.id, id); s.version = "1.0.0";
    data::say(s.dir, "assets/examples/", id);
    return s;
}
fn show(d: const data::Store&) { for &p in data::problems(d) { print(data::source(d, p.source).id, " ", p.file, " line ", p.line, ": ", p.text); } }
