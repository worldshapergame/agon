// tests/data/merge_test.goose (WS2): the example mods of docs/MODDING.md over a small base game: every printed data file has the effect
// that the guide promises, without a single problem. Then load order, conflicts, choices, mistakes, reload, the player's settings.
import vec;
import core from "../../src/core";       import host from "../../src/host";       import gfx from "../../src/gfx";
import data from "../../src/data";       import world from "../../src/world";     import solid from "../../src/solid";
import matter from "../../src/matter";
import .kinds;
import std;

fn find<T>(rows: const data::Row<T>[:], name: const u8[:]) -> const T& {
    for &r in rows { if r.name == name { return r.value; } }
    print("no item ", name);
    assert(false);
    return rows[0].value;
}
fn near(a: f64, b: f64) -> bool { return abs(a - b) <= abs(b) * 1.0e-6 + 1.0e-12; }
fn quiet(d: const data::Store&) { if data::problems(d).len > 0 { kinds::show(d); assert(false); } }

fn printed_examples() {
    var d = data::Store { .. };
    let all: data::Source[] = [kinds::base(), kinds::example("philipi.honey"), kinds::example("philipi.hot-springs"), kinds::example("philipi.frost"), kinds::example("philipi.moon"),
        data::Source { id: "ana.jars", dir: "mods/ana.jars" }];
    host::storage_write("mods/ana.jars/sounds/a.json", "{ \"add\": { \"jar\": { \"file\": \"jar.ogg\" } }, \"change\": { \"on_pour\": { \"philipi.honey:honey\": \"philipi.honey:glug\" } } }");
    assert(data::open(d, all, ""));
    quiet(d);

    var m: data::Row<matter::MaterialRecipe>[>..] = [];
    assert(data::table(d, "matter", m));
    let honey .= find(m, "philipi.honey:honey");
    let gold: u8[4] = [0xe8, 0xa3, 0x17, 255];
    assert(honey.name == "Honey" && honey.color == gold && near(honey.rest_density, 1420.0) && near(honey.viscosity, 10.0));
    assert(near(honey.melt_start, 233.15) && near(honey.melt_end, 243.15) && near(honey.heat_capacity, 4186.0));      // the rest is like water
    let water .= find(m, "water");
    assert(near(water.boil_start, 333.15) && near(water.viscosity, 0.002));                                             // hot-springs
    assert(near(find(m, "iron").conductivity, 120.0) && near(find(m, "copper").conductivity, 601.5) && near(find(m, "wood").conductivity, 0.6));   // tag:metal × 1.5
    let wood .= find(m, "wood");
    assert(wood.burns_to.len == 2 && m[wood.burns_to[0].recipe].name == "smoke" && m[wood.burns_to[1].recipe].name == "ember" && near(wood.burns_to[1].share, 0.3));
    assert(m[2].name == "iron" && m[2].from == 2 && m[1].from == 0);                                                    // changed by hot-springs; ice by nobody

    var parts: data::Row<kinds::Part>[>..] = [];
    assert(data::table(d, "parts", parts));
    let pump .= find(parts, "philipi.honey:honey_pump");
    assert(pump.name == "Honey pump" && pump.shape.len == 1 && pump.shape[0].form == kinds::Form.Tube { radius: 0.2, length: 0.4 } && pump.shape[0].material == "iron");
    assert(pump.pins.len == 1 && pump.pins[0] == kinds::Pin { name: "power", way: kinds::Direction.In } && pump.knobs[0].name == "rate" && pump.knobs[0].max == 5.0 && pump.knobs[0].unit == "L/s");
    assert(pump.draws == 24.0 && pump.does.len == 1 && pump.does[0].at == "top");
    assert(pump.does[0].does == kinds::Doing.Spring { material: "philipi.honey:honey", litres_per_second: "= rate * power / 12" });
    let names: u8[..32][2] = ["rate", "power"];
    let f, ok = data::formula("= rate * power / 12", names);
    assert(ok && data::value(f, [2.0, 6.0]) == 1.0);

    var tools: data::Row<kinds::Tool>[>..] = [];
    assert(data::table(d, "tools", tools));
    let ice .= find(tools, "philipi.frost:ice_brush");
    assert(ice.name == "Ice brush" && ice.icon == "snowflake" && ice.color == 0xff8fd3ff && ice.kelvin_per_second == -400.0);
    assert(near(ice.radius.start, 0.3) && near(ice.radius.min, 0.05) && ice.radius.max == 4.0);

    var w = kinds::WorldRules { .. };
    var p = kinds::PlayerRules { .. };
    assert(data::item(d, "rules", "world", w) && data::item(d, "rules", "player", p));
    assert(near(w.gravity, 1.62) && near(w.air_temperature, 253.15) && w.day_length == 600.0 && p.jump_height == 3.0 && near(p.walk_speed, 5.0 / 3.6));
    var sky = kinds::Sky { .. };
    var eye = kinds::Eye { .. };
    assert(data::item(d, "light", "sky", sky) && data::item(d, "light", "eye", eye));
    assert(near(sky.haze, 0.1) && near(sky.sun_size, 1.2) && eye.exposure == 0.5);

    var sounds: data::Row<kinds::Sound>[>..] = [];
    var events: data::Row<kinds::Sounds>[>..] = [];
    assert(data::table(d, "sounds", "-on_*", sounds) && data::table(d, "sounds", "on_*", events) && sounds.len == 3 && events.len == 2);
    let glug .= find(sounds, "philipi.honey:glug");
    assert(glug.noise == kinds::Noise.Pink && glug.low_pass == 900.0 && near(glug.attack, 0.02) && near(glug.decay, 0.3) && near(glug.pitch[0], 0.8) && near(glug.pitch[1], 1.2));
    assert(find(sounds, "ana.jars:jar").file == "mods/ana.jars/sounds/jar.ogg");
    let pour .= find(events, "on_pour");
    assert(pour.of.len == 2 && pour.of[0] == kinds::Voice { name: "water", sound: "splash" } && pour.of[1] == kinds::Voice { name: "philipi.honey:honey", sound: "philipi.honey:glug" });

    var theme = kinds::Theme { .. };
    var panels: data::Row<kinds::Panel>[>..] = [];
    var pies: data::Row<kinds::Pie>[>..] = [];
    assert(data::item(d, "ui", "theme", theme) && theme.accent == 0xffe8a317 && theme.corner == 12.0);
    assert(data::table(d, "ui", "-theme -layout -pie_*", panels) && panels.len == 1 && data::table(d, "ui", "pie_*", pies) && pies.len == 1);
    let panel .= panels[0].value;
    assert(panel.title == "Honey" && panel.opens_from == "quick_menu" && panel.rows.len == 2 && panel.rows[0].what == kinds::Widget.Slider { value: "setting:philipi.honey:stickiness" });
    assert(panel.rows[1].what == kinds::Widget.Button { text: "Pour a jar" } && panel.rows[1].sends == "philipi.honey:pour_jar");
    let sticky, there = data::setting(d, panel.rows[0].what.slider_name());
    assert(there && sticky == 1.0);
    assert(pies[0].value.slices.len == 3 && pies[0].value.slices[2] == "philipi.honey:honey_brush");

    var terrain: data::Row<kinds::Terrain>[>..] = [];
    assert(data::table(d, "terrain", terrain));
    let valleys .= find(terrain, "philipi.honey:honey_valleys");
    assert(valleys.layers.len == 2 && valleys.layers[0] == kinds::Layer { noise: kinds::Noise.Ridge, size: 800.0, height: 220.0 } && valleys.layers[1].where == "= slope < 0.5");
    assert(valleys.covers.len == 2 && near(valleys.covers[0].depth, 0.4) && valleys.covers[1].material == "philipi.honey:honey" && valleys.covers[1].below == -4.0);
    var keys: data::Row<kinds::Key>[>..] = [];
    assert(data::table(d, "controls", keys) && find(keys, "philipi.honey:pour_jar") == kinds::Key { name: "Pour a jar", key: "J", sends: "philipi.honey:pour_jar" });
    var words: data::Row<kinds::Word>[>..] = [];
    assert(data::table(d, "text/de", words) && words.len == 2 && words[0].name == "matter.philipi.honey:honey.name" && words[0].value.text == "Honig");
    assert(data::table(d, "text/en", words) && words.len == 2 && words[1].value.text == "Back");
    quiet(d);
    assert(data::owner(d, "philipi.honey:honey") == 1 && data::owner(d, "water") == 0 && data::source(d, 1).id == "philipi.honey");
    // J is "look far" in the base and "pour a jar" in honey: the only conflict of these five.
    assert(data::conflicts(d).len == 1 && data::conflicts(d)[0] == data::Conflict { kind: "controls", item: "philipi.honey:pour_jar", field: "key", first: 0, second: 1, wins: 1 });
}
fn kinds::slider_name(w: const kinds::Widget&) -> u8[..64] { var t: u8[..64] = []; match w { Slider s => data::say(t, s.value[8..]), _ => {}, } return t; }

