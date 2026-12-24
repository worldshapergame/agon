// tests/sandbox/moves_test.goose (sandbox): does matter in the sandbox do what it does in nature, with nothing but the fingers and buttons that a player has? Measured in the real solver:
// water flows and becomes level, sand piles at its angle, a ball of rubber bounces, glass and granite break when they fall, wood and rubber do not, and a lump can be thrown.
// What heat does is in heats_test.
import core from "../../src/core";   import host from "../../src/host";   import gfx from "../../src/gfx";
import data from "../../src/data";   import world from "../../src/world";   import solid from "../../src/solid";   import matter from "../../src/matter";
import sandbox from "../../src/sandbox";
import finger;
import std;
extern fn c_close() = "gfx_close";

var at: f64[3][>..] = [];
fn tenth(x: f64) -> f64 { return round(x * 10.0) / 10.0; }
fn water() {                                   // poured into one corner of the basin
    finger::press(sandbox::Act.Clear);  finger::choose("Water");
    finger::stroke(2.0, 9.0, 3.0, 9.0, 75);  finger::run(200);
    finger::places("water", at);
    var top: f64[9] = [0.0; 9];  var out = 0;
    for p in at {
        if p[0] > sandbox::POOL[1] + 0.2 || p[2] < sandbox::POOL[2] - 0.2 { out += 1;  continue; }
        let i = clamp((p[0] / 3.5) as! i64, 0, 2) * 3 + clamp(((p[2] - 7.0) / 3.67) as! i64, 0, 2);
        top[i] = max(top[i], p[1]);
    }
    var low: f64 = 99.0;  var high: f64 = 0.0;
    for t in top { low = min(low, t);  high = max(high, t); }
    print("water: ", at.len, " particles, poured into one corner. Its surface in nine parts of the basin: ", tenth(low), " to ", tenth(high), " cells high, ", out, " outside");
    assert(at.len > 200 && low > 0.0 && high - low < 1.0 && out < at.len / 20);
    finger::picture("water.png");  finger::clean("water");
}
fn sand() {
    finger::press(sandbox::Act.Clear);  finger::choose("Sand");
    finger::stroke(17.0, 9.0, 17.1, 9.0, 110);  finger::run(200);
    finger::places("sand", at);
    let m = finger::middle("sand");
    // Its surface: the highest grain in rings around the middle. The slope is taken between a fifth and two thirds of the height
    var ring: f64[24] = [0.0; 24];  var top: f64 = 0.0;
    for p in at { let r = apart_by(p[0] - m[0], p[2] - m[2]);  let i = clamp((r * 2.0) as! i64, 0, 23);  ring[i] = max(ring[i], p[1]);  top = max(top, p[1]); }
    var far: f64 = 0.0;  var near: f64 = 0.0;
    for i in 0..24 { if ring[i] > top * 0.2 { far = i * 0.5 + 0.25; }  if ring[i] > top * 0.67 { near = i * 0.5 + 0.25; } }
    let slope = atan2(top * 0.47, max(far - near, 0.1)) * 57.29578;
    print("sand: ", at.len, " grains, a heap ", tenth(top), " cells high, slope about ", round(slope), " degrees (its angle of friction is 34)");
    assert(top > 1.5 && slope > 14.0 && slope < 46.0);
    finger::picture("sand.png");  finger::clean("sand");
}
fn rubber() {                                  // the ball of the first scene
    finger::press(sandbox::Act.Reset);
    let from = finger::middle("rubber")[1];
    var low: f64 = 99.0;  var again: f64 = 0.0;
    for i in 0..45 {
        finger::run(3);
        let y = finger::middle("rubber")[1];
        if y < low { low = y;  again = y; } else { again = max(again, y); }
    }
    print("rubber: the middle of the ball falls from ", tenth(from), " to ", tenth(low), " cells and comes up again to ", tenth(again));
    assert(low < from - 4.0 && again > low + 1.0);
    finger::run(150);  finger::picture("rubber.png");  finger::clean("rubber");
}
fn apart_by(x: f64, y: f64) -> f64 { return sqrt(x * x + y * y); }
// Taps a lump onto the tray, lifts it with the finger, lets it go. How many of its particles are cracked, how many lie apart from the rest
fn drops(name: const u8[:], recipe: const u8[:], high: f64) -> f64, f64 {
    finger::press(sandbox::Act.Clear);  finger::choose(name);
    let x, y = finger::spot(17.0, 0.0, 8.0);
    finger::down(x, y);  for i in 0..4 { finger::move(x, y); }  finger::up(x, y);  finger::run(40);
    let was = finger::middle(recipe);
    finger::press(sandbox::Act.Grab);
    let gx, gy = finger::spot(was[0], was[1], was[2]);
    finger::down(gx, gy);  for i in 0..5 { finger::move(gx, gy); }
    assert(finger::s.work.piece > matter::GRAINS);
    let ex, ey = finger::spot(was[0], was[1] + high, was[2]);
    for i in 0..30 { finger::move(gx + (ex - gx) * (i + 1) as f32 / 30.0, gy + (ey - gy) * (i + 1) as f32 / 30.0); }
    for i in 0..15 { finger::move(ex, ey); }
    let up = finger::middle(recipe)[1];
    finger::up(ex, ey);  finger::run(70);
    let id = sandbox::recipe_of(sandbox::stuff, recipe);
    let m = finger::middle(recipe);            // looks at the matter too
    var n = 0;  var cracked = 0;  var apart = 0;
    for &b in finger::bits {
        if b.recipe != id { continue; }
        n += 1;
        if b.damage > 0.5 { cracked += 1; }
        if apart_by(b.at[0] * 16.0 - sandbox::TRAY[0] - m[0], b.at[2] * 16.0 - sandbox::TRAY[2] - m[2]) > 2.0 { apart += 1; }
    }
    print("falls: ", name, " from ", tenth((up - m[1]) / 16.0), " m: ", round(cracked * 100.0 / n), " % of it cracked, ", round(apart * 100.0 / n), " % lies more than two cells away");
    var file: u8[>..] = "falls-";  format(file, recipe, ".png");
    finger::picture(file);  finger::clean(name);
    return cracked * 1.0 / n, apart * 1.0 / n;
}
fn thrown() {
    finger::press(sandbox::Act.Clear);  finger::choose("Rubber");
    let x, y = finger::spot(8.0, 0.0, 4.0);
    finger::down(x, y);  for i in 0..4 { finger::move(x, y); }  finger::up(x, y);  finger::run(40);
    let was = finger::middle("rubber");
    finger::press(sandbox::Act.Grab);
    let gx, gy = finger::spot(was[0], was[1], was[2]);  let hx, hy = finger::spot(was[0], was[1] + 6.0, was[2]);  let tx, ty = finger::spot(was[0] + 6.0, was[1] + 8.0, was[2]);
    finger::down(gx, gy);  for i in 0..5 { finger::move(gx, gy); }
    for i in 0..20 { finger::move(gx + (hx - gx) * (i + 1) as f32 / 20.0, gy + (hy - gy) * (i + 1) as f32 / 20.0); }
    for i in 0..10 { finger::move(hx + (tx - hx) * (i + 1) as f32 / 10.0, hy + (ty - hy) * (i + 1) as f32 / 10.0); }
    finger::up(tx, ty);
    let gone = finger::middle("rubber");
    finger::run(20);
    let then = finger::middle("rubber");
    print("thrown: let go at ", tenth(gone[0]), " cells while the finger moves, a third of a second later at ", tenth(then[0]));
    assert(then[0] > gone[0] + 1.5);
    finger::clean("throw");
}
fn main() {
    finger::start();
    water();  sand();  rubber();  thrown();
    let glass, g = drops("Glass", "glass", 24.0);  assert(glass > 0.5);
    let stone, s = drops("Granite", "granite", 24.0);  assert(stone > 0.2);
    let wood, w = drops("Wood", "wood", 16.0);  assert(wood < 0.1 && w < 0.2);
    c_close();
}
