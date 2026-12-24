// src/data/units.goose (WS2): "60 °C", "34 GPa", "0.5 L/s", "400 W/(m·K)" as numbers. A unit is read as a factor and a
// dimension, so every product of units is understood and a wrong one is noticed. docs/MODDING.md §3.
import std;
import core;
import .parse;
namespace data;

enum Wrong { Nothing, NoNumber, UnknownUnit, OtherUnit }

// metre, kilogram, second, ampere, kelvin, mole, lumen. An angle has none of them.
struct Size { up: f64 = 1.0, down: f64 = 1.0, dim: i8[7] = [0; 7] }        // factor = up / down, both whole powers of ten if possible
struct Symbol { name: u8[..8], up: f64, down: f64, dim: i8[7], prefix: bool }

let SYMBOLS: Symbol[] = [
    Symbol { name: "m", up: 1.0, down: 1.0, dim: [1, 0, 0, 0, 0, 0, 0], prefix: true },
    Symbol { name: "g", up: 1.0, down: 1000.0, dim: [0, 1, 0, 0, 0, 0, 0], prefix: true },
    Symbol { name: "t", up: 1000.0, down: 1.0, dim: [0, 1, 0, 0, 0, 0, 0], prefix: false },
    Symbol { name: "s", up: 1.0, down: 1.0, dim: [0, 0, 1, 0, 0, 0, 0], prefix: true },
    Symbol { name: "min", up: 60.0, down: 1.0, dim: [0, 0, 1, 0, 0, 0, 0], prefix: false },
    Symbol { name: "h", up: 3600.0, down: 1.0, dim: [0, 0, 1, 0, 0, 0, 0], prefix: false },
    Symbol { name: "d", up: 86400.0, down: 1.0, dim: [0, 0, 1, 0, 0, 0, 0], prefix: false },
    Symbol { name: "A", up: 1.0, down: 1.0, dim: [0, 0, 0, 1, 0, 0, 0], prefix: true },
    Symbol { name: "K", up: 1.0, down: 1.0, dim: [0, 0, 0, 0, 1, 0, 0], prefix: true },
    Symbol { name: "mol", up: 1.0, down: 1.0, dim: [0, 0, 0, 0, 0, 1, 0], prefix: true },
    Symbol { name: "lm", up: 1.0, down: 1.0, dim: [0, 0, 0, 0, 0, 0, 1], prefix: true },
    Symbol { name: "lx", up: 1.0, down: 1.0, dim: [-2, 0, 0, 0, 0, 0, 1], prefix: true },
    Symbol { name: "cd", up: 1.0, down: 1.0, dim: [0, 0, 0, 0, 0, 0, 1], prefix: false },
    Symbol { name: "Hz", up: 1.0, down: 1.0, dim: [0, 0, -1, 0, 0, 0, 0], prefix: true },
    Symbol { name: "N", up: 1.0, down: 1.0, dim: [1, 1, -2, 0, 0, 0, 0], prefix: true },
    Symbol { name: "Pa", up: 1.0, down: 1.0, dim: [-1, 1, -2, 0, 0, 0, 0], prefix: true },
    Symbol { name: "bar", up: 100000.0, down: 1.0, dim: [-1, 1, -2, 0, 0, 0, 0], prefix: true },
    Symbol { name: "atm", up: 101325.0, down: 1.0, dim: [-1, 1, -2, 0, 0, 0, 0], prefix: false },
    Symbol { name: "J", up: 1.0, down: 1.0, dim: [2, 1, -2, 0, 0, 0, 0], prefix: true },
    Symbol { name: "Wh", up: 3600.0, down: 1.0, dim: [2, 1, -2, 0, 0, 0, 0], prefix: true },
    Symbol { name: "W", up: 1.0, down: 1.0, dim: [2, 1, -3, 0, 0, 0, 0], prefix: true },
    Symbol { name: "V", up: 1.0, down: 1.0, dim: [2, 1, -3, -1, 0, 0, 0], prefix: true },
    Symbol { name: "Ω", up: 1.0, down: 1.0, dim: [2, 1, -3, -2, 0, 0, 0], prefix: true },
    Symbol { name: "ohm", up: 1.0, down: 1.0, dim: [2, 1, -3, -2, 0, 0, 0], prefix: true },
    Symbol { name: "Ohm", up: 1.0, down: 1.0, dim: [2, 1, -3, -2, 0, 0, 0], prefix: false },
    Symbol { name: "S", up: 1.0, down: 1.0, dim: [-2, -1, 3, 2, 0, 0, 0], prefix: true },
    Symbol { name: "F", up: 1.0, down: 1.0, dim: [-2, -1, 4, 2, 0, 0, 0], prefix: true },
    Symbol { name: "C", up: 1.0, down: 1.0, dim: [0, 0, 1, 1, 0, 0, 0], prefix: true },
    Symbol { name: "H", up: 1.0, down: 1.0, dim: [2, 1, -2, -2, 0, 0, 0], prefix: true },
    Symbol { name: "L", up: 1.0, down: 1000.0, dim: [3, 0, 0, 0, 0, 0, 0], prefix: true },
    Symbol { name: "l", up: 1.0, down: 1000.0, dim: [3, 0, 0, 0, 0, 0, 0], prefix: true },
    Symbol { name: "rad", up: 1.0, down: 1.0, dim: [0, 0, 0, 0, 0, 0, 0], prefix: true },
    Symbol { name: "deg", up: 3.141592653589793, down: 180.0, dim: [0, 0, 0, 0, 0, 0, 0], prefix: false },
    Symbol { name: "°", up: 3.141592653589793, down: 180.0, dim: [0, 0, 0, 0, 0, 0, 0], prefix: false },
    Symbol { name: "%", up: 1.0, down: 100.0, dim: [0, 0, 0, 0, 0, 0, 0], prefix: false },
];
struct Prefix { name: u8[..2], up: f64, down: f64 }
let PREFIXES: Prefix[] = [
    Prefix { name: "k", up: 1.0e3, down: 1.0 }, Prefix { name: "M", up: 1.0e6, down: 1.0 }, Prefix { name: "G", up: 1.0e9, down: 1.0 },
    Prefix { name: "T", up: 1.0e12, down: 1.0 }, Prefix { name: "d", up: 1.0, down: 10.0 }, Prefix { name: "c", up: 1.0, down: 100.0 },
    Prefix { name: "m", up: 1.0, down: 1.0e3 }, Prefix { name: "µ", up: 1.0, down: 1.0e6 }, Prefix { name: "μ", up: 1.0, down: 1.0e6 },
    Prefix { name: "u", up: 1.0, down: 1.0e6 }, Prefix { name: "n", up: 1.0, down: 1.0e9 }, Prefix { name: "p", up: 1.0, down: 1.0e12 },
    Prefix { name: "h", up: 100.0, down: 1.0 },
];

