# Agon — Modding and the mod manager

Binding design for **WS2 (Modding & Mod Manager)** and, at the same time, the guide for anyone who
makes a mod. Part A shows how to make mods, part B is the reference, part C is the in-game mod
manager with modpacks, part D is how the engine does it. How mods behave with several players is in
`MULTIPLAYER.md` §12.

What is promised to a modder:

1. **A mod is one folder.** No build step, no engine rebuild, no computer needed. Save the file and
   see the change in the running game.
2. **A mod can change anything.** The base game itself is the first mod (`agon.base`): its
   materials, parts, tools, rules, sky, sounds and UI are plain mod files. If the game can do it, a
   mod can change it.
3. **The same mod runs on phone and PC.** Mods are shared as source and data, never as machine code.
4. **Everything can be switched off again.** A broken mod is stopped and named; it does not take the
   game down.
5. **Mods and packs work in multiplayer.** Everyone in a session automatically gets the host's set.

Three levels. Use the lowest one that does the job:

| Level | You write | Good for | Speed | Permission |
| --- | --- | --- | --- | --- |
| **1 Data** | `.json` files | Materials, parts, tools, rules, terrain, sky, sounds, UI, controls, text | Same as the base game | none |
| **2 Code** | `world.goose`, `screen.goose` | Behaviour, game modes, custom panels, new tools | API calls run at engine speed; your own loops run about 3–8 times slower than engine code | none |
| **3 Engine** | `shaders/`, `patch/` | New physics, new rendering, changed engine functions | Shaders at full GPU speed; changed CPU functions like level 2 | `shaders`, `engine` |

---

# Part A — Make a mod

## 1. Your first mod: one folder, one file

**On the phone:** status pill → **Mods** → **Make a mod** → type a name → tap **Start with: …**. The new
mod is already running. Its files are full of remarks that explain each line. The templates: *new material*,
*change things*, *world rules*, *landscape*, *world code*, *screen code*, *small game*, *translation*
(`mods/sdk/templates/`). The built-in editor comes later. Even easier: change a material in the
Inspector and tap **Save as mod** on the history chip; the game writes the folder for you.

**On a PC:** tap **Open mods folder** and create the folder yourself.

A folder with one data file is a complete mod:

```json
// mods/philipi.honey/matter/honey.json
{
  "add": {
    "honey": {
      "like": "water",            // start from water, then change only what differs
      "name": "Honey",
      "color": "#E8A317",
      "rest_density": 1420,       // a plain number is in SI units: kg/m³
      "viscosity": "10 Pa·s",     // or write the unit yourself (water is 0.001)
      "melt_start": "-40 °C",
      "melt_end": "-30 °C",
    },
  },
}
```

Honey is now in the material picker, pours, flows, freezes, conducts heat, can be painted, wired,
saved and shared, because it goes through the same one matter model as everything else.

The folder name is the mod's id: `author.name`, small letters, digits and `-`.

**Two mods that you can see at once.** Turn one on, close the page, and the world looks different. The first one is data: the grass is red.

```json
// mods/philipi.red-ground/light/ground.json
// Grass gives back almost nothing but red light. The eight numbers go from violet to red.
{ "change": { "grass": { "gives": [0.02, 0.02, 0.02, 0.02, 0.03, 0.1, 0.45, 0.6] } } }
```

The second one is code: a block of stone stands in front of you, with its shadow.

```goose
// mods/philipi.stone-block/world.goose
// A block of stone in front of every player, 2 metres wide. It is built once and stays in this world.
struct State { stands: bool = false }

fn on_tick(s: State&, t: agon::Tick) {
    if s.stands { return; }
    s.stands = true;
    agon::each_player() { p =>
        let front = agon::moved(p.at, agon::dir(p.looking.x * 6.0, 0.9, p.looking.z * 6.0));
        agon::build(agon::Shape.Block { size: agon::dir(2.0, 2.0, 2.0), round: 0.1 }, front, "granite");
    }
}
```

Turned off again, the first one gives the grass its green back. The block of the second one stays: what a mod has built belongs to the world.
What a mod pours (water, honey, lava) is calculated, but Agon does not draw loose matter yet, so you cannot see it.

## 2. The folder

Everything is optional. Use only the folders you need.

```
mods/philipi.honey/
  mod.json          name, version, tags, settings (the Share button fills it in if it is missing)
  icon.png          square picture for the mod list
  README.md         text for the mod's page
  matter/           materials and their parameters
  parts/            electric and logic parts
  tools/            building and painting tools
  rules/            gravity, day length, player movement, limits, roles
  terrain/          how the endless world is shaped
  light/            sky, sun, haze, exposure, colours
  sounds/           sounds and what triggers them
  ui/               theme, layout, pie menus, panels
  controls/         gestures, keys and mouse buttons
  text/             names and translations
  builds/           saved pieces to place
  worlds/           ready-made worlds
  world.goose       code for the world: runs once, on the host
  screen.goose      code for a screen: runs on every player's own device
  shaders/          GPU code that hooks into physics or light (level 3)
  patch/            replaces functions or shaders of the engine itself (level 3)
```

## 3. Data files

A data file is JSON that also accepts `//` comments and trailing commas. File names are free and one
file can hold many items. Each file has up to three sections:

| Section | Meaning |
| --- | --- |
| `"add"` | New items. `"like": "water"` copies another item first. |
| `"change"` | Change items that exist, from the base game or from any other mod. Only the fields you write are touched. |
| `"remove"` | A list of items to take out: `"remove": ["plasma_torch"]`. |

```json
// mods/philipi.hot-springs/matter/water.json
{
  "change": {
    "water": {
      "boil_start": "60 °C",
      "viscosity": { "times": 2 },         // also: plus, at_least, at_most
    },
    "tag:metal": {                         // every material with the tag "metal"
      "conductivity": { "times": 1.5 },
    },
  },
}
```

- **Names.** A short name means: my own item, else the base game's. Another mod's item is written in
  full: `"someone.jars:glass_jar"`.
- **Units.** A number is in SI units. Text may carry a unit: `"60 °C"`, `"34 GPa"`, `"10 cm"`,
  `"12 V"`, `"24 W"`, `"0.5 L/s"`, `"10 min"`. A wrong unit is reported with file and line.
- **Lists.** `{ "append": ["ice_brush"] }`, `{ "without": ["eyedropper"] }`, or a new list.
- **Formulas.** Text that starts with `=` is calculated: `"= 2 * stickiness"`. It may use your
  settings, other fields of the same item, a part's pins and knobs, `+ - * / ( )` and
  `min max clamp abs sqrt sin cos floor`.
