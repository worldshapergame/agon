// src/matter/materials.goose (WS4): the materials of the game, mods/*/matter/*.json, as the data layer hands them over.
// docs/ARCHITECTURE.md §4.2 and §10.2.
import data;
namespace matter;

// New rows from the files. A recipe keeps its number as long as the world lives, because every particle carries it: rows are
// matched by name, new ones go to the end, and what vanished from the files stays, for those who are still made of it.
// In burns_to and reacts a row names others by their place in this list; here that becomes their number.
fn materials_take(m: Matter&, rows: const data::Row<MaterialRecipe>[:]) {
    var place: u32[>..] = [];
    var changed = false;
    if m.recipes.len == 0 { m.recipes.push(MaterialRecipe { .. });  m.names.push(""); }         // number 0 is nobody's: to the world 0 is air, and a brush that takes 0 takes everything
    for &row in rows {
        let old, known = find(m, row.name);
        if known { place.push(old);  continue; }
        while m.names.len < m.recipes.len { m.names.push(""); }              // these came by hand: they are found by the name in the recipe
        place.push(m.recipes.len as u32);
        m.recipes.push(MaterialRecipe { .. });
        m.names.push(row.name);
        changed = true;
    }
    for i in 0..rows.len {
        var r = rows[i].value;
        for &b in r.burns_to { b.recipe = place_of_row(place, b.recipe); }
        for &x in r.reacts { x.with = place_of_row(place, x.with);  x.into = place_of_row(place, x.into); }
        let to = place[i];
        if m.recipes[to] != r { m.recipes[to] = r;  changed = true; }
    }
    if changed { m.recipes_new = true;  stir_all(m); }              // from the next tick on, also for what was at rest
}

// ---- how see-through a thing is (docs/ARCHITECTURE.md §4.2: absorption, scatter) ----------------------------------------------------------------
let BLOCK: f64 = 0.25;                         // metres
// Light goes through it: its tags say "clear", or it says what a metre of it takes, and that is little. The renderer has the same rule (render::is_clear), so a sensor
// and the eye agree. Metal lets nothing through.
fn lets_light(r: const MaterialRecipe&) -> bool {
    var takes = 0.0;
    for i in 0..8 { takes = most(takes, r.absorption[i] as f64 + r.scatter[i]); }
    return r.metalness <= 0.0 && takes < 100.0 && (takes > 0.0 || has_tag(r, "clear"));
}
// Makes any material see-through, or takes that away: stone, wood, iron. Nothing else of it changes: it stays as heavy, as hard and as hot.
//   share       of the light of its own colour that gets straight through `deep` metres of it: 1 is crystal, 0.5 is milky, 0 is not see-through at all
//   saturation  1: only its own hue gets through, as in a ruby; 0: every colour does, as in clear glass
// One thing alone: give a copy of its recipe a number of its own (recipe_new) and let a brush turn the thing into it (BrushKind.Turn). The others keep the old one.
fn see_through(r: MaterialRecipe&, share: f64, saturation: f64 = 1.0, deep: f64 = BLOCK) {
    r.absorption = [0.0; 8];  r.scatter = [0.0; 8];
    if share <= 0.0 {                          // the word goes too
        var tags: u8[..64] = "";
        var from: i64 = 0;
        for i in 0..r.tags.len + 1 { if i == r.tags.len || r.tags[i] == ' ' { if r.tags[from..i] != "clear" { if tags.len > 0 { tags.append(" "); }  tags.append(r.tags[from..i]); }  from = i + 1; } }
        r.tags = tags;
        return;
    }
    if !has_tag(r, "clear") && r.tags.len < 58 { if r.tags.len > 0 { r.tags.append(" "); }  r.tags.append("clear"); }
    r.metalness = 0.0;  r.roughness = 0.0;
    if r.ior < 1.3 { r.ior = 1.5; }
    // Its colour as shares of light, red, green, blue: the brightest gets through whole, and what they have in common is grey: that goes as far as `saturation` says
    var light: f64[3] = [0.0; 3];
    var top = 0.0;  var low = 1.0;
    for i in 0..3 { let v = r.color[i] / 255.0;  light[i] = v * v;  top = most(top, light[i]);  low = least(low, light[i]); }
    let full = least(most(saturation, 0.0), 1.0);
    for i in 0..3 {
        let pure = if top > low { (light[i] - low) / (top - low) } else { 1.0 };
        light[i] = most(0.02, 1.0 - full * (1.0 - pure));
    }
    // The eight wavelengths, from violet to red (417, 437, 463, 500, 542, 586, 620, 660 nm)
    let bands: f64[8] = [light[2], light[2], light[2], sqrt(light[1] * light[2]), light[1], sqrt(light[0] * light[1]), light[0], light[0]];
    for i in 0..8 {
        r.absorption[i] = (most(-core::exact_log(bands[i]), 0.0) / deep) as f32;
        r.scatter[i] = (most(-core::exact_log(least(share, 1.0)), 0.0) / deep) as f32;
    }
}
// A material that no file knows: it gets the next free number. Do it on every device in the same tick.
fn recipe_new(m: Matter&, r: const MaterialRecipe&, name: const u8[:]) -> u32 {
    while m.names.len < m.recipes.len { m.names.push(""); }
    if m.recipes.len == 0 { m.recipes.push(MaterialRecipe { .. });  m.names.push(""); }
    let old, known = find(m, name);
    let to = if known { old } else { m.recipes.len as u32 };
    if known { m.recipes[to] = r; } else { m.recipes.push(r);  m.names.push(name); }
    m.recipes_new = true;
    return to;
}
fn place_of_row(place: const u32[:], row: u32) -> u32 { return if row as i64 < place.len { place[row] } else { 0xffff }; }      // 0xffff: nobody

