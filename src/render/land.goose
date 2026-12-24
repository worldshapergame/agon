// src/render/land.goose (WS6): what the ground looks like. The landscapes (mods/*/terrain) call their materials by name; the world wants a number for
// each name, and the picture a look for each number. Here every name gets both.
import data;
import matter;
import world;
import .looks;
import .light;
import .spectral;
namespace render;

// What light does with a ground, by its name: mods/*/light/ground.json. It counts before the colour of the material's recipe
struct Ground { gives: f32[8] = [0.0; 8], rough: f32 = 1.0, ior: f32 = 1.0 }        // gives: the share of light that comes back, at the eight wavelengths of spectral.goose

fn describe(g: const Ground&, name: const u8[:]) -> data::Field {
    if name == "gives" { return field(data::Unit.Share, 0.0, 1.0, "Ground", "The share of light that comes back, from violet to red"); }
    if name == "rough" { return field(data::Unit.Share, 0.0, 1.0, "Ground", "0 is a mirror, 1 is matt"); }
    if name == "ior" { return field(data::Unit.None, 1.0, 3.0, "Ground", "How much it bends light: 1 has no shine, 1.33 is wet, 1.5 is glass"); }
    return data::Field { .. };
}
struct Dressed { number: u32 = 0, look: Look = Look { .. } }

let OWN_LOOKS: u32 = 3840;                             // from here on numbers of grounds that have no recipe: far from those of recipes, which count from 0

// After the files were read, and before a world is made: the land is built with these numbers.
fn dress(r: Renderer&, w: world::World&, m: const matter::Matter&, d: const data::Store&) {
    var names: u8[..48][>..] = [];
    world::materials(w, names);
    var grounds: data::Row<Ground>[>..] = [];
    data::table(d, "light/ground", grounds);
    var recipes: data::Row<matter::MaterialRecipe>[>..] = [];
    data::table(d, "matter", recipes);
    r.grounds.clear();
    var clear: u32[>..] = [];
    clear_ones(m, clear);
    for name, i in names {
        if i >= MOST_LOOKS - OWN_LOOKS as i64 { break; }
        let known, is_known = matter::find(m, name);                          // the solver has it: then the land and what is dug out of it are one material
        let number = if is_known { known } else { OWN_LOOKS + i as! u32 };
        world::material(w, name, number);
        var k = look_matt(float3 { 0.5, 0.5, 0.5 });                          // nobody says how it looks: grey
        for &row in recipes { if row.name == name { k = look_of(row.value);  if !is_known && is_clear(row.value) { clear.push(number); } } }
        for &row in grounds { if row.name == name { k = look_given(row.value); } }
        r.grounds.push(Dressed { number: number, look: k });
    }
    people_looks(r.grounds);
    world::clear_recipes(w, clear);
    r.looks_changed = true;
}
fn look_given(g: const Ground&) -> Look { var k = Look { give: g.gives };  face(k, g.ior, g.rough);  return k; }
