# WS4 plan: the exact matter solver, and the first levels that use it

Owner: WS4 (Alchemist). Written before the code, 2026-12-23. The design is `docs/ARCHITECTURE.md` §4 and §11; this
file says how WS4 builds its part, what other packages can call, and how each piece is checked. It starts from
`ws4-solver-prototype.md`. "Level" always means a size of cells (§4.7), not a map.

## 0. What was built, and where it differs from this plan

State: 2026-12-23. The solver runs whole on the graphics chip; numbers of every test are in `docs/status/ws4.md`.

**Built as planned:** state and exact rule (§3), one law (§4), size levels with shares, joining and splitting (§5), the tick (§6),
heat, fire, boiling (§7). The sea, rest and sleep: `ws4-sea-and-rest.md`. Materials from files and `reload` (`materials.goose`), cloth and rope (`ties.goose`, `ties.comp`), brushes
(`brushes.goose`, `brush.comp`), saving (`saves.goose`), sensors and events (`feel.goose`, `feel.comp`), light for sensors (`light.goose`, `light.comp`),
`probe` (`probe.goose`). **Not built yet:** `law_bond` for WS5, the empty `hook_matter`.

What turned out different while building, and why:

| Point | Now |
| --- | --- |
| Cloth and rope | the grid is too coarse to know threads: with the law alone cloth tears like dough. So each particle has a number that sorting never changes, and up to eight threads: to its neighbours, and over 4 places (rope also over 16), so that a pull is known far away at once. After every step ten rounds mend the motion so that no thread gets longer. Cloth and rope keep half of their own motion where nothing lies against them, or the grid would average the mending away. What rests holds its threads and does not move; its row says so, whether it only stands still or sleeps. Each round reads what the last one left and writes only its own row, so the order does not matter |
| When a tick's results take effect | four ticks later, on every device. Before, they took effect as soon as somebody asked, and two devices could drift apart |
| Loose grains | remember how far they came apart, and close up again before they push. Too far apart they neither push nor cling. Else a heap creeps on for ever |
| Mirror images | only nodes that somebody reads are calculated. Half of all used cells hold nothing but images, and nobody reads there |
| Mirror images at walls | up to 2.0 cells away, and only while the thing comes nearer or presses. The extra weight in images only for liquids: it lifted solids off the floor and made them shake |
| Solids at walls | solids in one piece have **no** images (since 2026-12-24): while a block rang, its images gave back a little more than they took, and it hopped higher each time. The nodes that lie in the ground stop it instead: they move at most as far as there is room below the nearest bit, whose surface lies a quarter of a cell in front of it. Coulomb's friction acts there too, at most as strong as what the ground carries. The ground counts as full there. Where two pieces reach one node, each has a motion of its own there (step.comp, PASS 5), so one block lies on another without a gap |
| Friction at walls | from pressure, or at least the particle's own support. The stretch along the wall is scaled with it: else the shape remembers a stretch that never happened, and grows for ever |
| Cracks | limit = crack - help x (volume - 1); what the load is over the limit opens the crack; the rest of the limit shrinks with it, so the stretch gathers in one place and the crack runs |
| Held matter | highest bit of `wear`. On the grid it has a mark of its own (it says it fills 48 cells, nothing else says more than 4); every node it touches stands still |
| Grains | volume follows the measured one only when pressed too close: else the pressure that friction needs leaks away |
| Gas | keeps its own motion beside heavy matter and is pushed out where it is full; 5 % drag per step |
| Heat | first step of a tick. Everything about heat runs 60 times faster than in nature ("a second shows a minute"): the rule `world.heat_speed`. The sums have room for water packed 14 times too densely |
| Fire | chance from place and time: (T - ignition)/150 K x air (emptiest neighbouring node) x heat around it. What burned becomes the recipe of `burns_to` for good; the rest is counted as air, to the unit |
| New particles on the chip | wait in the second half of `link[]` and become particles at the end of the tick; every 16th tick all particles are sorted by cell, and that closes the gaps |
| Budget number | follows the work that is left when every particle has the size that is wanted there, not the work of now (that overshot tenfold), and goes down only if the work with a 6 % smaller number still fits (else everything near the eye splits at once, again and again). Both are counted exactly, 4 ticks old |