- **Two mods change the same field:** `times` and `plus` add up. If both set a value, the later mod
  wins and the manager shows the conflict (§16).

Examples of the other folders (each kind has a complete field list, §11):

```json
// mods/philipi.honey/parts/pump.json
{
  "add": {
    "honey_pump": {
      "name": "Honey pump",
      "shape": [
        { "tube": { "radius": "20 cm", "length": "40 cm" }, "material": "iron" },
      ],
      "pins": { "power": "in" },
      "knobs": { "rate": { "min": 0, "max": 5, "start": 1, "unit": "L/s" } },
      "draws": "24 W",
      "does": [                           // runs everywhere at once, needs no code and no network
        { "spring": { "material": "honey", "litres_per_second": "= rate * power / 12" }, "at": "top" },
      ],
    },
  },
}
```

```json
// mods/philipi.frost/tools/ice_brush.json
{
  "add": {
    "ice_brush": {
      "name": "Ice brush", "like": "heat_down", "icon": "snowflake", "color": "#8FD3FF",
      "kelvin_per_second": -400,
      "radius": { "start": "30 cm", "min": "5 cm", "max": "4 m" },
    },
  },
}
```

```json
// mods/philipi.moon/rules/moon.json
{
  "change": {
    "world": { "gravity": "1.62 m/s²", "air_temperature": "-20 °C", "day_length": "10 min" },
    "player": { "jump_height": "3 m" },
  },
}
```

```json
// mods/philipi.moon/light/sky.json
{ "change": { "sky": { "haze": { "times": 0.1 }, "sun_size": "1.2 deg" }, "eye": { "exposure": 0.5 } } }
```

```json
// mods/philipi.honey/sounds/honey.json
{
  "add": {
    "glug": { "noise": "pink", "low_pass": "900 Hz", "attack": "20 ms", "decay": "300 ms", "pitch": [0.8, 1.2] },
  },
}
```

```json
// mods/philipi.honey/ui/honey.json
{
  "add": {
    "honey_panel": {
      "title": "Honey", "opens_from": "quick_menu",
      "rows": [
        { "slider": "setting:stickiness" },
        { "button": "Pour a jar", "sends": "pour_jar" },      // arrives in world.goose
      ],
    },
  },
  "change": {
    "theme": { "accent": "#E8A317" },
    "pie_paint": { "slices": { "append": ["honey_brush"] } },
  },
}
```

```json
// mods/philipi.honey/terrain/valleys.json
{
  "add": {
    "honey_valleys": {
      "name": "Honey valleys", "like": "hills",
      "layers": [
        { "noise": "ridge", "size": "800 m", "height": "220 m" },
        { "noise": "smooth", "size": "60 m", "height": "8 m", "where": "= slope < 0.5" },
      ],
      "covers": [
        { "material": "soil", "depth": "40 cm" },
        { "material": "honey", "below": "-4 m" },
      ],
    },
  },
}
```

```json
// mods/philipi.honey/controls/keys.json
{ "add": { "pour_jar": { "name": "Pour a jar", "key": "J", "sends": "pour_jar" } } }
```

```json
// mods/philipi.honey/text/de.json
{ "change": { "matter.honey.name": "Honig", "parts.honey_pump.name": "Honigpumpe" } }
```

## 4. Settings

Settings live in `mod.json`. The game builds the settings page from them; there is no UI to write.

```json
// mods/philipi.geyser/mod.json
{
  "name": "Geyser",
  "version": "1.2.0",
  "author": "Philipi",
  "about": "A hot spring that erupts every now and then.",
  "api": 1,
  "tags": ["water", "heat", "nature"],
  "settings": {
    "pause":  { "name": "Seconds between eruptions", "slider": [5, 120], "start": 30, "for": "everyone" },
    "height": { "name": "Height", "choice": ["low", "tall", "huge"], "start": "tall", "for": "everyone" },
    "count":  { "name": "Show the counter", "switch": true, "for": "me" },
  },
}
```

Types: `slider`, `switch`, `choice`, `color`, `text`, `key`. **For everyone** means the host's value
counts and is shared; **for me** is personal and can only be used by screen things. Read a setting in
code with `agon::setting("pause")` and in data with a formula: `"= pause / 2"`.

The settings of the game itself (quality, volume, keys, left-handed layout, name) are data too: fields in
`light/`, `sounds/`, `ui/`, `controls/` and `profile/`. A mod can bring other defaults. What a player
chooses lies in their own folder `me/`, which always loads last, so a mod never overrules a player.

## 5. Code: two files, two jobs

| File | Runs | May do | Must not do |
| --- | --- | --- | --- |
| `world.goose` | **once**, on the host, 60 times a second | Read and change the world, players, parts, rules. Everyone sees the result. | Draw or read a screen |
| `screen.goose` | on **every** player's own device | Draw panels and markers, move the camera, play sounds, handle input, send messages to the world | Change the world directly |

This split is all a modder has to know about multiplayer. A mod that keeps to it works with one
player and with eight, on a phone and on a PC.

Code is Goose. There is nothing to import and nothing to register: write a function with a known name
(§12) and the game calls it. **Ask for what you need:** a handler lists the things it wants, in any
order, and the loader passes them in.

```goose
// mods/philipi.geyser/world.goose
struct State { next: f64 = 5.0, eruptions: i32 = 0 }   // the mod's memory: saved with the world
struct Shared { count: i32 = 0 }                       // every screen can read this

let VENT = agon::Pos { x: 12.0, y: 0.5, z: -8.0 };

fn on_tick(s: State&, shared: Shared&, t: agon::Tick) {
    if t.seconds < s.next { return; }
    s.next = t.seconds + agon::setting("pause");
    s.eruptions += 1;
    shared.count = s.eruptions;
    agon::pour(VENT, 0.6, "water", 368.0, agon::dir(0.0, 14.0, 0.0));
    agon::each_player() { p => agon::tell(p.id, "The geyser erupts!"); }
}
```

```goose
// mods/philipi.geyser/screen.goose
fn on_ui(ui: agon::Ui&, shared: const Shared&) {
    if agon::setting("count") > 0.0 { ui.label("Eruptions: ", shared.count); }
}
```

- `State` is saved with the world, survives hot reload and moves along if another player takes over
  as host. It may hold numbers, text, other structs and any number of lists. Fields are stored by
  name, so you can add, remove and reorder fields later without breaking old worlds.
- `Shared` is copied to every screen when it changes. Keep it small.
- `struct Local { … }` in `screen.goose` is that screen's own memory. It is never saved or sent.

