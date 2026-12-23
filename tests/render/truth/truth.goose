// Draws what the light in a scene really is, slowly. The plan is docs/plans/ws6-truth-pictures.md.
//
//     truth picture <scene> <width> <height> <seconds> <file.pfm> [<seed> [<when> [only]]]     XYZ in candela per square metre
//                   (<scene>: a name of scenes.goose, or a .scene file as the game's renderer reads it; <when>: seconds, for waves; only: caustics by themselves)
//     truth scene <scene> <file>                                               the scene as text, for the game's renderer
//     truth sky <file.goose>                                                   the exact sky as a table, for sky_test.goose
//     truth check                                                              against numbers known without any renderer

import std;
import math;
import vec;
import os;
import tables;
import air;
import matter;
import shapes;
import light;
import scenes;
import checks;

struct Order { width: i32, height: i32, photons: i32, rays: i32, seconds: f64 }
struct Done { passes: i64, sum: f64[] }

// Draws the whole picture over and over, each time with photons and paths of its own, until the time is up
thread_fn work(seed: u64, order: Order) {
    var r = rng { seed };
    let start = clock();
    let e = scenes::eye;
    let ahead = normalize(e.to - e.at);
    let right = normalize(cross(ahead, double3 { 0.0, 1.0, 0.0 }));
    let up = cross(right, ahead);
    let step = 2.0 * tan(radians(e.tall) / 2.0) / order.height;
    var sum: f64[>..] = [];
    var first: f64[>..] = [];                 // where each pixel starts among the wavelengths
    sum.resize(order.width as i64 * order.height * 3, 0.0);
    for i in order.width as i64 * order.height { first.push(rand_flt(r)); }
    var passes = 0;
    while passes == 0 || clock() - start < order.seconds {
        light::send(r, order.photons);
        for y: i64 in order.height {
            for x: i64 in order.width {
                let at = y * order.width + x;
                // (behind glass or water only the first of the four wavelengths is left, and finds the photons near it: several rays,
                // whose first wavelengths are spread evenly, find them all)
                for k in order.rays {
                    let a = (x + rand_flt(r) - order.width / 2.0) * step;
                    let b = (order.height / 2.0 - y - rand_flt(r)) * step;
                    let nm = light::four(fract(first[at] + passes * 0.6180339887498949 + k / order.rays as f64));
                    let xyz = light::seen(light::follow(r, e.at, normalize(ahead + right * a + up * b), nm), nm) / order.rays as f64;
                    sum[at * 3] += xyz.x;
                    sum[at * 3 + 1] += xyz.y;
                    sum[at * 3 + 2] += xyz.z;
                }
            }
        }
        passes++;
    }
    qput(Done { passes: passes, sum: copy(sum) });
}

fn number(text: const u8[:]) -> f64 {
    let v, ok = parse_flt(text);
    assert(ok);
    return v;
}

fn picture(scene: const u8[:], width: i32, height: i32, seconds: f64, path: const u8[:], seed: u64) {
    let t0 = clock();
    guard scenes::build(scene) else { print("no such scene: ", scene); exit(2); }
    let ready = clock() - t0;
    let workers = max(1, hardware_threads());
    var order = Order { width: width, height: height, photons: width * height * 2, rays: 1, seconds: seconds };
    if scenes::water_waves { order.rays = 12; order.photons = 2500000; }           // caustics all over the picture
    for i in workers {
        // (Goose's random numbers count up by 0x9E37...7C15 and mix that: two starts that lie some of these steps apart give the same numbers, only
        // later, and soon the same light. So a worker starts where another mixing of its number says.)
        var start = rng { seed * 64 + i as u64 + 1 };
        thread_spawn(work, rand_u64(start), order);
    }
    var sum: f64[>..] = [];
    sum.resize(width as i64 * height * 3, 0.0);
    var passes = 0;
    for i in workers {
        let d = qget<Done>();
        passes += d.passes;
        for v, k in d.sum { sum[k] += v; }
    }
    var file: u8[>..] = [];
    format(file, "PF\n", width, " ", height, "\n-1.0\n");
    var row: f32[>..] = [];
    for y in height {
        row.clear();
        let from = (height as i64 - 1 - y) * width * 3;
        for k in width as i64 * 3 { row.push((sum[from + k] / passes) as f32); }
        file.append(bytes_of(row));
    }
    guard write_file(path, file) else { print("cannot write ", path); exit(2); }
    print(scene, ": ", passes, " passes by ", workers, " workers, sky ready after ", ready, " s, all in ", clock() - t0, " s");
}

