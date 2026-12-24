// src/sandbox/scene.goose (sandbox): the tray, what lies in it at the beginning, and what a finger can paint.
// Everything in it is real matter of src/matter with the materials of mods/agon.base/matter. Nothing here decides how anything behaves.
import std;
import core;
import host;
import matter;
namespace sandbox;

// The tray, in cells of 6.25 cm. It lies in the middle of one region of the solver. Its floor is seen; its walls are of clear glass, so that nothing is lost over the edge.
let TRAY: f64[3] = [112.0, 40.0, 112.0];
let SIZE: f64[3] = [24.0, 40.0, 18.0];
let POOL: f64[4] = [0.0, 10.5, 7.0, 18.0];     // the basin for water: from x to x, from z to z; its rim is a low wall
let RIM: f64 = 3.0;                            // how high that is

// How something is painted: a stream, lumps (each stroke is one body), a gas, a sheet, a line, or fire: hot smoke that lights what can burn.
enum Way { Stream, Lump, Gas, Sheet, Line, Fire }
struct Paint { name: u8[..12], recipe: u8[..12], way: Way, kelvin: f64 = 0.0 }          // kelvin 0: as warm as it usually is
let PAINTS: Paint[] = [                        // the best ones first: so many stand on the screen before anybody scrolls
    Paint { name: "Water", recipe: "water", way: Way.Stream }, Paint { name: "Sand", recipe: "sand", way: Way.Stream },
    Paint { name: "Rubber", recipe: "rubber", way: Way.Lump }, Paint { name: "Wood", recipe: "wood", way: Way.Lump },
    Paint { name: "Fire", recipe: "smoke", way: Way.Fire, kelvin: 1700.0 }, Paint { name: "Lava", recipe: "lava", way: Way.Stream },
    Paint { name: "Oil", recipe: "oil", way: Way.Stream }, Paint { name: "Ice", recipe: "ice", way: Way.Lump, kelvin: 250.0 },
    Paint { name: "Granite", recipe: "granite", way: Way.Lump }, Paint { name: "Smoke", recipe: "smoke", way: Way.Gas, kelvin: 520.0 },
    Paint { name: "Steam", recipe: "steam", way: Way.Gas, kelvin: 520.0 }, Paint { name: "Snow", recipe: "snow", way: Way.Stream, kelvin: 260.0 },
    Paint { name: "Cloth", recipe: "cloth", way: Way.Sheet }, Paint { name: "Iron", recipe: "iron", way: Way.Lump },
    Paint { name: "Glass", recipe: "glass", way: Way.Lump }, Paint { name: "Cork", recipe: "cork", way: Way.Lump },
    Paint { name: "Gravel", recipe: "gravel", way: Way.Stream }, Paint { name: "Soil", recipe: "soil", way: Way.Stream },
    Paint { name: "Ember", recipe: "ember", way: Way.Lump, kelvin: 1000.0 }, Paint { name: "Rope", recipe: "rope", way: Way.Line },
    Paint { name: "Plasma", recipe: "plasma", way: Way.Gas, kelvin: 4000.0 }, Paint { name: "Copper", recipe: "copper", way: Way.Lump },
    Paint { name: "Ash", recipe: "ash", way: Way.Stream }, Paint { name: "Grass", recipe: "grass", way: Way.Stream },
    Paint { name: "Wire", recipe: "wire", way: Way.Line },
];

fn recipe_of(m: const matter::Matter&, name: const u8[:]) -> u32 { let id, there = matter::find(m, name);  if !there { host::log(3, "a material is missing"); }  return id; }