// What a field is measured in: the factor from its own unit to SI, and the dimension. Fields in degrees and litres per second
// keep those units, because that is what they are called.
fn size_of(unit: Unit) -> Size {
    return match unit {
        None => Size { .. }, Metre => Size { dim: [1, 0, 0, 0, 0, 0, 0], .. }, MetrePerSecond => Size { dim: [1, 0, -1, 0, 0, 0, 0], .. },
        MetrePerSecond2 => Size { dim: [1, 0, -2, 0, 0, 0, 0], .. }, Kilogram => Size { dim: [0, 1, 0, 0, 0, 0, 0], .. },
        Density => Size { dim: [-3, 1, 0, 0, 0, 0, 0], .. }, Second => Size { dim: [0, 0, 1, 0, 0, 0, 0], .. },
        Kelvin => Size { dim: [0, 0, 0, 0, 1, 0, 0], .. }, Pascal => Size { dim: [-1, 1, -2, 0, 0, 0, 0], .. },
        PascalSecond => Size { dim: [-1, 1, -1, 0, 0, 0, 0], .. }, Volt => Size { dim: [2, 1, -3, -1, 0, 0, 0], .. },
        Ohm => Size { dim: [2, 1, -3, -2, 0, 0, 0], .. }, Siemens => Size { dim: [-2, -1, 3, 2, 0, 0, 0], .. },
        Watt => Size { dim: [2, 1, -3, 0, 0, 0, 0], .. }, Joule => Size { dim: [2, 1, -2, 0, 0, 0, 0], .. },
        LitrePerSecond => Size { up: 1.0, down: 1000.0, dim: [3, 0, -1, 0, 0, 0, 0] },
        Degree => Size { up: 3.141592653589793, down: 180.0, .. }, Share => Size { .. }, Text => Size { .. },
    };
}
fn unit_name(unit: Unit) -> const u8[:] {                         // for messages: a length ("30 cm")
    return match unit {
        None => "a number", Metre => "a length like '30 cm'", MetrePerSecond => "a speed like '5 m/s'", MetrePerSecond2 => "an acceleration like '9.81 m/s²'",
        Kilogram => "a mass like '2 kg'", Density => "a density like '1000 kg/m³'", Second => "a time like '20 ms'", Kelvin => "a temperature like '60 °C'",
        Pascal => "a pressure like '2 GPa'", PascalSecond => "a viscosity like '10 Pa·s'", Volt => "a voltage like '12 V'", Ohm => "a resistance like '50 Ω'",
        Siemens => "a conductance like '2 S'", Watt => "a power like '24 W'", Joule => "an energy like '5 kJ'", LitrePerSecond => "a flow like '0.5 L/s'",
        Degree => "an angle like '15 deg'", Share => "a share like 0.5 or '50 %'", Text => "a text",
    };
}