// Unit, smallest and largest value, and one sentence, for the pages where somebody turns the knobs, and for texts like "24 GPa".
fn about(unit: data::Unit, lo: f64, hi: f64, group: const u8[:], help: const u8[:], log_scale: bool = false) -> data::Field {
    return data::Field { unit: unit, lo: lo, hi: hi, log_scale: log_scale, group: group, help: help };
}
fn describe(r: const MaterialRecipe&, field: const u8[:]) -> data::Field {
    if field == "rest_density" { return about(data::Unit.Density, 0.01, 30000.0, "Body", "Mass of a cubic metre", true); }
    if field == "molar_mass" { return about(data::Unit.None, 0.001, 1.0, "Body", "kg per mole: how much room it takes as a gas"); }
    if field == "shear_modulus" { return about(data::Unit.Pascal, 0.0, 1.0e13, "Strength", "How hard it resists a change of shape; 0: it flows", true); }
    if field == "bulk_modulus" { return about(data::Unit.Pascal, 1.0, 1.0e13, "Strength", "How hard it resists being pressed together", true); }
    if field == "yield_stress" { return about(data::Unit.Pascal, 0.0, 1.0e12, "Strength", "From this load on it stays bent; 0: never", true); }
    if field == "friction_angle" { return about(data::Unit.None, 0.0, 80.0, "Strength", "Degrees: the slope a heap of it can hold"); }
    if field == "cohesion" { return about(data::Unit.Pascal, 0.0, 1.0e10, "Strength", "How grains stick together", true); }
    if field == "damage_threshold" { return about(data::Unit.Share, 0.0, 10.0, "Strength", "Stretch, as a share of its length, where it begins to crack; 0: never", true); }
    if field == "toughness" { return about(data::Unit.None, 0.0, 1.0e7, "Strength", "J/m2: what it takes to open a crack", true); }
    if field == "fatigue" { return about(data::Unit.Share, 0.0, 1.0, "Strength", "What every strong load leaves behind"); }
    if field == "grain" { return about(data::Unit.Metre, 0.0, 10.0, "Strength", "Size of the pieces it breaks into"); }
    if field == "bend_stiffness" { return about(data::Unit.None, 0.0, 1.0e6, "Thin things", "N m: how hard a thin sheet resists bending", true); }
    if field == "stretch_limit" { return about(data::Unit.Share, 0.0, 10.0, "Thin things", "Stretch at which a thread tears; 0: it is no cloth and no rope"); }
    if field == "viscosity" { return about(data::Unit.PascalSecond, 0.0, 1.0e9, "Flow", "How thick it flows as a liquid", true); }
    if field == "plastic_viscosity" { return about(data::Unit.PascalSecond, 0.0, 1.0e12, "Flow", "How slowly it gives way as a solid", true); }
    if field == "anisotropy" { return about(data::Unit.Share, 0.0, 1.0, "Strength", "How much weaker it is across its fibre"); }
    if field == "heat_capacity" { return about(data::Unit.None, 1.0, 100000.0, "Heat", "J/(kg K)", true); }
    if field == "conductivity" { return about(data::Unit.None, 0.0, 10000.0, "Heat", "W/(m K): how fast heat runs through it", true); }
    if field == "emissivity" { return about(data::Unit.Share, 0.0, 1.0, "Heat", "How well it glows and cools"); }
    if field == "thermal_expansion" { return about(data::Unit.None, -0.01, 0.01, "Heat", "Growth for every kelvin"); }
    for t in ["melt_start", "melt_end", "boil_start", "boil_end"] { if field == t { return about(data::Unit.Kelvin, 0.0, 100000.0, "Heat", "0 for the boiling point: always a gas"); } }
    if field == "latent_heat_melt" || field == "latent_heat_vapor" { return about(data::Unit.None, 0.0, 1.0e9, "Heat", "J/kg to melt it, or to boil it away", true); }
    if field == "ignition_temperature" { return about(data::Unit.Kelvin, 0.0, 100000.0, "Fire", "From here on it burns; 0: never"); }
    if field == "burn_heat" { return about(data::Unit.None, 0.0, 1.0e9, "Fire", "J/kg that burning gives", true); }
    if field == "burns_to.share" { return about(data::Unit.Share, 0.0, 1.0, "Fire", "Share of its mass that becomes this"); }
    if field == "reacts.above" { return about(data::Unit.Kelvin, 0.0, 100000.0, "Fire", "They react from this temperature on"); }
    if field == "absorption" { return about(data::Unit.None, 0.0, 10000.0, "Light", "What a metre of it takes of the light, from violet to red, as e to the minus this. Up to 100: see-through", true); }
    if field == "scatter" { return about(data::Unit.None, 0.0, 10000.0, "Light", "What a metre of it scatters, from violet to red: milk and mist", true); }
    if field == "ior" { return about(data::Unit.None, 1.0, 3.0, "Light", "How much it bends light: water 1.33, glass 1.5, diamond 2.4"); }
    if field == "roughness" { return about(data::Unit.Share, 0.0, 1.0, "Light", "0: a mirror, or clear; 1: matt"); }
    if field == "breakdown_field" { return about(data::Unit.None, 0.0, 1.0e12, "Electricity", "V/m where a spark jumps", true); }
    if field == "conductivity_e" { return about(data::Unit.None, 0.0, 1.0e9, "Electricity", "S/m: how well current runs through it", true); }
    return data::Field { .. };
}
