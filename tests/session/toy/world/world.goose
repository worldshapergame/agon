// tests/session/toy/world (WS8): a world that keeps lists and adds them up. See ../README.md.
import vec;
import std;
import core;
import data;
import binary;
namespace world;

struct Edit {
    op: EditOp = EditOp.Add, shape: EditShape = EditShape.Ball { r: 65536 }, level: i8 = 0, on: core::PieceId = core::PieceId { .. },
    at: core::FinePos = core::FinePos { .. }, turn: core::Turn = core::Turn { .. }, blend: i32 = 0, strength: i32 = 65536, recipe: u32 = 0,
    by: core::PlayerId = core::PlayerId { .. },
}
enum EditOp { Add, Remove, Paint, Smooth, Sharpen, Flatten, Grab }
enum EditShape { Ball { r: i32 }, Block { half: i32[3], r: i32 }, Tube { r: i32, half_len: i32 }, Ring { r: i32, t: i32 }, Stroke { first: u32, count: u32 } }
struct StrokePoint { step: i16[3] = [0; 3], r: u16 = 0 }
struct Brick {
    on: core::PieceId = core::PieceId { .. }, at: core::CellPos = core::CellPos { .. }, level: i8 = 0, same: bool = false,
    made_by: core::EditId = core::EditId { .. }, order: u32 = 0,
    recipes: u16[16] = [0; 16], kind: u8[512] = [0; 512], shape: i16[512] = [0; 512], heat: u16[64] = [0; 64], fill: u8[64] = [0; 64],
}
struct Piece {
    at: core::FinePos = core::FinePos { .. }, turn: core::Turn = core::Turn { .. }, scale: i32 = 65536, loose: bool = false,
    by: core::PlayerId = core::PlayerId { .. },
}
struct RayHit {
    t: f32 = 0.0, p: float3 = float3 { 0.0, 0.0, 0.0 }, n: float3 = float3 { 0.0, 1.0, 0.0 }, recipe: u32 = 0,
    on: core::PieceId = core::PieceId { .. }, at: core::FinePos = core::FinePos { .. }, edit: core::EditId = core::EditId { .. },
}
struct PickedBrick { at: core::CellPos = core::CellPos { .. }, level: i8 = 0, cells: u64[8] = [0; 8] }
struct Block { cell: u16 = 0, shift: i16[3] = [0; 3], turn: i16[3] = [0; 3], wear: u8 = 0 }
struct Change { on: core::PieceId = core::PieceId { .. }, box: core::CellBox = core::CellBox { .. }, level: i8 = 0 }
struct RegionState { key: core::RegionKey = core::RegionKey { .. }, hash: u64 = 0 }

struct Item { id: u32 = 0, live: bool = true, dots: u32 = 0, e: Edit = Edit { .. } }
struct Dot { id: u32 = 0, n: u32 = 0, p: StrokePoint = StrokePoint { .. } }        // n: which point of its stroke

struct Thing { id: u32 = 0, p: Piece = Piece { .. }, content: i64 = 0, size: i64 = 0, bends: u64 = 0 }      // content: a text in World.texts
struct Rest { at: core::CellPos = core::CellPos { .. }, on: u32 = 0, sum: u64 = 0 }
struct Stub { key: core::RegionKey = core::RegionKey { .. }, hash: u64 = 0 }                                       // a region that lies in the file

root struct World {
    ready: bool = false, seed: u64 = 0, style: u32 = 0, number: u32 = 0,
    items: Item[>..<] = [], dots: Dot[>..<] = [], things: Thing[>..<] = [], texts: u8[>..] = [], rests: Rest[>..<] = [], cuts: u64 = 0,
    stubs: Stub[>..<] = [], calls: i64 = 0, far: i64 = 0,           // far: regions farther than this from every body are let go; 0: never
}
let REST: i8 = 127;                                                 // the region of everything that belongs to no region

fn create(w: World&, style: u32, seed: u64) {
    w.seed = seed;  w.style = style;  w.ready = true;  w.cuts = 0;  w.calls = 0;
    w.items.clear();  w.dots.clear();  w.things.clear();  w.texts.clear();  w.rests.clear();  w.stubs.clear();
}
fn reload(w: World&, d: const data::Store&) {}

