# WS2 — The data layer, and compiling mods on the device

Owner: WS2 (Modsmith). Design: `docs/MODDING.md` (binding), `docs/ARCHITECTURE.md` §10.8, §13. This file says how it is
built and how it is checked. The manager, packs and the bridge of the 52 functions have their own plan:
`ws2-manager-packs-and-bridge.md`.

A first version of this plan was written before the design documents were in reach. Where the two differed, the documents
won. What changed is listed in §5.

## 1. Two facts that shape everything

Both were measured with the pinned Goose v2026.6, on Linux x86-64, as arm64 Android code in an emulated processor and as Windows
code in Wine (`tests/mods/unit_test.py`, also with `android` and `windows`).

1. **`sin`, `cos`, `tan`, `atan2`, `cbrt` and `tanh` differ between the systems, on Windows also `exp` and `pow`.** `+ - * /`, `sqrt`,
   `floor` and `log` were equal everywhere. So everything that every device calculates by itself (formulas in data, later patches)
   uses `core::exact_sin` and its sisters. World code runs only on the host; there the difference is harmless.
2. **A mod cannot call Goose code of the game directly.** Goose refuses it: *"called by C that Goose code called, before it
   returned"*. So the API crosses through C while the engine is at rest: the main loop calls engine, mods, engine in turn, and
   the `mx_*` functions are exports of the engine that the mod's C calls.

## 2. The data layer: `src/data/`

One generic layer for every kind. A package gives a plain struct with defaults, and everything else comes from it.

| File | Content |
| --- | --- |
| `data.goose` | The contract of §10.8: sources, `open`, `table`, `choose`, hashes, versions |
| `parse.goose` | Reader for JSON with `//` comments and trailing commas; every value knows its line. Flat list of nodes, no recursion, depth limit 32 |
| `units.goose` | `number("60 °C", Unit.Kelvin)`. Reads any product of units (`W/(m·K)`, `kJ/kg`, `m/s²`) into a factor and a dimension, and compares the dimension with the unit of the field |
| `formula.goose` | `"= rate * power / 12"` → a short program of at most 96 bytes, calculated exactly |
| `fields.goose` | The only loop over the fields of a struct: describes its type as bytes, turns a value into bytes and back. Imports nothing of Agon, so the mod unit uses the same file for `State` |
| `memory.goose` | The type description as a map of the memory: number of a value, `get`, `set`, `write`, `read`, the `State` of a mod between two versions |
| `fill.goose` | JSON → value: `times`, `plus`, `at_least`, `at_most`, `append`, `without`, names of items, formulas, "Did you mean" |
| `merge.goose` | Reads the files: which mod adds, changes, removes what; names, tags, conflicts, choices, hashes |
| `table.goose` | The rows of one kind in load order: add, change, formulas |
| `text.goose` | Value → JSON (for `choose`, packs, *Save as mod*), JSON schema |

**Why bytes and a map.** Goose allows 100,000 generated nodes for `const for` in one program. A first version walked the fields in every
function and used that up with a dozen small structs. Now one loop describes the type, about 7 nodes per field, and all the logic is
ordinary code that exists once instead of once per kind. It works on the bytes of the value, whose layout Goose fixes (its spec,
appendix C); `from_bytes` checks them before they become a typed value again, so a mistake here cannot make an impossible value.

### 2.1 Rules

- **Order.** Sources in load order; the base game first, `me/` last. In one source: all `add` (with `like`), then `change`, then `remove`.
- **Names.** Items of the base game are short (`water`), items of a mod are `<mod>:<item>`, at most 48 bytes. A short name means
  my own item, else the base game's.
- **Names inside values.** `"material": "honey"` in a mod that adds `honey` becomes `philipi.honey:honey`, because packages only
  know full names. It happens to texts that are exactly the short name of an own item, except in fields made for reading
  (`name`, `title`, `text`, `help`, `about`, `icon`, `file`, `key`). A package can be exact about it with
  `refers(row, field) -> kind` next to `describe`; then a wrong name is also reported.
- **Messages.** A field `sends` (buttons in `ui/`, keys in `controls/`) always becomes `<mod>:<name>`: a message to the world code of
  the mod that wrote it. In the base game it stays as it is and means an action of the game.
- **References by number.** A text in a whole-number field (`"recipe": "smoke"` in `burns_to`) is the row of that item in the
  same table. Rows are known before any value is filled in, so items may refer to each other in any order.
