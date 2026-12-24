// src/matter/recipes.goose (WS4): from the values of a recipe (SI units) to the few numbers the solver works with.
// docs/ARCHITECTURE.md §4.2, plan §4. Only + - x / and square roots, so every device gets the same numbers (§11 rule 5).
import math;
import binary;
import core;
namespace matter;

let LEVELS: i32 = 24;                          // sizes of cells the solver knows, from LOWEST upward
let LOWEST: i32 = -6;
let LAW: i32 = 36;                             // numbers per recipe and level: 9 x 4 in shaders/matter/layout.glsl
let STIFFEST: f64 = 1.5;                       // more shape than this per step is not stable (measured, plan §2)
let SETTLES_BY: f64 = 2.0;                     // measured on iron that falls on granite
let BOUNCES: f64 = 2.6;                        // measured on rubber that falls from 1 m
let AIR_PRESSURE: f64 = 101325.0;
let BURN_TICKS: f64 = 36000.0;                 // a particle of 3 cm with all the air it wants burns for ten minutes in nature

let STEPS: i32 = 6;                            // of a tick, on the finest levels: shaders/matter/layout.glsl
fn steps_of(level: i32) -> i32 { return if level <= 0 { STEPS } else if level <= 2 { 3 } else { 1 }; }   // per tick
fn cell_of_level(level: i32) -> f64 {          // metres
    var h: f64 = 0.0625;
    for i in 0..level { h = h * 2.0; }
    for i in level..0 { h = h * 0.5; }
    return h;
}
fn speed_of(level: i32) -> f64 { return cell_of_level(level) * 60.0 * steps_of(level); }             // metres per second for one cell per step
fn weight_of(level: i32, gravity: f64) -> f64 { return gravity / (3600.0 * steps_of(level) * steps_of(level) * cell_of_level(level)); }

fn whole_number(x: i32) -> f32 { return binary::f32_of_bits(x as! u32); }          // the bits of a whole number, for a row of decimals
fn most(a: f64, b: f64) -> f64 { return if a > b { a } else { b }; }
fn larger(a: i64, b: i64) -> i64 { return if a > b { a } else { b }; }
fn least(a: f64, b: f64) -> f64 { return if a < b { a } else { b }; }
fn cube_root(x: f64) -> f64 {                  // Newton; for x from 1e-12 to 1
    var r = 1.0;
    for i in 0..60 { r = (2.0 * r + x / (r * r)) / 3.0; }
    return r;
}
// How strongly ground of this material holds back water that streams over it: stress on the bed = this x density x speed x speed, for water one cell
// deep. Law of Manning and Strickler as Parker measured it on gravel: speed / shear speed = 8.1 (depth / roughness)^(1/6), and 1 / 8.1^2 = 0.0152. The
// roughness is 2.5 grains (Nikuradse); without a grain 0.0015 mm, a smooth wall (Moody). Sand of 1 mm: 0.0045 at 10 cm of water, gravel of 1 cm 0.0096.
fn bed_of(r: const MaterialRecipe&, h: f64) -> f64 { return 0.0152 * cube_root(least(most(2.5 * r.grain, 0.0000015) / h, 1.0)); }

// What a stretch by `share` of its length looks like in the solver's measure of shape (the size of e = b - 1).
fn shape_of_stretch(share: f64, poisson: f64) -> f64 {
    let l = 1.0 + share;
    let c = l * l * l;
    return 2.4494897427831781 * (c - 1.0) / (c + 2.0) * (1.0 + poisson) / 1.5;
}

