"""The mods of tests/mods/unit_test.py: {name: {file: text}}."""

# Every function of agon.goose once, with values that cannot be mixed up. What must arrive at the engine: ALL_WORLD, ALL_SCREEN in unit_test.py.
ALL = {
    'mod.json': '{ "settings": { "pause": { "slider": [0, 9], "start": 1 } } }',
    'world.goose': '''// all world functions
fn on_start() {
    let a = agon::pos(1.5, -2.25, 1000000.125);
    let v = agon::dir(0.5, -0.25, 8.0);
    let water = agon::material("water");
    agon::log("material ", water.id);
    agon::log("value ", agon::value(water, "viscosity"));
    let c = agon::look(a);
    agon::log("cell ", c);
    agon::log("surface ", agon::surface(a));
    var hit = agon::Hit { .. };
    if agon::ray(a, v, 50.0, hit) { agon::log("hit ", hit); }
    agon::log("rule ", agon::rule("gravity"));
    agon::log("setting ", agon::setting("pause"));
    agon::each_player() { p => agon::log("player ", p); }
    agon::each_part("lamp") { p => agon::log("part ", p); }
    agon::pour(a, 0.6, "water", 368.0, v);
    agon::take(a, 0.7);
    agon::turn(a, 0.8, "honey");
    agon::heat(a, 0.9, -40.0);
    agon::charge(a, 1.1, 230.0);
    agon::push(a, 1.2, v);
    agon::set_value(water, "viscosity", 0.01);
    agon::set_rule("gravity", 1.62);
    let ball = agon::build(agon::Shape.Ball { radius: 2.5 }, a, "honey");
    agon::build(agon::Shape.Block { size: agon::dir(1.0, 2.0, 3.0), round: 0.125 }, a, "water");
    agon::carve(agon::Shape.Tube { radius: 0.25, length: 4.0 }, a);
    agon::carve(agon::Shape.Ring { radius: 3.5, thickness: 0.5 }, a);
    agon::remove(ball);
    let fire = agon::start(agon::Effect.Heat { radius: 1.5, kelvin_per_second: 50.0 }, a);
    agon::start(agon::Effect.Wind { radius: 2.0, speed: v }, a);
    agon::start(agon::Effect.Pull { radius: 2.5, strength: 9.0 }, a);
    agon::start(agon::Effect.Spring { radius: 0.3, material: water, litres_per_second: 0.5, kelvin: 290.0 }, a);
    agon::start(agon::Effect.Drain { radius: 0.4, litres_per_second: 0.75 }, a);
    agon::stop(fire);
    let lamp = agon::place("lamp", a);
    let battery = agon::place("battery", a, v);
    agon::log("volts ", agon::volts(lamp, "power"));
    agon::set_volts(lamp, "power", 12.0);
    agon::log("knob ", agon::knob(lamp, "rate"));
    agon::set_knob(lamp, "rate", 0.375);
    agon::wire(battery, "plus", lamp, "power");
    agon::remove(lamp);
    let house = agon::put("house", a, 45.0);
    agon::remove(house);
    agon::pause(true);
    agon::tell(agon::ALL, "one ", 2, " three");
    agon::move_player(2, a);
    agon::note(1, "boom", 0.5, a, "text");
    agon::log("random ", agon::random(2.0, 4.0));
    agon::save_point("before");
    agon::log("back ", agon::go_back("before"));
    agon::sound("glug", a, 0.8);
}
''',
    'screen.goose': '''// all screen functions
struct Local { on: bool = true, size: f32 = 0.5 }
fn on_ui(ui: agon::Ui&, l: Local&, f: agon::Frame) {
    ui.card("Card") {
        ui.label("a ", 1, " b");
        if ui.button("Press") { agon::log("pressed"); }
        if ui.toggle("Switch", l.on) { agon::log("on ", l.on); }
        if ui.slider("Size", l.size, 0.25, 0.75) { agon::log("size ", l.size); }
    };
    agon::log("rows ", ui.row);
    let a = f.pointer;
    let b = agon::moved(agon::above(a, 2.0), agon::dir(1.0, 0.0, -1.0));
    agon::line(a, b, 0xFF8800);
    agon::ring(a, agon::dir(0.0, 1.0, 0.0), 0.5, 0x80FF8800);
    agon::text_at(b, "here");
    agon::light(b, 0xFFFFFF, 1500.0);
    agon::play("click", a, 0.9);
    agon::send("go", 7.0, b, "now");
}
fn on_camera(c: agon::Camera&) { c.view_angle = 75.0; c.at.y += 1.0; }
fn on_input(i: agon::Input) -> bool { agon::log("key ", i.key); return i.key == "j"; }
fn on_tool(s: agon::Stroke) { agon::log("tool ", s); }
fn on_note(m: agon::Message) { agon::log("note ", m); }
''',
}