**Known limits.** (1) Water stands up to a cell above an edge (6 cm on level 0) before it runs over, and does not enter gaps
narrower than two cells. The slanted planes through edges are gone (`faces` in `bricks.comp`): 0.59 of a cell now stays above an edge
instead of 0.95 (`water`: 34.9 cm behind an edge of 31.3 cm). What is left comes from the grid: contact begins about a cell early, and over a step the lowest layer loses its speed to the
still water below it. Finer cells help in the same measure. (2) Matter on one grid shares its motion: a stone made of particles sinks slowly in water.
Stones are WS5's blocks, which the water sees as walls. (3) Particle solids are soft; what is brittle crumbles to grains instead
of breaking into pieces, for the same reason. (4) While much is poured in at once the work is above the limit for about half a second.
(5) A closed pocket does not use up its air.

## 1. What this delivers

| Piece | Where |
| --- | --- |
| The one law, shared with WS5 | `shaders/matter/law.glsl` |
| Layout of everything the solver keeps on the graphics chip | `shaders/matter/layout.glsl` |
| The matter step for all levels at once | `shaders/matter/*.comp`, driven by `src/matter/` |
| The whole interface of `matter` (§10.2) | `src/matter/matter.goose` |
| The 21 base materials as data | `mods/agon.base/matter/*.json` |
| Tests and proofs | `tests/matter/` |

**Not in here, because another chat owns it:** stiff solids as blocks with bonds (WS5, `solid`), stored cells and the
exact distance of the world (WS3), the finished picture (WS6). The solver calls `solid` at its place in the step, gives
WS5 the law for a bond, and takes its walls from a short list of `world::Edit` until `shaders/world/edits.glsl` exists.

## 2. What the lab showed before this plan

Throwaway experiments in C++ with the same maths. They decide the points where the prototype or §4.7 was open.

| Question | Measured | Decision |
| --- | --- | --- |
| Cut decimals off, or round them? | cutting off loses 2 % of all motion per second, rounding 0.001 % in 10 ticks | round to nearest, halves away from zero, everywhere |
| Water of the prototype, 12 cells deep | ground pressed together by 17 to 20 %, level sinks to 10.2 cells, never calm (0.23 m/s) | new liquid rule, §4 |
| New liquid rule | level stays at 11.8 of 12 cells, calm | taken |
| **Border of two levels by images, as §4.7 describes it** | **0.2 to 0.6 % of the motion is lost at every crossing; still water stirs forever at 0.6 to 0.9 m/s** | **fails the test of WORKSTREAMS §7 step 2** |
| Border by shares (§5) | motion kept to 0.01 %, still water moves 1 cm/s, a dam break reaches the middle at tick 23 and the far wall at tick 29, exactly like all-fine and all-coarse water | taken |
| Is the elastic rule as stiff as its numbers say? | a clamped beam bends within 6 % of beam theory at three stiffnesses, waves run within 10 % | taken; pascal can be converted, §4 |
| How stiff can a particle be? | stable up to 95 kPa shear on level 0, four times that per doubling of `cell / step` | stiffer matter is WS5's blocks, as §4.3 says |

**Proposed text for §4.7, "Borders between levels"** (not changed by me): *In a band of eight fine cells a fine particle
belongs to both grids: with the share 1 − a to its own and with the share a to the next coarser one, where a grows
from 0 to 1 across the band. Its motion is taken from both grids with the same shares. Beyond the band particles
join.* And in the table level 2 needs 3 steps per tick, not 2: its steps must fall on steps of level 1.

## 3. The state and the rule that keeps it exact

**At the end of a tick the state is the list of particles, and nothing else.** Bricks, lists, sums and nodes are made
new in every tick from that list. So saving, joining a session and comparing are the same thing: write the list,
read the list, add up one hash per particle.

- A particle is the 27 words of §4.1 plus one word on the graphics chip: the direction of the fibre, or its links.
- Nothing may depend on slots or on order. Where something could run out (particles, bricks, entries), the decision
  is made **for all or for none** from counted numbers, never "first come, first served".
