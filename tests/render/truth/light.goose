// Follows light through the bodies. The sun's light that a clear or mirroring body has turned is followed from the sun and
// kept where it lands on something matt or on rough metal (photons); all other light is followed back from the eye. No
// light is in both: each path from the sun is cut at the first of those surfaces.
namespace light;

import std;
import math;
import vec;
import tables;
import air;
import matter;
import shapes;
import ways;

type Four = f64[4];

struct Photon { p: double3, power: f64, nm: f64, part: i32, next: i32, way: float3 }

let SLOTS = 1048576;
let LONGEST = 730.0;
// Light within so many nanometres of a wavelength is gathered for it
let ALIKE = 15.0;

var photons: Photon[>..] = [];
var slots: i32[SLOTS] = [-1; SLOTS];
// Photons are gathered from within this distance, in metres
var reach = 0.004;
// What became of the photons' light: sent, landed, gone to the sky, taken on the way
var told = [0.0; 4];
// Only what photons bring to the first matt thing seen: caustics by themselves
var only_photons = false;

// A way to somewhere on the sun's disc, and where on its radius
fn toward_sun(r: rng&) -> double3, f64 {
    let a, b = ways::across(air::sun_way);
    let part = sqrt(rand_flt(r));
    let turn = TAU * rand_flt(r);
    let off = part * air::SUN_RADIUS;
    return normalize(air::sun_way + a * (off * cos(turn)) + b * (off * sin(turn))), part;
}

fn slot_of(x: i64, y: i64, z: i64) -> i64 {
    let mixed = (x as! u64 * 73856093) ^ (y as! u64 * 19349663) ^ (z as! u64 * 83492791);
    return (mixed % SLOTS) as i64;
}

fn cell(v: f64) -> i64 { floor(v / (2.0 * reach)) as i64 }

fn keep(p: double3, part: i32, power: f64, nm: f64, way: double3) {
    let slot = slot_of(cell(p.x), cell(p.y), cell(p.z));
    let next = slots[slot];
    slots[slot] = photons.len as i32;
    let along = float3 { way.x as f32, way.y as f32, way.z as f32 };
    photons.push(Photon { p, power, nm, part, next, along });
}

// A rough metal's facet for light seen along `v`, in the surface's own axes
struct Bounce { way: double3, facet: f64, share: f64 }

fn off_facets(r: rng&, n: double3, d: double3, rough: f64) -> Bounce {
    let a, b = ways::across(n);
    let v = double3 { -dot(d, a), -dot(d, b), max(-dot(d, n), 1.0e-6) };
    let h = matter::seen_facet(v, rough, rand_flt(r), rand_flt(r));
    let facet = dot(v, h);
    let l = h * (2.0 * facet) - v;
    guard l.z > 0.0 else { return Bounce { n, 1.0, 0.0 }; }
    return Bounce { normalize(a * l.x + b * l.y + n * l.z), facet, matter::seen_both(v, l, rough) / matter::seen_one(v, rough) };
}

// Whether light that comes here is kept and seen from the eye, instead of being followed on: all but clear and mirroring
fn lands(m: matter::Matter) -> bool { m.kind == matter::MATT || (m.kind == matter::METAL && m.rough >= matter::SMOOTH) }

// Follows one photon of this much light until it lands, where it is kept. `first`: the body it must
// meet first, else it is not flown at all (below 0: any).
fn fly(r: rng&, start: double3, way: double3, nm: f64, sent: f64, first: i64) {
    var o = start;
    var d = way;
    var power = sent;
    var within: i32 = -1;             // the clear body the light goes through: things may lie in it, as on the floor of a pool
    for step in 200 {
        let hit, met = shapes::nearest(o, d);
        if step == 0 {
            if !met || (first >= 0 && hit.body != first) { return; }
            told[0] += sent;
        }
        if !met { told[2] += power; return; }
        let p = o + d * hit.t;
        let m = matter::matters[shapes::bodies[hit.body].matter];
        let out = shapes::normal(hit.part, p);
        let n = if hit.inside { -out } else { out };
        let cosine = clamp(-dot(d, n), 0.0, 1.0);
        o = p;
        if within >= 0 {
            let left = power * exp(-matter::row(matter::matters[shapes::bodies[within].matter].first + 1, nm) * hit.t);
            told[3] += power - left;
            power = left;
        }
        if lands(m) {
            keep(p, hit.part, power, nm, d);
            told[1] += power;
            return;
        }
        let before = power;
        let index = matter::row(m.first, nm);
        let second = matter::row(m.first + 1, nm);
        if m.kind == matter::CLEAR {
            let from = if hit.inside { index } else { 1.0 };
            let into = if hit.inside { 1.0 } else { index };
            let back, other = matter::boundary(cosine, from, into);
            if rand_flt(r) < back { d = normalize(d + n * (2.0 * cosine)); }
            else { d = normalize(d * (from / into) + n * (from / into * cosine - other)); within = if hit.inside { -1 } else { hit.body }; }
        } else {
            power *= matter::metal_back(cosine, index, second);
            d = normalize(d + n * (2.0 * cosine));
        }
        told[3] += before - power;
        if power < sent * 1.0e-4 { told[3] += power; return; }
    }
    told[3] += power;
}