# Good mods: they count, so the test sees whether they were called every time and whether their memory survived.
COUNTER = {
    'world.goose': '''struct State { ticks: i32 = 0, names: u8[..16][>..] = [], best: f64 = 1.5 }
struct Shared { ticks: i32 = 0 }
fn on_tick(s: State&, shared: Shared&) {
    s.ticks += 1;
    shared.ticks = s.ticks;
    if s.ticks % 2 == 1 { var name: u8[..16] = []; format(name, "n", s.ticks); s.names.push(name); }
}
fn on_message(s: State&, m: agon::Message) { agon::log(str("ticks ", s.ticks, " names ", s.names, " best ", s.best)); }
fn on_stop(s: State&) { agon::log("stops at ", s.ticks); }
''',
    'screen.goose': '''struct Local { frames: i32 = 0 }
fn on_frame(l: Local&) { l.frames += 1; }
fn on_note(l: Local&, shared: const Shared&) { agon::log(str("frames ", l.frames, " shared ", shared.ticks)); }
''',
}
# The same mod after its author worked on it: fields added, removed, moved and with another type.
COUNTER_2 = {
    'world.goose': COUNTER['world.goose'].replace('struct State { ticks: i32 = 0, names: u8[..16][>..] = [], best: f64 = 1.5 }',
                                                  'struct State { mood: u8[..8] = "new", names: u8[..24][>..] = [], ticks: i64 = 0 }')
                                         .replace(' best ", s.best', ' mood ", s.mood').replace('shared.ticks = s.ticks;', 'shared.ticks = s.ticks as! i32;').replace('u8[..16]', 'u8[..24]'),
    'screen.goose': COUNTER['screen.goose'],
}

BAD = {
    'bad.index': {'world.goose': '''fn on_tick() {
    var few = [1, 2, 3];
    var i = 7;
    few[i] = 0;
}
'''},
    'bad.deep': {'world.goose': '''recursive fn down(n: i64) -> i64 { return down(n + 1) + n; }
fn on_tick() { agon::log("never ", down(0)); }
'''},
    'bad.tail': {'world.goose': '''recursive fn down(n: i64) -> i64 { if n < 0 { return 0; } return down(n + 1); }
fn on_tick() { agon::log("never ", down(0)); }
'''},
    # Again in the same unit: the end of the stack has to be watched again after the first one.
    'bad.again': {'world.goose': '''recursive fn down(n: i64) -> i64 { if n < 0 { return 0; } return down(n + 1); }
fn on_tick() { agon::log("never ", down(0)); }
'''},
    'bad.memory': {'world.goose': '''fn on_tick() {
    var all: i64[>..] = [];
    loop { all.push(1); }
}
'''},
    'bad.endless': {'screen.goose': '''fn on_frame() { var i = 0; loop { i = i ^ 1; } }
'''},
    'bad.while': {'screen.goose': '''fn on_ui(ui: agon::Ui&) { var i = 5; while i > 0 { i = 5; } ui.label("never"); }
'''},
    'bad.zero': {'world.goose': '''fn on_tick(t: agon::Tick) { let n = t.number - t.number; agon::log("never ", t.number / n); }
'''},
    'bad.abort': {'world.goose': '''fn on_message(m: agon::Message) { abort("my own words"); }
'''},
    'bad.state': {'world.goose': '''struct State { list: i64[>..] = [] }
fn on_tick(s: State&) { s.list.push(1); agon::log("items ", s.list.len); assert(s.list.len < 3); }
'''},
}
# Mistakes in the start values, before any handler was called.
BAD_START = {'world.goose': '''let table = [1, 2, 3];
let which = 5;
let first = table[which];
fn on_tick() { agon::log("never ", first); }
'''}

