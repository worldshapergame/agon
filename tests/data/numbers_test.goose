// tests/data/numbers_test.goose (WS2): units, formulas, the number of a value, saving in a format that survives changes of a struct, JSON of
// any struct, the JSON schema, and the State of a mod between two versions of it.
import std;
import core from "../../src/core";       import host from "../../src/host";       import data from "../../src/data";

struct Try { text: const u8[:], unit: data::Unit, value: f64, wrong: data::Wrong = data::Wrong.Nothing }
fn near(a: f64, b: f64) -> bool { return abs(a - b) <= abs(b) * 1.0e-12 + 1.0e-300; }
fn units() {
    let all: Try[] = [
        Try { text: "60 °C", unit: data::Unit.Kelvin, value: 333.15 }, Try { text: "50 °F", unit: data::Unit.Kelvin, value: 283.15 }, Try { text: "34 GPa", unit: data::Unit.Pascal, value: 3.4e10 },
        Try { text: "10 cm", unit: data::Unit.Metre, value: 0.1 }, Try { text: "10cm", unit: data::Unit.Metre, value: 0.1 }, Try { text: "0.5 L/s", unit: data::Unit.LitrePerSecond, value: 0.5 },
        Try { text: "1 m³/s", unit: data::Unit.LitrePerSecond, value: 1000.0 }, Try { text: "10 min", unit: data::Unit.Second, value: 600.0 }, Try { text: "10 Pa·s", unit: data::Unit.PascalSecond, value: 10.0 },
        Try { text: "1.62 m/s²", unit: data::Unit.MetrePerSecond2, value: 1.62 }, Try { text: "1.62 m/s^2", unit: data::Unit.MetrePerSecond2, value: 1.62 }, Try { text: "1.2 deg", unit: data::Unit.Degree, value: 1.2 },
        Try { text: "400 W/(m·K)", unit: data::Unit.None, value: 400.0 }, Try { text: "4.2 kJ/kg·K", unit: data::Unit.None, value: 4200.0 }, Try { text: "90 km/h", unit: data::Unit.MetrePerSecond, value: 25.0 },
        Try { text: "50 %", unit: data::Unit.Share, value: 0.5 }, Try { text: "900 Hz", unit: data::Unit.None, value: 900.0 }, Try { text: "1.2 g/cm³", unit: data::Unit.Density, value: 1200.0 },
        Try { text: "20 ms", unit: data::Unit.Second, value: 0.02 }, Try { text: "2 kΩ", unit: data::Unit.Ohm, value: 2000.0 }, Try { text: "5 µm", unit: data::Unit.Metre, value: 5.0e-6 },
        Try { text: "20 dB", unit: data::Unit.None, value: 10.0 }, Try { text: "2 1/m", unit: data::Unit.None, value: 2.0 }, Try { text: "7", unit: data::Unit.Kelvin, value: 7.0 }, Try { text: "-3e-2", unit: data::Unit.None, value: -0.03 },
        Try { text: "5 kg", unit: data::Unit.Metre, value: 0.0, wrong: data::Wrong.OtherUnit }, Try { text: "3 parsec", unit: data::Unit.Metre, value: 0.0, wrong: data::Wrong.UnknownUnit },
        Try { text: "hot", unit: data::Unit.Kelvin, value: 0.0, wrong: data::Wrong.NoNumber }, Try { text: "5 °C", unit: data::Unit.Pascal, value: 0.0, wrong: data::Wrong.OtherUnit },
    ];
    for &x in all {
        let v, w = data::measure(x.text, x.unit, false);
        if !near(v, x.value) || w != x.wrong { print("units: ", x.text, " → ", v, " ", w); assert(false); }
    }
    let ten, _ = data::measure("10 °C", data::Unit.Kelvin, true);                    // a difference: { "plus": "10 °C" }
    let v, ok = data::number("60 °C", data::Unit.Kelvin);
    assert(ten == 10.0 && ok && v == 333.15);
}

