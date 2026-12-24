// src/session/rules.goose (WS8): the numbers a world is played by: gravity, movement, who may do what, limits.
// Data kind `rules` (docs/ARCHITECTURE.md §13): mods/agon.base/rules/*.json, items `world`, `player`, `avatar`, `roles`,
// `limits`. The defaults here are the same as in those files; tests/session/rules compares both.
//
// A rule is one decimal in SI units with a name: "gravity" or "world.gravity". It is changed only by `Command.Rule`,
// with its number: the place in the list below. Saved worlds store names, so a new field may stand anywhere.
import data;
namespace session;

// `data::table` reads one struct per kind, so the fields of all items stand in one; the name of a row decides which of them count.
struct RuleRow {
    // world
    gravity: f64 = 9.81,                // metres per second squared, downwards
    air_temperature: f64 = 293.15,      // kelvin
    heat_speed: f64 = 60.0,             // so many times faster than in nature: fires, melting and cooling
    day_length: f64 = 1200.0,           // seconds from noon to noon; 0: the sun stands still
    day_start: f64 = 0.35,              // time of day at tick 0: 0 midnight, 0.5 noon
    sea_level: f64 = 0.0,               // metres above the terrain style's own water level
    breaking: f64 = 1.0,                // 0: solids never crack
    loose_falls: f64 = 1.0,             // 0: what is cut off stays where it is
    goes_on: f64 = 0.0,                 // 1: the others may go on without the owner
    copies: f64 = 0.0,                  // 1: a guest may keep a copy of the world
    // player
    walk_speed: f64 = 4.0,              // metres per second
    run_speed: f64 = 8.0,
    sneak_speed: f64 = 1.5,
    swim_speed: f64 = 3.0,
    climb_speed: f64 = 2.0,
    fly_speed: f64 = 12.0,              // with Shift, or the stick pushed to its rim: times fly_boost
    fly_boost: f64 = 5.0,
    jump_height: f64 = 1.2,             // metres
    step_height: f64 = 0.6,             // walked up without a jump
    slope: f64 = 50.0,                  // degrees; steeper ground is slid down or climbed
    climbs: f64 = 1.0,                  // 0: nobody climbs walls
    strength: f64 = 1500.0,             // newton with which a hand holds something
    reach: f64 = 5.0,                   // metres
    // avatar
    height: f64 = 1.8,                  // metres, standing
    width: f64 = 0.6,
    eyes: f64 = 1.65,                   // above the ground
    sneak_height: f64 = 1.2,
    mass: f64 = 75.0,                   // kilogram
    // roles: the lowest right that may do it: 0 owner, 1 builder, 2 player, 3 watcher
    build: f64 = 1.0,                   // sculpt, smooth, grab, shapes, selections, pieces
    paint: f64 = 1.0,
    matter: f64 = 1.0,                  // pour, take, heat, charge, push
    parts: f64 = 1.0,                   // place parts, wires
    knobs: f64 = 1.0,
    use: f64 = 2.0,                     // buttons, levers, doors
    carry: f64 = 2.0,                   // loose pieces
    fly: f64 = 1.0,                     // also moves at any speed
    materials: f64 = 1.0,
    rules: f64 = 0.0,
    others: f64 = 1.0,                  // change or undo what somebody else made
    pause: f64 = 1.0,
    say: f64 = 3.0,                     // pings and messages of mods
    people: f64 = 0.0,                  // rights of others
    // limits
    awake_matter: f64 = 10000.0,        // particles calculated at the same time, for the weakest device
    players: f64 = 8.0,
    hottest: f64 = 1.0e6,               // kelvin that one brush may add
    area: f64 = 0.0,                    // metres around the start where people below owner may build; 0: everywhere
}
let ITEMS: u8[..8][5] = ["world", "player", "avatar", "roles", "limits"];
let FIRSTS: u8[..24][5] = ["gravity", "walk_speed", "height", "build", "awake_matter"];       // the first rule of each item