// The exact light of the sky for five heights of the sun: 7 heights above the horizon times 6 ways around, in red, green
// and blue (linear, as sRGB has them) and candela per square metre; and for each sun the light on a surface facing it, in lux
fn sky_table(out: u8[>..]&) {
    fn color(xyz: double3) -> double3 { return matter::to_rgb(xyz.x, xyz.y, xyz.z); }
    fn seen_all(light: f64[tables::COUNT]) -> double3 {
        var sum = double3_0;
        for v, i in light { sum = sum + double3 { tables::CIE_X[i], tables::CIE_Y[i], tables::CIE_Z[i] } * (v * 683.0 * tables::STEP); }
        return sum;
    }
    let ups = [0.004, 0.02, 0.06, 0.15, 0.35, 0.65, 0.95];          // sines
    let turns = [4.0, 20.0, 45.0, 90.0, 135.0, 178.0];              // degrees around from the sun
    format(out, "// Written by tests/render/truth/truth.goose: the exact sky.\nnamespace sky;\nlet SKY: f32[6][210] = [         // sun's height in degrees, sine of the way's height, degrees around from the sun; red, green, blue\n");
    var suns: double3[>..] = [];
    for degrees_up in [75.0, 45.0, 20.0, 6.0, 1.0] {
        let u = radians(degrees_up);
        air::prepare(double3 { cos(u), sin(u), 0.0 }, true);
        suns.push(color(seen_all(air::sun_here)));
        for up in ups { for turn in turns {
            var light: f64[tables::COUNT] = [0.0; tables::COUNT];
            for i in tables::COUNT { light[i] = air::sky(air::sky_way(up, radians(turn)), tables::FIRST + tables::STEP * i); }
            let c = color(seen_all(light));
            format(out, "    [", degrees_up, ", ", up, ", ", turn, ", ", c.x as f32, ", ", c.y as f32, ", ", c.z as f32, "],\n");
        } }
    }
    format(out, "];\nlet SUN: f32[3][5] = [\n");
    for c in suns { format(out, "    [", c.x as f32, ", ", c.y as f32, ", ", c.z as f32, "],\n"); }
    format(out, "];\n");
}

fn main() {
    let a = args();
    if a.len >= 7 && a.len <= 10 && a[1] == "picture" {
        if a.len >= 9 { shapes::seconds = number(a[8]); }
        light::only_photons = a.len == 10 && a[9] == "only";
        picture(a[2], number(a[3]) as i32, number(a[4]) as i32, number(a[5]), a[6], if a.len >= 8 { number(a[7]) as u64 } else { 0 });
    } else if a.len == 4 && a[1] == "scene" {
        scenes::only_places = true;
        guard scenes::build(a[2]) else { print("no such scene: ", a[2]); exit(2); }
        var text: u8[>..] = [];
        format(text, "// ", a[2], ", written by tests/render/truth/truth.goose\n");
        scenes::write_down(text);
        guard write_file(a[3], text) else { print("cannot write ", a[3]); exit(2); }
    } else if a.len == 3 && a[1] == "sky" {
        var text: u8[>..] = [];
        sky_table(text);
        guard write_file(a[2], text) else { print("cannot write ", a[2]); exit(2); }
    } else if a.len == 2 && a[1] == "check" {
        exit(if checks::run() { 0 } else { 1 });
    } else if a.len == 3 && a[1] == "check" && a[2] == "waves" {
        var r = rng { 12345 };
        checks::waves(r);
        checks::suns_over_water(r);
        exit(if checks::good { 0 } else { 1 });
    } else {
        print("truth picture <scene> <width> <height> <seconds> <file.pfm> [<seed> [<when> [only]]], truth scene <scene> <file>, truth sky <file.goose>, or truth check");
        exit(2);
    }
}