fn number(text: const u8[:], unit: Unit) -> f64, bool {           // "60 °C" → 333.15
    let v, wrong = measure(text, unit, false);
    return v, wrong == Wrong.Nothing;
}

// step: a difference and not a place on the scale, so 10 °C are 10 K.
fn measure(text: const u8[:], unit: Unit, step: bool) -> f64, Wrong {
    let t = trim(text);
    let size = number_length(t);
    if size == 0 || unit == Unit.Text { return 0.0, Wrong.NoNumber; }
    let v, ok = parse_flt(t[..size]);
    if !ok || v > 1.0e300 || v < -1.0e300 { return 0.0, Wrong.NoNumber; }
    let rest = trim(t[size..]);
    if rest.len == 0 { return v, Wrong.Nothing; }
    let want = size_of(unit);
    if rest == "°C" || rest == "°F" || rest == "dB" {
        if rest == "dB" && unit == Unit.None { return core::exact_exp(v * 0.11512925464970229), Wrong.Nothing; }      // loudness: 20 dB are 10 times
        if unit != Unit.Kelvin && unit != Unit.None { return 0.0, Wrong.OtherUnit; }
        if rest == "°C" { return if step { v } else { v + 273.15 }, Wrong.Nothing; }
        return if step { v * 5.0 / 9.0 } else { (v + 459.67) * 5.0 / 9.0 }, Wrong.Nothing;
    }
    let have, known = product(rest);
    if !known { return 0.0, Wrong.UnknownUnit; }
    if unit == Unit.Degree && (have.up / have.down == want.up / want.down) { return v, Wrong.Nothing; }   // no detour through radians
    if unit != Unit.None && have.dim != want.dim { return 0.0, Wrong.OtherUnit; }
    return v * (have.up * want.down) / (have.down * want.up), Wrong.Nothing;
}

// "W/(m·K)", "kg/m³", "m/s^2". Everything after the first / divides, so W/m·K means the same as W/(m·K).
fn product(text: const u8[:]) -> Size, bool {
    var all = Size { .. };
    var below = false;
    var i = 0;
    var any = false;
    while i < text.len {
        let c = text[i];
        if c == ' ' || c == '*' || c == '(' || c == ')' { i += 1; continue; }
        if starts_with(text[i..], "·") || starts_with(text[i..], "⋅") { i += if c == 0xc2 { 2 } else { 3 }; continue; }
        if c == '/' { below = true; i += 1; continue; }
        if c == '1' && below == false && !any { i += 1; any = true; continue; }     // 1/m
        let from = i;
        while i < text.len && letter(text, i) { i += 1; }
        if i == from { return all, false; }
        let one, known = symbol(text[from..i]);
        if !known { return all, false; }
        let power, used = exponent(text[i..]);
        i += used;
        any = true;
        let n = if below { -power } else { power };
        for k in 7 { all.dim[k] = (all.dim[k] + one.dim[k] * n) as! i8; }
        for _ in abs(n) {
            all.up *= if n > 0 { one.up } else { one.down };
            all.down *= if n > 0 { one.down } else { one.up };
        }
        if all.up > 1.0e200 || all.down > 1.0e200 { return all, false; }
    }
    return all, any;
}
fn letter(t: const u8[:], i: i64) -> bool {                       // part of a unit's name; ² ³ · begin with 0xc2 and are none
    let c = t[i];
    if c == 0xc2 { return i + 1 < t.len && (t[i + 1] == 0xb0 || t[i + 1] == 0xb5); }          // ° µ
    if c == 0xb0 || c == 0xb5 { return i > 0 && t[i - 1] == 0xc2; }
    return ascii::is_alpha(c) || c == '%' || c == 0xce || (i > 0 && t[i - 1] == 0xce);        // Ω μ
}
fn exponent(t: const u8[:]) -> i64, i64 {                         // ², ^2, 2, ^-1; how many bytes it takes
    if starts_with(t, "²") { return 2, 2; }
    if starts_with(t, "³") { return 3, 2; }
    var i = 0;
    var sign = 1;
    if i < t.len && t[i] == '^' { i += 1; }
    if i + 1 < t.len && t[i] == '-' && ascii::is_digit(t[i + 1]) { sign = -1; i += 1; }
    if i < t.len && t[i] >= '1' && t[i] <= '9' { return sign * (t[i] as i64 - '0'), i + 1; }
    return 1, 0;
}
fn symbol(name: const u8[:]) -> Size, bool {
    for &s in SYMBOLS { if s.name == name { return Size { up: s.up, down: s.down, dim: s.dim }, true; } }
    for &p in PREFIXES {
        if !starts_with(name, p.name) { continue; }
        let rest = name[p.name.len..];
        for &s in SYMBOLS { if s.prefix && s.name == rest { return Size { up: s.up * p.up, down: s.down * p.down, dim: s.dim }, true; } }
    }
    return Size { .. }, false;
}
