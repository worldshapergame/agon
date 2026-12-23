// tests/session/toy/logic (WS8): parts with one value each that spreads along wires. See ../README.md.
import std;
import core;
import data;
import matter;
import binary;
import world;
namespace logic;

struct Part {
    kind: u32 = 0, on: core::PieceId = core::PieceId { .. }, at: core::FinePos = core::FinePos { .. }, turn: core::Turn = core::Turn { .. },
    knobs: i32[8] = [0; 8], by: core::PlayerId = core::PlayerId { .. },
}
struct Pin { part: core::PartId = core::PartId { .. }, pin: u8 = 0 }
struct Signal { pin: Pin = Pin { .. }, volts: f32 = 0.0 }
struct Lamp { on: core::PieceId = core::PieceId { .. }, at: core::FinePos = core::FinePos { .. }, color: u32 = 0xffffffff, lumens: f32 = 0.0 }

struct Item { id: u32 = 0, p: Part = Part { .. }, value: i32 = 0, down: bool = false, held: bool = false, hold: i32 = 0 }
struct Line { a: Pin = Pin { .. }, b: Pin = Pin { .. } }
root struct Circuit { live: i32 = 0, items: Item[>..<] = [], lines: Line[>..<] = [], ask: matter::Sense[>..] = [], found: core::PartId[>..] = [] }
let KINDS = ["button", "lamp", "heater", "sensor"];

fn create(c: Circuit&) { c.items.clear();  c.lines.clear();  c.ask.clear(); }
fn reload(c: Circuit&, d: const data::Store&) {}
fn at(c: const Circuit&, id: core::PartId) -> i64 { return c.items.find_index() { it.id == id.id }; }
fn place(c: Circuit&, id: core::PartId, p: const Part&) { let i = at(c, id);  if i >= 0 { c.items[i].p = copy(p); } else { c.items.push(Item { id: id.id, p: copy(p), .. }); }  senses_again(c); }
fn remove(c: Circuit&, id: core::PartId) { c.items.retain() { it.id != id.id };  c.lines.retain() { it.a.part.id != id.id && it.b.part.id != id.id };  senses_again(c); }
fn set_knob(c: Circuit&, id: core::PartId, knob: u8, value: i32) { let i = at(c, id);  if i >= 0 { c.items[i].p.knobs[knob] = value; } }
fn press(c: Circuit&, id: core::PartId, by: core::PlayerId, down: bool) { let i = at(c, id);  if i >= 0 { c.items[i].down = down; } }
fn same(a: Pin, b: Pin) -> bool { return a.part.id == b.part.id && a.pin == b.pin; }
fn connect(c: Circuit&, a: Pin, b: Pin, ohms: i32, on: bool) { if on { c.lines.push(Line { a: a, b: b }); } else { c.lines.retain() { !(same(it.a, a) && same(it.b, b)) && !(same(it.a, b) && same(it.b, a)) }; } }
fn drive(c: Circuit&, p: Pin, millivolts: i32, on: bool) { let i = at(c, p.part);  if i >= 0 { c.items[i].held = on;  c.items[i].hold = millivolts; } }
fn senses_again(c: Circuit&) { c.ask.clear();  for &i in c.items { if i.p.kind == 3 { c.ask.push(matter::Sense { id: i.id, at: i.p.at, .. }); } } }
fn step(c: Circuit&, tick: i64, readings: const matter::Reading[:], acts: matter::Acts&, out: Signal[>..]&) {
    for &r in readings { let i = at(c, core::PartId { id: r.id });  if i >= 0 { c.items[i].value = r.value % 100000; } }
    for &i in c.items { if i.p.kind == 0 { i.value = if i.down { 5000 } else { i.value * 7 / 8 }; }  if i.held { i.value = i.hold; } }
    for &l in c.lines {
        let a = at(c, l.a.part);
        let b = at(c, l.b.part);
        if a < 0 || b < 0 { continue; }
        let d = (c.items[a].value - c.items[b].value) / 4;
        c.items[a].value -= d;
        c.items[b].value += d;
    }
    for &i in c.items {
        if i.p.kind == 2 && i.value > 1000 { acts.brushes.push(matter::Brush { kind: matter::BrushKind.Heat, at: i.p.at, radius: 262144, heat: i.value / 10, .. }); }
        if i.p.kind == 1 && i.value > 100 { out.push(Signal { pin: Pin { part: core::PartId { id: i.id }, .. }, volts: i.value / 1000.0 }); }
    }
}
fn senses(c: const Circuit&) -> const matter::Sense[:] { return c.ask[..]; }
let dark: Lamp[] = [];
fn lamps(c: const Circuit&) -> const Lamp[:] { return dark; }
fn part(c: const Circuit&, id: core::PartId) -> Part, bool { let i = at(c, id);  if i < 0 { return Part { .. }, false; }  return c.items[i].p, true; }
var found: core::PartId[>..] = [];
fn parts(c: const Circuit&, kind: u32) -> const core::PartId[:] { found.clear();  for &i in c.items { if i.p.kind == kind { found.push(core::PartId { id: i.id }); } }  return found[..]; }
fn volts(c: const Circuit&, p: Pin) -> f32 { let i = at(c, p.part);  return if i < 0 { 0.0 } else { c.items[i].value / 1000.0 }; }
fn kind(c: const Circuit&, name: const u8[:]) -> u32, bool { for n, i in KINDS { if n == name { return i as! u32, true; } }  return 0, false; }
fn kind_name(c: const Circuit&, kind: u32) -> const u8[:] { return if kind < 4 { KINDS[kind] } else { "" }; }
fn write(c: const Circuit&, out: u8[>..]&) {
    binary::write_u32le(out, c.items.len as! u32);
    for &i in c.items { world::store(out, i); }
    binary::write_u32le(out, c.lines.len as! u32);
    for &l in c.lines { world::store(out, l); }
}
fn read(c: Circuit&, from: const u8[:]) -> bool {
    c.items.clear();  c.lines.clear();
    var r = binary::reader(from);
    let n, a = binary::read_u32le(r);
    if !a || n > 1000000 { return false; }
    for i in 0..n { var v = Item { .. };  if !world::take(r, v) { return false; }  c.items.push(v); }
    let m, b = binary::read_u32le(r);
    if !b || m > 1000000 { return false; }
    for i in 0..m { var v = Line { .. };  if !world::take(r, v) { return false; }  c.lines.push(v); }
    senses_again(c);
    return true;
}
fn hash(c: const Circuit&) -> u64 {
    var h: u64 = 3;
    for &i in c.items {
        var k: i64 = 0;
        for x, n in i.p.knobs { k += x * (n * 2 + 1); }
        h += hash_combine(hash_combine(::hash(i.id), ::hash(i.value) ^ world::place_hash(i.p.at)), ::hash(k) ^ ::hash(i.p.kind) ^ ::hash(i.p.on.id as u64 << 20) ^ (if i.down { 8 } else { 0 }) ^ (if i.held { ::hash(i.hold as i64 << 30) } else { 0 }));
    }
    for &l in c.lines { h += hash_combine(::hash(l.a.part.id), ::hash(l.a.pin)) + hash_combine(::hash(l.b.part.id), ::hash(l.b.pin)); }
    return h;
}
