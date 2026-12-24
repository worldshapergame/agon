// tests/sandbox/heats_test.goose (sandbox): what heat does to matter in the sandbox, with nothing but the buttons Heat and Cool and the paint Fire. Measured in the real solver:
// ice melts, water freezes to a solid and boils away, wood burns to smoke and embers, and these to ash. What moves and breaks is in moves_test.
import core from "../../src/core";   import host from "../../src/host";   import gfx from "../../src/gfx";
import data from "../../src/data";   import world from "../../src/world";   import solid from "../../src/solid";   import matter from "../../src/matter";
import sandbox from "../../src/sandbox";
import finger;
import std;
extern fn c_close() = "gfx_close";

// Of this material: how many particles are colder than ice may be, how many liquid, how many steam. Steam of water keeps the recipe of water: only hotter than 100 °C it is
var weighs: f64 = 0.0;                         // and how many kilograms of it are no steam
fn water_is(name: const u8[:]) -> i64, i64, i64 {
    let id = sandbox::recipe_of(sandbox::stuff, name);
    matter::look(sandbox::stuff, finger::bits, finger::words);
    var ice = 0;  var wet = 0;  var steam = 0;  weighs = 0.0;
    for &b in finger::bits { if b.recipe == id { if b.kelvin < 373.4 { weighs += b.mass / 65536.0 * 0.0305; }           // eight particles are a cell of water: 0.244 kg
        if b.kelvin < 273.1 { ice += 1; } else if b.kelvin < 373.4 { wet += 1; } else { steam += 1; } } }
    return ice, wet, steam;
}
fn high(name: const u8[:]) -> f64 {            // how high the uppermost of it lies
    var at: f64[3][>..] = [];  finger::places(name, at);
    var top: f64 = 0.0;  for p in at { top = max(top, p[1]); }
    return top;
}
fn heat(ticks: i64, x: f64, z: f64, how: sandbox::Act) { finger::press(how);  finger::stroke(x, z, x + 0.2, z, ticks); }
fn lump(name: const u8[:], x: f64, z: f64) { finger::choose(name);  let a, b = finger::spot(x, 0.0, z);  finger::down(a, b);  for i in 0..4 { finger::move(a, b); }  finger::up(a, b);  finger::run(30); }
fn ice() {
    finger::press(sandbox::Act.Clear);  lump("Ice", 17.0, 9.0);
    let ice, wet, steam = water_is("ice");  let stood = high("ice");
    assert(ice > 60 && wet + steam == 0);
    heat(14, 17.0, 9.0, sandbox::Act.Hot);  finger::run(50);
    let ice2, wet2, steam2 = water_is("ice");  let lies = high("ice");
    print("ice: ", ice, " particles, ", stood, " cells high; after 14 ticks of heat ", ice2, " are ice, ", wet2, " water, ", steam2, " steam, and it is ", lies, " cells high");
    finger::picture("ice-melts.png");
    assert(wet2 > ice / 2 && lies < stood);
    finger::clean("ice");
}
fn water() {
    finger::press(sandbox::Act.Clear);  finger::choose("Water");
    finger::stroke(4.0, 11.0, 6.0, 13.0, 60);  finger::run(80);
    let was = finger::many("water");
    finger::press(sandbox::Act.Cold);
    for i in 0..3 { finger::stroke(1.5, 9.0 + i as f64 * 3.0, 9.0, 9.0 + i as f64 * 3.0, 50); }
    let ice, wet, steam = water_is("water");
    finger::picture("water-freezes.png");
    print("water: ", was, " particles; after Cool ", ice, " are ice, ", wet, " water");
    assert(ice > was / 4);
    let full = weighs;
    finger::press(sandbox::Act.Hot);
    var most: i64 = 0;
    for i in 0..4 { finger::stroke(4.0, 11.0, 7.0, 14.0, 40);  let a, b, c = water_is("water");  most = max(most, c); }
    finger::picture("water-boils.png");
    let ice2, wet2, steam2 = water_is("water");
    print("water: after Heat ", ice2, " are ice, ", wet2, " water, at most ", most, " particles of steam at once; of ", full, " kg ", weighs, " kg are left");
    assert(most > 50 && weighs < full * 0.95);
    finger::clean("water");
}
fn wood() {
    finger::press(sandbox::Act.Clear);  lump("Wood", 17.0, 9.0);
    let was = finger::many("wood");
    finger::choose("Fire");  finger::stroke(17.0, 9.0, 17.3, 9.0, 70);
    finger::look(34.0, 16.0, 3.0, 9.0);  finger::run(60);  finger::picture("wood-burns.png");
    var smoke: i64 = 0;  var ember = finger::many("ember");
    for i in 0..10 {
        finger::run(100);
        ember = max(ember, finger::many("ember"));  if i > 3 { smoke = max(smoke, finger::many("smoke")); }               // the smoke that the paint Fire is made of is gone by then
        print("wood: ", (i + 1) * 100 + 60, " ticks after the fire ", finger::many("wood"), " wood, ", finger::many("ember"), " ember, ", finger::many("ash"), " ash, ", finger::many("smoke"), " smoke");
        if finger::many("wood") < was / 3 && i > 3 { break; }
    }
    let left = finger::many("wood");  let ash = finger::many("ash");
    finger::picture("wood-is-ash.png");
    print("wood: of ", was, " particles ", left, " are left; at most ", ember, " ember, ", smoke, " smoke of its own, ", ash, " ash");
    assert(left < was / 2 && smoke > 20 && ember > 5 && ash > 0);
    finger::clean("wood");
}
fn main() { finger::start();  ice();  water();  wood();  c_close(); }
