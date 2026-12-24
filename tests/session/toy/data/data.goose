// tests/session/toy/data (WS8): numbers of a struct by their place, and rows that a test sets. See ../README.md.
import std;
namespace data;

root struct Store { count: i32 = 0, gravity: f64 = 0.0, world: u64 = 0, player: u8[..24] = "", versions: u32 = 0 }     // player: its name, in the settings; versions: grows when that changed; gravity: when set, `table` has one row "world" with it; world: the hash of all of it
struct Row<T> { name: u8[..48], from: i32, value: T }
enum Unit {
    None, Metre, MetrePerSecond, MetrePerSecond2, Kilogram, Density, Second, Kelvin, Pascal, PascalSecond, Volt, Ohm, Siemens, Watt, Joule,
    LitrePerSecond, Degree, Share, Text,
}
struct Field { unit: Unit = Unit.None, lo: f64 = -1.0e30, hi: f64 = 1.0e30, log_scale: bool = false, group: u8[..24] = "", help: u8[..120] = "" }

fn table<T>(d: const Store&, kind: const u8[:], out: Row<T>[>..]&) -> bool {
    if kind == "profile" && d.player.len > 0 {
        var own = T { .. };
        const for <N, A> in fields<T> { const if N == "name" { own.A = d.player[..]; } }
        out.push(Row<T> { name: "player", from: 0, value: own });
        return true;
    }
    if d.gravity == 0.0 || kind != "rules" { return false; }
    var v = T { .. };
    const for <N, A> in fields<T> { const if N == "gravity" { v.A = d.gravity; } }
    out.push(Row<T> { name: "world", from: 0, value: v });
    return true;
}
fn version(d: const Store&, kind: const u8[:]) -> u32 { return d.versions; }
fn get<T>(v: const T&, field: u16) -> f64 {
    var i: u16 = 0;
    var x = 0.0;
    const for <N, A> in fields<T> { if i == field { x = number(v.A); }  i += 1; }
    return x;
}
fn set<T>(v: T&, field: u16, to: f64) {
    var i: u16 = 0;
    const for <N, A> in fields<T> { if i == field { give(v.A, to); }  i += 1; }
}
fn number(x: f32) -> f64 { return x; }
fn number<T>(x: const T&) -> f64 { return 0.0; }
fn give(x: f32&, to: f64) { x = to as f32; }
fn give<T>(x: T&, to: f64) {}
fn world_hash(d: const Store&) -> u64 { return d.world; }           // 0: nobody uses mods here