fn item(w: const World&, id: u32) -> i64 { return w.items.find_index() { it.id == id }; }
fn thing(w: const World&, id: u32) -> i64 { return w.things.find_index() { it.id == id }; }
// Which regions are in memory is the same on every device, so whoever changes something has to bring its region first.
fn is_here(w: const World&, k: core::RegionKey) -> bool { return w.stubs.find_index() { same_key(it.key, k) } < 0; }
fn add(w: World&, id: core::EditId, e: const Edit&) {
    if !is_here(w, home(e)) { print("shape ", id.id, " goes to region ", home(e).x, " ", home(e).y, " ", home(e).z, ", which is not here"); }
    assert(is_here(w, home(e)));
    let i = item(w, id.id);
    if i >= 0 { w.items[i] = Item { id: id.id, live: true, e: copy(e) }; } else { w.items.push(Item { id: id.id, live: true, e: copy(e) }); }     // its old place
    w.dots.retain() { it.id != id.id };
}
fn set(w: World&, id: core::EditId, e: const Edit&) { assert(is_here(w, home(e)));  let i = item(w, id.id);  if i >= 0 && w.items[i].live { w.items[i].e = copy(e); } }
fn remove(w: World&, id: core::EditId) { let i = item(w, id.id);  if i >= 0 { w.items[i].live = false;  w.items[i].dots = 0;  w.dots.retain() { it.id != id.id }; } }
fn stroke_point(w: World&, id: core::EditId, p: const StrokePoint&) {
    let i = item(w, id.id);
    if i >= 0 && w.items[i].live { w.dots.push(Dot { id: id.id, n: w.items[i].dots, p: copy(p) });  w.items[i].dots += 1; }
}
fn settle(w: World&, b: const Brick&) {
    if !is_here(w, region_of(b.at)) { return; }                     // in the real world awake matter keeps its regions near; this toy does not know it
    let i = w.rests.find_index() { it.at == b.at && it.on == b.on.id };
    let sum = ::hash(bytes_of(b.kind)) + ::hash(b.order);
    if i >= 0 { w.rests[i].sum = sum; } else { w.rests.push(Rest { at: b.at, on: b.on.id, sum: sum }); }
}
fn detach(w: World&, id: core::PieceId, cells: const PickedBrick[:], from: core::PieceId, keep: bool, rough: i32 = 0, seed: u32 = 0) {
    var sum: u64 = 0;
    for &c in cells { sum += ::hash(c.at.x) ^ ::hash(c.at.y * 3) ^ ::hash(c.at.z * 7) ^ ::hash(c.level);  for x, i in c.cells { sum += ::hash(x ^ i as! u64); } }
    let at = w.texts.len;
    format(w.texts, "cells ", sum, " of ", from.id, " ", rough, " ", seed);
    let t = Thing { id: id.id, content: at, size: w.texts.len - at, .. };
    let i = thing(w, id.id);
    if i >= 0 { w.things[i] = t; } else { w.things.push(t); }
    if !keep { w.cuts += hash_combine(sum, from.id); }
}
fn bend(w: World&, id: core::PieceId, level: i8, how: const Block&) {
    let i = thing(w, id.id);
    if i >= 0 { w.things[i].bends += ::hash(how.cell) ^ ::hash(how.wear as u32 << 9); }
}
fn add_piece(w: World&, id: core::PieceId, p: const Piece&, content: const u8[:]) -> bool {
    if content.len > 3 && content[0..3] == "bad" { return false; }
    let at = w.texts.len;
    w.texts.append(content);
    let t = Thing { id: id.id, p: copy(p), content: at, size: content.len, .. };
    let i = thing(w, id.id);
    if i >= 0 { w.things[i] = t; } else { w.things.push(t); }
    return true;
}
fn set_piece(w: World&, id: core::PieceId, p: const Piece&) { let i = thing(w, id.id);  if i >= 0 { w.things[i].p = copy(p); } }
fn remove_piece(w: World&, id: core::PieceId) { w.things.retain() { it.id != id.id }; }
let nothing: Change[] = [];
fn changed(w: const World&) -> const Change[:] { return nothing; }

