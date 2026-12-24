// tests/matter/land_test.goose (WS4): what lies on the land. Snow in a basin gets heat from a brush: it takes what melting costs, is water then, and needs a third of the room.
// Turf on a glowing stone burns and leaves soil; gravel holds a steeper slope than sand. Nothing is lost.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import data from "../../src/data";
import solid from "../../src/solid";
import world from "../../src/world";
import matter from "../../src/matter";
import std;
import .files;
extern fn c_close() = "gfx_close";

fn place(x: f64, y: f64, z: f64) -> core::FinePos {                // metres
    var p = core::FinePos { .. };
    let all: f64[3] = [x * 16.0, y * 16.0, z * 16.0];
    var cell: i64[3] = [0; 3];
    for a in 0..3 { cell[a] = matter::whole_below(all[a]) as! i64;  p.sub[a] = ((all[a] - cell[a]) * 32768.0) as! i16; }
    p.cell = core::CellPos { x: cell[0], y: cell[1], z: cell[2] };
    return p;
}
// One tick. by: so much warmer (1/256 K) gets everything within 30 cm of the middle of the snow
fn go(m: matter::Matter&, tick: i64, by: i32) {
    let w = world::World { .. };
    var acts = matter::Acts { .. };
    if by > 0 { acts.brushes.push(matter::Brush { kind: matter::BrushKind.Heat, at: place(0.125, 0.125, 0.125), radius: (0.3 * 16.0 * 65536.0) as! i32, heat: by }); }
    var late = matter::Late { .. };
    gfx::frame_begin();
    while !matter::late(m, tick, late) { gfx::flush(); }
    matter::step(m, w, tick, acts, [], 20000);
    gfx::frame_end();
}

fn main() {
    var rows: data::Row<matter::MaterialRecipe>[>..] = [];
    assert(files::read("assets/base/matter", rows) && gfx::init(true));
    var m = matter::Matter { .. };
    matter::create(m, 20000);
    matter::materials_take(m, rows);
    let snow, a = matter::find(m, "snow");  let water, b = matter::find(m, "water");  let grass, c = matter::find(m, "grass");  let soil, d = matter::find(m, "soil");
    let granite, e = matter::find(m, "granite");  let gravel, f = matter::find(m, "gravel");  let sand, g = matter::find(m, "sand");
    assert(a && b && c && d && e && f && g);
    matter::ground_box(m, [-4.0, -1.0, -4.0], [16.0, 0.0, 4.0]);
    // A basin, 25 cm wide inside, with snow in it, 25 cm high
    matter::ground_box(m, [-0.5, 0.0, -0.5], [0.75, 1.5, 0.75]);
    matter::ground_box(m, [0.0, 0.0, 0.0], [0.25, 1.5, 0.25], 0, world::EditOp.Remove);
    let first = m.births.len as i32 / 28;
    let many = matter::place_box(m, 0, [0, 0, 0], [8, 8, 8], snow, 268.0);
    let snow_mass = many as i64 * matter::half_up(0.3 * 65536.0);
    // Turf on a glowing stone
    matter::place_box(m, 0, [96, 0, 0], [8, 4, 8], granite, 1100.0, [0.0; 3], true);
    let turf_first = m.births.len as i32 / 28;
    let turf = matter::place_box(m, 0, [96, 4, 0], [8, 8, 8], grass, 293.0);
    // Two heaps
    let gravel_first = m.births.len as i32 / 28;
    let stones = matter::place_box(m, 0, [192, 0, 0], [12, 12, 12], gravel, 293.0);
    let sand_first = m.births.len as i32 / 28;
    matter::place_box(m, 0, [288, 0, 0], [12, 12, 12], sand, 293.0);
    matter::births_mark(m);
    var bits: matter::Bit[>..] = [];  var words: i32[>..] = [];
    var molten: i64 = -1;  var burnt: i64 = 0;
    var top = 0.0;  var melted_at = 0.0;
    for t: i64 in 0..900 {
        // 40 times 4.25 K: 6 K to the end of melting, 159 K for the melting itself (334 kJ/kg at 2.1 kJ/kg K). So 5 K are left over, and it is water of 279.2 K
go(m, t, if t >= 60 && t < 100 { 1088 } else { 0 });
        if t % 20 != 19 { continue; }
        assert(m.fault == 0);
        matter::look(m, bits, words);
        var still_snow = 0;  var is_water = 0;  var mass: i64 = 0;  var surface = 0.0;  var warm = 0.0;
        var is_soil = 0;  var hot = 0.0;
        for q in bits {
            if q.recipe == snow { still_snow += 1; }
            if q.recipe == soil { is_soil += 1; }
            if q.mark >= first && q.mark < first + many && (q.recipe == snow || q.recipe == water) {      // smoke has no mark of its own
                mass += q.mass;  warm += q.kelvin / many;  if q.recipe == water { is_water += 1; }  surface = matter::most(surface, q.at[1]); }
            if q.mark >= turf_first && q.mark < turf_first + turf { hot = matter::most(hot, q.kelvin); }
        }
        if still_snow == 0 && molten < 0 { molten = t + 1; }
        burnt = is_soil;  top = surface;  if t == 139 { melted_at = warm; }
        if t < 140 || t % 120 == 59 || t == 899 { print("tick ", t + 1, ": snow ", still_snow, ", water ", is_water, ", ", warm, " K, highest ", surface * 100.0, " cm, mass ", mass, " of ", snow_mass, "; turf: ", is_soil, " bits are soil, the hottest ", hot, " K"); }
        if molten < 0 { assert(mass == snow_mass); }
    }
    var wide: f64[2] = [0.0; 2];  var high: f64[2] = [0.0; 2];  // how wide on average; mean height
    for q in bits {
        if q.mark < gravel_first { continue; }
        let k = if q.mark < sand_first { 0 } else { 1 };
        let x = q.at[0] - (if k == 0 { 6.1875 } else { 9.1875 });
        wide[k] += x * x;  high[k] += q.at[1] / stones;
    }
    for k in 0..2 { wide[k] = sqrt(wide[k] / stones); }
    print("all snow is water from tick ", molten, "; it stood 25 cm high, the water ", top * 100.0, " cm (right: 0.3 x 25 = 7.5, the uppermost drops lie lower than its surface)");
    print("heaps after 15 s: gravel ", high[0] * 100.0, " cm mean height, spread ", wide[0] * 100.0, "; sand ", high[1] * 100.0, " cm, ", wide[1] * 100.0);
    matter::solver_close(m);
    assert(molten > 0 && top > 0.05 && top < 0.1);
    assert(abs(melted_at - 279.2) < 0.6);
    assert(burnt > 0);
    assert(high[0] > high[1] && wide[0] < wide[1]);                                // 38 degrees against 34
    c_close();
}
