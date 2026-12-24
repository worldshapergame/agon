// src/sandbox/touch.goose (sandbox): fingers. One finger on the tray or on matter works with the chosen tool. One finger beside it turns the view, two fingers move and zoom it.
// What a tool does to matter are the brushes and hands of src/matter, the same that the game uses.
import std;
import vec;
import core;
import host;
import gfx;
import solid;
import matter;
namespace sandbox;

enum Role { Nothing, Press, Strip, Asks, Works, Turns, Pinches }
struct Finger { id: i32 = -1, role: Role = Role.Nothing, x: f32 = 0.0, y: f32 = 0.0, from_x: f32 = 0.0, from_y: f32 = 0.0, since: f64 = 0.0, act: Act = Act.None, moved: bool = false,
    gone: bool = false }                       // it left the screen before it could do anything: it still does that much

// What a finger found: asked in one picture, known two or three pictures later.
struct Asked { ticket: u32 = 0, ray: Ray = Ray { .. }, id: i32 = -1, gone: bool = false }
struct Found { there: bool = false, at: f64[3] = [0.0; 3], far: f64 = 0.0, recipe: i32 = -1, piece: i32 = 0, kelvin: f64 = 0.0 }          // at: in cells of the tray

// The stroke of the finger that works
struct Work {
    known: bool = false, at: f64[3] = [0.0; 3],                // where it works now
    ticks: i64 = 0,                                            // so long already
    lumps: i64 = 0, lump: f64[3] = [0.0; 3],                   // lumps so far, the last one
    piece: i32 = 0, far: f64 = 0.0,                            // what it holds, and how far from the eye
    was: f64[3] = [0.0; 3], moves: bool = false,               // where it was in the last tick
}

let RADIUS: f64[3] = [1.0, 1.75, 2.75];        // cells
let SHARE: f64[3] = [0.22, 0.085, 0.045];      // of a stream: so much of the ball gets full in each tick

// Where a ray meets the floor of the tray, or else how far along the ray the highest point of the tray's middle lies.
fn floor_at(r: Ray) -> f64[3], bool {
    if r.along[1] > -0.02 { return [0.0; 3], false; }
    let p = on(r, -r.from[1] / r.along[1]);
    return [p[0], 0.0, p[2]], p[0] >= -0.5 && p[2] >= -0.5 && p[0] <= SIZE[0] + 0.5 && p[2] <= SIZE[2] + 0.5;
}
fn inside_tray(p: f64[3]) -> f64[3] { return [clamp(p[0], 0.5, SIZE[0] - 0.5), clamp(p[1], 0.0, SIZE[1] - 4.0), clamp(p[2], 0.5, SIZE[2] - 0.5)]; }
fn fine(p: f64[3]) -> core::FinePos {          // from cells of the tray to a place in the world
    var o = core::FinePos { .. };
    var cell: i64[3] = [0; 3];
    for a in 0..3 { let x = p[a] + TRAY[a];  cell[a] = floor(x) as! i64;  o.sub[a] = ((x - cell[a]) * 32768.0) as! i16; }
    o.cell = core::CellPos { x: cell[0], y: cell[1], z: cell[2] };
    return o;
}
fn brush(kind: matter::BrushKind, at: f64[3], radius: f64, amount: f64 = 1.0, recipe: u32 = 0, heat: f64 = 0.0, speed: f64[3] = [0.0; 3]) -> matter::Brush {
    var b = matter::Brush { kind: kind, at: fine(at), radius: (radius * 65536.0) as! i32, amount: (amount * 65536.0) as! i32, recipe: recipe, heat: (heat * 256.0) as! i32 };
    for a in 0..3 { b.move[a] = (speed[a] * 16384.0) as! i32; }
    return b;
}
// Where a ball of new matter may begin: not in a wall of the tray, and not in the rim of the basin but on it.
fn free_place(p: f64[3], r: f64) -> f64[3] {
    let q: f64[3] = [clamp(p[0], r + 0.1, SIZE[0] - r - 0.1), p[1], clamp(p[2], r + 0.1, SIZE[2] - r - 0.1)];
    let beside = q[0] > POOL[1] - r && q[0] < POOL[1] + 1.0 + r && q[2] > POOL[2] - 1.0 - r;                 // the wall along z, the one along x
    let behind = q[2] > POOL[2] - 1.0 - r && q[2] < POOL[2] + r && q[0] < POOL[1] + 1.0 + r;
    return if (beside || behind) && q[1] < RIM { [q[0], RIM, q[2]] } else { q };
}
fn above(p: f64[3], by: f64) -> f64[3] { return [p[0], p[1] + by, p[2]]; }
fn apart(a: f64[3], b: f64[3]) -> f64 { let d: f64[3] = [a[0] - b[0], a[1] - b[1], a[2] - b[2]];  return sqrt(dot3(d, d)); }