More small, complete mods:

```goose
// mods/philipi.thermometer/screen.goose
// Shows the temperature under your finger or mouse.
fn on_ui(ui: agon::Ui&, f: agon::Frame) {
    if !f.pointing { return; }
    let c = agon::look(f.pointer);
    ui.label(agon::round(agon::celsius(c.temperature)), " °C");
}
```

```goose
// mods/philipi.guard/world.goose
// Protects everything within 20 m of the start: nobody can change it.
fn on_action(a: agon::Action&) -> bool {
    let near = a.at.x * a.at.x + a.at.z * a.at.z < 400.0;
    if near && a.doing != agon::Doing.Use {
        agon::tell(a.player, "This place is protected.");
        return false;                       // refuse the action
    }
    return true;
}
```

```goose
// mods/philipi.fireworks/world.goose
// Anything that catches fire throws sparks. A part of this mod pulses with its own power pin.
struct State { sparks: i32 = 0 }

fn on_event(s: State&, e: agon::Event) {
    match e {
        CaughtFire fire => {
            s.sparks += 1;
            agon::pour(agon::above(fire.at, 0.5), 0.1, "ember", 1400.0, agon::dir(0.0, 6.0, 0.0));
            agon::sound("fire_crackle", fire.at);
        },
        _ => {},
    }
}

fn on_part(p: agon::Part, t: agon::Tick) {
    if agon::volts(p, "power") > 6.0 && t.number % 60 == 0 { agon::heat(p.at, 0.3, 200.0); }
}
```

**From a screen to the world.** A button lives on one screen, its effect belongs to everyone, so the
screen sends a message and the world acts on it:

```goose
// mods/philipi.honey/screen.goose
struct Local { open: bool = false }

fn on_ui(ui: agon::Ui&, l: Local&, f: agon::Frame) {
    ui.toggle("Honey panel", l.open);
    if l.open {
        ui.card("Honey") {
            if ui.button("Pour a jar here") { agon::send("pour_jar", 0.0, f.pointer); }
        };
    }
}
```

```goose
// mods/philipi.honey/world.goose
fn on_message(m: agon::Message) {
    if m.name == "pour_jar" { agon::pour(agon::above(m.at, 1.0), 0.15, "honey"); }
}
```

A mod may split its code into more files (`import .helpers;`). A mod that `needs` another mod can
call its functions by the short name: `jars::fill(j, 2.5)`.

**Let others extend your mod.** Add `"opens": ["fish"]` to `mod.json` and declare the struct in
`world.goose`. Other mods can then put files in a `fish/` folder, and a handler gets the whole list
by asking for it:

```goose
// mods/philipi.pond/world.goose
struct Fish { name: u8[..24] = "fish", speed: f32 = 1.5, material: u8[..48] = "water" }

fn on_start(all: const Fish[:]) {
    for f in all { agon::log("fish: ", f.name); }
}
```

## 6. Going into the engine: shaders and patches

Level 3 needs a permission in `mod.json`, and players are told about it before they turn the mod on.

**Shader hooks** (`"permissions": ["shaders"]`). Write one function in a file with a known name. The
game compiles it on the device and calls it at that point. Several mods may use the same hook; they
run in load order.

```glsl
// mods/philipi.night-vision/shaders/finish.glsl
// The last step for every pixel.
vec3 mod_finish(vec3 color, vec2 uv) {
    float light = dot(color, vec3(0.2, 0.7, 0.1));
    return vec3(0.15, 1.0, 0.25) * light * 3.0;
}
```

```glsl
// mods/philipi.sticky/shaders/matter.glsl
// Physics hook: every awake bit of matter, every step, on every device.
// Normal decimals. The game makes sure that all players calculate exactly the same thing.
void mod_matter(inout Cell c, const Place p) {
    if (c.material == MAT_honey) { c.move *= 0.98; }
}
```

| File | Function | Runs | Numbers |
| --- | --- | --- | --- |
| `shaders/matter.glsl` | `mod_matter(inout Cell, Place)` | each awake particle and each bond of a solid under load, each physics step, on every device | decimal with `+ − ×`, `exact_rcp` (1/x) and `exact_rsq` (1/√x); anything else is named as an error |
| `shaders/surface.glsl` | `mod_surface(inout Surface, Place)` | where a ray meets matter: colour, gloss, bumps, glow | decimal |
| `shaders/volume.glsl` | `mod_volume(inout Volume, Place)` | air, smoke, water a ray goes through | decimal |
| `shaders/sky.glsl` | `mod_sky(inout Bands, vec3 dir)` | rays that leave the world | decimal |
| `shaders/finish.glsl` | `mod_finish(vec3, vec2)` | last step for every pixel | decimal |
| `shaders/ui.glsl` | `mod_ui(vec4, vec2)` | every UI pixel | decimal |
| `shaders/passes/*.comp` + `.json` | a whole pass of your own | where `"after"` in the `.json` says | decimal |

**Patches** (`"permissions": ["engine"]`). Everything not covered by data, code or hooks. Put a file
in `patch/` at the same path as the engine file and declare a function with the same name. It
replaces the original; the original stays callable with `base_` in front:

```goose
// mods/philipi.big-brush/patch/src/build/stroke.goose   (example; look up real names in the engine source)
fn brush_radius(tool_radius: f32, pressure: f32) -> f32 {
    return base_brush_radius(tool_radius, pressure) * 1.2;
}
```

The engine's own Goose and GLSL source ships inside every build. The editor opens it read-only under
**Engine source**, with **Copy function into my mod**. Patching works on the phone too; there is no
separate engine build (§24).

## 7. See it live, find mistakes

- **Hot reload.** Save a file and the running game takes it over:

  | Changed | Takes effect |
  | --- | --- |
  | Data, settings, text, sounds, UI | at the next tick or frame |
  | `screen.goose` | at the next frame, `Local` is kept |
  | `world.goose` | at the next tick, `State` and `Shared` are kept |
  | Shader hook | as soon as it has compiled in the background; the old one runs until then |
  | Patch | right away if only functions changed; if a struct changed, the engine restarts from a snapshot of the same moment |

- **Mistakes** are shown in plain words with file and line, on the phone too, and the last working
  version keeps running: `world.goose line 9: "pasue" is not a setting. Did you mean "pause"?`
- **On is not the same as running.** When the code or a shader hook of a mod is on but does not run, its row and its page say so, with the reason: `Its code does not run: …`
  Code counts as running only when the game really calls it.