- Random numbers come from place, tick and purpose, never from a slot.
- Whole-number units as in §2.3, except the sums on the grid: 2^-22 instead of 2^-20 (ten times less motion lost).

## 4. The law (`law.glsl`)

One function asks (before the grid), one keeps (after it). `matter::resolve` makes their numbers from SI values, per
recipe and level, with `u = cell / step time`:

| Number | From | Limit |
| --- | --- | --- |
| shape S | 8 G / (ρ u²) | 1.5 |
| pressure K | 4 × bulk / (ρ u²) | 1 with shape, 3 without |
| flow | 8 η × step / (ρ cell²), at least 0.01 for liquids | 1 |
| yield | √(2/3) × yield stress / shear modulus in use; grows with pressure by the friction angle | 1 |
| gravity | 9.81 × step² / cell | |

- **Liquid:** the volume is remembered and corrected by 5 % per step towards the measured one, never above 1. Slow
  water is a little thicker, so it comes to rest. Weight counts per volume, so pressed water is not heavier.
- **Near a free surface** the measured volume is corrected for the missing half, from its own gradient.
- **Walls** are mirror images as in §4.4. The image also carries the weight of the matter between particle and image,
  otherwise the lowest two cells carry only half of what lies on them.
- **Breaking:** stretch beyond `damage_threshold` adds damage. How much more stretch opens the crack follows from
  `toughness / (stress × cell)`, so a crack costs the same energy on every level. `fatigue` adds a little at every
  load, `anisotropy` lowers the limit across `fiber_dir`, `cohesion` is what holds grains together. Heat lowers all
  limits. There is no list of break types.
- **For WS5:** `law_bond` answers for a bond between two blocks: stretch, shift, bend and twist in; push back, lasting
  bend, damage and "open" out. Same recipe numbers.

## 5. Levels

**The wanted size is a smooth field, not a choice per brick.** For any place: the largest of eye (distance to the
nearest player / 64, doubled behind all backs), action (size of what was touched / 16) and speed (what would move more
than 0.6 cells per step), times one budget number for the whole world. Every source falls off by at most 1/32, so the
field can never jump and neighbouring levels never differ by more than one. No bricks have to be balanced.

- *Below 2 cells wanted*: own grid. *From 1.875 to 2*: shares. *Above*: the particles of one fine cell and recipe join
  to one coarse particle. *A coarse particle below 1*: splits into eight. Checked every fourth tick; half a second
  must pass before going back.
- **Steps per tick** 6 (level ≤ 0), 3 (levels 1 and 2), 1 (level ≥ 3).
- **Mass is kept to the last unit.** Eight joined masses may leave a rest of 0 to 7 units; it is counted per recipe
  and level and given to the next ones that join.
- **Budget:** the number of particle steps of tick T − 4 is known exactly. Above `limits.awake_matter` the budget
  number grows by up to 3 % per tick, below 80 % it falls again.

## 6. One tick on the graphics chip

```
births     particles that brushes, parts or world code pour, made on the CPU in whole numbers
mark       region, level and share of every particle; asks for the bricks it can reach in this tick
spread     asks for their neighbours             ready   neighbour tables, walls of new bricks, old bricks free
change     every 4th tick: join, split           enter   every particle into the lists of step 0
6 times    cells: sums per used cell, 9 threads each    nodes: sums per node, only where something is
           particles: gather, law, heat (first step), links, walls, move, enter the lists of the next step
end        counts, hash, events, readings for the CPU; (every 16th tick, before the steps: sort by cell, close gaps)
```

- **Bricks** of 8³ cells in a hash table that is made new every tick, so nothing is ever deleted from it. A brick
  that stays keeps its place and its walls. 2,048 bricks.
- **Lists are never emptied:** each head carries the number of its step. That saves one pass and one barrier per step
  against the prototype. Three barriers per step remain.
- **Coarse levels act only in their steps**, in the same passes.
- **Rest:** a brick that was slow for 60 ticks holds: its particles still press on others, but are not calculated. When
  all its neighbours hold too, it sleeps and costs nothing. Motion, pressure, heat or a command wakes it.

## 7. Heat, change of phase, fire, water