// The table is made once. A loop over the fields of a struct is written out by the compiler, and there is only so much room for
// that in the whole program (100,000 nodes), so it stands here twice and nowhere else.
struct RuleInfo { item: u8[..8] = "", name: u8[..24] = "", start: f64 = 0.0, lo: f64 = 0.0, hi: f64 = 1.0e6 }
let TABLE = rule_table();
fn rule_table() -> RuleInfo[..64] {
    var out: RuleInfo[..64] = [];
    let v = RuleRow { .. };
    const for <N, A> in fields<RuleRow> { out.push(RuleInfo { name: N, start: v.A, .. }); }
    var item = 0;
    for &x in out {
        if item < 4 && x.name == FIRSTS[item + 1] { item += 1; }
        x.item = ITEMS[item];
        if x.item == "roles" { x.hi = 4.0; }            // 4: nobody
        else if x.name == "gravity" { x.lo = -1000.0; x.hi = 1000.0; }
        else if x.name == "air_temperature" { x.hi = 60000.0; }
        else if x.name == "heat_speed" { x.hi = 1000.0; }
        else if x.name == "sea_level" { x.lo = -1.0e9; x.hi = 1.0e9; }
        else if x.name == "hottest" || x.name == "area" || x.name == "day_length" { x.hi = 1.0e9; }
        else if x.name == "players" { x.lo = 1.0; x.hi = 16.0; }
        else if x.name == "awake_matter" { x.lo = 100.0; x.hi = 1.0e7; }
    }
    return out;
}
fn rule_count() -> i32 { return TABLE.len as! i32; }

// The number of a rule. The bare name is enough: no name stands in two items.
fn rule_index(name: const u8[:]) -> i32 {
    for &x, i in TABLE {
        if x.name == name || (name.len == x.item.len + x.name.len + 1 && name[x.item.len] == '.' && name[..x.item.len] == x.item && name[x.item.len + 1..] == x.name) { return i as! i32; }
    }
    return -1;
}
fn rule_name(number: i32, out: u8[>..]&) { format(out, TABLE[number].item[..], ".", TABLE[number].name[..]); }         // "world.gravity"

// A new value is brought into its range, so that no command can stop the world: a rule is never an invalid number.
fn rule_fitted(number: i32, value: f64) -> f64 {
    if number < 0 { return 0.0; }
    let x .= TABLE[number];
    if value != value { return x.lo; }
    return if value < x.lo { x.lo } else if value > x.hi { x.hi } else { value };
}

// What the data files say.
fn rules_from(d: const data::Store&, out: f64[:]) {
    for &x, i in TABLE { out[i] = x.start; }
    var rows: data::Row<RuleRow>[>..] = [];
    data::table(d, "rules", rows);
    for &row in rows {
        var values: f64[..64] = [];
        const for <N, A> in fields<RuleRow> { values.push(row.value.A); }
        for &x, i in TABLE { if x.item == row.name { out[i] = rule_fitted(i as! i32, values[i]); } }
    }
}
fn describe(r: const RuleRow&, field: const u8[:]) -> data::Field {      // unit, range and help, for the Inspector and checks
    let i = rule_index(field);
    var f = data::Field { lo: rule_fitted(i, -1.0e30), hi: rule_fitted(i, 1.0e30), .. };
    if rule_is(field, "gravity") { f.unit = data::Unit.MetrePerSecond2; f.help = "How strongly everything is pulled down."; }
    else if rule_is(field, "air_temperature") { f.unit = data::Unit.Kelvin; f.help = "Air where nothing heats or cools it."; }
    else if rule_is(field, "day_length|") { f.unit = data::Unit.Second; f.help = "From noon to noon. 0: the sun stands still."; }
    else if rule_is(field, "sea_level|jump_height|step_height|height|width|eyes|sneak_height|reach|area") { f.unit = data::Unit.Metre; }
    else if rule_is(field, "walk_speed|run_speed|sneak_speed|swim_speed|climb_speed|fly_speed") { f.unit = data::Unit.MetrePerSecond; }
    else if rule_is(field, "mass") { f.unit = data::Unit.Kilogram; }
    else if rule_is(field, "slope") { f.unit = data::Unit.Degree; f.help = "Steeper ground is slid down or climbed."; }
    else if rule_is(field, "hottest") { f.unit = data::Unit.Kelvin; f.help = "How much one brush may heat."; }
    return f;
}
fn rule_is(name: const u8[:], list: const u8[:]) -> bool {
    var rest = list;
    while rest.len > 0 {
        var n = 0;
        while n < rest.len && rest[n] != '|' { n += 1; }
        if rest[..n] == name { return true; }
        rest = if n < rest.len { rest[n + 1..] } else { "" };
    }
    return false;
}
