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

**What does not move costs nothing.** Each particle counts how long nothing has moved around it. After about a second its count is full.
Then it is in one of two states:

| State | When | What it costs |
| --- | --- | --- |
| held | something awake is in the same brick (8 x 8 x 8 cells) or in one beside it | it stays exactly where it is, but still presses on others: it enters the grid, nothing more |
| asleep | nothing awake is that near | **nothing**: it lies behind the list of particles, and no pass of a tick touches it |

When nothing at all is awake and nobody changed anything, the processor skips the whole tick.

**What wakes it.** Something near it moves; something near it changes its warmth by more than 0.01 K in a tick, or cracks; new matter appears beside it;
somebody digs or builds there (`stir`, a box); a rule changes (everything wakes); a window of the sea opens or closes; or somebody comes so near or goes so
far away that its cells should have another size.

**What counts as moving** (`shaders/matter/rest.glsl`): one particle alone faster than 1.5 cells per second, or all particles of a brick together
faster than 0.12 cells per second in one direction. There are two limits because water at rest still trembles a little, every drop another way, while honey creeps: slower, but
all of it the same way. What has been calm for a quarter of a second settles: friction takes away what still trembles.

**Exact, and why.** The count lies in the particle (5 bits of `wear`; the age has 10 bits now). What a particle does depends only on the counts around it, never on where
it is stored. So it does not matter if somebody stays in the list longer than needed. But whoever is needed must be back **before** the steps of a tick
begin, or the water beside it would fall into a hole. The order in a tick:

1. what sleeps where something was changed comes back (only when something was changed)
2. every particle in the list marks its brick: here is somebody, awake or not, moving or not
3. each brick with somebody awake calls back what sleeps in it and around it, also across sizes of cells
4. the steps; who is held only enters the grid
5. in every eighth tick whole bricks fall asleep, if nothing around them is awake

The hash of all sleepers is kept as a sum, so the hash of everything is right in every tick and still costs nothing for them. What sleeps still counts for the size of the cells
(`budget_follow`): otherwise everything would become fine again as soon as it rests, wake up, become coarse, and so on for ever.

**Checked by** `rest_test.goose` (work and time before and after; one story three times: as it is, in another order, and with nobody ever leaving the list; the same hash every ten
ticks) and `wake_test.goose` (an eye that moves across two sizes of cells; a wave into a sleeping bay, as fast and as high as into one that never sleeps).

**Learned.** 1. The two tables of bricks took turns by even and odd ticks. When whole ticks are skipped, that goes wrong, and only on waking up. The solver now counts the
ticks it really calculated (`run_`). 2. The last tick before all sleep must still be calculated: it takes the last tremble out.

**Known limits**

- What creeps more slowly than 0.12 cells per second stops: 0.8 cm/s with cells of 6 cm, 6 cm/s with cells of 50 cm. Thick honey freezes early
- Solved since: water that a storm has stirred comes to rest on a slope too (section 3)
- A heap of sand in the open creeps apart for more than twelve seconds (up to 6 cm/s) and gets too flat. In a tray it sleeps after a second and a half. The fault is in the law for
  loose grains, not in rest
- When a player joins, all devices have to put their sleepers back into the list in the same tick, before the state is sent

## 3. Deep water: what was tried so that its drops lie evenly and the bay rests

**Solved on 2026-12-24: the bay rests after a storm and keeps its level.** What did it stands at the end of this section. First what did not (2026-12-23), each line from a run of 1,860 ticks of the bay (calm, storm from tick 60 to 600, calm):

