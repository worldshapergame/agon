// src/core/core.goose (WS1): what every package shares: units, places, ids, exact mathematics, hash, compression.
// Contract: docs/ARCHITECTURE.md §2. The rules for everything called "exact" are in §11.
import binary;
import vec;
namespace core;

// ── Units (§2.1) ────────────────────────────────────────────────────────────────────────

let CELL: f32 = 0.0625;                                // metres: the exact cell of level 0; level L has CELL * 2^L
let BRICK_CELLS: i32 = 8;                              // 0.5 m
let REGION_CELLS: i32 = 256;                           // 16 m
let TICKS_PER_SECOND: i32 = 60;
let STEPS_PER_TICK: i32 = 6;                           // matter steps of 1/360 s
let LATE: i64 = 4;                                     // what the GPU finds out in tick T takes effect in tick T + 4

// ── Exact side: whole numbers, equal on every device ────────────────────────────────────

struct CellPos { x: i64 = 0, y: i64 = 0, z: i64 = 0 }
struct FinePos { cell: CellPos = CellPos { .. }, sub: i16[3] = [0; 3] }   // cell plus 1/32768 parts: places in commands and edits
struct Turn { q: i16[4] = [0, 0, 0, 16384] }           // unit quaternion in 1/16384 parts
struct CellBox { lo: CellPos = CellPos { .. }, hi: CellPos = CellPos { .. } }
struct RegionKey { x: i64 = 0, y: i64 = 0, z: i64 = 0, level: i8 = 0 }
struct EditId { id: u32 = 0 }                          // given in command order, so equal everywhere; upper half: reserved by world code
struct PieceId { id: u32 = 0 }                         // 0: the ground; 1 to 16: the bodies of the players; above: like EditId
struct PartId { id: u32 = 0 }
struct PlayerId { slot: u8 = 0 }                       // 0 to 15; 254: everyone; 255: the world itself (world code, rules)
struct Hash { bytes: u8[32] = [0; 32] }                // BLAKE2b

// ── Screen side: decimals relative to an anchor ─────────────────────────────────────────

struct Rect { x: f32 = 0.0, y: f32 = 0.0, w: f32 = 0.0, h: f32 = 0.0 }    // logical points, origin top-left
fn inside(r: Rect, x: f32, y: f32) -> bool { return x >= r.x && y >= r.y && x < r.x + r.w && y < r.y + r.h; }
struct View {
    anchor: CellPos = CellPos { .. },                  // global cell at the picture's origin
    position: float3 = float3 { 0.0, 1.7, 0.0 },       // camera relative to the anchor, metres
    forward: float3 = float3 { 0.0, 0.0, -1.0 }, up: float3 = float3 { 0.0, 1.0, 0.0 },
    fov_y_rad: f32 = 1.05, near: f32 = 0.02,
    ortho: bool = false, ortho_height: f32 = 10.0,
}

struct Profile {                                       // the player: data kind `profile`, item `player`; read by app, player, net and ui
    name: u8[..24] = "", color: u32 = 0xffe58a2e,      // alpha, blue, green, red
    language: u8[..8] = "en",                          // a file of `text`
    ask: bool = true,                                  // before someone joins
    keep_open: bool = true,                            // others may continue in my world when I leave
}

// ── Places ──────────────────────────────────────────────────────────────────────────────

fn metres(p: CellPos, anchor: CellPos) -> float3 {     // exact to screen: the lower corner of the cell
    return float3 { axis_metres(p.x - anchor.x, 0), axis_metres(p.y - anchor.y, 0), axis_metres(p.z - anchor.z, 0) };
}
fn metres(p: FinePos, anchor: CellPos) -> float3 {     // the same for a place inside a cell
    return float3 {
        axis_metres(p.cell.x - anchor.x, p.sub[0]), axis_metres(p.cell.y - anchor.y, p.sub[1]),
        axis_metres(p.cell.z - anchor.z, p.sub[2]),
    };
}
fn cell_of(p: float3, anchor: CellPos) -> FinePos {    // screen to exact, rounded; the only way in
    let x, sx = axis_cell(p.x);
    let y, sy = axis_cell(p.y);
    let z, sz = axis_cell(p.z);
    return FinePos { cell: CellPos { x: anchor.x + x, y: anchor.y + y, z: anchor.z + z }, sub: [sx, sy, sz] };
}
fn axis_metres(cells: i64, sub: i16) -> f32 { return ((cells + sub / 32768.0) * 0.0625) as f32; }
fn axis_cell(m: f32) -> i64, i16 {
    // Counted in 1/32768 cells first, so that rounding up into the next cell needs no special case.
    let parts = whole(m as f64 * 524288.0, 4.0e18);    // 16 cells per metre x 32768
    return parts >> 15, (parts & 32767) as i16;
}

