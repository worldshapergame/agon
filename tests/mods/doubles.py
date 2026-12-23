"""Doubles for the packages that mods reach through the bridge (WS2): the stand-ins of scripts/contracts.py with other bodies in some functions.
They print what arrives and answer with values that cannot be mixed up. For tests/mods/bridge_test.py."""
import re

SESSION = '''
struct Section { name: u8[..64] = "", at: i64 = 0, len: i64 = 0 }
var double_tick: i64 = 100;       var double_id: u32 = 0x80000000;
var double_orders: Order[>..] = [];   var coming: Order[>..] = [];    // of the open tick, and of the next one
var double_talk: Order[>..] = [];     var notes: Order[>..] = [];
var double_events: matter::Event[>..] = [];   var coming_events: matter::Event[>..] = [];   var double_entries: Entry[>..] = [];
var sections: Section[>..] = [];  var kept_bytes: u8[>..] = [];       // of the world that is open
var stored: Section[>..] = [];                                        // a snapshot of the list; the bytes are only ever added
var people_here = [Person { who: core::PlayerId { slot: 0 }, name: "Ana", hosting: true, at: core::FinePos { cell: core::CellPos { x: 32, y: 0, z: -16 } }, look: [16384, 0] },
                   Person { who: core::PlayerId { slot: 3 }, name: "Ben", at: core::FinePos { cell: core::CellPos { x: 3200, y: 0, z: 0 }, sub: [16384, 0, 0] }, look: [0, 8192] }];

fn by(slot: u8, c: Command) -> Order { return Order { tick: double_tick, from: core::PlayerId { slot: slot }, command: c }; }
fn feed(c: Command) { coming.push(by(3, c)); }
fn cell(x: i64) -> core::FinePos { return core::FinePos { cell: core::CellPos { x: x, y: 32, z: 48 } }; }
fn feed_orders(which: const u8[:]) {
    let brush = Stroke { tool: 2, act: Act.Smooth, recipe: 21, level: 1, radius: 8 << 16, amount: 32768 };
    let edit = world::Edit { shape: world::EditShape.Ball { r: 4 << 16 }, at: cell(160), recipe: 3 };
    let there = world::Piece { at: cell(480) };
    if which == "far" { feed(Command.AddShape { id: core::EditId { id: 0 }, edit: world::Edit { shape: world::EditShape.Ball { r: 4 << 16 }, at: cell(1600), recipe: 3 } }); return; }
    double_entries.push(Entry { id: 9, at: cell(800), first: Command.Run { how: Running.On } });
    feed(Command.StrokeStart { stroke: 5, brush: brush, on: core::PieceId { id: 0 }, at: cell(160) });
    feed(Command.StrokePoint { stroke: 5, step: [1024, 0, -512], pressure: 200 });
    feed(Command.StrokeEnd { stroke: 5 });
    feed(Command.ChangeEntry { entry: 9, brush: brush });
    feed(Command.AddShape { id: core::EditId { id: 0 }, edit: edit });
    feed(Command.SetShape { id: core::EditId { id: 11 }, edit: edit });
    feed(Command.RemoveShape { id: core::EditId { id: 11 } });
    feed(Command.Matter { brush: matter::Brush { kind: matter::BrushKind.Pour, at: cell(320), radius: 8 << 16, level: -1, amount: 65536, recipe: 3, heat: 70000 } });
    feed(Command.Pick { group: 1, what: Picking.Part { id: core::PartId { id: 40 } }, on: true });
    feed(Command.MovePicked { group: 1, id: core::PieceId { id: 21 }, to: there, keep: true });
    feed(Command.RemovePicked { group: 1 });
    feed(Command.PlacePiece { id: core::PieceId { id: 0 }, file: 5, to: there });
    feed(Command.SetPiece { id: core::PieceId { id: 20 }, to: there });
    feed(Command.RemovePiece { id: core::PieceId { id: 20 } });
    feed(Command.Hold { piece: core::PieceId { id: 20 }, grip: cell(0), to: cell(640), on: true });
    feed(Command.PlacePart { id: core::PartId { id: 0 }, part: logic::Part { kind: 1, on: core::PieceId { id: 20 }, at: cell(16) } });
    feed(Command.RemovePart { id: core::PartId { id: 40 } });
    feed(Command.Wire { a: logic::Pin { part: core::PartId { id: 40 } }, b: logic::Pin { part: core::PartId { id: 41 } }, on: true });
    feed(Command.Knob { part: core::PartId { id: 40 }, knob: 1, value: 5 });
    feed(Command.Use { part: core::PartId { id: 40 }, down: true });
    feed(Command.NewMaterial { like: 3, name: "ice" });
    feed(Command.MaterialValue { recipe: 3, field: 9, value: 2.5 });
    feed(Command.Rule { rule: 7, value: 1.5 });
    feed(Command.Undo { whose: core::PlayerId { slot: 3 }, entry: 9 });
    feed(Command.Redo { whose: core::PlayerId { slot: 3 }, entry: 9 });
    feed(Command.Run { how: Running.Off });
    feed(Command.Pose { at: cell(0), look: [0, 0], stance: 0 });
    feed(Command.Join { person: Person { who: core::PlayerId { slot: 4 } } });
    feed(Command.Leave { who: core::PlayerId { slot: 5 } });
}
fn happened(e: matter::Event) { coming_events.push(e); }
fn feed_events() {
    let at = core::CellPos { x: 16, y: 32, z: -48 };
    happened(matter::Event.Phase { at: at, recipe: 3, was: 1, now: 2 });
    happened(matter::Event.Fire { at: at, recipe: 40 });
    happened(matter::Event.Hit { at: at, recipe: 21, force: 7.5 });
    happened(matter::Event.Broke { at: at, recipe: 21, size: 12.5 });
}
fn feed_note(mod: i64) { notes.push(by(255, Command.Say { what: Talk.Note, to: core::PlayerId { slot: 0 }, mod: mod as! u16, name: "boom", value: 1.5, at: cell(16), text: "hello" })); }
fn new_frame() { double_events.clear(); double_talk.clear(); double_talk.append(notes); notes.clear(); }
fn open() { double_events.append(coming_events); coming_events.clear(); double_orders.clear(); double_orders.append(coming); coming.clear(); }
fn run() { for &o in double_orders { if o.refused { print("refused ", o.command); } else if o.from.slot == 3 { print("goes on ", o.command); } } double_orders.clear(); double_tick += 1; }
fn other_world(how: const u8[:]) {
    if how == "store" { stored.clear(); stored.append(sections); }
    if how == "load" { sections.clear(); sections.append(stored); }
    if how == "new" { sections.clear(); double_tick = 0; }
}
'''
LOGIC = '''
let NAMES: u8[..32][] = ["battery", "lamp", "effect_heat", "effect_wind", "effect_pull", "effect_spring", "effect_drain", "test.all:rocket"];
let KNOBS: u8[..32][] = ["rate", "radius", "kelvin_per_second", "speed", "strength", "material", "litres_per_second", "kelvin"];
var double_parts = [Part { kind: 0, at: core::FinePos { cell: core::CellPos { x: 16, y: 32, z: 48 } }, knobs: [125; 8] },
                    Part { kind: 1, on: core::PieceId { id: 20 }, at: core::FinePos { cell: core::CellPos { x: 16, y: 0, z: 0 } } },
                    Part { kind: 1, at: core::FinePos { cell: core::CellPos { x: 90000, y: 0, z: 0 } } },
                    Part { kind: 7, at: core::FinePos { cell: core::CellPos { x: 64, y: 32, z: 0 } }, turn: core::Turn { q: [0, 0, -11585, 11585] } }];      // number 40 and up
var asked_parts: core::PartId[>..] = [];
fn feed_part(name: const u8[:]) {}
fn number(names: const u8[..32][:], name: const u8[:]) -> i64 { for i in names.len { if names[i] == name { return i; } } return -1; }
'''
UI = 'var pressed: u8[..32] = "";\n'
BUILD = '''
var double_gestures: Gesture[>..] = [];   var double_strokes: ToolStroke[>..] = [];
fn feed_key(name: const u8[:]) { var g = Gesture { kind: GestureKind.KeyDown, fingers: 0, x: 0.25, y: 0.75, amount: 2.0 }; for c in name { g.key.push(c); } double_gestures.push(g); }
fn feed_tool() { double_strokes.push(ToolStroke { tool: 1, step: 1, at: core::FinePos { cell: core::CellPos { x: 16, y: 32, z: 48 } }, radius: 0.3, pressure: 0.6 }); double_strokes.push(ToolStroke { tool: 2, step: 0 }); }
'''