// A block, in cells from the corner of the tray. Eight particles fill a cell.
fn lay(m: matter::Matter&, x: f64, y: f64, z: f64, wide: f64, high: f64, deep: f64, name: const u8[:], kelvin: f64 = 293.15, piece: i32 = 0, speed: f64[3] = [0.0; 3]) {
    let at: i64[3] = [((TRAY[0] + x) * 2.0) as! i64, ((TRAY[1] + y) * 2.0) as! i64, ((TRAY[2] + z) * 2.0) as! i64];
    matter::place_box(m, 0, at, [(wide * 2.0) as! i32, (high * 2.0) as! i32, (deep * 2.0) as! i32], recipe_of(m, name), kelvin, speed, false, piece);
}
// A round lump, or with high > 0 a round column. Rows of particles, all of one piece. wide and high in particles.
fn round_lump(m: matter::Matter&, x: f64, y: f64, z: f64, wide: i64, high: i64, name: const u8[:], piece: i32 = 0, speed: f64[3] = [0.0; 3]) {      // x, y, z: its middle; of a column its foot
    let r = wide * 0.5;
    for j in 0..(if high > 0 { high } else { wide }) { for i in 0..wide {
        let a = i + 0.5 - r;  let b = if high > 0 { 0.0 } else { j + 0.5 - r };
        let left = r * r - a * a - b * b;
        if left <= 0.0 { continue; }
        let half = min(round(sqrt(left)), r) as! i64;
        if half > 0 { lay(m, x + (i - r) * 0.5, y + (if high > 0 { j as f64 } else { j - r }) * 0.5, z - half * 0.5, 0.5, 0.5, half as f64, name, 293.15, piece, speed); }
    } }
}
fn ground(m: matter::Matter&, x: f64, y: f64, z: f64, to_x: f64, to_y: f64, to_z: f64) {
    let u = 1.0 / 16.0;                        // metres in a cell
    matter::ground_box(m, [(TRAY[0] + x) * u, (TRAY[1] + y) * u, (TRAY[2] + z) * u], [(TRAY[0] + to_x) * u, (TRAY[1] + to_y) * u, (TRAY[2] + to_z) * u], recipe_of(m, "granite"));
}
fn scene_tray(m: matter::Matter&) {
    let w = SIZE[0];  let h = SIZE[1];  let d = SIZE[2];
    m.shapes.clear();
    ground(m, -8.0, -8.0, -8.0, w + 8.0, 0.0, d + 8.0);
    ground(m, -8.0, -1.0, -8.0, 0.0, h, d + 8.0);
    ground(m, w, -1.0, -8.0, w + 8.0, h, d + 8.0);
    ground(m, -8.0, -1.0, -8.0, w + 8.0, h, 0.0);
    ground(m, -8.0, -1.0, d, w + 8.0, h, d + 8.0);
    ground(m, POOL[0] - 1.0, -1.0, POOL[2] - 1.0, POOL[1] + 1.0, RIM, POOL[2]);          // the rim of the basin
    ground(m, POOL[1], -1.0, POOL[2] - 1.0, POOL[1] + 1.0, RIM, POOL[3] + 1.0);
}
// What lies in the tray at the beginning. small: 0 all of it, about 5,000 particles once the fire smokes; 1 and 2: less, for a phone that cannot move all of it smoothly.
fn scene_fill(m: matter::Matter&, small: i64) {
    let full = small == 0;
    lay(m, 0.0, 0.0, 7.0, 10.5, if small < 2 { 1.5 } else { 0.5 }, 11.0, "water");
    round_lump(m, 5.0, 12.0, 12.0, if full { 10 } else { 8 }, 0, "water");                                            // falls into the basin
    round_lump(m, 17.0, 0.0, 13.0, if full { 10 } else { 8 }, if full { 12 } else { 10 }, "sand");                    // a column that runs apart
    round_lump(m, 15.5, 11.0, 3.5, if small < 2 { 8 } else { 6 }, 0, "rubber", 2, [0.5, 0.0, 0.4]);                   // jumps. No wider: a ball of 10 that lies still begins to tremble in this solver after 6 s, and tears
    // A small fire: two logs, a third one across them, and embers in between. Its smoke is as much again: so little wood makes about 1,500 particles of it
    lay(m, 2.5, 0.0, 1.5, 1.0, 1.5, 3.0, "wood", 293.15, 3);
    lay(m, 5.5, 0.0, 1.5, 1.0, 1.5, 3.0, "wood", 293.15, 4);
    lay(m, 2.0, 1.5, 2.5, 5.0, 1.0, 1.0, "wood", 760.0, 5);
    lay(m, 3.5, 0.0, 2.0, 2.0, 0.5, 2.0, "ember", 1150.0, 6);
}