struct Sum { text: const u8[:], value: f64, ok: bool = true }
fn formulas() {
    let names: u8[..32][3] = ["rate", "power", "slope"];
    let all: Sum[] = [
        Sum { text: "= rate * power / 12", value: 10.0 }, Sum { text: "= slope < 0.5", value: 1.0 }, Sum { text: "= -(2 + 3) * 4 - 1", value: -21.0 }, Sum { text: "= clamp(rate, 0, 1) + min(3, 4) * max(1, power)", value: 73.0 },
        Sum { text: "= sqrt(2) * sqrt(2) + floor(-1.5) + abs(-3)", value: 3.0000000000000004 }, Sum { text: "= 1 / 0", value: 0.0 }, Sum { text: "=2 - 3 - 4", value: -5.0 }, Sum { text: "= 12 / 2 / 3", value: 2.0 },
        Sum { text: "= 0.1 + 123456.789", value: 123456.889 }, Sum { text: "= sqrt(-1)", value: 0.0 }, Sum { text: "= 1 + 2 == 3", value: 1.0 }, Sum { text: "= rate +", value: 0.0, ok: false }, Sum { text: "= rat * 2", value: 0.0, ok: false },
        Sum { text: "= (1 + 2", value: 0.0, ok: false }, Sum { text: "= 1 + 2)", value: 0.0, ok: false }, Sum { text: "= min(1)", value: 0.0, ok: false }, Sum { text: "= 1 2", value: 0.0, ok: false }, Sum { text: "= tan(1)", value: 0.0, ok: false },
        Sum { text: "=", value: 0.0, ok: false }, Sum { text: "= ((((((((((((((((((((((((((1))))))))))))))))))))))))))", value: 0.0, ok: false },
    ];
    for &x in all {
        let f, ok = data::formula(x.text, names);
        let v = data::value(f, [5.0, 24.0, 0.25]);
        if ok != x.ok || !near(v, x.value) { print("formulas: ", x.text, " → ", ok, " ", v); assert(false); }
    }
    let wave, ok = data::formula("= sin(rate) + cos(power)", names);                  // the same on every device
    assert(ok && data::value(wave, [5.0, 24.0]) == core::exact_sin(5.0) + core::exact_cos(24.0) && wave.inputs == 3);
    assert(data::value(wave, []) == 1.0);                                             // missing inputs count as 0
    var broken = data::Formula { .. };
    var r = rng { 3 };
    for _ in 100000 { broken.code.clear(); for _ in r.rand_range(20) { broken.code.push(r.rand_range(30) as! u8); } let v = data::value(broken, [1.0, 2.0]); assert(v == v); }
}

enum Mode { Fixed, Loose, Wild }
enum Look { None, Tint { r: f32 = 0.5, g: f32 = 0.25 }, File { name: u8[..16] = "" } }
struct Inner { a: f32 = 1.0, deep: f32[2] = [3.0, 4.0] }
struct Row {
    name: u8[..32] = "", color: u8[4] = [1, 2, 3, 4], on: bool = true, n: i32 = 7, big: u64 = 9, d: f64 = 1.5,
    m: Mode = Mode.Loose, look: Look = Look.None, inner: Inner = Inner { a: 2.0 }, list: Inner[..3] = [], texts: u8[..8][..4] = [], v: f32[8] = [0.5; 8], long: i16[..300] = [],
}
enum Mode2 { Odd, Wild, Loose }                                   // Fixed is gone, the others changed places
struct Later { extra: i32 = 5, d: f32 = 0.0, list: Inner[..2] = [], name: u8[..4] = "zz", m: Mode2 = Mode2.Odd, look: Look = Look.None, big: i64 = 0, v: f64[3] = [1.0; 3], inner: i32 = 3, n: u8 = 0 }