fn mod(name: const u8[:], file: const u8[:], text: const u8[:]) -> data::Source {
    var s = data::Source { .. };
    data::say(s.id, name); s.version = "1.0.0";
    data::say(s.dir, "mods/", name);
    var path: u8[>..] = [];
    format(path, "mods/", name, "/", file);
    assert(host::storage_write(path, text));
    return s;
}
fn water(d: const data::Store&) -> matter::MaterialRecipe {
    var m: data::Row<matter::MaterialRecipe>[>..] = [];
    data::table(d, "matter", m);
    return find(m, "water");
}
fn says(d: const data::Store&, file: const u8[:], line: i32, text: const u8[:]) {
    for &p in data::problems(d) { if p.file == file && p.line == line && p.text == text { return; } }
    print("missing: ", file, " ", line, " ", text);
    kinds::show(d);
    assert(false);
}

fn order_and_conflicts() {
    var d = data::Store { .. };
    let a = mod("ana.hot", "matter/w.json", "{ \"change\": { \"water\": { \"boil_start\": \"60 °C\", \"viscosity\": { \"times\": 2 } }, \"tag:metal\": { \"conductivity\": 5 } } }");
    let b = mod("ben.cold", "matter/w.json", "{ \"change\": { \"water\": { \"boil_start\": \"40 °C\", \"viscosity\": { \"plus\": 1 } }, \"iron\": { \"conductivity\": 7 } } }");
    data::open(d, [kinds::base(), a, b], "");
    assert(near(water(d).boil_start, 313.15) && near(water(d).viscosity, 1.002));             // the later one wins; × 2 and + 1 both count, in order
    assert(data::conflicts(d).len == 2 && data::conflicts(d)[0] == data::Conflict { kind: "matter", item: "water", field: "boil_start", first: 1, second: 2, wins: 2 });
    assert(data::conflicts(d)[1] == data::Conflict { kind: "matter", item: "iron", field: "conductivity", first: 1, second: 2, wins: 2 });   // through a tag
    for i in 2 {                                                  // what each of them writes, also through a tag; and what the base wrote: nothing for water
        let c = data::conflicts(d)[i];
        let base = data::conflict_value(d, c, 0);   let first = data::conflict_value(d, c, 1);   let second = data::conflict_value(d, c, 2);
        if i == 0 { assert(base == "" && first == "60 °C" && second == "40 °C"); } else { assert(base == "80 W/(m·K)" && first == "5" && second == "7"); }
    }
    let same = data::world_hash(d);                               // what only one player sees or hears does not make another world, wherever it stands
    let words = mod("dora.words", "text/en.json", "{ \"add\": { \"dora_hello\": \"Hello\" } }");
    assert(host::storage_write("mods/dora.words/mod.json", "{ \"settings\": { \"loud\": { \"switch\": true, \"for\": \"everyone\" } } }"));
    let screen = data::screen_hash(d);
    data::open(d, [kinds::base(), words, a, b], "");
    assert(data::world_hash(d) == same && data::screen_hash(d) != screen);
    data::open(d, [kinds::base(), a, b], "");
    let one_way = data::world_hash(d);
    let version = data::version(d, "matter");
    data::open(d, [kinds::base(), b, a], "");
    assert(near(water(d).boil_start, 333.15) && near(water(d).viscosity, 2.002) && data::world_hash(d) != one_way && data::version(d, "matter") == version + 1);
    data::open(d, [kinds::base(), b, a], "");
    assert(data::version(d, "matter") == version + 1);                                          // nothing changed

    // The player decides: this mod, that mod, or neither.
    data::open(d, [kinds::base(), a, b], "{ \"choices\": { \"matter/water.boil_start\": \"ana.hot\" } }");
    assert(near(water(d).boil_start, 333.15) && near(water(d).viscosity, 1.002) && data::conflicts(d)[0].wins == 1);
    data::open(d, [kinds::base(), a, b], "{ \"choices\": { \"matter/water.boil_start\": \"\" } }");
    assert(near(water(d).boil_start, 373.15) && data::conflicts(d)[0].wins == 0);

    // One takes out what the other changes.
    let c = mod("cem.dry", "matter/no.json", "{ \"remove\": [\"water\", \"glas\"] }");
    data::open(d, [kinds::base(), a, c], "");
    var m: data::Row<matter::MaterialRecipe>[>..] = [];
    data::table(d, "matter", m);
    for &r in m { assert(r.name != "water"); }
    assert(find(m, "ice").heat_capacity == 4186.0);                                              // ice was made like water, that stays
    for &r in m { if r.name == "wood" { assert(m[r.value.burns_to[0].recipe].name == "smoke"); } }   // rows moved up, references with them
    assert(data::conflicts(d)[0] == data::Conflict { kind: "matter", item: "water", field: "", first: 1, second: 2, wins: 2 });
    says(d, "matter/no.json", 1, "there is no \"glas\" to take out");
}