fn edit(w: const World&, id: core::EditId) -> Edit, bool {
    let i = item(w, id.id);
    if i < 0 || !w.items[i].live { return Edit { .. }, false; }
    return w.items[i].e, true;
}
fn piece(w: const World&, id: core::PieceId) -> Piece, bool {
    if id.id == 0 { return Piece { .. }, true; }
    let i = thing(w, id.id);
    if i < 0 { return Piece { .. }, false; }
    return w.things[i].p, true;
}
var asked: i64 = 0;                                                 // how often `distance` was asked
fn distance(w: const World&, at: core::FinePos) -> i32 {                    // flat ground at y = 0, every live ball and every live block
    asked += 1;
    var d = clamp(at.cell.y * 65536 + (at.sub[1] as i64) * 2, -2000000000, 2000000000) as i32;
    for &i in w.items {
        if !i.live || i.e.on.id != 0 { continue; }
        match i.e.shape {
            Ball b => {
                let x = (at.cell.x - i.e.at.cell.x) as f64;  let y = (at.cell.y - i.e.at.cell.y) as f64;  let z = (at.cell.z - i.e.at.cell.z) as f64;
                let far = clamp(sqrt(x * x + y * y + z * z) * 65536.0 - b.r, -2.0e9, 2.0e9) as! i32;
                match i.e.op { Add => { d = min(d, far); }, Remove => { d = max(d, -far); }, _ => {} }
            },
            Block b => {
                let far = to_block(i.e, b.half, b.r, at);
                match i.e.op { Add => { d = min(d, far); }, Remove => { d = max(d, -far); }, _ => {} }
            },
            _ => {},
        }
    }
    return d;
}
fn sqrt(x: f64) -> f64 { return ::sqrt(x); }
fn to_block(e: const Edit&, half: i32[3], r: i32, at: core::FinePos) -> i32 {      // half: with its rounding r, in cells, 16+16 bits
    var v = [(at.cell.x - e.at.cell.x) + (at.sub[0] - e.at.sub[0]) / 32768.0, (at.cell.y - e.at.cell.y) + (at.sub[1] - e.at.sub[1]) / 32768.0, (at.cell.z - e.at.cell.z) + (at.sub[2] - e.at.sub[2]) / 32768.0];
    let x = -e.turn.q[0] / 16384.0;  let y = -e.turn.q[1] / 16384.0;  let z = -e.turn.q[2] / 16384.0;  let s = e.turn.q[3] / 16384.0;       // turned back
    let c = [y * v[2] - z * v[1] + s * v[0], z * v[0] - x * v[2] + s * v[1], x * v[1] - y * v[0] + s * v[2]];
    v = [v[0] + 2.0 * (y * c[2] - z * c[1]), v[1] + 2.0 * (z * c[0] - x * c[2]), v[2] + 2.0 * (x * c[1] - y * c[0])];
    var out = 0.0;  var inside = -1.0e9;
    for i in 0..3 { let k = abs(v[i]) - (half[i] - r) / 65536.0;  inside = max(inside, k);  if k > 0.0 { out += k * k; } }
    return clamp((::sqrt(out) + min(inside, 0.0)) * 65536.0 - r, -2.0e9, 2.0e9) as! i32;
}
fn connected(w: const World&, on: core::PieceId, from: core::FinePos, same_recipe: bool, reach: i32, out: PickedBrick[>..]&) {
    out.push(PickedBrick { at: core::CellPos { x: from.cell.x & -8, y: from.cell.y & -8, z: from.cell.z & -8 }, cells: [0xffff; 8], .. });
}
fn piece_file(w: const World&, id: core::PieceId, out: u8[>..]&) { let i = thing(w, id.id);  if i >= 0 { out.append(w.texts[w.things[i].content..w.things[i].content + w.things[i].size]); } }