# package: (what is added, {function: body})
DOUBLES = {
    'session': (SESSION, {
        'role': 'return Role.Host;', 'tick': 'return double_tick;', 'me': 'return core::PlayerId { slot: 0 };', 'people': 'return people_here[..];',
        'rule': 'return if name == "gravity" { 9.81 } else { 0.0 };', 'rule_number': 'return 7, name == "gravity";',
        'stroke': 'return Stroke { tool: 1, act: Act.Pour, recipe: 3, level: 0, radius: 16 << 16, amount: 65536 }, cell(160), stroke == 5;',
        'talk': 'return double_talk[..];', 'events': 'return double_events[..];', 'orders': 'return double_orders[..];',
        'submit': 'print("submit ", command); coming.push(by(0, command)); return 1;',
        'submit_world': 'print("order ", mod, " ", command); match command { Say t => { if t.what == Talk.Note { notes.push(by(255, command)); } }, _ => {} }',
        'reserve': 'double_id += 1; return double_id;', 'random': 'return 1 << 30;', 'learn': 'print("learn ", piece.len, " bytes"); return 77;',
        'save_point': 'print("save_point ", name);', 'go_back': 'print("go_back ", name); return name == "before";',
        'history': 'return double_entries[..];',
        'keep': 'for &k in sections { if k.name == section { k.at = kept_bytes.len; k.len = bytes.len; kept_bytes.append(bytes); return; } } var k = Section { at: kept_bytes.len, len: bytes.len }; for c in section { k.name.push(c); } sections.push(k); kept_bytes.append(bytes);',
        'kept': 'for &k in sections { if k.name == section { out.append(kept_bytes[k.at..k.at + k.len]); return true; } } return false;',
    }),
    'matter': ('', {
        'find': 'let ids: u32[] = [0, 3, 50, 40, 21]; let names = ["air", "water", "test.all:own", "ember", "honey"]; for i in names.len { if names[i] == name { return ids[i], true; } } return 0, false;',
        'probe': 'print("probe ", at); return Sample { recipe: 3, solid: true, temperature: 295.4, potential: 1.5, fill: 0.5, pressure: 101325.0, speed: float3 { 0.1, 0.2, 0.3 } };',
    }),
    'world': ('', {
        'distance': 'print("distance ", at); return -12 * 65536;',
        'ray_from': 'print("ray_from ", from, " ", d, " ", reach); return RayHit { t: 4.5, p: float3 { 4.0, 2.0, 0.5 }, recipe: 17 }, true;',
        'edit': 'return Edit { shape: EditShape.Ball { r: 4 << 16 }, at: core::FinePos { cell: core::CellPos { x: 320, y: 0, z: 0 } }, recipe: 21 }, id.id == 11;',
        'piece': 'return Piece { at: core::FinePos { cell: core::CellPos { x: 160, y: 0, z: 0 } }, turn: core::Turn { q: [0, 11585, 0, 11585] }, scale: 131072 }, id.id == 20;',
    }),
    'logic': (LOGIC, {
        'kind': 'let i = number(NAMES, name); return max(i, 0) as! u32, i >= 0;', 'kind_name': 'return NAMES[kind][..];',
        'parts': 'asked_parts.clear(); for i in double_parts.len { if double_parts[i].kind == kind { asked_parts.push(core::PartId { id: 40 + i as! u32 }); } } return asked_parts[..];',
        'part': 'if id.id < 40 || id.id > 43 { return Part { .. }, false; } return double_parts[id.id - 40], true;',
        'pin': 'return if name == "plus" { 0 } else { 1 }, name == "plus" || name == "power";', 'volts': 'print("volts ", p); return 9.5;',
        'knob': 'let i = number(KNOBS, name); return max(i, 0) as! u8, i >= 0;', 'knob_value': 'return number / 1000.0;', 'knob_number': 'return (value * 1000.0 + 0.5) as! i32;',
    }),
    'ui': (UI, {
        'card': 'print("card ", rect, " ", title); return true;', 'card_end': 'print("card_end");', 'label': 'print("label ", text);', 'button': 'print("button ", text); return text == pressed;',
        'toggle': 'print("toggle ", text, " ", on); if text != pressed { return false; } on = !on; return true;',
        'slider': 'print("slider ", text, " ", value, " ", lo, " ", hi); value = hi; return true;',
        'line': 'print("line ", a, " ", b, " ", color);', 'ring': 'print("ring ", at, " ", normal, " ", radius, " ", color);', 'text_at': 'print("text_at ", at, " ", text);',
    }),
    'build': (BUILD, {
        'gestures': 'return double_gestures[..];', 'pointer': 'return core::FinePos { cell: core::CellPos { x: 160, y: 16, z: 320 } }, true;', 'strokes': 'return double_strokes[..];',
        'tool_name': 'return if tool == 1 { "test.all:own_brush" } else { "ice_brush" };',
    }),
    'render': ('', {'lamp': 'print("lamp ", at, " ", color, " ", lumens);'}),
    'audio': ('', {'play': 'print("play ", name, " ", at, " ", volume);'}),
}