fn settings_and_formulas() {
    var d = data::Store { .. };
    let a = mod("ana.jam", "mod.json", "{ \"settings\": { \"thick\": { \"slider\": [1, 10], \"start\": 4, \"for\": \"everyone\" }, \"kind\": { \"choice\": [\"red\", \"blue\"], \"start\": \"blue\" }, \"hot\": { \"switch\": true }, \"tint\": { \"color\": \"#102030\" } } }");
    mod("ana.jam", "matter/jam.json", "{ \"add\": { \"jam\": { \"like\": \"water\", \"viscosity\": \"= 2 * thick + density_part\", \"rest_density\": \"= 1000 + viscosity\", \"cohesion\": \"= max(thick, 9) / 3\", \"name\": \"= kind\" } } }");
    mod("ana.jam", "parts/p.json", "{ \"add\": { \"press\": { \"knobs\": { \"hot\": 1 }, \"does\": [{ \"heat\": \"= thick * hot * power\" }] } } }");
    data::open(d, [kinds::base(), a], "");
    var m: data::Row<matter::MaterialRecipe>[>..] = [];
    data::table(d, "matter", m);
    let jam .= find(m, "ana.jam:jam");
    assert(near(jam.viscosity, 0.001) && near(jam.rest_density, 1000.001) && jam.cohesion == 3.0 && jam.name == "blue");
    says(d, "matter/jam.json", 1, "the formula of \"viscosity\" does not work: \"density_part\" is not known here");
    var parts: data::Row<kinds::Part>[>..] = [];
    data::table(d, "parts", parts);
    assert(find(parts, "ana.jam:press").does[0].does == kinds::Doing.Heat { kelvin_per_second: "= 4.0 * hot * power" });    // hot is the knob, not the setting
    let v, ok = data::setting(d, 1, "kind");
    assert(ok && v == 1.0);
    let t, _ = data::setting(d, "ana.jam:tint");
    assert(t == 0xff102030);
    let before = data::world_hash(d);
    data::open(d, [kinds::base(), a], "{ \"mods\": [{ \"id\": \"ana.jam\", \"settings\": { \"thick\": 99, \"kind\": \"red\" } }] }");
    let most, _ = data::setting(d, 1, "thick");
    let word, _ = data::setting(d, 1, "kind");
    assert(most == 10.0 && word == 0.0 && data::world_hash(d) != before);                       // kept inside the slider
    data::open(d, [kinds::base(), a], "{ \"mods\": [{ \"id\": \"ana.jam\", \"settings\": { \"thick\": \"7 mm\" } }] }");
    let start, _ = data::setting(d, 1, "thick");
    assert(start == 4.0);                                         // the pack has something that is no number: as if it said nothing
    let b = mod("ana.unit", "mod.json", "{ \"settings\": {\n \"long\": { \"slider\": [2, 9], \"start\": \"5 s\" } } }");
    data::open(d, [kinds::base(), b], "");
    says(d, "mod.json", 2, "a slider starts with a plain number, without quotes or a unit: \"start\": 30");
    let lowest, _ = data::setting(d, 1, "long");
    assert(lowest == 2.0);
}

