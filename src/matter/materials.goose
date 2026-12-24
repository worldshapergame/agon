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
    if field == "bounce" { return about(data::Unit.Share, 0.0, 1.0, "Strength", "How much of the height it fell from it jumps back; 0: as little as stiff things do", true); }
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
    if field == "breakdown_field" { return about(data::Unit.None, 0.0, 1.0e12, "Electricity", "V/m where a spark jumps", true); }
    if field == "conductivity_e" { return about(data::Unit.None, 0.0, 1.0e9, "Electricity", "S/m: how well current runs through it", true); }
    return data::Field { .. };
}