| Tried | drops of the lowest layer in its lowest quarter (even: 0.25 to 0.5) | current up the slope 12 to 21 s after the storm | asleep then | run-up | surface |
| --- | --- | --- | --- | --- | --- |
| nothing | 0.98 | 300 to 350 mm/s | 2 % | 29.8 m | -2 to -5 cm |
| each cell tells its drops where they crowd, and they drift apart | 0.62 | 200 mm/s | 0 | 29.3 m | -5 to -6 cm |
| the same, and the volume beside the ground is corrected 15 times faster | 0.5 | 0 | **all 19,591** | **27.6 m: the waves die** | -7 cm |
| the same, only while no swell runs in | 0.57 | 45 to 97 mm/s | 0 to 8,200 | 29.7 m | -5 to -8 cm |
| drops drift apart, and slow water loses its speed within a second while no swell runs in | 0.59 | 12 to 16 mm/s | **8,072 of about 19,600, 16 s after the storm** | 29.4 m | **-10 cm** |

- Every way that lets the bay rest leaves the water 5 to 10 cm too low. A level must keep its water, so none of them went in
- **The crowded drops are not the cause, they are a result.** A calm bay that is forbidden to rest builds the same current by itself: 36 mm/s after 1 s, 218 after 4 s, 307 after 8 s. Only then do
  the drops crowd (0.50, 0.58, 0.81). So something pushes water up the sloping ground that should not. It also tilts the surface: low in the deep part, high at the shore
- It is not the rule in `wall_stop` that a stopped drop did not grow: without that rule it is worse (-11 cm), and applied in both directions it changes nothing
- It is not the density of the copies below the ground either. Water is denser at depth, and the copies are only as dense as the drops they mirror. Correcting that (0.7 %) changes nothing: 298 instead
  of 305 mm/s after 8 s

**The cause, measured on 2026-12-24** (a small box with a flat bed that turns into a slope, test `slope`; a copy of it in C that notes every push). Three faults:

1. **Nodes in the ground.** Where drops leave a gap at the bed, the node of the grid below them moves away from the wall, by 0.7 to 1.0 of the weight in each step. In front of the wall the mirror image of that
   node should pull the drops in again, but there the grid has no node. So the drops above are pushed off, the pressure at the bed is 8 to 17 % too high, and the water is driven up every slope. Sum of all pushes
   along the slope on the lowest half cell, in thousandths of the weight: pressure +245, shear +69, mixing -92, weight -188: **+34 are left over**. In the second layer +22, in the third to eighth about +1
2. **The search for walls.** At the kink no cell knew both the flat bed and the slope. In narrow channels some cells never found the slope
3. **Fullness was capped at 1.** So the uppermost cell and a half of water never pushes back, and calm water sinks together. That is why every earlier try lost 5 to 10 cm

Mean speed up the slope in the small box after 2, 4, 8 s: with nothing mended 47, 14, 52 mm/s and rising; slope alone with the new search 16, 88, 313; with all three mended **8, 13, 14**.

The bay with these mends. The storm is the same everywhere. "Current" is the mean speed of all water, not the current up the slope as in the table above:

| Tried | current after the storm | who rests then | run-up | level (particles; before the storm 19,958) |
| --- | --- | --- | --- | --- |
| old search for walls, nodes in the ground, a little more than full allowed | 30 to 40 mm/s, 12 to 21 s after | up to 4,025 of 19,722 for a moment, then 304 | **30.7 m** | +4.3 cm (19,955): **it keeps its level** |
| the same with the new search | 10 mm/s after 12 s, **then 0** | about 10,480 of 19,680; the other half still trembles too much | **40.0 m, up to the end of the beach** | +1.4 to +2.1 cm (19,993): **it keeps its level** |

- Neither went into the code: the first does not rest, the second let thin water run up the whole beach

**What went in (2026-12-24, second turn).** Seven parts, all needed:

1. **The search for walls** (`bricks.comp`) looks from 13 places in and around a cell instead of stepping from wall to wall. And it had one more fault: where the beach and the cliff touch, the distance is 0 inside the rock. That seam
   was taken for a surface, and drops climbed inside the beach. **That made most of the run-up to 40 m** (with it mended and a friction of 0.04: 30.5 m). Test `drop` watches it: a few drops on a slope, at a wall and between two; none may ever climb