// The numbers of one recipe on one level. A solid that is stiffer than a step can hold becomes as stiff as possible, and
// its limits are moved so that it still breaks at the same energy: a fall that breaks it in reality breaks it here.
// faster: heat runs so many times faster than in nature (the rule world.heat_speed).
fn resolve(all: const MaterialRecipe[:], r: const MaterialRecipe&, level: i32, faster: f64) -> f32[36] {
    let h = cell_of_level(level);
    let step = 1.0 / (60.0 * steps_of(level));
    let u = h / step;
    let rho = most(r.rest_density, 0.01);
    let hard = rho * u * u;                    // pascal; what a step can move
    let bulk = r.bulk_modulus as f64;
    // Threads (ties.goose) hold what is thin, and tear at its stretch_limit. What is left for the grid is how hard it is to bend: as a
    // sheet one particle thick that bends just as hard.
    let thin = r.stretch_limit > 0.0;
    let thick = 0.5 * h;
    let shear = if thin { most(4.0 * r.bend_stiffness / (thick * thick * thick), 0.0001 * hard) } else { r.shear_modulus as f64 };
    let shape = least(8.0 * shear / hard, STIFFEST);
    let shear_here = shape * hard / 8.0;
    let press = least(4.0 * bulk / hard, if shear > 0.0 { 1.0 } else { 3.0 });
    let bulk_here = press * hard / 4.0;
    let poisson = if shear > 0.0 { most(0.0, (3.0 * bulk - 2.0 * shear) / (2.0 * (3.0 * bulk + shear))) } else { 0.5 };
    let sine = core::exact_sin(r.friction_angle * 0.017453292519943295);
    let grains = r.friction_angle > 0.0 && r.yield_stress == 0.0 && r.damage_threshold == 0.0;
    // Shear that a pressure of 1 can hold (Drucker and Prager). The pieces of broken stone slip along a plane, as a slope does: root 3 x sine. The other form is
    // for a pillar that is pressed from above; with 45 degrees nothing would ever slip in a plane, and a crushed block would stand like a wall.
    let rub = if grains { 6.0 * sine / (3.0 - sine) } else { 1.7320508075688772 * sine };
    let grow = if shape > 0.0 { 0.81649658092772603 * rub * bulk_here / shear_here } else { 0.0 };

    // A slope cannot be finer than a particle: what a layer of a quarter cell presses with always counts, or heaps would creep.
    let sticks = r.cohesion + 0.25 * rho * 9.81 * h;
    var yields = 9.0;
    var easier = 1.0;
    if grains { yields = if sine > 0.0 && shape > 0.0 { 0.81649658092772603 * rub * sticks * sqrt(1.0 - sine * sine) / sine / shear_here } else { 0.0 }; }
    else if r.yield_stress > 0.0 && shape > 0.0 {
        let nature = 0.81649658092772603 * r.yield_stress / shear_here;
        yields = least(nature, 0.3);           // more is not stable. So stiff metal bends far too easily here,
        easier = yields / nature;              // by this much; what bending does to it has to count so much less, or iron would crack where it only rings
    }

    var crack = 9.0;
    var opens = 0.0;
    var help = 0.0;
    var tire = 0.0;
    var tough = 0.0;
    var blow = 0.0;                            // speed of a blow that cracks it, in cells per step; 0: the others break as the law says
    var across = 1.0 - least(r.anisotropy, 0.9);                   // its limit across the fibre, as a share of the one along it
    if r.damage_threshold > 0.0 && shape > 0.0 && !thin {
        // A crack begins where the stress is highest: at a scratch, a corner, the first point that touches. Beside a round flaw it is 3 times the mean (Kirsch), and
        // nobody sees that on a grid. How much of it counts says how long a flaw must be before the material notices it: toughness / (stiffness x threshold squared)
        // (Hillerborg). Glass notices a quarter of a millimetre, granite 3 cm. Metal yields there instead.
        let stiff = 9.0 * bulk * shear / (3.0 * bulk + shear);
        let notices = r.toughness / most(stiff * r.damage_threshold * r.damage_threshold, 1.0e-9);
        // The speed of a blow that cracks it: strength / (density x speed of sound) (law.glsl, blow). Only for what notices flaws under a millimetre, as glass: a scratch that
        // nobody sees decides there. Granite notices 2 cm and ice 7 mm: their grains stop a crack, and the law above has their fall right already. And only for what
        // breaks before it has stretched by a twentieth, which is what engineers call brittle: rubber is not.
        let sound = sqrt((bulk + 4.0 / 3.0 * shear) / rho);
        if notices < 0.001 && r.damage_threshold < 0.05 && r.yield_stress == 0.0 && r.anisotropy == 0.0 { blow = r.damage_threshold * stiff / (rho * sound) / u; }
        let peak = if r.yield_stress > 0.0 { 1.0 } else { 1.0 + 2.0 * h / (h + notices) };
        let far = r.damage_threshold / peak * sqrt(shear / shear_here);    // as far it would have to stretch here to hold as much energy as in nature
        let share = most(r.damage_threshold / peak, least(0.5, far));
        crack = shape_of_stretch(share, poisson);
        // Along the fibre wood holds more than a step can (share is cut off at 0.5). Across it, it has its own limit: a share of the real one, not of what is left of it.
        across = most(across, shape_of_stretch(most(r.damage_threshold / peak * across, least(0.5, far * across)), poisson) / crack);
        help = 7.3 * sine;                     // pressure closes cracks: stone carries far more than it can be pulled
        if yields < crack && far > share { help = help * share / far; }              // metal: being pulled apart counts as much less as the limit is too low
        crack = crack * (1.0 + help * (1.0 - 2.0 * poisson) / (1.6329931618554521 * (1.0 + poisson)));
        let young = 9.0 * bulk_here * shear_here / (3.0 * bulk_here + shear_here);
        // The energy to open a crack belongs to its area, not to the cells: small cells may stretch further.
        let further = shape_of_stretch(least(2.0 * r.toughness / most(young * share * h, 1.0e-9), 4.0), poisson);
        opens = 1.0 / most(further, 0.02 * crack);
        tire = r.fatigue / crack;
        if yields < crack { tough = easier / (2.4494897427831781 * r.damage_threshold); }           // it cracks at the energy that bends it as far as this in nature
    }
    let liquid_flow = least(most(8.0 * r.viscosity * step / (rho * h * h), 0.01), 1.0);
    // How a solid springs (law.glsl, springs). One that is stiffer in nature than a step can hold rings for so long only because it is softer here: SETTLES_BY takes that
    // away. What is as soft in nature as here (cloth, a soft beam) keeps its spring. Rubber is what stretches to more than twice its
    // length without a crack and without staying bent (that is how ASTM D1566 defines it); it gives back about 55 % of a blow (rebound resilience, ISO 4662: 50 to 60).
    let softer = if shear > 0.0 && !grains && !thin { 1.0 - shear_here / shear } else { 0.0 };
    let rubber = r.damage_threshold > 1.0 && r.yield_stress == 0.0 && shear > 0.0 && !thin;
    let solid_flow = if rubber { -BOUNCES * 0.55 } else { least(SETTLES_BY * softer + 8.0 * r.plastic_viscosity * step / (rho * h * h), 4.0) };
    let wide = most(r.melt_end - r.melt_start, 1.0);
    let capacity = most(r.heat_capacity, 1.0) / 4186.0;
    let coarse = 0.0625 / h;                   // heat needs longer through a larger cell
    let holds = most(rho * r.heat_capacity / 4186000.0, 0.000001);
    let burns = r.ignition_temperature > 0.0 && r.burn_heat > 0.0;
    // Heat runs `faster` times faster than in nature: a plank burns for an hour there, and nobody watches a stone cool for a
    // day. Everything about heat has the same factor, cooling too, so all balances stay the real ones.
    // Two things in touch exchange heat through their outer layers, as deep as heat gets in a second; that decides, not the
    // slow way through the middle: square root of (conductivity x density x heat capacity) x surface / heat it holds.
    let c = most(r.heat_capacity, 1.0);
    let through = 4.0 * r.conductivity / (rho * c * h * h);
    let touch = sqrt(r.conductivity * rho * c) * 2.0 / (rho * c * h);
    var spread = faster / 60.0 * most(through, touch);        // share of a difference in heat that is gone after a tick
    if shear == 0.0 { spread = most(spread, 0.01 * coarse); }      // a liquid mixes
    if r.boil_start <= 0.0 { spread = 0.1; }
    let cool = faster * 0.0000072 * r.emissivity / holds * coarse;          // radiation at 1000 K from one side of a particle
    let calm = faster * 0.0000013 / holds * coarse;
    let burn = if burns { coarse * faster / BURN_TICKS } else { 0.0 };
    let gain = if burns { 0.6 * r.burn_heat / c * burn } else { 0.0 };           // what a surface gets back; the rest goes with the flames
    var into: i32 = 0;                         // recipes + 1; 0: none
    var gives: i32 = 0;
    var keep: f64 = 0.0;
    for b in r.burns_to {
        if b.recipe as i64 >= all.len { continue; }
        if all[b.recipe].boil_start <= 0.0 { gives = b.recipe as i32 + 1; } else { into = b.recipe as i32 + 1;  keep = b.share; }
    }
    // What it turns into by itself, once it is warm enough and all of it has melted: a reaction with its own kind. Snow becomes water, with a third of the room.
    var turns: i32 = 0;                        // recipe + 1; 0: into nothing
    var from_heat: f64 = 0.0;
    for x in r.reacts {
        if x.with as i64 >= all.len || x.into as i64 >= all.len || all[x.with].name != r.name { continue; }
        turns = x.into as i32 + 1;  from_heat = most(x.above, if r.latent_heat_melt > 0.0 { r.melt_start + wide } else { 0.0 });
    }
    let mass_of_gas = 0.125 * 1000.0 * 8.314462618 / (AIR_PRESSURE * most(r.molar_mass, 0.001));  // cells per unit of mass and kelvin
    return [
        (125.0 / rho) as f32, shape as f32, press as f32, (if shear > 0.0 { solid_flow } else { liquid_flow }) as f32,
        yields as f32, grow as f32, (if shear == 0.0 { 1.0 } else if grains { 1.0 + r.cohesion / bulk_here } else { 3.9 }) as f32,
            (if shear == 0.0 { 0.0 } else if sine > 0.0 { least(sine / sqrt(1.0 - sine * sine), 1.0) } else { 0.5 }) as f32,     // friction on the ground: ice slides far, granite does not
        crack as f32, opens as f32, tire as f32, help as f32,
        (if r.anisotropy > 0.0 && !thin { 1.0 / (across * across) } else { -blow }) as f32, tough as f32, r.melt_start, (1.0 / wide) as f32,
        r.thermal_expansion, if r.boil_start > 0.0 { r.boil_start } else { 0.0 }, mass_of_gas as f32, liquid_flow as f32,
        spread as f32, capacity as f32, (if burns { r.ignition_temperature as f64 } else { 0.0 }) as f32, gain as f32,
        burn as f32, keep as f32, whole_number(into), whole_number(gives),
        cool as f32, (if r.latent_heat_melt > 0.0 { r.latent_heat_melt / most(r.heat_capacity, 1.0) } else { 0.0 }) as f32,
            (if r.boil_start > 0.0 { most(r.latent_heat_vapor / most(r.heat_capacity, 1.0), 1.0) } else { 0.0 }) as f32, calm as f32,
        bed_of(r, h) as f32, whole_number(turns), from_heat as f32, 0.0,
    ];
}