fn home(e: const Edit&) -> core::RegionKey { return if e.on.id != 0 { core::RegionKey { level: REST, .. } } else { region_of(e.at.cell) }; }
fn region_of(at: core::CellPos) -> core::RegionKey { return core::RegionKey { x: at.x >> 8, y: at.y >> 8, z: at.z >> 8, level: 0 }; }
fn dot_hash(d: const Dot&) -> u64 { return hash_combine(::hash(d.id as u64 << 20 | d.n), ::hash(d.p.step[0] + (d.p.step[1] as i64 << 16) + (d.p.step[2] as i64 << 32)) ^ ::hash(d.p.r)); }
fn item_hash(i: const Item&) -> u64 {
    if !i.live { return 0; }
    var h = ::hash(i.id);
    let e .= i.e;
    let kind = match e.shape { Ball b => ::hash(b.r), Block b => ::hash(b.half[0]) ^ ::hash(b.half[1] as i64 * 3) ^ ::hash(b.r), Tube b => ::hash(b.r) ^ 1, Ring b => ::hash(b.r) ^ 2, Stroke => 77 };
    h = hash_combine(h, kind ^ ::hash(match e.op { Add => 0, Remove => 1, Paint => 2, Smooth => 3, Sharpen => 4, Flatten => 5, Grab => 6 }));
    h = hash_combine(h, place_hash(e.at) ^ ::hash(e.turn.q[0] as i64 * 5 + e.turn.q[1] as i64 * 7 + e.turn.q[2] as i64 * 11 + e.turn.q[3]));
    h = hash_combine(h, ::hash(e.level) ^ ::hash(e.on.id as u64 << 8) ^ ::hash(e.blend as i64 * 13) ^ ::hash(e.strength as i64 * 17) ^ ::hash(e.recipe as u64 << 40) ^ ::hash(e.by.slot as u64 << 50));
    return h;
}
fn place_hash(p: core::FinePos) -> u64 { return hash_combine(hash_combine(::hash(p.cell.x), ::hash(p.cell.y)), hash_combine(::hash(p.cell.z), ::hash(p.sub[0] + (p.sub[1] as i64 << 16) + (p.sub[2] as i64 << 32)))); }
fn thing_hash(w: const World&, t: const Thing&) -> u64 {
    let pose = hash_combine(place_hash(t.p.at), ::hash(t.p.turn.q[0] as i64 * 5 + t.p.turn.q[1] as i64 * 7 + t.p.turn.q[2] as i64 * 11 + t.p.turn.q[3] as i64 * 13));
    return hash_combine(hash_combine(::hash(t.id), pose), ::hash(w.texts[t.content..t.content + t.size]) ^ t.bends ^ ::hash(t.p.scale) ^ (if t.p.loose { 99 } else { 0 }) ^ ::hash(t.p.by.slot as u64 << 30));
}
fn rest_hash(r: const Rest&) -> u64 { return hash_combine(::hash(r.at.x) ^ ::hash(r.at.y * 3) ^ ::hash(r.at.z * 5), r.sum ^ ::hash(r.on)); }

fn same_key(a: core::RegionKey, b: core::RegionKey) -> bool { return a.x == b.x && a.y == b.y && a.z == b.z && a.level == b.level; }
fn has_key(keys: const core::RegionKey[:], k: core::RegionKey) -> bool { for x in keys { if same_key(x, k) { return true; } }  return false; }
fn region_hash(w: const World&, k: core::RegionKey) -> u64 {
    var h: u64 = 0;
    if k.level == REST { for &t in w.things { h += thing_hash(w, t); }  h += w.cuts * 31; }
    for &i in w.items { if same_key(home(i.e), k) { h += item_hash(i);  if i.live { for &d in w.dots { if d.id == i.id { h += dot_hash(d); } } } } }
    if k.level != REST { for &r in w.rests { if same_key(region_of(r.at), k) { h += rest_hash(r); } } }
    return h;
}
fn regions(w: const World&, out: RegionState[>..]&) {
    let rest = core::RegionKey { level: REST, .. };
    out.push(RegionState { key: rest, hash: region_hash(w, rest) });
    var keys: core::RegionKey[>..] = [];
    for &i in w.items { let k = home(i.e);  if k.level != REST && !has_key(keys, k) { keys.push(k); } }
    for &r in w.rests { let k = region_of(r.at);  if !has_key(keys, k) { keys.push(k); } }
    for k in keys { out.push(RegionState { key: k, hash: region_hash(w, k) }); }
    for &s in w.stubs { out.push(RegionState { key: s.key, hash: s.hash }); }
}
fn hash(w: const World&) -> u64 {
    var h: u64 = w.cuts * 31 + w.seed;
    for &i in w.items { h += item_hash(i); }
    for &d in w.dots { h += dot_hash(d); }
    for &r in w.rests { h += rest_hash(r); }
    for &t in w.things { h += thing_hash(w, t); }
    for &s in w.stubs { h += s.hash; }
    return h;
}