fn turns_light(b: shapes::Body) -> bool { b.reach > 0.0 && !lands(matter::matters[b.matter]) }

fn forget() {
    photons.clear();
    for &s in slots { s = -1; }
}

// Sends `count` photons from the sun at the bodies that turn light, and keeps them where they land
fn send(r: rng&, count: i64) {
    forget();
    var area = 0.0;
    for b in shapes::bodies { if turns_light(b) { area += PI * b.reach * b.reach; } }
    guard area > 0.0 && air::even < 0.0 else { return; }
    for i in count {
        var pick = rand_flt(r) * area;
        var chosen = -1;
        for b, k in shapes::bodies {
            if turns_light(b) {
                chosen = k;
                pick -= PI * b.reach * b.reach;
                if pick < 0.0 { break; }
            }
        }
        let aim = shapes::bodies[chosen];
        let s, part = toward_sun(r);
        let nm = tables::FIRST + (LONGEST - tables::FIRST) * rand_flt(r);
        let a, b = ways::across(s);
        let off = aim.reach * sqrt(rand_flt(r));
        let turn = TAU * rand_flt(r);
        // (what meets another body first belongs to that one)
        fly(r, aim.middle + a * (off * cos(turn)) + b * (off * sin(turn)) + s * 1000.0, -s, nm,
            air::at(air::sun_here, nm) * air::edge(part, nm) * area * (LONGEST - tables::FIRST) / count, chosen);
    }
}

// How much of the light from `l` rough metal sends to `v`, per steradian (both in the surface's own axes)
fn lobe(v: double3, l: double3, m: matter::Matter, nm: f64) -> f64 {
    let h = normalize(v + l);
    return matter::facets(h.z, m.rough) * matter::seen_both(v, l, m.rough) / (4.0 * v.z * max(l.z, 1.0e-6))
        * matter::metal_back(dot(v, h), matter::row(m.first, nm), matter::row(m.first + 1, nm));
}
fn in_axes(d: double3, a: double3, b: double3, n: double3) -> double3 { double3 { dot(d, a), dot(d, b), max(dot(d, n), 1.0e-6) } }

// The turned sunlight that lands here and goes on to where the ray along `d` came from, at each of the wavelengths
fn gather(p: double3, part: i32, nm: Four, many: i64, m: matter::Matter, n: double3, d: double3) -> Four {
    let a, b = ways::across(n);
    let v = in_axes(-d, a, b, n);
    var sum: Four = [0.0; 4];
    let size = 2.0 * reach;
    let x0 = floor(p.x / size - 0.5) as i64;
    let y0 = floor(p.y / size - 0.5) as i64;
    let z0 = floor(p.z / size - 0.5) as i64;
    for k in 8 {
        let x = x0 + k % 2;
        let y = y0 + k / 2 % 2;
        let z = z0 + k / 4;
        var i = slots[slot_of(x, y, z)];
        while i >= 0 {
            let it .= photons[i];
            i = it.next;
            let far = length_sq(it.p - p) / (reach * reach);
            if far >= 1.0 || it.part != part || cell(it.p.x) != x || cell(it.p.y) != y || cell(it.p.z) != z { continue; }
            let share = 2.0 * (1.0 - far) / (PI * reach * reach) * it.power;
            for j in many {
                guard abs(it.nm - nm[j]) < ALIKE else { continue; }
                let from = double3 { -it.way.x, -it.way.y, -it.way.z };
                let on = if m.kind == matter::MATT { matter::row(m.first, nm[j]) / PI } else { lobe(v, in_axes(from, a, b, n), m, nm[j]) };
                sum[j] += on * share / (min(nm[j] + ALIKE, LONGEST) - max(nm[j] - ALIKE, tables::FIRST));
            }
        }
    }
    return sum;
}

