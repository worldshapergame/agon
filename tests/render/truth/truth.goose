// Draws what the light in a scene really is, slowly. The plan is docs/plans/ws6-truth-pictures.md.
//
//     truth picture <scene> <width> <height> <seconds> <file.pfm> [<seed>]     XYZ in candela per square metre
//     truth scene <scene> <file>                                               the scene as text, for the game's renderer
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

struct Order { width: i32, height: i32, photons: i32, seconds: f64 }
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
                let a = (x + rand_flt(r) - order.width / 2.0) * step;
                let b = (order.height / 2.0 - y - rand_flt(r)) * step;
                let nm = light::four(fract(first[at] + passes * 0.6180339887498949));
                let xyz = light::seen(light::follow(r, e.at, normalize(ahead + right * a + up * b), nm), nm);
                sum[at * 3] += xyz.x;
                sum[at * 3 + 1] += xyz.y;
                sum[at * 3 + 2] += xyz.z;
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
    let order = Order { width: width, height: height, photons: width * height * 2, seconds: seconds };
    for i in workers { thread_spawn(work, 0x9E3779B97F4A7C15 * (seed * 64 + i as u64 + 1), order); }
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

fn main() {
    let a = args();
    if (a.len == 7 || a.len == 8) && a[1] == "picture" {
        picture(a[2], number(a[3]) as i32, number(a[4]) as i32, number(a[5]), a[6], if a.len == 8 { number(a[7]) as u64 } else { 0 });
    } else if a.len == 4 && a[1] == "scene" {
        scenes::only_places = true;
        guard scenes::build(a[2]) else { print("no such scene: ", a[2]); exit(2); }
        var text: u8[>..] = [];
        format(text, "// ", a[2], ", written by tests/render/truth/truth.goose\n");
        scenes::write_down(text);
        guard write_file(a[3], text) else { print("cannot write ", a[3]); exit(2); }
    } else if a.len == 2 && a[1] == "check" {
        exit(if checks::run() { 0 } else { 1 });
    } else {
        print("truth picture <scene> <width> <height> <seconds> <file.pfm> [<seed>], truth scene <scene> <file>, or truth check");
        exit(2);
    }
}
