"""Doubles for the packages that mods reach through the bridge (WS2): the stand-ins of scripts/contracts.py with other bodies in some functions.
They print what arrives and answer with values that cannot be mixed up. For tests/mods/bridge_test.py."""
import re

SESSION = '''
fn with_mod(c: Command, mod: u16) -> Command {                    // as the real session: the parameter counts, not what the caller wrote into the note
    return match c { Say x => Command.Say { what: x.what, to: x.to, mod: mod, name: x.name, value: x.value, at: x.at, text: x.text }, _ => c };
}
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
        'submit_world': 'print("order ", mod, " ", command); match command { Say t => { if t.what == Talk.Note { notes.push(by(255, with_mod(command, mod))); } }, _ => {} }',
        'reserve': 'double_id += 1; return double_id;', 'random': 'return 1 << 30;', 'learn': 'print("learn ", piece.len, " bytes"); return 77;',
        'save_point': 'print("save_point ", name);', 'go_back': 'print("go_back ", name); return name == "before";',
        'history': 'return double_entries[..];',
        'keep': 'for &k in sections { if k.name == section { k.at = kept_bytes.len; k.len = bytes.len; kept_bytes.append(bytes); return; } } var k = Section { at: kept_bytes.len, len: bytes.len }; for c in section { k.name.push(c); } sections.push(k); kept_bytes.append(bytes);',
        'kept': 'for &k in sections { if k.name == section { out.append(kept_bytes[k.at..k.at + k.len]); return true; } } return false;',
    }),
    'matter': ('', {
        'find': 'let ids: u32[] = [0, 3, 50, 40, 21, 4, 5]; let names = ["air", "water", "test.all:own", "ember", "honey", "sand", "iron"]; for i in names.len { if names[i] == name { return ids[i], true; } } return 0, false;',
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
        'card': 'print("card ", rect, " ", title); return title.len == 0 || pressed != str("x ", title);', 'card_end': 'print("card_end");', 'label': 'print("label ", text);', 'button': 'print("button ", text); return text == pressed;',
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
    'card': 'note("card", title); drawn[drawn.len - 1].rect = rect; if title.len > 0 && press == "x" { press.clear(); return false; } return true;', 'card_end': 'note("end", "");', 'label': 'note("label", text);',
    'button': 'note("button", text); return hit(text);',
    'toggle': 'note("toggle", text, on); if !hit(text) { return false; } on = !on; return true;',
    'slider': 'note("slider", text, false, value); if !hit(text) { return false; } value = number; return true;',
    'field': 'note("field", str(text, "|", value)); if !hit(text) { return false; } value.clear(); for c in enter { value.push(c); } return true;',
    'list': 'return 0, min(rows, visible) - 1;', 'tr': 'return if german && key == "mods.packs" { "Pakete" } else { key };',
})}



# For tests/mods/together_test.py: two programs, each one device, with a real socket between them (wire_… in together.c). The host closes one list of
# orders per tick and sends it; the guest runs the same ticks. Both add up which data each tick ran with, so one tick with other data is noticed.
WIRE = '''
fn with_mod(c: Command, mod: u16) -> Command {                    // as the real session: the parameter counts, not what the caller wrote into the note
    return match c { Say x => Command.Say { what: x.what, to: x.to, mod: mod, name: x.name, value: x.value, at: x.at, text: x.text }, _ => c };
}
extern fn wire_send(kind: i32, bytes: const u8[:]) = "wire_send";
struct Section { name: u8[..64] = "", at: i64 = 0, len: i64 = 0 }
struct Head { number: i64 = 0, sum: u64 = 0, hash: u64 = 0 }
var double_role = Role.Alone;         var double_tick: i64 = 1000;        var my_slot: u8 = 0;            var guest_in = false;
var open_orders: Order[>..] = [];     var coming: Order[>..] = [];        var added: Order[>..] = [];     // of the open tick; of the next one; what world code adds
var double_talk: Order[>..] = [];     var notes: Order[>..] = [];
var heads: Head[>..] = [];            var listed: Section[>..] = [];      var list_bytes: u8[>..] = [];   // a guest: lists that arrived
var sum: u64 = 0;                     var have_world: u64 = 0;            var waits_for: u64 = 0;         var waited = 0;
var sections: Section[>..] = [];      var kept_bytes: u8[>..] = [];
var people_here: Person[>..] = [];    var shared_bytes: i64 = 0;
fn person(slot: u8, name: const u8[:], hosting: bool) -> Person { var p = Person { who: core::PlayerId { slot: slot }, hosting: hosting }; for c in name { p.name.push(c); } return p; }
fn alone(name: const u8[:]) { double_role = Role.Alone; my_slot = 0; guest_in = false; waits_for = 0; people_here.clear(); people_here.push(person(0, name, true)); coming.clear(); notes.clear(); heads.clear(); listed.clear(); sections.clear(); }
fn new_frame() { double_talk.clear(); double_talk.append(notes); notes.clear(); }
fn may_open() -> bool {
    if waits_for != 0 && waits_for != have_world { waited += 1; return false; }          // UseMods: not one tick before the new data is there
    waits_for = 0;
    added.clear();
    open_orders.clear();
    if double_role != Role.Guest { open_orders.append(coming); coming.clear(); return true; }
    if heads.len == 0 { return false; }
    let h = heads[0];
    if h.number != double_tick || h.sum != sum || h.hash != have_world { print("BAD: tick ", double_tick, " runs with other data than at the host's: ", h, " ", sum, " ", have_world); }
    if !data::unraw(list_bytes[listed[0].at..listed[0].at + listed[0].len], open_orders) { print("BAD: a list cannot be read"); }
    heads.remove_at(0);
    listed.remove_at(0);
    return true;
}
fn run() {
    open_orders.append(added);
    if double_role == Role.Host && guest_in {
        var bytes: u8[>..] = [];
        put_head(bytes);
        for &o in open_orders { data::raw(o, bytes); match o.command { Say t => { if t.name.starts_with("#shared") { shared_bytes += t.text.len + 40; } }, _ => {} } }
        wire_send(84, bytes);
    }
    for &o in open_orders { match o.command {
        Say t => { if t.what != Talk.Message && (t.to.slot == 254 || t.to.slot == my_slot) { notes.push(o); } },
        UseMods u => { waits_for = u.world_hash; print("all change in tick ", double_tick); },
        _ => {},
    } }
    sum = (sum ^ have_world ^ double_tick as! u64) * 0x9e3779b97f4a7c15;
    double_tick += 1;
}
fn take_ticks(bytes: const u8[:]) {
    var h: Head[>..] = [];
    if bytes.len < 24 || !data::unraw(bytes[..24], h) { print("BAD: a list without a head"); return; }
    heads.push(h[0]);
    listed.push(Section { at: list_bytes.len, len: bytes.len - 24 });
    list_bytes.append(bytes[24..]);
}
fn put_head(out: u8[>..]&) { let h = Head { number: double_tick, sum: sum, hash: have_world }; data::raw(h, out); }
fn snapshot(out: u8[>..]&) { put_head(out); for &k in sections { data::raw(k, out); } }
fn install(bytes: const u8[:], all: const u8[:], me: const u8[:]) {          // the world of the host, as of this tick
    var h: Head[>..] = [];
    data::unraw(bytes[..24], h);
    heads.clear();                                                // lists of a visit before this one
    listed.clear();
    double_tick = h[0].number;
    sum = h[0].sum;
    sections.clear();
    data::unraw(bytes[24..], sections);
    kept_bytes.clear();
    kept_bytes.append(all);
    double_role = Role.Guest;
    my_slot = 1;
    people_here.clear();
    people_here.push(person(0, "Ana", true));
    people_here.push(person(1, me, false));
}
'''
NET = '''
var double_state = State.Off;         var text_now: u8[>..] = [];         var has_text = false;
var wants: core::Hash[>..] = [];      var peer = false;                   var joiner: u64 = 0;            var joiner_waits = false;
struct Blob { hash: core::Hash, at: i64, len: i64 }
var blobs: Blob[>..] = [];            var blob_bytes: u8[>..] = [];       var damage = 0;                 var sent: i64 = 0;
struct Word { text: u8[..64] = "" }
var words: Word[>..] = [];            var name: u8[..24] = "";        var double_key = core::Hash { .. };
extern fn wire_take(out: u8[>..]&) -> i32 = "wire_take";
extern fn wire_send(kind: i32, bytes: const u8[:]) = "wire_send";
fn numbers(v: u64) -> u8[>..] { var b: u8[>..] = []; data::raw(v, b); return b; }
fn receive_all(s: session::Session&) {
    loop {
        var b: u8[>..] = [];
        let kind = wire_take(b);
        if kind < 0 { break; }
        if kind == 74 { peer = true; if has_text { wire_send(77, text_now); } }                                               // J: somebody wants to join
        if kind == 77 { text_now.clear(); text_now.append(b); has_text = true; if double_state == State.Joining { double_state = State.AskMods; } }      // M: the list of mods
        if kind == 70 { var h: core::Hash[>..] = []; data::unraw(b, h); wants.append(h); }                                    // F: a file is wanted
        if kind == 79 { var h: core::Hash[>..] = []; data::unraw(b[..32], h); blobs.push(Blob { hash: h[0], at: blob_bytes.len, len: b.len - 32 }); blob_bytes.append(b[32..]); }      // O: here it is
        if kind == 82 { var v: u64[>..] = []; data::unraw(b, v); joiner = v[0]; joiner_waits = true; }                       // R: the guest has the same mods
        if kind == 67 { var o: session::Order[>..] = []; if data::unraw(b, o) { session::coming.append(o); } }               // C: a command of the guest
        if kind == 76 { print("the guest left"); peer = false; joiner_waits = false; session::guest_in = false; while session::people_here.len > 1 { session::people_here.pop(); } }      // L
        if kind == 83 { let n, _ = parse_int(b[..12]); session::install(b[12..12 + n], b[12 + n..], name); double_state = State.In; print("in from tick ", session::double_tick); }      // S: the world
        if kind == 84 { session::take_ticks(b); }                                                                             // T: a tick
        if kind == 87 { var w = Word { .. }; for c in b { w.text.push(c); } words.push(w); }                                  // W: a word of the script
        if kind == 72 { session::double_role = session::Role.Host; session::people_here.remove_at(0); session::people_here[0].hosting = true; double_state = State.Hosting; print("hosting now"); }      // H
    }
    if joiner_waits && joiner == session::have_world && session::waits_for == 0 {                                         // only with the same world hash
        joiner_waits = false;
        var head: u8[>..] = [];
        session::snapshot(head);
        var all: u8[>..] = [];
        let n = str(head.len);
        for _ in 12 - n.len { all.push('0'); }
        all.append(n);
        all.append(head);
        all.append(session::kept_bytes);
        wire_send(83, all);
        session::people_here.push(session::person(1, "Ben", false));
        session::guest_in = true;
    }
}
fn go_away(s: session::Session&) { wire_send(76, ""); double_state = State.Off; has_text = false; blobs.clear(); session::alone(name); }
'''
TOGETHER = {
    'session': (WIRE, {
        'role': 'return double_role;', 'tick': 'return double_tick;', 'me': 'return core::PlayerId { slot: my_slot };', 'people': 'return people_here[..];',
        'talk': 'return double_talk[..];', 'orders': 'return open_orders[..];',
        'submit': 'var o = Order { tick: double_tick, from: core::PlayerId { slot: my_slot }, command: command }; if double_role == Role.Guest { var b: u8[>..] = []; data::raw(o, b); wire_send(67, b); } else { coming.push(o); } return 1;',
        'submit_world': 'added.push(Order { tick: double_tick, from: core::PlayerId { slot: 255 }, command: with_mod(command, mod) });',
        'reload': 'have_world = data::world_hash(d);',
        'keep': 'for &k in sections { if k.name == section { k.at = kept_bytes.len; k.len = bytes.len; kept_bytes.append(bytes); return; } } var k = Section { at: kept_bytes.len, len: bytes.len }; for c in section { k.name.push(c); } sections.push(k); kept_bytes.append(bytes);',
        'kept': 'for &k in sections { if k.name == section { out.append(kept_bytes[k.at..k.at + k.len]); return true; } } return false;',
    }),
    'net': (NET, {
        'status': 'return Status { state: double_state };', 'poll': 'receive_all(s);',
        'host_open': 'double_state = State.Hosting; session::double_role = session::Role.Host; return true;',
        'join': 'double_state = State.Joining; has_text = false; wire_send(74, ""); return true;', 'leave': 'go_away(s);',
        'set_manifest': 'text_now.clear(); text_now.append(bytes); has_text = true; if peer { wire_send(77, bytes); }',
        'host_key': 'return double_key, has_text;',
        'manifest': 'if !has_text { return false; } out.append(text_now); return true;',
        'wanted': 'out.append(wants); wants.clear();',
        'offer': 'sent += bytes.len; print("sent a file"); var b: u8[>..] = []; data::raw(hash, b); b.append(bytes); wire_send(79, b);',
        'fetch': 'print("fetches a file"); var b: u8[>..] = []; data::raw(hash, b); wire_send(70, b);',
        'arrived': 'for i in blobs.len { if blobs[i].hash != hash { continue; } let at = out.len; out.append(blob_bytes[blobs[i].at..blobs[i].at + blobs[i].len]); if damage > 0 { damage -= 1; out[at + blobs[i].len / 2] ^= 1; } blobs.remove_at(i); return true; } return false;',
        'ready': 'print("ready"); wire_send(82, numbers(world_hash));',
        'refuse': 'print("does not want these mods"); wire_send(76, ""); double_state = State.Off; has_text = false;',
    }),
    'ui': PAGES['ui'],
}


NOT_IN_BLOCK = {'net': {'host_key': '\nfn host_key(n: const Net&) -> core::Hash, bool { return core::Hash { .. }, false; }\n'}}      # real since WS8's 0.0.16, the document does not name it yet
REAL = ('core', 'data', 'host', 'gfx', 'mods')                     # as they are, also in a program with doubles


def sources(contracts, bodies, silent=False):
    """{file: text} of src/ for a program with doubles. Every package outside REAL is made from its block in docs/ARCHITECTURE.md (scripts/contracts.py
    makes these stand-ins), so that it does not matter which of them exist already."""
    files = {file.relative_to(contracts.TREE).as_posix(): file.read_text() for package in REAL for file in (contracts.TREE / 'src' / package).glob('*.goose')}
    for file, block in contracts.blocks().items():
        package = file.split('/')[1]
        if package not in (*REAL, 'main'):
            text = contracts.working(package, contracts.StandIn(package, block).source())
            text += ''.join(more for name, more in NOT_IN_BLOCK.get(package, {}).items() if f'fn {name}(' not in text)
            files[file] = with_doubles(package, text, silent, bodies) if package in bodies else text
    return files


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
    more = ''.join(f'import {name};\n' for name in ('std', 'data') if f'import {name};' not in text and (name == 'std' or f'{name}::' in extra))
    head, tail = re.split(rf'^namespace {package};$', text, maxsplit=1, flags=re.M)
    return f'{head}{more}namespace {package};{tail}\n{extra}'