# For tests/mods/pages_test.py: a screen that writes down what is drawn, and a finger that finds things by the text on them.
FINGER = '''
struct Drawn { what: u8[..8] = "", text: u8[..240] = "", on: bool = false, value: f32 = 0.0, rect: core::Rect = core::Rect { .. } }
var drawn: Drawn[>..] = [];
var press: u8[..240] = "";            var enter: u8[..120] = "";      var number: f32 = 0.0;          // the first thing whose text starts like this is used
var visible: i32 = 1000000;           var german = false;
fn note(what: const u8[:], text: const u8[:], on: bool = false, value: f32 = 0.0) {
    var d = Drawn { on: on, value: value };
    for c in what { d.what.push(c); }
    for c in text { if d.text.len < d.text.cap { d.text.push(c); } }
    drawn.push(d);
}
fn hit(text: const u8[:]) -> bool { if press.len == 0 || !text.starts_with(press) { return false; } press.clear(); return true; }
'''
PAGES = {'ui': (FINGER, {
    'card': 'note("card", title); drawn[drawn.len - 1].rect = rect; return true;', 'card_end': 'note("end", "");', 'label': 'note("label", text);',
    'button': 'note("button", text); return hit(text);',
    'toggle': 'note("toggle", text, on); if !hit(text) { return false; } on = !on; return true;',
    'slider': 'note("slider", text, false, value); if !hit(text) { return false; } value = number; return true;',
    'field': 'note("field", str(text, "|", value)); if !hit(text) { return false; } value.clear(); for c in enter { value.push(c); } return true;',
    'list': 'return 0, min(rows, visible) - 1;', 'tr': 'return if german && key == "mods.packs" { "Pakete" } else { key };',
})}