- **Mod log** (Make → Log): what `agon::log` wrote, errors, and the time each mod costs.
- **Live edit from a PC:** turn on **Edit from computer** in Make, type the shown code into
  `python3 tools/mod.py link CODE`, and files saved on the PC appear in the game on the phone.
- **Editor help:** `mods/sdk/` contains the API as one readable file and a JSON schema per data
  folder (`schemas/rules.json` for `rules/`, `schemas/mod.json` for `mod.json`). An editor that knows JSON
  schemas completes names, shows what a field means, and marks mistakes. In VS Code: setting `json.schemas`,
  `{ "fileMatch": ["**/rules/*.json"], "url": "<path to sdk>/schemas/rules.json" }`, and *JSON with
  Comments* as the language. A folder gets its schema when the part of the game that owns it exists; today
  these are `light`, `profile`, `rules` and `terrain`. Goose's own language server works on mod code.

`tools/mod.py` on a PC: `new`, `check` (all checks the game does, without the game), `pack`, `link`.

## 8. Share it

Mods → your mod → **Share**. The game checks the mod, asks for what is missing (name, version,
author, tags) and makes one file, `philipi.honey-1.0.0.agonmod`, for the normal share sheet. On a PC
the file lands in `Agon/shared`. In a multiplayer game, everyone who joins gets the mods
automatically (`MULTIPLAYER.md` §12).

---

# Part B — Reference

## 9. What to change where

Every area of the game has a data way, a code way and a deep way:

| I want to change | Data | Code | Engine level |
| --- | --- | --- | --- |
| Materials and all their parameters | `matter/` | `set_value` | `shaders/matter.glsl` |
| Physics: how matter moves | `rules/` `world`, material fields | `push`, `start(Effect…)` | `shaders/matter.glsl`, `patch/src/matter`, `patch/shaders/matter` |
| Heat | thermal fields, `rules/` `air_temperature`, `heat_speed` | `heat`, `Effect.Heat` | as physics |
| Electricity | electrical fields, `parts/` | `volts`, `set_volts`, `wire` | `patch/src/logic` |
| Logic parts | `parts/` | `on_part`, `place`, `knob` | `patch/src/logic` |
| Terrain and worlds | `terrain/`, `worlds/`, `builds/` | `build`, `carve`, `put` | `patch/src/world`, `patch/shaders/world` |
| Rendering and light | `light/`, optical fields | `light`, `on_camera` | `shaders/surface`, `volume`, `sky`, `finish`, `passes/`, `patch/shaders/render` |
| Building tools | `tools/` | `on_tool`, `on_action` | `patch/src/build` |
| UI, menus, language | `ui/`, `text/` | `on_ui` | `shaders/ui.glsl`, `patch/src/ui`, `patch/src/app` |
| Controls | `controls/` | `on_input` | `patch/src/build` |
| Rules and game modes | `rules/` | `on_action`, `on_event`, `State` | `patch/src/session` |
| Player movement, camera, avatar | `rules/` `player`, `avatar` | `move_player`, `on_camera` | `patch/src/player` |
| Sounds | `sounds/` | `sound`, `play` | `patch/src/audio` |
| Saves | automatic for `State` | `save_point`, `go_back` | `patch/src/session` |
| Who may do what with others | `rules/` `roles` | `on_action`, `note`, `send` | `patch/src/session`, `patch/src/net` |

**Rule for all eight workstreams:** a number, colour, text or limit that a player could want to
change goes into a data table of `mods/agon.base/`, not into engine code. `scripts/check_moddable.py`
(WS2) runs `reload` of every package on the real files and lists what each one reads. The tests fail
when a file of the base game, an example or a template has a mistake, or when the 52 functions differ
between the places where they stand. A folder that nobody reads yet, a field that no file of the base game
writes, and a number without unit or help are listed as *missing*; with `--strict` they count as wrong too.
**After changing a struct of a data folder:** `python3 scripts/check_moddable.py --write` makes its schema again.

## 10. `mod.json`

All fields are optional while a mod is only on your device. Sharing needs the first four.

| Field | Example | Meaning |
| --- | --- | --- |
| `name` | `"Honey"` | Shown name |
| `version` | `"1.2.0"` | Three numbers: breaking . new . fixes |
| `author` | `"Philipi"` | Shown author |
| `api` | `1` | Mod API number it was written for (§14) |
| `about` | `"Thick golden honey."` | One or two sentences |
| `tags` | `["matter", "food"]` | Search words (§15) |
| `game` | `">=0.4"` | Game versions it works with |
| `needs` | `{ "someone.jars": "^1.2" }` | Must be on, is loaded first; the short name becomes a namespace in code |
| `likes` | `{ "someone.toast": "*" }` | Works with it, not required |
| `clashes` | `["someone.no-liquids"]` | Never on at the same time |
| `after` | `["someone.water-plus"]` | Order hint |
| `permissions` | `["shaders"]` | `shaders`, `engine`; nothing else exists because levels 1 and 2 need none |
| `settings` | see §4 | Settings page |
| `opens` | `["fish"]` | New data folders other mods may fill |
| `license`, `link`, `based_on` | `"CC0-1.0"` | Shown on the mod's page |

Version ranges: `">=1.2"`, `"^1.2"` (1.2 or newer, below 2), `"1.2.x"`, `"*"`.

## 11. Data folders

One struct in the owning engine package defines the fields, defaults and units of a kind. The loader,
the Inspector, the save file, the JSON schema and the reference page are all generated from that one
struct, so they cannot disagree (§21).

| Folder | Items | Main fields | Owner of the kind | Matters to |
| --- | --- | --- | --- | --- |
| `matter/` | materials | everything in `ARCHITECTURE.md` §4.2, `like`, `tags`, `burns_to`, `reacts`; also how it bends and breaks: `toughness`, `fatigue`, `grain`, `fiber_dir` (`ARCHITECTURE.md` §4.8) | WS4 | everyone |
| `parts/` | parts | `shape`, `pins`, `knobs`, `draws`, `does`, `senses` | WS5 | everyone |
| `tools/` | tools | `like`, `radius`, `blend`, effect fields, `icon`, `color` | WS7 | everyone |
| `rules/` | `world`, `player`, `avatar`, `roles`, `limits` | gravity, air, `heat_speed`, day, movement, who may do what, `goes_on` (1: when the owner leaves, the others may play on; it starts at 0), `sea_level`, `breaking`, `loose_falls`, how finely moving matter is calculated (`limits.awake_matter`) | WS8 | everyone |
| `terrain/` | terrain styles | `layers`, `covers`, `caves`, `water_level` | WS3 | everyone |
| `builds/` | saved pieces (`.agonpiece`) | made in the game with **Save as piece** | WS7 | everyone |
| `worlds/` | ready-made worlds (`.agon`) | made in the game | WS8 | everyone |
| `light/` | `sky`, `sun`, `eye`, `look`, `quality` | haze, sun size and colour, exposure, tone, picture size, rays and bounces | WS6 | screen only |
| `sounds/` | sounds. Later: `on_…` tables | voice fields. Later: `file` (`.ogg`, `.wav`) | WS1 | screen only |
| `ui/` | `theme`, `layout`, `pie_…`, panels | colours, sizes, slices, rows | WS7 | screen only |
| `controls/` | actions | `gesture`, `key`, `mouse`, `sends` | WS7 | screen only |
| `text/` | one file per language | key → text | WS7 | screen only |
| `profile/` | `player` | name, colour, language, ask before someone joins | WS1 | screen only |