// Nearest whole number, brought into range first; an invalid number (NaN) gives 0.
fn whole(x: f64, most: f64) -> i64 {
    if x != x { return 0; }
    let r = if x < -most { -most } else if x > most { most } else { x };
    return (r + (if r < 0.0 { -0.5 } else { 0.5 })) as! i64;
}

// ── Random numbers without a running state (§11 rule 7) ─────────────────────────────────
// The same function is exact_rand in shaders/common/exact.glsl; tests/core compares both.

fn rand(seed: u64, tick: i64, place: CellPos, purpose: u32) -> u32 {
    var h = stir(purpose, seed as! u32);
    h = stir(h, (seed >> 32) as! u32);
    h = stir(h, tick as! u32);      h = stir(h, (tick >> 32) as! u32);
    h = stir(h, place.x as! u32);   h = stir(h, (place.x >> 32) as! u32);
    h = stir(h, place.y as! u32);   h = stir(h, (place.y >> 32) as! u32);
    h = stir(h, place.z as! u32);   h = stir(h, (place.z >> 32) as! u32);
    return calm(h);
}
// One round and the last mixing of MurmurHash3 (32 bit, by Austin Appleby, public domain).
fn stir(h: u32, value: u32) -> u32 {
    let k = value * 0xcc9e2d51;
    let m = h ^ (((k << 15) | (k >> 17)) * 0x1b873593);
    return ((m << 13) | (m >> 19)) * 5 + 0xe6546b64;
}
fn calm(h: u32) -> u32 {
    var x = (h ^ (h >> 16)) * 0x85ebca6b;
    x = (x ^ (x >> 13)) * 0xc2b2ae35;
    return x ^ (x >> 16);
}

// ── sin, cos, exp, log from + - x / only (§11 rule 5) ───────────────────────────────────
// Every processor rounds these four the same way, so the results are equal to the last bit. They are series that
// end where the next term no longer shows; tests/core compares them with 60-digit values: at most 1 unit in the last
// place for |x| up to 1,000,000. A number that is no angle (beyond 1e15, endless, invalid) counts as 0.

fn exact_sin(x: f64) -> f64 {
    let n, r, rest = quarter(x);
    let v = if n & 1 == 0 { sin_part(r, rest) } else { cos_part(r, rest) };
    return if n & 2 == 0 { v } else { -v };
}
fn exact_cos(x: f64) -> f64 {
    let n, r, rest = quarter(x);
    let v = if n & 1 == 0 { cos_part(r, rest) } else { sin_part(r, rest) };
    return if (n + 1) & 2 == 0 { v } else { -v };
}
fn exact_exp(x: f64) -> f64 {                          // from 0 (below -708) to e^709
    if x != x { return 1.0; }
    if x < -708.0 { return 0.0; }
    let y = if x > 709.0 { 709.0 } else { x };
    let k = whole(y * 1.4426950408889634, 2000.0);
    let hi = y - k * 0.6931471803691238;               // ln 2 in two parts; k times the first one is exact
    let lo = k * 1.9082149292705877e-10;
    let r = hi - lo;
    let rest = (hi - r) - lo;
    var s = 1.6059043836821613e-10;                    // 1/13!
    s = s * r + 2.08767569878681e-09;
    s = s * r + 2.505210838544172e-08;
    s = s * r + 2.755731922398589e-07;
    s = s * r + 2.7557319223985893e-06;
    s = s * r + 2.48015873015873e-05;
    s = s * r + 0.0001984126984126984;
    s = s * r + 0.001388888888888889;
    s = s * r + 0.008333333333333333;
    s = s * r + 0.041666666666666664;
    s = s * r + 0.16666666666666666;
    s = s * r + 0.5;
    let e = 1.0 + (r + (r * r * s + rest * (1.0 + r)));
    return e * binary::f64_of_bits(((k + 1023) as! u64) << 52);
}
fn exact_log(x: f64) -> f64 {                          // of 0 and below: the logarithm of the smallest number there is
    if !(x > 0.0) { return -744.4400719213812; }
    var v = if x > 1.7976931348623157e308 { 1.7976931348623157e308 } else { x };
    var k: i64 = 0;
    if v < 2.2250738585072014e-308 { v = v * 18014398509481984.0; k = -54; }
    let bits = binary::bits_of_f64(v);
    k += ((bits >> 52) as! i64) - 1023;
    var m = binary::f64_of_bits((bits & 0x000fffffffffffff) | 0x3ff0000000000000);       // 1 to 2
    if m > 1.4142135623730951 { m = m * 0.5; k += 1; }
    let f = m - 1.0;
    let s = f / (2.0 + f);
    let z = s * s;
    var t = 0.08695652173913043;                       // 2/23, 2/21, ... 2/3
    t = t * z + 0.09523809523809523;
    t = t * z + 0.10526315789473684;
    t = t * z + 0.11764705882352941;
    t = t * z + 0.13333333333333333;
    t = t * z + 0.15384615384615385;
    t = t * z + 0.18181818181818182;
    t = t * z + 0.2222222222222222;
    t = t * z + 0.2857142857142857;
    t = t * z + 0.4;
    t = t * z + 0.6666666666666666;
    let half = 0.5 * f * f;                            // log(1 + f) = f - half + s (half + z t)
    let low = s * (half + z * t) + k * 1.9082149292705877e-10;
    return k * 0.6931471803691238 - ((half - low) - f);
}

