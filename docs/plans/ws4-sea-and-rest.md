# WS4 plan: the sea, and matter that rests at no cost

Owner: WS4 (Alchemist). Written before the code, 2026-12-23. It fills two gaps of `ws4-exact-solver-and-levels.md` §0: the sea below
the sea line (§7 there) and rest (§6 there). The design is `docs/ARCHITECTURE.md` §4.4 ("Going to rest") and §4.7 ("Oceans").

## 1. The sea

**The sea is a formula, not matter.** Everything below the rule `world.sea_level` that is not ground is water at rest. It has no
particles, costs nothing and has no end. With `world.sea_waves` it carries a swell: height, motion and pressure of the water at any
place and time are a formula too (Airy's waves, whole range from shallow to deep), so a far sea can be drawn without being calculated.

**Where something happens it becomes matter: a window.** A window is a box of cells of one level. When it opens, its cells below
the surface are filled with water at rest in one tick. Inside, the one matter system does everything: waves break, water splashes at
cliffs, runs up a beach and back. At its open sides the window touches the endless sea:

| At an open side | How |
| --- | --- |
| Pressure | two layers of cells outside press and move like the sea (its formula), as eight still particles per cell. They exist only on the grid |
| Water that flows out | the sea takes it: the particle is gone, its mass is written to the sea's account |
| Water that is missing | the outermost layer of cells inside is filled up to what the formula says, from the same account |
| Waves that run out | six cells inside the open side lead the motion gently over into that of the sea, so nothing is thrown back |
| Too much or too little inside | before the steps of a tick those six cells are measured, side by side: how much water is there, how much belongs there. The share that is too much runs out as fast as a long wave carries it, `sqrt(weight x depth)`; what is missing comes in the same way (`sea_runs`) |

**It can never drain, and no unit is lost.** The account counts what the sea gave and what it took, exact to 1/65536 particle, per
level, in 64 bits. At every moment: water in windows and on land = given - taken - turned into air. A window that is closed gives all its
water back.

**Exact:** births and decisions come from whole-number sums per cell, never from slots. Windows open and close by command, so on
every device in the same tick.

Interface, in `src/matter/sea.goose`:

```goose
fn sea_window(m: Matter&, level: i32, lo: i64[3], size: i32[3], sides: u32) -> i32;   // [session] opens it. sides: 1 -x, 2 +x, 4 -z, 8 +z, 16 below
fn sea_close(m: Matter&, window: i32);                                                // [session] the sea takes its water back
fn sea_account(m: Matter&, level: i32) -> i64, i64;                                   // given, taken; waits, for tests
```

Rules (`rules/` `world`): `sea_level` (m), `sea_waves` (height from trough to crest, m), `sea_wave_length` (m), `sea_wave_direction`
(degrees from +x to +z), `sea_temperature` (K). Shaders: `sea.glsl` (the formula, for WS6's picture too), `sea.comp`.

**Checked by** `tests/matter/sea_test.goose`, a bay 40 m long with a beach and a cliff, cells of 50 cm: 1. still: the level stays,
nothing moves; 2. swell of 1 m: waves arrive, break, splash above the cliff, run up the beach and back; 3. swell off: the level goes back to where
it was; 4. (`tests/matter/hole_test.goose`)
a ditch is dug into the cliff: it fills to the sea's level and stops, the sea does not sink.
In every look the account must be right to the unit.

**Learned while building it.** Still water was stirred for ever, for five reasons, each found in a run: 1. mirror images reflected the pull of
gravity too; 2. in a corner two walls are equally far, and one slanted wall was found instead of two: the search now starts beside the middle;
3. eighths of a cell that the ground cuts were left out or filled whole: now by their share; 4. the correction for free surfaces also
worked deep inside and made uneven places look too full: now only up to full; 5. behind a blunt corner a wedge stayed empty and sucked
water in (a current of 1 m/s up every slope): now both walls are listed, and an image counts for the wall that it lies deepest behind. A little
friction at the bed (`CLINGS`, the same per second on every level) lets the rest die down. No plane goes through an edge that stands out any more.

**Learned from storm and ditch**, each again in a run:

| Seen | Cause | Now |
| --- | --- | --- |
| Waves stopped 1.4 m before the shore | a plane through the cliff's corner closed the channel beside it | a plane is a wall only with ground behind its foot, and not where the ground falls away to both sides of it (`faces`) |
| The ditch stopped half full, an empty strip in the water | the ditch began exactly at the old face of the cliff. Taking away up to a face leaves a sheet without thickness, and the distance to it is still 0 | the ground is looked for a little behind the plane, not on it |
| 5 % too much water after a storm, up to eight times too dense at the ground | a drop pressed exactly onto a mirror never leaves it | the middle of a drop stays 0.1 cell away (`GAP`) |
| | water fuller than 4 was taken for held matter, and froze | what is held has a mark of its own on the grid |
| | what a wall stopped still counted the growth away from the wall, forgot that it was pressed together and never pushed back | that growth is taken out |
| | the open side aimed at the sea's own motion, 0 when calm, and held back what wanted out | `sea_runs` |
| Cold water boiled where a wave hit a wall | the sum of heat per node ran over above five times the density | units with room for 14 times (3000 K) and 40 times (room temperature) |

WS3's exact distance has to keep the second row in mind: blocks lie face to face everywhere, so sheets without thickness and seams inside
the ground will be common. Tried and not taken: `FOLLOW` above 0.05 (a pond then stands up to 4 cm too high), open sides that answer two or three times as
hard (the ditch hardly gains, waves lose a metre on the beach), one image less behind outer edges (no effect), images only up to 1.5 or 1.75 cells.

## 2. Rest

See the section added when it is built.