- **Lists.** A new list, `append`, `without`. An object for a list makes one element per entry, with `name` = the key
  (`pins`, `knobs`). An item that is only a text or number fills the first field after `name`.
- **Enums.** A text names a case (`"blend": "smooth"`). `{ "tube": { "radius": "20 cm" } }` is a case with values; it may also stand
  directly among the fields of a struct that has one field of that enum.
- **Files as items.** Every file in `builds/` and `worlds/` that is not JSON is an item with its name, and `file` = its path. A field
  `file` counts from the folder of the data file and becomes a whole path (`mods/philipi.honey/sounds/jar.ogg`).
- **Formulas** are calculated when the turn of their mod is over, top to bottom. They see the settings of their mod and the other
  fields of the item. In a text field the owner calculates later (parts); there only the settings are filled in.
- **Limits.** `describe` gives them; a value outside is moved to the edge and reported.
- **Several readers.** Each struct that asks for a kind is remembered (`readers`). An unknown field is only a problem when no reader of this
  item knows it, two readers do not wipe out each other's problems, and the same mistake is told once.
- **Never fatal.** A wrong file, field, unit or name is a `Problem` with source, file, line and one sentence; everything else counts.

### 2.2 Additions to the contract

Nothing in the block of §10.8 changes. These functions come in addition:

| Function | For |
| --- | --- |
| `table<T>(d, kind, only, out)` | Kinds with several structs. `only`: `"on_*"`, or everything except `"-on_* -theme"`. `"text/de"` reads one file name of a kind |
| `item<T>(d, kind, name, v) -> bool` | One item with its own struct: `rules` `world`, `light` `sky`, `ui` `theme` |
| `source(d, i)`, `owner(d, name)` | Name and version of a mod for "changed by" |
| `setting(d, source, name) -> f64, bool` | A setting of a mod |
| `from_json<T>`, `to_json<T>` | One struct from and to JSON: `mod.json`, packs |
| `put_schema_fields(map, out)` | The fields of a kind for its JSON schema; `scripts/check_moddable.py` makes the file |
| `refers(row, field) -> kind` | Written by the owner of a kind next to `describe`: the kind whose items a text names |

The number that `field_of` gives is the place of the value in memory. It is the same on every device with the same version of the game, and
must not be written into files. `field_of<T>`, `get` and `set` build the map each time (some microseconds); who asks often keeps a
`data::Map` (`learn<T>(map)`) and calls `place_of`, `value_at` and `put_value_at`.

`describe` is found through the struct itself: `value.describe("reacts.above")` looks in the package of the struct first. A
package that describes one of its kinds describes all of them. Without `describe` a field has no unit and no limits.

### 2.3 How it is checked

`tests/data/*_test.goose`, headless, compiled with every check of the debug mode:

- JSON: good and damaged files, every prefix of a file, 20,000 random changes of bytes. Never a stop, always a line.
- Units and formulas: a table of texts with their values; wrong units; formulas against values calculated by hand.
- Merging: the examples of `MODDING.md` as printed, against a small base; load order, `like` chains, circles, tags, conflicts, choices.
- `write` and `read`: added, removed and reordered fields, changed number types, damaged bytes. Never a stop.
- The real material struct of `src/matter` (468 bytes) as soon as it exists; until then the stand-in with the same text.
- Time: 200 materials and 20 mods.

## 3. Compiling on the device: `native/mod/`

```
mods/<id>/*.goose ─► agonc (own thread) ──────────────────────► cache/code/<key>/unit.c
                       source check, one program, Goose → C
unit.c ─► libagonmod (in the game) ─► TinyCC in memory ─► handlers behind the guard ─► mx_* of the engine
```

| Piece | Content |
| --- | --- |
| `agonc.goose` | Root program of `agonc <job> <folder>`. Reads the job, runs the loader, calls the compiler, leaves out mods with mistakes |
| `loader.goose` | Goose text of all mods → one program. Source check, the line in front of each file, dispatcher, `State`, `Shared`, `Local` |
| `explain.goose` | What Goose says about a mod → one plain sentence with file and line |
| `compiler.cpp` | The steps of the pinned Goose compiler as one function that reads its files from memory. Nothing in the compiler is changed |
| `unit.c`, `unit.h` | `libagonmod`: TinyCC, the second Goose runtime, the guard, loop counting |
| `mod.c`, `mod.h` | In the game: opens `libagonmod` when a code mod is on and lets engine and mods take turns |
| `api.inc` | The 52 names a mod may call |
| `build.py` | Makes `agonc` and `libagonmod` for `linux`, `windows`, `android`, `emulator`; `source <file.zip>` packs the source of the library (LGPL) |