// 1 / x and 1 / square root of x for x > 0, in 32-bit decimals: the same functions as in shaders/common/exact.glsl, for
// what is calculated on both sides. Each: a start value from whole numbers, then three Newton steps.
fn exact_rcp(x: f32) -> f32 {
    var r = binary::f32_of_bits(0x7EF311C7 - binary::bits_of_f32(x));
    r = r * (2.0 - x * r);
    r = r * (2.0 - x * r);
    return r * (2.0 - x * r);
}
fn exact_rsq(x: f32) -> f32 {
    let h = 0.5 * x;
    var r = binary::f32_of_bits(0x5F3759DF - (binary::bits_of_f32(x) >> 1));
    r = r * (1.5 - h * r * r);
    r = r * (1.5 - h * r * r);
    return r * (1.5 - h * r * r);
}

// The angle without its whole quarter turns: which quarter, the angle from -pi/4 to pi/4, and what rounding cut off.
fn quarter(x: f64) -> i64, f64, f64 {
    if !(x > -1.0e15 && x < 1.0e15) { return 0, 0.0, 0.0; }    // beyond that there is no angle left in the number
    let n = whole(x * 0.6366197723675814, 1.0e15);
    let far = (x - n * 1.5707963267341256) - n * 6.077100506303966e-11;          // pi/2 in three parts
    let near = n * 2.0222662487959506e-21;
    let r = far - near;
    return n & 3, (if r > 1.0 || r < -1.0 { 0.0 } else { r }), (far - r) - near;
}
fn sin_part(r: f64, rest: f64) -> f64 {
    let z = r * r;
    var s = 2.8114572543455206e-15;                    // 1/17!, -1/15!, ... -1/3!
    s = s * z - 7.647163731819816e-13;
    s = s * z + 1.6059043836821613e-10;
    s = s * z - 2.505210838544172e-08;
    s = s * z + 2.7557319223985893e-06;
    s = s * z - 0.0001984126984126984;
    s = s * z + 0.008333333333333333;
    s = s * z - 0.16666666666666666;
    return r + (r * z * s + rest * (1.0 - 0.5 * z));
}
fn cos_part(r: f64, rest: f64) -> f64 {
    let z = r * r;
    var s = 4.779477332387385e-14;                     // 1/16!, -1/14!, ... 1/4!
    s = s * z - 1.1470745597729725e-11;
    s = s * z + 2.08767569878681e-09;
    s = s * z - 2.755731922398589e-07;
    s = s * z + 2.48015873015873e-05;
    s = s * z - 0.001388888888888889;
    s = s * z + 0.041666666666666664;
    let half = 0.5 * z;
    let one = 1.0 - half;
    return one + (((1.0 - one) - half) + (z * z * s - r * rest));
}

// ── Hash and compression: Monocypher and miniz behind native/abi.h ──────────────────────

extern fn c_hash(bytes: const u8[:], out: Hash&) = "core_hash";
extern fn c_squeeze(from: const u8[:], out: u8[>..]&) = "core_squeeze";
extern fn c_unsqueeze(from: const u8[:], out: u8[>..]&, most_bytes: i64) -> bool = "core_unsqueeze";

fn hash_of(bytes: const u8[:]) -> Hash {               // BLAKE2b: mods, packs, save chunks
    var h = Hash { .. };
    c_hash(bytes, h);
    return h;
}
fn squeeze(from: const u8[:], out: u8[>..]&) { c_squeeze(from, out); }           // deflate, appended to out
fn unsqueeze(from: const u8[:], out: u8[>..]&, most_bytes: i64) -> bool {        // false: damaged, or larger than most_bytes
    return c_unsqueeze(from, out, most_bytes);
}

extern fn c_version(out: u8[>..]&) = "core_version";
extern fn c_simulation(out: Hash&) = "core_simulation";
fn version(out: u8[>..]&) { c_version(out); }          // "0.0.3"
fn simulation_id() -> Hash {                           // devices with the same one calculate the same world (docs/ARCHITECTURE.md §9.2, §11)
    var h = Hash { .. };
    c_simulation(h);
    return h;
}