fn mistakes() {
    var d = data::Store { .. };
    let a = mod("ana.bad", "matter/a.json", "{\n  \"add\": {\n    \"jam\": { \"like\": \"watr\",\n      \"viscocity\": 3,\n      \"rest_density\": \"5 parsec\",\n      \"melt_start\": \"5 kg\",\n      \"color\": \"yellow\",\n      \"fiber_dir\": [1, 2, 3, 4],\n      \"burns_to\": [{ \"recipe\": \"smok\" }, {}, {}, {}, {}]\n    },\n    \"round\": { \"like\": \"circle\" }, \"circle\": { \"like\": \"round\" }\n  },\n  \"change\": { \"watr\": {}, \"tag:metall\": {} },\n  \"chnge\": {}\n}\n");
    let b = mod("ben.broken", "matter/b.json", "{ \"add\": { \"tea\": { \"rest_density\": 990 } } }");
    data::open(d, [kinds::base(), a, b], "");
    var m: data::Row<matter::MaterialRecipe>[>..] = [];
    data::table(d, "matter", m);
    let dir: f32[3] = [1.0, 2.0, 3.0];
    assert(find(m, "ana.bad:jam").rest_density == 1000.0 && find(m, "ana.bad:jam").fiber_dir == dir && find(m, "ben.broken:tea").rest_density == 990.0);
    says(d, "matter/a.json", 3, "there is no \"watr\" to be like. Did you mean \"water\"?");
    says(d, "matter/a.json", 4, "there is no field \"viscocity\" here. Did you mean \"viscosity\"?");
    says(d, "matter/a.json", 5, "\"5 parsec\" has a unit that is not known");
    says(d, "matter/a.json", 7, "\"color\" needs a colour like \"#E8A317\"");
    says(d, "matter/a.json", 9, "\"smok\" does not exist. Did you mean \"smoke\"?");
    says(d, "matter/a.json", 9, "\"burns_to\" has room for 4; the rest is left out");
    says(d, "matter/a.json", 13, "there is no \"watr\" to change. Did you mean \"water\"?");
    says(d, "matter/a.json", 13, "nothing has the tag \"metall\"");
    says(d, "matter/a.json", 14, "there are only the sections \"add\", \"change\" and \"remove\"");
    let count = data::problems(d).len;
    data::table(d, "matter", m);
    assert(data::problems(d).len == count);                                                      // asked again, said once

    // A file that breaks keeps its last version; the message names the line.
    host::storage_write("mods/ben.broken/matter/b.json", "{ \"add\": {\n \"tea\": { \"rest_density\": 995\n");
    data::open(d, [kinds::base(), b], "");
    data::table(d, "matter", m);
    assert(find(m, "ben.broken:tea").rest_density == 990.0);
    says(d, "matter/b.json", 3, "the file ends too early: a closing bracket is missing");
    host::storage_write("mods/ben.broken/matter/b.json", "{ \"add\": { \"tea\": { \"rest_density\": 995 } } }");
    data::open(d, [kinds::base(), b], "");
    data::table(d, "matter", m);
    assert(find(m, "ben.broken:tea").rest_density == 995.0);
    quiet(d);
}