- **Conduction** once per tick over the grid. Each particle weighs in with what it conducts, so a poor conductor
  slows the flow, and what one loses the others gain.
- **Phase** follows from temperature with latent heat. Between `melt_start` and `melt_end` shape falls to 0. Above
  `boil_start` matter turns into light gas in small amounts, mass for mass.
- **Fire needs three things, and all are measured:** fuel (`burn_heat`, not yet charred), air (free space around, not
  filled by smoke or water) and heat (surroundings above `ignition_temperature`). Without one of them it goes out.
  It gives off hot gas, which carries the fire on. What burned is char for good, by `burns_to` of its recipe.
- **Water keeps its level:** poured water is matter, exact to the unit. Below the sea line stands the endless sea:
  background at rest that presses like water, takes in what comes to rest and gives what is missing.

## 8. Interface

`src/matter/matter.goose` is the block of §10.2 word for word. Additions that others may use:

```goose
fn ground(m: Matter&, shapes: const world::Edit[:]);   // walls until WS3's exact distance exists: Ball, Block, Tube; Add, Remove
fn check(scene: i32, ticks: i32) -> u64;               // a reference scene without a world: its hash. For "Check this phone"
fn check_known(scene: i32, ticks: i32) -> u64;         // what it must be
struct Work { .. }                                     // what the last known tick cost: particles, steps, bricks, entries per level
```

Shaders of others include `layout.glsl` (particles, bricks, nodes, recipes; numbers `AT_MATTER` + 0 to 11) and `law.glsl`.
A mod's `mod_matter` replaces the empty one in `shaders/matter/hook.glsl`.

## 9. How each piece is checked

All tests run the real shaders on a software graphics chip. None may take longer than a minute.

| Test in `tests/matter/` | Passes when |
| --- | --- |
| `reference` | the known scenes give their known hashes after 1, 10, 60 ticks; the same again when particles, threads and slots are shuffled |
| `sizes` | the same dam break on levels −2 to 8 and across borders arrives at the same time; mass equal to the unit; motion and heat within the numbers of §2 |
| `water` | a basin keeps its level after a splash; it overflows by what is poured in too much; an obstacle raises it by its volume; the sea refills a hole and keeps its line |
| `solids` | an elastic beam bends as the textbook says and returns; beyond yield the bend stays; beyond the limit it snaps; fibre splits lengthwise; many small loads tire it; heat softens it; cloth tears at its limit. All from recipe numbers |
| `bond` | `law_bond` for wood, iron, glass, granite: stiffness, bend that stays, load at the crack, number of loads until it tires, against the formulas |
| `fire` | goes out without fuel, air or heat; spreads along fuel; what burned stays char; mass is equal to the unit |
| `budget` | water, fire and solids at once: particle steps stay below the limit while three times as much is poured in |
| `state` | write, read in a fresh program, go on: same hashes; brushes, readings and events come at T + 4 |

**Phone and PC the same.** Same shaders, same scenes, compared bit for bit on: lavapipe on x86-64; lavapipe on arm64
(emulated); the Vulkan driver of the Android emulator (another program than lavapipe). A real phone chip can only be
checked on the phone: `matter::check` is made for that page.

**Cost.** Work is counted in the running solver. Per pass the slower of two counts: arithmetic from Arm's offline compiler for
Mali-G715 (7 cores at 890 MHz), and the lines of memory that 16 neighbours touch, counted by the running solver. Slow memory and
0.3 ms for waits come on top. The sum must stay below 1.5 ms per tick. This is a calculation and is always called one.

**Pictures.** A small `// picture only` shader shows particles in colour of their recipe and heat, for judging motion. It
is a tool of the tests, not the picture of the game.

## 10. Order of work

1. Layout, law, recipes with `resolve`, one level, walls. Test `reference`.
2. Levels side by side, join and split, budget. Test `sizes`.
3. Break and bend, links, `law_bond`. Tests `solids`, `bond`.
4. Heat, phase, fire. Test `fire`. Sea and rest. Test `water`.
5. Brushes, `late`, `write`, `read`, `probe`. Tests `state`, `budget`.
6. Cycle counts, the proofs of §9, pictures, APK, PC build, land.

Each step ends with a run of its test and a commit.