`world.heat_speed` is 60: heat runs 60 times faster than in nature, so fires and melting happen at playing speed; **cooling is 60 times faster too**, because one factor for all of heat keeps the real balance (with two, no fire would ever go out, or none would start).

**Everyone** kinds are part of the shared world: all players must have the same ones. **Screen only**
kinds change one device and may differ between players.

Used materials are written into the world file with their final values. A world still opens and still
behaves the same if a data mod is missing later; the material just loses its picker entry.

## 12. Handlers

`world.goose` (runs on the host):

| Function | Called |
| --- | --- |
| `on_start()` | when the world opens or the mod is turned on |
| `on_tick(agon::Tick)` | 60 times a second |
| `on_action(agon::Action&) -> bool` | before anything a player does takes effect, for strokes at every point; change it, or return `false` to refuse |
| `on_event(agon::Event)` | something happened: phase change, fire, hit, break, pin switched, player joined or left |
| `on_part(agon::Part)` | each tick for every part this mod added that is near a player |
| `on_message(agon::Message)` | a screen, panel or key of this mod used `send`; `from` is the player |
| `on_stop()` | before the mod is turned off or the world closes |

`screen.goose` (runs on each device):

| Function | Called |
| --- | --- |
| `on_open()` | when the screen starts |
| `on_frame(agon::Frame)` | every drawn frame |
| `on_ui(agon::Ui&)` | every frame, to draw readouts and panels |
| `on_input(agon::Input) -> bool` | before the game handles a gesture or key; return `true` if you used it |
| `on_tool(agon::Stroke)` | while a tool added by this mod is used |
| `on_camera(agon::Camera&)` | after the game placed the camera |
| `on_note(agon::Message)` | world code of this mod used `note` |

Every handler may also ask for `State&`, `Shared&` (read-only on screens), `Local&`, `agon::Tick`
(world), `agon::Frame` (screen) and any opened data list such as `const Fish[:]`.

## 13. The API, version 1 (first draft)

One file, `mods/sdk/agon.goose`, namespace `agon`. This is the start contract for WS2. The
exact text is in `docs/plans/contract-mod-api-v1.md`; it was type-checked with Goose v2026.6 together
with every code example in this document. Below is the short form. Additions are free, changes
follow §14.

**Places.** `Pos` is a place in metres with 64-bit numbers and works anywhere in the endless world.
`Dir` is a direction, a size or a speed in m/s.

```goose
struct Pos { x: f64, y: f64, z: f64 }      struct Dir { x: f32, y: f32, z: f32 }
fn pos(x, y, z) -> Pos                     fn dir(x, y, z) -> Dir
fn above(p: Pos, metres) -> Pos            fn moved(p: Pos, by: Dir) -> Pos
```

**Reading** (world and screen).

```goose
fn material(name) -> Material                       fn value(m: Material, field) -> f64
fn look(at: Pos) -> Cell                            // material, temperature, voltage, fill, pressure, solid, speed
fn surface(at: Pos) -> f32                          // metres to the nearest solid surface, negative inside
fn ray(from: Pos, along: Dir, reach, hit: Hit&) -> bool
fn rule(name) -> f64                                fn setting(name) -> f64
fn each_player() { p => … }                         fn each_part(kind) { p => … }
fn log(…)                                           fn celsius(kelvin) -> f32      fn round(v) -> i32
```

**Changing the world** (world only). Every call becomes a command that all devices carry out.

```goose
fn pour(at, radius, material, kelvin = 293, speed = none)     fn take(at, radius)
fn turn(at, radius, material)                                 fn heat(at, radius, kelvin)     // negative cools
fn charge(at, radius, volts)                                  fn push(at, radius, speed: Dir)
fn set_value(m: Material, field, v)                           fn set_rule(name, v)
fn build(s: Shape, at, material) -> ShapeId                   fn carve(s: Shape, at) -> ShapeId
fn remove(ShapeId | Part | PieceId)                           // Shape: Ball, Block, Tube, Ring
fn start(e: Effect, at) -> EffectId                           fn stop(EffectId)
                                                              // Effect: Heat, Wind, Pull, Spring, Drain
fn put(piece, at, degrees = 0) -> PieceId                     fn pause(on)                     // a saved piece; matter stands still
fn place(kind, at, up = upward) -> Part                       fn wire(a: Part, pin, b: Part, pin)
fn volts(p: Part, pin) -> f32                                 fn set_volts(p: Part, pin, v)
fn knob(p: Part, name) -> f32                                 fn set_knob(p: Part, name, v)
fn tell(player, …)                                            fn note(player, name, value, at, text)
fn move_player(player, to: Pos)                               fn sound(name, at, volume = 1)
fn save_point(name)                                           fn go_back(name)
fn random(lo = 0, hi = 1) -> f64                              let ALL                          // every player
```

`on_action` tells what the player is `doing`: Add, Remove, Smooth, Sharpen, Flatten, Grab, Paint, Pour, Take,
Heat, Charge, Push, Change, Move, Copy, PlacePiece, PlacePart, RemovePart, Wire, TurnKnob, NewMaterial,
EditMaterial, EditRule, Undo, Redo, Pause, Use.