fn places() {
    for n in ["name", "color", "color.3", "on", "n", "big", "d", "m", "look", "look.r", "look.tint.g", "inner", "inner.a", "inner.deep.1", "list", "list.0.a", "list.2.deep.1", "texts", "v.7", "long.299"] {
        let _, ok = data::field_of<Row>(n);
        if !ok { print("places: ", n); assert(false); }
    }
    for n in ["", "nope", "color.4", "list.3.a", "v.-1", "inner.b", "look.x", "n.x", "name.0"] { let _, ok = data::field_of<Row>(n); assert(!ok); }
    var x = Row { .. };
    let far, _ = data::field_of<Row>("list.1.deep.1");
    assert(data::get(x, far) == 4.0);                             // not there yet: what a new one would have
    data::set(x, far, 42.0);
    let first: f32[2] = [3.0, 4.0];
    assert(x.list.len == 2 && x.list[0].a == 1.0 && x.list[0].deep == first && x.list[1].deep[1] == 42.0 && data::get(x, far) == 42.0);
    let count, _ = data::field_of<Row>("list");
    assert(data::get(x, count) == 2.0);
    data::set(x, count, 9.0);
    assert(x.list.len == 3 && x.list[2] == Inner { .. });         // as many as fit
    let m, _ = data::field_of<Row>("m");
    data::set(x, m, 2.0);
    assert(x.m == Mode.Wild && data::get(x, m) == 2.0);
    let c, _ = data::field_of<Row>("color.1");
    data::set(x, c, 999.0);
    assert(x.color[1] == 255 && data::get(x, c) == 255.0);
    let look, _ = data::field_of<Row>("look");
    let green, _ = data::field_of<Row>("look.g");
    assert(data::get(x, green) == 0.0);                           // no Tint now
    data::set(x, look, 1.0);
    assert(x.look == Look.Tint { r: 0.5, g: 0.25 } && data::get(x, green) == 0.25);
    data::set(x, green, 0.75);
    assert(x.look == Look.Tint { r: 0.5, g: 0.75 });
    let n, _ = data::field_of<Row>("n");
    data::set(x, n, -2.5);
    assert(x.n == -2);
    data::set(x, 65535, 1.0);
    let name, _ = data::field_of<Row>("name");
    data::set(x, name, 1.0);
    assert(x.name == "" && data::get(x, name) == 0.0);            // texts are no numbers
}

fn full() -> Row {
    var x = Row { name: "honey", n: -300, big: 0xfedcba9876543210, d: 0.1, look: Look.File { name: "jar" } };
    x.texts.push("ab"); x.texts.push("cdefghij");
    x.list.push(Inner { a: 9.0 }); x.list.push(Inner { a: 8.0 }); x.list.push(Inner { a: 7.0 });
    for i in 200 { x.long.push((i * 163 - 16000) as! i16); }
    return x;
}
fn saving() {
    let x = full();
    var out: u8[>..] = [];
    data::write(x, out);
    var y = Row { .. };
    assert(data::read(y, out) == out.len && y == x);
    var z = Later { .. };
    assert(data::read(z, out) == out.len);
    assert(z.extra == 5 && z.d == 0.1 && z.list.len == 2 && z.list[1].a == 8.0 && z.name == "hone" && z.m == Mode2.Loose && z.look == Look.File { name: "jar" });
    assert(z.big == 0x7fffffffffffffff && z.v[2] == 0.5 && z.inner == 3 && z.n == 0);           // too large, and another kind of thing
    out.clear();
    data::write(z, out);
    assert(data::read(y, out) == out.len && y.name == "hone" && y.inner == Inner { a: 2.0 } && y.long.len == 0 && y.v[7] == 0.5 && y.v[2] == 0.5);
    // Two structs behind each other in one buffer, and damage at any place.
    out.clear();
    data::write(x, out);
    let one = out.len;
    data::write(x, out);
    assert(data::read(y, out) == one && y == x && data::read(y, out[one..]) == one && y == x);
    var r = rng { 5 };
    var readable = 0;
    for _ in 10000 {
        var bad: u8[>..] = [];
        bad.append(out[..one]);
        for _ in 1 + r.rand_range(4) { bad[r.rand_range(bad.len)] = r.rand_range(256) as! u8; }
        if data::read(y, bad[..if r.rand_range(2) == 0 { r.rand_range(bad.len + 1) } else { bad.len }]) > 0 { readable += 1; }
        else { assert(y == Row { .. }); }                         // all or nothing
    }
    print("10000 damaged structs: ", readable, " still readable; a full one takes ", one, " bytes");
}