2. **Nodes in the ground** (`step.comp` PASS 2): slow liquid there hardly moves to the wall or away from it
3. **A little more than full** is allowed (`FULLER`): the uppermost cell and a half is pressed together by its own weight
4. **Friction uphill** (`ROUGH`): what runs up a slope loses 0.08 of its speed on a way as long as it is deep
5. **Slow water calms down** (`STILLS`): below 0.4 cells per second it loses twice its speed per second. It ends the last slow current
6. **A drop that the sea lets in wakes nobody** while the sea only trickles in (`sea.comp`); the sea fills a cell again when 0.625 of a drop is missing, no longer 0.75
7. **The windows of the sea stay awake while there is a swell** (`solver.goose`): it grows by 1 % per tick, too slowly for sleeping water to notice

| Tried, all with parts 1 to 3 | run-up | particles after the storm (before: 19,958), surface | who rests | other |
| --- | --- | --- | --- | --- |
| friction 0.04, no part 5 | 30.5 m | 19,933, +1.4 cm | 8,196 stay awake | |
| friction 0.08, no part 5 | 30.0 m | 20,010, +1.8 cm | all, later | |
| part 5 at half strength | 29.8 m | 20,014, +2.5 cm | 15,248 stay awake | |
| part 5 for up and down only | 28.2 m | 19,796, -3.1 cm | all | the waves die |
| friction 0.08 in all directions | 29.6 m | 19,920, -0.3 cm | nearly all | **a breaking dam needs 1.85 and 4.2 fall times instead of 1.2 and 2.4: every splash would crawl** |
| 0.08 on slopes, 0.005 on level ground | 29.6 m | 19,957, 0.0 cm | nearly all | the dam still needs 3.0 |
| **0.08 uphill only: in the code** | **29.7 m** | **19,951, +1.3 cm** | **all 19,644, 12 s after the storm** | dam 1.2 to 1.3 and 2.3 to 2.5, as in nature |

**What is still not right**

- The friction is tuned, not nature's: 0.08 is far rougher than sand, and "only uphill" is a trick. By the engineers' rule for a smooth beach of 1 in 5 such waves would run up to about 33 m
- 29.7 m holds until 3 s after the wind has gone. After 5 to 7 s the bay sloshes once up to 31.5 m, with 602 l beyond 30 m. The old solver did that too: 31.9 m, 1,231 l
- About 16 drops (243 l) stay lying on the beach between the line at 28.0 m and 29.1 m
- A calm bay begins at +2.9 cm, because it is filled a little too full for its own weight
- After a ditch has filled, the bay ends 1.0 cm below the line; it is 314 particles short of what it had at +2.9 cm. `hole` allows 2 % now, it was 1 %
- Water over a low edge: 78 drops spill in `water`, with the old solver 202. The rule for nodes in the ground, at walls that stand upright, holds it back. The level behind the edge stands at 35.8 cm, 35.1 before

**Changed on 2026-12-24, third turn.** Part 4, the friction uphill, is gone. It was a trick, and the 29.7 m above only held because of it.

- **Friction of the bed is a real rule now** (`bed_of`, `bed_at`): Manning's law with Strickler's roughness, 0.0152 x (2.5 grains / depth)^(1/3), for the sand of 1 mm that the bay is made of, in every direction. At most 0.03. Written down from memory
- **Waves run up to 34.4 m.** Hunt's formula for this swell (1.2 m, 20 m long, slope 1 in 5) gives about 33 m
- **The late "slosh" is the last wave of the storm.** It comes in at tick 470 and reaches its highest place at tick 960. With a storm that does not end it reaches the same place
- **Drops no longer lie on the dry beach:** two causes. Thin water took over the volume that the grid measured, which is too small at a surface, and so pushed itself up (`follow`: ten times more slowly there); and slow drops hung above the bed instead
  of touching it (`CLOSES`). 243 l before, 37 l now, all at the water's edge
- Still corrections for the grid, not nature: `CLINGS`, `STILLS`, `CLOSES`