**The job.** `<folder>/job.txt` has one line per fact: `mod philipi.honey` (the first is number 0, its files lie in `<folder>/0/`),
`file world.goose`, `setting pause`, `opens fish`, `needs jars someone.jars`. `agonc` answers on stdout with lines
`error|note <tab> mod number <tab> file <tab> line <tab> sentence` and ends with 0 (`unit.c` is there, perhaps without some mods),
1 (nothing could be made), 2 (wrong call) or 3 (`patch`: not built yet).

**The exchange.** `mod.c` asks the engine what comes next and carries bytes between the two programs. The engine side is eleven exports of
`src/mods/bridge.goose`: `mods_next`, `mods_answer`, `mods_turn`, `mods_fault`, `mods_kept`, `mods_restored`, `mods_rows`, `mods_unit`,
`mods_built`, `mods_attached` and the 52 `mx_*`. `tests/mods/unit/engine.goose` is a small working example of that side.

### 3.1 The loader

- **Source check** on tokens, not on text. Refused: `extern`, `export`, `trusted`, threads, `main`, namespaces of others, `mx_*`, and imports
  other than own files and the plain modules of the standard library (`std`, `math`, `vec`, `mat`, `quat`, `dictionary`, `slot_pool`,
  `slice_pool`, `regex`, `base64`, `csv`). In `screen.goose` the functions that change the world are named with a hint: use `send`.
- **Second wall.** `libagonmod` only links functions from a list of its own. Reading files, starting programs or opening the network is
  not on it, so a call that slipped past the check does not link.
- One line in front of the first line of the author, so line numbers stay right.
- Each handler of each mod becomes one exported function that fetches what the handler asks for. Handlers may name their
  parameters in any order; the type decides.
- `State`, `Shared` and `Local` become `root struct`s with generated save and load through `fields.goose`.

### 3.2 The guard

- **Loops.** All loops in the C that Goose writes are `for (…)`. `#define for(...)` in front of the mod part counts every round; 20 million
  per handler call, then it stops.
- **Memory.** Every list has its own stack with a guard page behind it, 16 MB each.
- **Failed checks, memory, recursion** jump back to `mod.c`, never through engine code: handlers only call `mx_*`, and those return.
- **Windows** has no signals and its own `longjmp` cannot pass code from TinyCC, so `unit.c` has a small jump of its own there. For recursion
  without end 64 KB at the end of the stack stay free for the way out, and the page before them is watched again after each time.
- After a fault the unit's own lists are put back to where they were, the other mods' `State` is saved, the unit is built again
  without the broken mod, and the `State` is loaded.

### 3.3 How it is checked

- `tests/mods/unit_test.py`: builds `agonc` and `libagonmod` the way the game gets them, compiles the six example mods through the child
  process, loads and runs them against a stand-in for the engine; all 52 functions with exact values; ten bad mods (index, recursion, memory,
  endless loop, …) between good ones; hot reload with a changed `State`; 26 sources that are refused or explained.
- `unit_test.py android`: all of it, `agonc` too, as arm64 Android code in an emulated processor. `unit_test.py windows`: all of it as
  Windows code in Wine. Both also compare the numbers of mods and the C text with the PC.
- Not possible here: a real phone and a real Windows PC.

## 4. Order of work

1. Data layer with its tests.
2. `agonc`, loader, `libagonmod`, SDK, the six examples against an engine double.
3. Library, packs, manager, bridge (second plan).
4. The whole game with everything in it, checker, status file, guide.

Later, as `WORKSTREAMS.md` §5 says: shader hooks (step 6, needs the shaders of WS4, WS6 and WS7), patches (step 7), the editor (step 8).
`agonc patch` answers with one clear sentence until then. `agonc shader` works since 2026-12-24 (`MODDING.md` §23).

## 5. What the documents changed in the first plan

| First plan | Now |
| --- | --- |
| The compiler runs inside the game | So it is since 2026-12-24, with a guard (`native/mod/inside.c`). In between it was a program of its own, which Android's translator for arm64 could not start |
| One program per mod | One program for all code mods, one guarded call per handler and mod (17 ms instead of 72 ms for 20 mods) |
| A time limit with a timer signal | Loop rounds are counted; no signals, the same on Windows |
| Mods declare the engine functions they use | They import nothing; the loader puts `agon` in front |
| Own names for files and folders | Those of `MODDING.md` §2, §20 and §25 |