// What the finger does in this tick. room: more matter may come. Returns whether it would have painted, had there been room.
fn work_tick(m: matter::Matter&, k: Work&, tool: Act, paint: i64, size: i64, room: bool, acts: matter::Acts&) -> bool {
    if !k.known { return false; }
    k.ticks += 1;
    let r = RADIUS[size];
    let p = inside_tray(k.at);
    if tool == Act.Erase { acts.brushes.push(brush(matter::BrushKind.Take, above(p, 0.3 * r), r * 1.25));  return false; }
    if tool == Act.Hot { acts.brushes.push(brush(matter::BrushKind.Heat, p, r * 1.4, 1.0, 0, 22.0));  return false; }
    if tool == Act.Cold { acts.brushes.push(brush(matter::BrushKind.Heat, p, r * 1.4, 1.0, 0, -12.0));  return false; }
    if tool == Act.Grab {
        if k.piece > matter::GRAINS {
            acts.joints.push(solid::Joint { b: core::PieceId { id: k.piece as! u32 }, kind: solid::JointKind.Hand, at: fine(p) });
        } else if k.moves {                    // water, sand, smoke: the finger pushes them along
            var v: f64[3] = [0.0; 3];
            for a in 0..3 { v[a] = clamp((k.at[a] - k.was[a]) * 60.0 / 16.0 * 0.55, -5.0, 5.0); }
            if dot3(v, v) > 0.01 { acts.brushes.push(brush(matter::BrushKind.Push, p, r + 1.5, 1.0, 0, 0.0, v)); }
        }
        k.was = k.at;  k.moves = true;
        return false;
    }
    let what = PAINTS[paint];
    let recipe = recipe_of(m, what.recipe);
    if what.way == Way.Fire { acts.brushes.push(brush(matter::BrushKind.Heat, p, r * 1.3, 1.0, 0, 40.0)); }
    if !room { return true; }
    let o = free_place(p, r);
    match what.way {
        Stream => { acts.brushes.push(brush(matter::BrushKind.Pour, above(o, r + 4.0), r, SHARE[size], recipe, what.kelvin, [0.0, -1.5, 0.0])); },
        Gas => { acts.brushes.push(brush(matter::BrushKind.Pour, above(o, r + 0.5), r, SHARE[size] * 0.6, recipe, what.kelvin, [0.0, 0.5, 0.0])); },
        Fire => { acts.brushes.push(brush(matter::BrushKind.Pour, above(o, r + 0.3), r, SHARE[size] * 0.7, recipe, what.kelvin, [0.0, 0.8, 0.0])); },
        Lump => {
            if k.lumps == 0 || apart(p, k.lump) > r * 0.9 {
                acts.brushes.push(brush(matter::BrushKind.Pour, above(o, r + 1.0), r, 1.0, recipe, what.kelvin));
                k.lumps += 1;  k.lump = p;
            }
        },
        Sheet => {
            if k.lumps == 0 {
                let n: i32 = [12 as i32, 18, 24][size];  let half = n as f64 * 0.25;
                let x = clamp(p[0], half + 0.5, SIZE[0] - half - 0.5);  let z = clamp(p[2], half + 0.5, SIZE[2] - half - 0.5);
                lay(m, x - half, o[1] + 6.0, z - half, half * 2.0, 0.5, half * 2.0, what.recipe);
                k.lumps = 1;
            }
        },
        Line => {
            if k.lumps == 0 {
                let n: i32 = [12 as i32, 20, 32][size];  let half = n as f64 * 0.25;
                lay(m, clamp(p[0], half + 0.5, SIZE[0] - half - 0.5) - half, o[1] + 6.0, p[2], half * 2.0, 0.5, 0.5, what.recipe);
                k.lumps = 1;
            }
        },
    }
    return false;
}