fn json() {
    let x = full();
    var out: u8[>..] = [];
    data::to_json(x, out);
    var y = Row { .. };
    assert(data::from_json(out, "x.json", y) && data::noted.len == 0);
    y.big = x.big;                                                // a number in JSON has 53 bits
    if y != x { print(out); print(y); assert(false); }
    out.clear();
    let plain = Row { .. };
    data::to_json(plain, out);
    assert(out == "{}\n");                                        // only what differs
    out.clear();
    let other = Row { inner: Inner { .. } };
    data::to_json(other, out);              // differs from the default of the field, not of the type
    data::from_json(out, "x.json", y);
    var z = Row { .. };
    data::from_json(out, "x.json", z);
    assert(z.inner == Inner { .. } && out == "{\n  \"inner\": {\n    \"a\": 1.0\n  }\n}\n");
    out.clear();
    var map = data::Map { .. };
    data::learn<Row>(map);
    data::ask<Row>(map);
    out.append("{ \"like\": {}");
    data::put_schema_fields(map, out);
    out.append(" }");
    var nodes: data::Node[>..] = [];
    var pool: u8[>..] = [];
    let root, line, wrong = data::parse(out, nodes, pool);
    if root == 0 { print(line, wrong); assert(false); }
    let d = data::Doc { nodes: nodes, pool: pool };
    print(d.nodes[root].count, " fields and cases");
    assert(data::member(d, root, "look") > 0 && data::member(d, root, "tint") > 0 && contains(out, '['));
}

root struct State { hits: i64[>..] = [], next: f64 = 5.0, rows: Inner[>..] = [], last: Inner = Inner { .. }, word: u8[>..] = [], look: Look = Look.None }
root struct State2 { rows: Inner[>..] = [], next: f64 = 5.0, count: i32 = 3, hits: f32[>..] = [], look: Look = Look.None, note: u8[>..] = [], last: Inner[..2] = [] }
fn states() {
    var a = State { .. };
    for i in 3 { a.hits.push(i * 1000 - 7); }
    a.rows.push(Inner { a: 9.0 }); a.next = 77.0; a.last.a = 6.0; a.word.append("hello"); a.look = Look.Tint { .. };
    var kept: u8[>..] = [];
    data::keep(a, kept);
    var saved: u8[>..] = [];
    assert(data::save_state(kept, saved));                        // this goes into the world
    // The same version again.
    var b = State { .. };
    b.hits.push(1);
    var fresh: u8[>..] = [];
    var empty = State { .. };
    data::keep(empty, fresh);
    var fields: u8[>..] = [];
    assert(data::load_state(saved, fresh, fields));
    data::restore(b, fields);
    assert(b.hits == a.hits && b.next == 77.0 && b.rows == a.rows && b.last == a.last && b.word == "hello" && b.look == a.look);
    // A later version: fields added, dropped, in another order, with other types.
    var c = State2 { count: 4 };
    c.note.append("new");
    fresh.clear();
    data::keep(c, fresh);
    fields.clear();
    assert(data::load_state(saved, fresh, fields));
    data::restore(c, fields);
    assert(c.hits.len == 3 && c.hits[2] == 1993.0 && c.count == 4 && c.rows == a.rows && c.next == 77.0 && c.look == a.look && c.note == "new" && c.last.len == 0);
    var r = rng { 11 };
    var readable = 0;
    for _ in 5000 {
        var bad: u8[>..] = [];
        bad.append(saved);
        for _ in 1 + r.rand_range(3) { bad[r.rand_range(bad.len)] = r.rand_range(256) as! u8; }
        fields.clear();
        if data::load_state(bad, fresh, fields) { readable += 1; data::restore(c, fields); }
    }
    print("5000 damaged states: ", readable, " still readable");
}

fn ::main() {
    units();
    formulas();
    places();
    saving();
    json();
    states();
    print("numbers: all right");
}