def end_of(text, at, pair):
    depth = 0
    for i in range(at, len(text)):
        depth += (text[i] == pair[0]) - (text[i] == pair[1])
        if depth == 0 and text[i] == pair[1]:
            return i + 1
    raise AssertionError(f'no end of {pair}')


def without_prints(text):
    """For measuring: writing a line costs more than the mods themselves."""
    while m := re.search(r'\bprint\(', text):
        end = end_of(text, m.end() - 1, '()')
        text = text[:m.start()] + '{}' + text[end + text[end:].index(';') + 1:]
    return text


def with_doubles(package, text, silent=False, doubles=DOUBLES):
    extra, bodies = doubles[package]
    if silent:
        extra, bodies = without_prints(extra), {name: without_prints(body) for name, body in bodies.items()}
    for name, body in bodies.items():
        start = re.search(rf'\bfn {name}\(', text)
        assert start, f'{package} has no function {name} any more'
        close = end_of(text, start.end() - 1, '()')
        begin = text.index('{', close)
        text = text[:begin] + '{ ' + body + ' }' + text[end_of(text, begin, '{}'):]
    more = 'import std;\n' if 'import std;' not in text else ''
    head, tail = re.split(rf'^namespace {package};$', text, maxsplit=1, flags=re.M)
    return f'{head}{more}namespace {package};{tail}\n{extra}'