// As bytes: for every region its key, then what lies in it. Reading a region replaces it.
fn put_place(out: u8[>..]&, p: core::FinePos) { binary::write_i64le(out, p.cell.x);  binary::write_i64le(out, p.cell.y);  binary::write_i64le(out, p.cell.z);  for x in p.sub { binary::write_i16le(out, x); } }
fn get_place(r: binary::Reader&) -> core::FinePos {
    let x, a = binary::read_i64le(r);  let y, b = binary::read_i64le(r);  let z, c = binary::read_i64le(r);
    let i, d = binary::read_i16le(r);  let j, e = binary::read_i16le(r);  let k, f = binary::read_i16le(r);
    return core::FinePos { cell: core::CellPos { x: x, y: y, z: z }, sub: [i, j, k] };
}
fn write(w: const World&, only: const core::RegionKey[:], out: u8[>..]&) {
    var keys: core::RegionKey[>..] = [];
    if only.len > 0 { keys.append(only); } else {
        var all: RegionState[>..] = [];
        regions(w, all);
        for &r in all { let i = w.stubs.find_index() { same_key(it.key, r.key) };  if i < 0 { keys.push(r.key); } }
    }
    for k in keys {
        store(out, k);
        if k.level == REST {                                            // with the table of all regions, so that whoever reads it knows what lies in the file
            binary::write_u64le(out, w.cuts);  binary::write_u32le(out, w.things.len as! u32);
            for &t in w.things { store(out, t);  out.append(w.texts[t.content..t.content + t.size]); }
            var all: RegionState[>..] = [];
            regions(w, all);
            binary::write_u32le(out, all.len as! u32 - 1);
            for &r in all { if r.key.level != REST { store(out, r.key);  store(out, r.hash); } }
        }
        var n: u32 = 0;
        for &i in w.items { if same_key(home(i.e), k) { n += 1; } }
        binary::write_u32le(out, n);
        for &i in w.items {
            if !same_key(home(i.e), k) { continue; }
            store(out, i);
            var m: u32 = 0;
            if i.live { for &d in w.dots { if d.id == i.id { m += 1; } } }                 // of a removed one only its number stays
            binary::write_u32le(out, m);
            if m > 0 { for &d in w.dots { if d.id == i.id { store(out, d); } } }
        }
        n = 0;
        if k.level != REST { for &r in w.rests { if same_key(region_of(r.at), k) { n += 1; } } }
        binary::write_u32le(out, n);
        if n > 0 { for &r in w.rests { if same_key(region_of(r.at), k) { store(out, r); } } }
    }
}
// Any flat struct, field by field.
fn store(out: u8[>..]&, v: bool) { out.push(if v { 1 } else { 0 }); }
fn store(out: u8[>..]&, v: u8) { out.push(v); }
fn store(out: u8[>..]&, v: i8) { out.push(v as! u8); }
fn store(out: u8[>..]&, v: u16) { binary::write_u16le(out, v); }
fn store(out: u8[>..]&, v: i16) { binary::write_i16le(out, v); }
fn store(out: u8[>..]&, v: u32) { binary::write_u32le(out, v); }
fn store(out: u8[>..]&, v: i32) { binary::write_i32le(out, v); }
fn store(out: u8[>..]&, v: u64) { binary::write_u64le(out, v); }
fn store(out: u8[>..]&, v: i64) { binary::write_i64le(out, v); }
fn store(out: u8[>..]&, v: f32) { binary::write_f32le(out, v); }
fn store(out: u8[>..]&, v: const i16[3]&) { for x in v { store(out, x); } }
fn store(out: u8[>..]&, v: const i16[4]&) { for x in v { store(out, x); } }
fn store(out: u8[>..]&, v: const i32[3]&) { for x in v { store(out, x); } }
fn store(out: u8[>..]&, v: const i32[8]&) { for x in v { store(out, x); } }
fn store(out: u8[>..]&, v: const u8[..32]&) { out.push(v.len as! u8);  out.append(v); }
fn store(out: u8[>..]&, v: EditOp) { var i: u8 = 0;  const for <N, V> in variants<EditOp> { if v == V { out.push(i); }  i += 1; } }
fn store(out: u8[>..]&, v: const EditShape&) { var i: u8 = 0;  const for <N, V> in variants<EditShape> { match v { V c => { out.push(i);  const for <F, A> in fields<V> { store(out, c.A); } }, _ => {} }  i += 1; } }
fn store<T>(out: u8[>..]&, v: const T&) { const for <N, A> in fields<T> { store(out, v.A); } }
fn take(r: binary::Reader&, v: bool&) -> bool { let x, ok = binary::read_u8(r);  v = x == 1;  return ok; }
fn take(r: binary::Reader&, v: u8&) -> bool { let x, ok = binary::read_u8(r);  v = x;  return ok; }
fn take(r: binary::Reader&, v: i8&) -> bool { let x, ok = binary::read_i8(r);  v = x;  return ok; }
fn take(r: binary::Reader&, v: u16&) -> bool { let x, ok = binary::read_u16le(r);  v = x;  return ok; }
fn take(r: binary::Reader&, v: i16&) -> bool { let x, ok = binary::read_i16le(r);  v = x;  return ok; }
fn take(r: binary::Reader&, v: u32&) -> bool { let x, ok = binary::read_u32le(r);  v = x;  return ok; }
fn take(r: binary::Reader&, v: i32&) -> bool { let x, ok = binary::read_i32le(r);  v = x;  return ok; }
fn take(r: binary::Reader&, v: u64&) -> bool { let x, ok = binary::read_u64le(r);  v = x;  return ok; }
fn take(r: binary::Reader&, v: i64&) -> bool { let x, ok = binary::read_i64le(r);  v = x;  return ok; }
fn take(r: binary::Reader&, v: f32&) -> bool { let x, ok = binary::read_f32le(r);  v = x;  return ok; }
fn take(r: binary::Reader&, v: i16[3]&) -> bool { for &x in v { if !take(r, x) { return false; } }  return true; }
fn take(r: binary::Reader&, v: i16[4]&) -> bool { for &x in v { if !take(r, x) { return false; } }  return true; }
fn take(r: binary::Reader&, v: i32[3]&) -> bool { for &x in v { if !take(r, x) { return false; } }  return true; }
fn take(r: binary::Reader&, v: i32[8]&) -> bool { for &x in v { if !take(r, x) { return false; } }  return true; }
fn take(r: binary::Reader&, v: u8[..32]&) -> bool { let n, a = binary::read_u8(r);  let x, ok = binary::read_bytes(r, min(n, 32));  if a && ok { v = x; }  return a && ok; }
fn take(r: binary::Reader&, v: EditOp&) -> bool { let k, ok = binary::read_u8(r);  var i: u8 = 0;  const for <N, V> in variants<EditOp> { if i == k { v = V; }  i += 1; }  return ok && k < i; }
fn take(r: binary::Reader&, v: EditShape&) -> bool {
    let k, ok = binary::read_u8(r);
    var i: u8 = 0;
    const for <N, V> in variants<EditShape> { if i == k { var c = default<V>();  const for <F, A> in fields<V> { if !take(r, c.A) { return false; } }  v = c; }  i += 1; }
    return ok && k < i;
}
fn take<T>(r: binary::Reader&, v: T&) -> bool { const for <N, A> in fields<T> { if !take(r, v.A) { return false; } }  return true; }
fn drop_region(w: World&, k: core::RegionKey) {
    for &i in w.items { if i.live && same_key(home(i.e), k) { let id = i.id;  w.dots.retain() { it.id != id }; } }
    w.items.retain() { !same_key(home(it.e), k) };
    if k.level != REST { w.rests.retain() { !same_key(region_of(it.at), k) }; }
    w.stubs.retain() { !same_key(it.key, k) };
}
fn read(w: World&, from: const u8[:]) -> bool {
    var r = binary::reader(from);
    while r.pos < from.len {
        var k = core::RegionKey { .. };
        if !take(r, k) { return false; }
        drop_region(w, k);
        if k.level == REST {
            let cuts, a = binary::read_u64le(r);
            let n, b = binary::read_u32le(r);
            if !a || !b { return false; }
            w.cuts = cuts;  w.things.clear();
            for i in 0..n { var t = Thing { .. };  if !take(r, t) { return false; }  let c, ok = binary::read_bytes(r, t.size);  if !ok { return false; }  t.content = w.texts.len;  w.texts.append(c);  w.things.push(t); }
            let m, d = binary::read_u32le(r);
            if !d { return false; }
            w.stubs.clear();
            for i in 0..m { var s = Stub { .. };  if !take(r, s.key) || !take(r, s.hash) { return false; }  w.stubs.push(s); }
        }
        let n, a = binary::read_u32le(r);
        if !a { return false; }
        for i in 0..n {
            var x = Item { .. };
            if !take(r, x) { return false; }
            w.items.push(x);
            let m, b = binary::read_u32le(r);
            if !b { return false; }
            for j in 0..m { var d = Dot { .. };  if !take(r, d) { return false; }  w.dots.push(d); }
        }
        let q, b = binary::read_u32le(r);
        if !b { return false; }
        for i in 0..q { var x = Rest { .. };  if !take(r, x) { return false; }  w.rests.push(x); }
    }
    return true;
}
// Far regions: near is what lies within `far` regions of a body.
fn is_near(w: const World&, k: core::RegionKey) -> bool {
    if w.far == 0 || k.level == REST { return true; }
    for &t in w.things { if t.id >= 1 && t.id <= 16 { let b = region_of(t.p.at.cell);  if abs(b.x - k.x) <= w.far && abs(b.y - k.y) <= w.far && abs(b.z - k.z) <= w.far { return true; } } }
    return false;
}
fn wanted(w: const World&, out: core::RegionKey[>..]&) { for &s in w.stubs { if is_near(w, s.key) { out.push(s.key); } } }
fn let_go(w: World&, out: u8[>..]&) -> core::RegionKey, bool {
    var go = core::RegionKey { level: REST, .. };
    for &i in w.items { if !is_near(w, home(i.e)) { go = home(i.e);  break; } }
    if go.level == REST { for &r in w.rests { if !is_near(w, region_of(r.at)) { go = region_of(r.at);  break; } } }
    if go.level == REST { return go, false; }
    let one = [go];
    write(w, one, out);
    let h = region_hash(w, go);
    drop_region(w, go);
    w.stubs.push(Stub { key: go, hash: h });
    return go, true;
}
fn fall(w: World&, out: core::PieceId[>..]&) {}
fn begin_tick(w: World&, tick: i64) -> bool {
    w.calls += 1;
    for &s in w.stubs { if is_near(w, s.key) { return false; } }                    // the session has to bring it from the file first
    return slow == 0 || w.calls % slow != 1;
}
var slow = 0;                                                                       // every so many calls the answer is still on its way

fn sdf(w: const World&, p: float3) -> f32 { return p.y; }
fn raycast(w: const World&, o: float3, d: float3, reach: f32) -> RayHit, bool { return RayHit { .. }, false; }
fn ray_from(w: const World&, from: core::FinePos, d: float3, reach: f32) -> RayHit, bool { return RayHit { .. }, false; }
fn preview(w: World&, stroke: u32, e: const Edit&, of: core::EditId = core::EditId { .. }) {}
fn preview_point(w: World&, stroke: u32, p: const StrokePoint&) {}
fn preview_piece(w: World&, id: core::PieceId, to: const Piece&) {}
fn preview_end(w: World&, stroke: u32) {}
fn prepare_frame(w: World&, view: const core::View&, hidden: core::PieceId) {}
fn statistics(w: const World&) -> Statistics { return Statistics { .. }; }
struct Statistics { pages: i32 = 0, asked: i32 = 0, baked: i32 = 0 }