// Several packages read one kind, each with the struct it needs (light: sky, eye, quality). Nobody complains about what another one
// knows, nobody wipes out what another one found, and one mistake is told once.
fn several_readers() {
    var d = data::Store { .. };
    let m = mod("ana.dim", "light/a.json", "{ \"change\": {\n \"sky\": { \"haze\": \"5 parsec\" },\n \"quality\": { \"rais\": 2 },\n \"eye\": { \"exposure\": 1 }\n} }");
    data::open(d, [kinds::base(), m], "");
    var sky: data::Row<kinds::Sky>[>..] = [];
    var eye: data::Row<kinds::Eye>[>..] = [];
    var quality: data::Row<kinds::Quality>[>..] = [];
    for _ in 2 { data::table(d, "light", sky); data::table(d, "light", eye); data::table(d, "light", quality); }
    assert(data::problems(d).len == 2 && find(eye, "eye").exposure == 1.0 && find(sky, "sky").haze == 1.0);
    says(d, "light/a.json", 2, "\"5 parsec\" has a unit that is not known");
    says(d, "light/a.json", 3, "there is no field \"rais\" here. Did you mean \"rays\"?");
    // Who asks for one item by name is exact: `scale` belongs to `quality`, so it is wrong in `sky`.
    let n = mod("ana.dim", "light/a.json", "{ \"change\": { \"sky\": { \"scale\": 1 }, \"eye\": { \"exposure\": 1 } } }");
    data::open(d, [kinds::base(), n], "");
    var one = kinds::Sky { .. };
    var two = kinds::Quality { .. };
    assert(data::item(d, "light", "sky", one) && data::item(d, "light", "quality", two));
    assert(data::problems(d).len == 1 && data::problems(d)[0].text == "there is no field \"scale\" here");
}