What `build`, `put`, `place` and `start` return can be kept in `State`: it stays valid in saves and when
another player takes over as host. Use `start` for anything that lasts. An effect that runs for a minute is
sent once; calling `heat` 60 times a second is sent 60 times a second (§19 shows each mod's network cost).
There is no largest or smallest size: `agon::carve` with a radius of 2 km digs a valley and costs one command.

**The screen** (screen only).

```goose
ui.card(title) { … }        ui.label(…)          ui.button(text) -> bool
ui.toggle(text, on) -> bool ui.slider(text, value, lo, hi) -> bool
fn line(a, b, color)        fn ring(at, normal, radius, color)      fn text_at(at, text)
fn light(at, color, lumens) fn play(sound, at, volume = 1)          fn send(name, value, at, text)
```

Your panels stand at the left edge, one below the other. The game does this, and it works on a phone and on a PC. The cross of a panel folds it to its title;
tapped again, it opens. While a page like *Mods* or *Settings* is open, panels that would cover it wait until the page is closed: then `ui.card` is false, and what
stands inside its braces does not run. So do not calculate anything important in there.

`look` and `on_event` describe matter as it was four ticks (67 ms) ago, because it is computed on the GPU.
`surface` and `ray` for terrain and shapes are up to date.

## 14. Versions: old mods keep working

- The API has one whole number (`"api": 1`). New functions may be added under the same number at any
  time; nothing that worked is changed or removed under it.
- A change that would break mods makes API 2. The SDK for API 1 stays in the game and is mapped onto
  the new engine, so mods written for 1 still compile and run.
- `tests/mods/corpus/` holds small mods for every published API number, including all examples in
  this document. Every build compiles and runs them. A build that breaks one does not ship.
- Data fields are never renamed silently: an old name stays as an alias.
- **Patches are the exception.** They replace engine functions, and engine functions change. Each
  patch stores a fingerprint of the original it was written against. After a game update the patch
  stays on if the original is unchanged and is switched off with a clear note if not.

## 15. Tags

Three sorts of tags, all searchable the same way:

| Sort | Who sets it | Examples |
| --- | --- | --- |
| **Author tags** | the mod's `tags` | `matter` `physics` `heat` `electricity` `logic` `building` `tools` `terrain` `world` `gamemode` `light` `graphics` `sound` `ui` `controls` `language` `performance` `library` `fun`, or any other word |
| **Automatic tags** | the game, from the content, so they are always true | `has:materials` `has:parts` `has:code` `has:shaders` `has:patches`, `for:everyone` or `for:me`, `needs:someone.jars`, `author:philipi`, `version:1.2.0`, `game:0.6`, `api:1`, `permission:engine`, `size:small` |
| **Your labels** | the player, private | `favourite`, `testing`, folders |

---

# Part C — The mod manager

Opened from the quick menu (`UI_SPEC.md` §11). It follows the UI spec: one sheet, thumb reach, 48 dp
rows, the world stays visible behind it. The same screen on a phone and on a PC.

## 16. Mods: find, switch, order

```
+------------------------------------------------------------+
|   Mods          Packs          Make                      ✕ |
|  [ Search: honey tag:matter                    ]   Sort ▾  |
|  (On 5) (Updates 1) (Conflicts 1) (matter) (tools) (ui) (+)|
| ---------------------------------------------------------- |
|  ▣  Honey          1.0.0  Philipi   matter food      [on ] |
|  ▣  Geyser         1.2.0  Philipi   nature code      [on ] |
|  ▣  Night vision   0.3.0  Ana       graphics shader  [off] |
|       needs game 0.7                                       |
| ---------------------------------------------------------- |
|  Pack: Volcano night ▾                  [ Import ] [ New ] |
+------------------------------------------------------------+
```

- **On and off** with one switch. It takes effect at once if hot reload can do it (§7), otherwise the
  world reloads in a few seconds. Turning a mod on offers to turn on what it `needs`; turning one off
  names the mods that depend on it.
- **Search** as you type in name, author, text and tags. Chips do the same without typing. Filters
  combine: `tag:matter author:philipi is:on has:code size:<1MB cost:>0.5ms`, also `for: needs: game:
  api: version: permission: label: pack:`. A `-` in front means without: `-has:code`. `is:` knows `on`,
  `off`, `update`, `conflict`, `error`, `mine`, `new`, `unused`. A search can be saved as a chip.
- **Sort** by name, last changed, last used, author, size, cost, or **load order**.
- **Load order** view shows the switched-on mods from first to last; drag to move. Later mods win.
  Mods are kept after what they `need`; a move that would break that is refused with the reason.
  **Sort for me** uses `needs`, `after` and content type.
- **Conflicts** are shown as sentences, each with a choice that is remembered in the pack:

  ```
  Water · boiling point
     Hot springs sets 60 °C      Cold world sets 40 °C
     Now: Cold world (it is later)      [Use Hot springs]  [Use Cold world]  [Keep original]
  ```

  Reported: the same field set twice, a changed item that another mod removed, one engine function
  replaced by two mods, the same key for two actions, `clashes`, missing or too old `needs`.
  `times`, `plus`, `append`, handlers and shader hooks from several mods work together and are not
  conflicts.
- **Mod page:** picture, text, settings (§4), what it changes in plain words, permissions, needs,
  versions, cost, files. Actions: **Settings**, **Share**, **Edit** (mine) or **Make my own copy**
  (others; keeps the credit in `based_on`), **Label**, **Delete** (asks if a pack uses it; 7 days in
  the bin).
- **Many at once:** hold a row to select several, then on, off, label, add to pack, share, delete.

**How it looks today.** `ui` can only put things under each other so far. Until it can put them side by side (asked of WS7):

- A mod takes two rows: its switch, and "More about Honey". The three pages stand as buttons at the bottom.
- **Load order:** tap a mod, then *Earlier* or *Later*. **Many at once:** the button *Select several*.
- **Filters** are a page of their own, *Show only*, with a switch for each word and how many mods have it. For "without", type a `-` in
  front of the word in the search.
- There are no pictures yet.

## 17. Packs

A pack is a fixed list of mods with exact versions, their order, their settings and the conflict
choices. One pack is active at a time. **My mods** is the pack you start with.

- **Make** from what is on now, or empty; add with **+**, drag to order.
- **Switch** in two taps. Data and code change in place; the world reloads only if it must.
- **Exact versions:** two packs may use different versions of the same mod; both are kept.
- **Update** shows what would change, per mod, and can be undone. A pack never changes by itself.
- **Share** as one file, `volcano-night-1.1.0.agonpack`, with the mods inside, or as text (list only)
  for someone who has the mods. **Import** by opening the file, from the share sheet, from the file
  picker, or by dropping it on the window on a PC. Before anything is stored, the import page shows
  the mods, their permissions and what you already have.
- **A world remembers its pack.** When mods of it are off now, opening the world asks once: use the world's
  pack or the current one. **In multiplayer** the host's pack is used by everyone and your own comes back
  when you leave.

```json
// volcano-night-1.1.0.agonpack → pack.json
{
  "name": "Volcano night", "version": "1.1.0", "author": "Philipi",
  "about": "Lava, ash and thunder.", "tags": ["lava", "survival"],
  "game": ">=0.6", "api": 1,
  "mods": [                                              // the order is the load order
    { "id": "philipi.geyser", "version": "1.2.0", "hash": "b2:3f9a…", "settings": { "pause": 20 } },
    { "id": "someone.lava-plus", "version": "0.9.1", "hash": "b2:77c0…" },
  ],
  "choices": { "matter/water.boil_start": "philipi.geyser" },
}
```

## 18. Safe with strangers' mods

| Level | What it can reach | What the player sees |
| --- | --- | --- |
| Data | Values in tables | nothing special |
| Code | Only the `agon` API. No files, no network, no other programs, no raw memory. | `code` tag |
| Shaders | The GPU. Can be slow or stop the graphics driver. | "Uses its own graphics code" before turning it on |
| Patches | The whole game process, like the game itself. | "Changes the engine. Only turn this on if you trust the author." plus the list of replaced functions |

- Code mods are compiled by the game from source, in a restricted Goose: no C calls, no `trusted`
  code, no threads, no operating system functions, no imports from outside the mod. Memory errors are
  impossible in the language or stopped with file and line.
- An endless loop is stopped after a fixed number of rounds, runaway memory at a fixed limit. The mod
  is switched off, named, and the game goes on.
- **Safe start:** if the game did not get through the last start, or the graphics driver stopped, the
  next start offers *start without mods*, *turn off the mod changed last* or *try again*.
- Imported files are unpacked with limits on size, number and names of files; nothing can be written
  outside the mod's own folder.

## 19. What mods cost

The manager shows per mod: time per tick and per frame, memory, network bytes per second, and GPU time
for shaders. Mods over budget get a yellow mark with the reason; they are not switched off for being
slow, only for hanging.

| Budget (all mods together, target phone; to be validated) | Value |
| --- | --- |
| `world.goose` handlers | 1.0 ms per tick |
| `screen.goose` handlers | 1.0 ms per frame |
| Mod memory | 64 MB |
| Mod shader hooks | 1.5 ms GPU per frame |
| Network caused by world code | 2 KB/s per player |
| Hard stop for one handler call | 20 million loop rounds |

---

# Part D — How the engine does it (WS2)

## 20. Pieces

| Piece | Content |
| --- | --- |
| `src/data/` | The data layer, used by every package: reads JSON with comments, units, formulas; `like`, `add`, `change`, `remove`; order, conflicts, content hashes; fills typed tables. Imports only `core` and `host`. |
| `src/mods/` | Library of installed mods, packs, the manager and editor screens, hot reload, settings, the engine side of the mod API (`mx_*` exports). |
| `native/mod/` → `agonc` (`libagonc.so`, `agonc.dll`) | A library that the game loads when something has to be compiled. It works inside the game, on a thread of its own; no second program is started: the source check, the Goose compiler (source → C), glslang (GLSL → SPIR-V), the exact pass and the patch builder. A crash or an endless loop in it ends the job, not the game (`native/mod/inside.c`). |
| `native/mod/` → `libagonmod.so` / `agonmod.dll` | A library, loaded only when a code or patch mod is on: TinyCC (C → machine code in memory), a second Goose runtime, the fault guard. |
| `mods/sdk/` | Public files: `agon.goose`, `shaders/agon.glsl`, JSON schemas, templates. |
| `mods/agon.base/` | The base game as a mod. Each folder is filled by the workstream that owns the kind (§11). |
| `mods/examples/` | The example mods of this document, complete and tested. |
| `tools/mod.py` | Command line helper for PC. |

## 21. From folder to running

```
scan folders and packs -> check mod.json -> order (needs, after, player's order)
      |
      |- data -> merge field by field in load order -> typed tables -> matter, parts, tools, …
      |- code -> agonc: scan -> one Goose program for all code mods -> C -> TinyCC in memory -> attach
      |- shaders -> agonc: insert hook calls -> glslang -> exact pass -> SPIR-V -> new pipelines in the background
      `- patches -> agonc: patched engine source -> C -> rebuild only what changed -> attach
```

- **Typed tables from one struct.** A kind is a plain Goose struct with default values. The loader
  walks its fields at compile time (`const for <N, A> in fields<T>`) to read JSON, merge, save, hash
  and send it. A `describe` function next to the struct gives unit, range, scale and help text; from
  it come the Inspector rows, the JSON schema and the reference page. Adding a field to the struct
  makes it moddable everywhere. `scripts/check_moddable.py` compares the structs with `agon.base`.
- **Several readers of one folder.** `light/` has items of different sorts, and each package takes only
  what it needs, with a struct of its own. A field is wrong only when nobody who reads this item knows it.
  `data::item(d, "light", "sky", sky)` is the exact way: then `scale` in `sky` is a mistake, although
  `quality` has such a field. With `data::table` for the whole folder that mistake stays unseen.
- **Goose version trap:** in v2026.6 `const for` over fields has two bindings, `<N, A>`, not three as in
  newer docs, and may make at most 100,000 nodes in the whole program.
- Every step is cached by the hash of its input, so starting with an unchanged pack does no work.
  Machine code is never written to disk; it is made again from the cached C in milliseconds.
- **Two hashes** describe a set: the *world hash* (everything that must be equal for all players) and
  the *screen hash*. §11 says which folders count for which. A patch counts for the world unless it
  only touches `render`, `ui`, `audio` or `app`.

## 22. Code mods inside the running game

- The loader puts one line in front of each mod file, on the same line as the author's first line so
  that line numbers stay right: `import agon; namespace m_philipi_geyser;` plus short names for
  `needs`. It then writes the dispatcher: one exported function per handler, which calls the mods in
  load order and passes what each handler asked for.
- `struct State` becomes a `root struct`, so it can hold several lists, and gets generated save and
  load code by field name and type.
- **Two Goose programs live in one process**, the engine and the mod unit, each with its own runtime.
  Goose allows C to call an exported function only while that program is not running. So the engine
  never calls a mod directly. The C main loop (`native/platform/main.c`, `ARCHITECTURE.md` §5.3)
  alternates: engine phase, mod handlers, engine phase. Inside a handler, the `mx_*` functions the mod
  calls are exports of the engine, which is resting at that moment. They reach the engine's state through
  `mods::Reach` (`ARCHITECTURE.md` §10.9).
- **Guard.** Each loop round counts down (`#define for(...)` in front of the generated C). A list may
  grow to 16 MB, then it hits a guard page. Failed checks, guard hits and deep recursion jump back to
  the main loop, never through engine code. Each handler is its own guarded call. A mod with a fault is
  skipped at once; the unit is rebuilt without it, and the others keep their `State`.
- **Hot reload** = build the new unit beside the old one, save `State`, `goose_exit`, attach the new one,
  `goose_init`, load `State`. Compiling happens in `agonc`, a library inside the game, on a thread with low
  priority and a stack of 64 MB, one job after the other, the same way on phone and PC. It was a program of its own until 2026-12-24: Android's
  translator for arm64 crashes when an app starts a second program. Now its text goes to the game instead of a pipe; a fault or a failed check in it comes
  back to the start of the job; a job that takes longer than two minutes is stopped, but never while `malloc` is at work (`native/mod/inside.c`, `tests/mods/inside_test.py`).

## 23. Shaders on the device

Engine shaders are prebuilt and embedded. Only when a hook is active are the shaders with this hook compiled again on the device,
with **glslang** 16.7.0, the same front end that `glslc` uses for the engine. The job `shader` of `agonc` does it, behind the guard of §22,
so a mistake in a mod or in the compiler cannot hurt the game (`native/mod/shaders.cpp`). The text of all engine shaders lies inside it.

1. An engine shader with a hook includes `mod/<hook>.glsl` and calls the function, for example `hook_sky(b, way)`. In the engine this
   file is empty, so a hook costs nothing without mods.
2. With mods, `agonc` puts their functions in the place of that file and calls them in load order. Every name a mod declares gets a
   number in front, so two mods can use the same names. Field names stay.
3. All loops of a mod together end after 1,000 rounds in one call of its function: a graphics chip that never answers would end the game.
   Reading and writing outside of a buffer does nothing bad (`robustBufferAccess`).
4. `matter.glsl` hooks change the simulation, so they go through the exact pass (`ARCHITECTURE.md` §11): it makes every `+ − ×` give the
   same bits on all devices and names the line of anything it cannot promise.
5. A mod with a mistake is left out, with its file, its line and a plain sentence. All others are built without it. Its hook is out of the
   picture until it is repaired; an older version of it does not stay, as it does with code.
6. The result lies in `cache/shaders/`, so the next start does not compile. The driver makes the new pipelines in the background. The
   picture goes on as it was until all of them are ready, then they change between two pictures (`src/mods/hooks.goose`).

A hook cannot use `layout`, `buffer`, `uniform`, `shared`, `barrier`, `imageStore`, `atomic…`, `#include` or `#extension`, and nothing that
begins with `hook_`. It may use the engine's own functions of that shader, but those can change with every version of the game.

**What is there and what is not (2026-12-24).** All six hooks compile, alone and with several mods. The renderer calls `sky` when
`docs/status/ws2-for-ws6.patch` is in it; on a PC its five shaders are built again in about half a second. **No shader of the landed engine calls a hook
yet.** Still missing: the calls for `surface`, `volume` and `finish` (WS6), `matter` (WS4) and `ui` (WS7); the numbers `MAT_…`, which `agonc`
takes from its job but the game does not write yet; passes of your own (`shaders/passes/`); and new pipelines for shaders that are not compute shaders,
which `finish` needs for its place in the picture (`uv`).

## 24. Engine patches at almost full speed

TinyCC makes code quickly, but the code is 3–8 times slower than the shipped, optimised engine. So a
patched engine is not rebuilt whole:

1. At build time every engine function gets a fingerprint of its generated C (with all types it uses)
   and is listed with its address in the shipped library.
2. On the device, the Goose compiler produces the C for the patched engine source.
3. Functions with an unchanged fingerprint are linked to the shipped, optimised code. Only the
   patched functions, and those that lead to them, are compiled by TinyCC.
4. All of it works on the same live engine state, so attaching a patch needs no restart, unless a
   struct changed. Then the session is saved to a snapshot, the engine starts with the new layout and
   the snapshot is loaded.

Shader patches run at full speed because the GPU driver optimises them. That covers matter, solids, pages
and light, so patches of the heavy parts cost nothing extra.

## 25. Files on the device

```
<Agon data>/
  me/                            your settings, as data files; always loaded last
  mods/<author.name>/            your own, editable mods (visible in the phone's Files app, on PC a normal folder).
                                 A folder you put here while the game runs is in the list at once
  store/<hash>.agonmod           imported and downloaded mods, never changed, shared between packs
  packs/<name>.json              packs
  mods.json                      labels, saved filters, and hosts whose mods you always trust
  cache/                         merged tables, generated C, SPIR-V; can be deleted at any time
```

A `.agonmod` is a zip of the folder, a `.agonpack` a zip of `pack.json`, a picture and `.agonmod`
files. Hashes are BLAKE2b over the sorted file list and contents.

## 26. Tested, and still open

By `tests/mods/unit_test.py`, as Linux code, as arm64 Android code in an emulated processor and as Windows code in Wine:

| Question | Result |
| --- | --- |
| Can Goose mod code be compiled in memory and call the running engine? | Yes. 20 mods on the build machine: Goose to C 0.19 s, C to machine code 19 ms, one frame 0.045 ms. |
| Do the code examples in §5 work? | Yes, and all 52 functions arrive with exact values. |
| Mistakes in a mod | Stopped with a message, the other mods go on: out of bounds, division by zero, `assert`, `abort`, endless loops, runaway memory, and functions that call each other without end (Windows code: after 5 to 15 ms, about 157,000 calls, 16 MB of stack). |
| Hot reload to a different build | Works; engine state untouched. `State` saved by field name survives added, removed and reordered fields. |

During planning (Linux x86-64):

| Question | Result |
| --- | --- |
| How long does Goose take? | 2,000 lines 0.02 s, 10,000 lines 0.14 s, 40,000 lines 0.53 s and 131 MB (synthetic code, `-O0`). So a full engine rebuild for patches is realistic. |
| Patch one engine function, keep the rest optimised, same live state | Works in a small example: the function and its three callers were rebuilt, the rest reused. |
| Speed of TinyCC code | 3 times slower in a simple number loop, 8 times in a heavy solver, compared with `gcc -O3`. |
| Does Android allow code made in memory? | For normal apps, yes (`execmem`, meant for JIT compilers). |

Still open:

1. In-memory code, the fault guard and `agonc` on a real phone and a real Windows PC.
2. Size of glslang in the app and compile time of the engine's largest shader on a phone.
3. The patch method with the real engine, including structs and enums.