// The light that comes back along this way from what is there, at each of the four wavelengths
fn follow(r: rng&, start: double3, way: double3, nm: Four) -> Four {
    var sum: Four = [0.0; 4];
    var share: Four = [1.0; 4];
    var many = 4;                     // how many of the four still go the same way
    var o = start;
    var d = way;
    var within: i32 = -1;             // the clear body it goes through
    var sees_sun = true;              // not after a surface where light lands: the sun's light on those is counted there
    for step in 400 {
        let hit, met = shapes::nearest(o, d);
        if !met {
            if only_photons { break; }
            for i in many {
                sum[i] += share[i] * air::sky(d, nm[i]);
                if sees_sun { sum[i] += share[i] * air::disc(d, nm[i]); }
            }
            break;
        }
        let p = o + d * hit.t;
        let m = matter::matters[shapes::bodies[hit.body].matter];
        let out = shapes::normal(hit.part, p);
        let n = if hit.inside { -out } else { out };
        let cosine = clamp(-dot(d, n), 0.0, 1.0);
        o = p;
        if within >= 0 { for i in many { share[i] *= exp(-matter::row(matter::matters[shapes::bodies[within].matter].first + 1, nm[i]) * hit.t); } }
        if m.kind == matter::CLEAR {
            var back: Four = [0.0; 4];
            var chance = 0.0;
            for i in many {
                let index = matter::row(m.first, nm[i]);
                let from = if hit.inside { index } else { 1.0 };
                let into = if hit.inside { 1.0 } else { index };
                let sent, other = matter::boundary(cosine, from, into);
                back[i] = sent;
                chance += sent / many;
            }
            if rand_flt(r) < chance {
                for i in many { share[i] *= back[i] / chance; }
                d = normalize(d + n * (2.0 * cosine));
            } else {
                // Each wavelength goes its own way from here: the first goes on, in place of all
                let index = matter::row(m.first, nm[0]);
                let from = if hit.inside { index } else { 1.0 };
                let into = if hit.inside { 1.0 } else { index };
                let sent, other = matter::boundary(cosine, from, into);
                share[0] *= (1.0 - sent) / (1.0 - chance) * many;
                many = 1;
                within = if hit.inside { -1 } else { hit.body };
                d = normalize(d * (from / into) + n * (from / into * cosine - other));
            }
        } else if m.kind == matter::METAL && m.rough < matter::SMOOTH {
            for i in many { share[i] *= matter::metal_back(cosine, matter::row(m.first, nm[i]), matter::row(m.first + 1, nm[i])); }
            d = normalize(d + n * (2.0 * cosine));
        } else {
            let matt = m.kind == matter::MATT;
            if air::even < 0.0 {
                let s, part = toward_sun(r);
                let c = dot(n, s);
                if c > 0.0 && !only_photons && !shapes::blocked(p, s) {
                    let a, b = ways::across(n);
                    for i in many {
                        let on = if matt { matter::row(m.first, nm[i]) / PI } else { lobe(in_axes(-d, a, b, n), in_axes(s, a, b, n), m, nm[i]) };
                        sum[i] += share[i] * c * on * air::at(air::sun_here, nm[i]) * air::edge(part, nm[i]);
                    }
                }
                // Light from the eye's side goes in and out of a clear body, and what each way does to its brightness cancels. That
                // of photons only comes out: for what lies in a clear body, one part in the square of its index reaches the air.
                let landed = gather(p, hit.part, nm, many, m, n, d);
                for i in many {
                    let index = if within >= 0 { matter::row(matter::matters[shapes::bodies[within].matter].first, nm[i]) } else { 1.0 };
                    sum[i] += share[i] * landed[i] / (index * index);
                }
                if only_photons { break; }
            }
            if matt {
                for i in many { share[i] *= matter::row(m.first, nm[i]); }
                d = ways::onward(r, n);
            } else {
                let to = off_facets(r, n, d, m.rough);
                for i in many { share[i] *= to.share * matter::metal_back(to.facet, matter::row(m.first, nm[i]), matter::row(m.first + 1, nm[i])); }
                d = to.way;
            }
            sees_sun = false;
        }
        var most = 0.0;
        for i in many { most = max(most, share[i]); }
        if step >= 4 {
            let stays = min(0.95, most);
            if rand_flt(r) >= stays { break; }
            for i in many { share[i] /= stays; }
        }
    }
    return sum;
}

// Four wavelengths spread evenly over all, the first of them `part` of the way
fn four(part: f64) -> Four {
    var nm: Four = [0.0; 4];
    for i in 4 { nm[i] = tables::FIRST + (LONGEST - tables::FIRST) * fract(part + 0.25 * i); }
    return nm;
}

// What an eye makes of light at those four: CIE X, Y and Z in candela per square metre (or lux)
fn seen(light: Four, nm: Four) -> double3 {
    var xyz = double3 { 0.0, 0.0, 0.0 };
    for i in 4 {
        xyz.x += light[i] * air::at(tables::CIE_X, nm[i]);
        xyz.y += light[i] * air::at(tables::CIE_Y, nm[i]);
        xyz.z += light[i] * air::at(tables::CIE_Z, nm[i]);
    }
    return xyz * (683.0 * (LONGEST - tables::FIRST) / 4.0);
}