fn own_settings() {
    var d = data::Store { .. };
    let all: data::Source[] = [kinds::base(), kinds::example("philipi.moon"), data::Source { id: "me", version: "", dir: "me" }];
    host::storage_write("me/matter/cheat.json", "{ \"change\": { \"water\": { \"viscosity\": 9 } } }");
    data::open(d, all, "");
    says(d, "matter/cheat.json", 0, "your own settings cannot change the world");
    let world_before = data::world_hash(d);
    let screen_before = data::screen_hash(d);
    let changes = data::changes(d);
    data::choose(d, "light", "sky", "haze", "0.7");
    data::choose(d, "light", "quality", "rays", "3");
    data::choose(d, "light", "sky", "sun_size", "2 deg");
    data::choose(d, "light", "sky", "haze", "0.8");
    data::choose(d, "ui", "theme", "accent", "#112233");
    assert(data::changes(d) == changes + 5);
    for round in 2 {                                              // right away, and after a new start
        var sky = kinds::Sky { .. };
        var q = kinds::Quality { .. };
        var theme = kinds::Theme { .. };
        assert(data::item(d, "light", "sky", sky) && data::item(d, "light", "quality", q) && data::item(d, "ui", "theme", theme));
        assert(near(sky.haze, 0.8) && sky.sun_size == 2.0 && q.rays == 3 && theme.accent == 0xff112233);
        data::open(d, all, "");
    }
    assert(data::world_hash(d) == world_before && data::screen_hash(d) == screen_before);       // what a player chooses is their own
    data::choose(d, "light", "sky", "haze", "");
    var sky = kinds::Sky { .. };
    data::item(d, "light", "sky", sky);
    assert(near(sky.haze, 0.1) && sky.sun_size == 2.0);
}

fn files_as_items() {
    var d = data::Store { .. };
    let a = mod("ana.castle", "builds/tower.agonpiece", "not JSON at all \r\n");
    mod("ana.castle", "fish/pike.json", "{ \"add\": { \"pike\": { \"speed\": 3 }, \"carp\": {} } }");
    data::open(d, [kinds::base(), a], "");
    var pieces: data::Row<kinds::Piece_file>[>..] = [];
    assert(data::table(d, "builds", pieces) && pieces.len == 1 && pieces[0].name == "ana.castle:tower" && pieces[0].value.file == "mods/ana.castle/builds/tower.agonpiece");
    var fish: data::Row<kinds::Fish>[>..] = [];
    assert(data::table(d, "fish", fish) && fish.len == 2 && fish[0].value.speed == 3.0 && fish[1].value.speed == 1.5);
    let before = data::world_hash(d);
    host::storage_write("mods/ana.castle/builds/tower.agonpiece", "other bytes");
    data::open(d, [kinds::base(), a], "");
    assert(data::world_hash(d) != before);
    quiet(d);
    assert(!data::table(d, "nothing", fish) && fish.len == 0);
}

fn time_it() {                                                    // 200 materials and 20 mods that change them
    var text: u8[>..] = [];
    text.append("{ \"add\": {");
    for i in 200 { format(text, if i > 0 { "," } else { "" }, "\"m", i, "\": { \"name\": \"Material ", i, "\", \"tags\": [\"t", i % 7, "\"], \"rest_density\": \"", (i + 1) * 100, " kg/m³\", \"viscosity\": 0.5, \"conductivity\": 3, \"melt_start\": \"50 °C\", \"color\": \"#102030\" }"); }
    text.append("} }");
    host::storage_write("many/matter/all.json", text);
    var all: data::Source[>..] = [];
    all.push(data::Source { id: "agon.base", dir: "many" });
    for i in 20 {
        var t: u8[>..] = [];
        format(t, "{ \"change\": { \"tag:t", i % 7, "\": { \"viscosity\": { \"times\": 1.1 } }, \"m", i, "\": { \"conductivity\": ", i, " } } }");
        var id: u8[>..] = [];
        format(id, "x.mod", i);
        all.push(mod(id, "matter/x.json", t));
    }
    var d = data::Store { .. };
    let start = host::now_ms();
    data::open(d, all, "");
    let middle = host::now_ms();
    var m: data::Row<matter::MaterialRecipe>[>..] = [];
    data::table(d, "matter", m);
    let end = host::now_ms();
    assert(m.len == 200);
    quiet(d);
    print("200 materials, 20 mods: open ", middle - start, " ms, table ", end - middle, " ms");
    assert(end - start < 500.0);
}

fn ::main() {
    assert(host::init());
    kinds::write_base();
    printed_examples();
    order_and_conflicts();
    settings_and_formulas();
    mistakes();
    several_readers();
    own_settings();
    files_as_items();
    time_it();
    print("merge: all right");
}