# What the loader refuses, or the compiler does not understand: {id: (files, what the message must say)}. "0" stands for the number of the mod.
WRONG = {
    'no.extern': ({'world.goose': '\nextern fn system(c: const u8[:]) -> i32;\nfn on_tick() { system("ls"); }\n'}, 'world.goose\t2\ta mod cannot use "extern"'),
    'no.export': ({'world.goose': 'export fn hello() {}\nfn on_tick() {}\n'}, 'world.goose\t1\ta mod cannot use "export"'),
    'no.trusted': ({'world.goose': 'trusted fn x() {}\nfn on_tick() { x(); }\n'}, 'world.goose\t1\ta mod cannot use "trusted"'),
    'no.os': ({'world.goose': 'import os;\nfn on_tick() { remove_file("a"); }\n'}, 'world.goose\t1\ta mod cannot import "os"'),
    'no.exit': ({'world.goose': 'fn on_tick() {\n    exit(1);\n}\n'}, 'world.goose\t2\ta mod cannot use "exit"'),
    'no.thread': ({'world.goose': 'fn on_tick() { thread_spawn(hello); }\nfn hello() {}\n'}, 'world.goose\t1\ta mod cannot use "thread_spawn"'),
    'no.embed': ({'world.goose': 'let x = embed_file("../../secret.txt");\nfn on_tick() {}\n'}, 'world.goose\t1\ta mod cannot use "embed_file"'),
    'no.mx': ({'world.goose': 'fn on_tick() { agon::mx_log("a"); }\n'}, 'world.goose\t1\t"mx_log" belongs to the engine'),
    'no.namespace': ({'world.goose': 'namespace mine;\nfn on_tick() {}\n'}, 'world.goose\t1\tleave out "namespace"'),
    'no.other': ({'world.goose': 'fn on_tick() {\n    m_test_counter::on_tick();\n}\n'}, 'world.goose\t2\t"m_test_counter" belongs to the engine'),
    'no.main': ({'world.goose': 'fn main() {}\n'}, 'world.goose\t1\ta mod has no main'),
    'no.outside': ({'world.goose': 'import .helper;\nfn on_tick() {}\n'}, 'world.goose\t1\tthere is no file "helper.goose" in this mod'),
    'typo.setting': ({'mod.json': '{ "settings": { "pause": { "slider": [0, 9] } } }', 'world.goose': '\n\nfn on_tick() { agon::log(agon::setting("pasue")); }\n'},
                     'world.goose\t3\t"pasue" is not a setting. Did you mean "pause"?'),
    'typo.function': ({'world.goose': 'fn on_tick() {\n    agon::puor(agon::pos(0.0, 0.0, 0.0), 1.0, "water");\n}\n'}, 'world.goose\t2\tagon has no "puor". Did you mean "pour"?'),
    'typo.handler': ({'world.goose': 'fn on_tik() {}\nfn on_tick() {}\n'}, 'note\t0\tworld.goose\t1\tthe game never calls "on_tik". Did you mean "on_tick"?'),
    'typo.variable': ({'world.goose': 'fn on_tick(t: agon::Tick) {\n    let twice = t.nmber * 2;\n    agon::log(twice);\n}\n'}, 'world.goose\t2\t'),
    'wrong.side': ({'screen.goose': 'fn on_ui(ui: agon::Ui&) {\n    agon::pour(agon::pos(0.0, 0.0, 0.0), 1.0, "water");\n}\n'}, 'screen.goose\t2\tagon::pour changes the world, and a screen cannot do that'),
    'wrong.file': ({'screen.goose': 'fn on_tick() {}\n'}, 'screen.goose\t1\ton_tick belongs into world.goose'),
    'wrong.ask': ({'world.goose': 'fn on_tick(c: agon::Camera&) {}\n'}, 'world.goose\t1\ton_tick cannot get agon::Camera. It can ask for agon::Tick, State&, Shared&'),
    'wrong.answer': ({'world.goose': 'fn on_action(a: agon::Action&) {}\n'}, 'world.goose\t1\ton_action has to answer true or false'),
    'wrong.copy': ({'world.goose': 'struct State { n: i32 = 0 }\nfn on_tick(s: State) {}\n'}, 'world.goose\t2\twrite State& with an &'),
    'wrong.start': ({'world.goose': 'struct State {\n    n: i32,\n}\nfn on_tick(s: State&) {}\n'}, 'world.goose\t2\t"n" in State needs a start value'),
    'wrong.shared': ({'world.goose': 'struct Shared { n: i32 = 0 }\nfn on_tick() {}\n', 'screen.goose': 'fn on_frame(s: Shared&) {}\n'}, 'screen.goose\t1\ta screen can read Shared, but not change it'),
    'wrong.text': ({'world.goose': 'fn on_tick() {\n    agon::log("open);\n}\n'}, 'world.goose\t2\t'),
    'wrong.brace': ({'world.goose': 'fn on_tick() {\n    if true { agon::log("a");\n}\n'}, 'world.goose\t'),
    'wrong.type': ({'world.goose': 'fn on_tick() {\n    let n: i32 = "text";\n}\n'}, 'world.goose\t2\t'),
}

# One checksum per kind of calculation, over 20,000 inputs.
NUMBERS = {'world.goose': '''import math;
fn mix(h: u64, v: f64) -> u64 { var n = h; for c in str(v) { n = (n ^ c) * 1099511628211; } return n; }
fn sweep<F>(name: const u8[:]) {
    var h: u64 = 14695981039346656037;
    var s: i64 = 12345;
    for i in 20000 {
        s = (s * 1103515245 + 12345) % 2147483648;
        let a = (s as f64) / 2147483648.0 * 40.0 - 20.0;
        s = (s * 1103515245 + 12345) % 2147483648;
        let b = (s as f64) / 2147483648.0 * 9.0 + 0.001;
        h = mix(h, F(a, b));
    }
    print(name, " ", h);
}
fn on_start() {
    sweep("whole") { a, b => ((a * 1000.0) as i64 * 31 % 977 / 3) as f64 };
    sweep("add_mul_div") { a, b => a * b + a / b - b * 0.37 };
    sweep("sqrt") { a, b => sqrt(b) + sqrt(a * a + b) };
    sweep("floor_round") { a, b => floor(a * b) + round(a) };
    sweep("sin") { a, b => sin(a) };
    sweep("cos") { a, b => cos(a) };
    sweep("tan") { a, b => tan(a) };
    sweep("atan2") { a, b => atan2(a, b) };
    sweep("cbrt") { a, b => cbrt(a) };
    sweep("tanh") { a, b => tanh(a) };
    sweep("exp") { a, b => exp(a) };
    sweep("log") { a, b => log(b) };
    sweep("pow") { a, b => pow(b, a * 0.2) };
}
'''}
