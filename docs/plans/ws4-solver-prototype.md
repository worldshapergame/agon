# WS4: exact solver prototype (evidence from planning)

Owner: WS4. This is **not game code** and is not built into anything. It is the throwaway test behind
`docs/ARCHITECTURE.md` §4.3, §4.4 and §11. It answers three questions:

1. Can one set of rules move water, rubber and sand together, with heat, on one shared grid? **Yes.**
2. Can a graphics chip and a processor give **exactly the same bits** with fast, normal decimals? **Yes**,
   with the two rules of `docs/ARCHITECTURE.md` §11: stored and summed as whole numbers, computed in strict
   decimals.
3. Does it fit a phone? **By calculation yes** (cycle table below). No real phone has run it yet.

It is kept because WS4 starts from it: a small scene with known results that every new device, compiler and
shader change is compared against. The real solver is GLSL in `shaders/matter/`, driven by Goose in
`src/matter/`.

## Reference results

The scene has 25,536 particles: a column of water (21,504), a hot floating block of rubber (1,728) and a
pile of sand (2,304), in a box of 26 cells with a slope in one corner. One tick = six steps of 1/360 s. The
hash is the sum of one hash per particle over all its 25 stored whole numbers, so it does not depend on the
order of the particles.

| Ticks | Hash | What is happening |
| --- | --- | --- |
| 1 | `8ee655d574460a31` | everything starts to fall |
| 2 | `b2374e0e8b5bcad4` | |
| 10 | `fb09eb4b1c18a781` | the water hits the floor and the slope |
| 25 | `82c4909b94f71d9b` | fastest moment, 5.1 m/s |
| 60 | `b8979f6b29710ef9` | the rubber is thrown up |
| 180 | `f07efba4873ae891` | nearly at rest, fastest 0.45 m/s |

| Who computed it | Up to tick | Same hashes? |
| --- | --- | --- |
| The compute shader on a software Vulkan driver (lavapipe), threads in random order | 180 | yes |
| The same text as C++, gcc `-O3 -march=native` | 180 | yes |
| gcc `-O2` | 25 | yes |
| clang for arm64 (emulated) | 10 | yes |
| gcc `-O0` | 2 | yes |
| **Counter-test:** the shader without the exact pass (`exact.py`) | 2 | **no**, differs from tick 2 |
| **Counter-test:** gcc allowed to fuse a multiply with an add | 1 | **no**, differs at tick 1 |

The counter-tests matter: they show that the test notices a single wrong last bit, and that the exact pass is
needed. Quality after 180 ticks: the water is 3 % compressed, nothing is inside a wall (box or slope).

Try it (about 3 seconds): save the listings of this file under their names in one folder, then

```sh
c++ -std=c++20 -O2 -ffp-contract=off -fsingle-precision-constant check.cpp -o check && ./check 25
```

The shader is compiled once per pass (`glslc --target-env=vulkan1.1 -O0 -DPASS=<0..4> solver.comp`), taken
apart with `spirv-dis --raw-id`, sent through `exact.py` and put together again with `spirv-as`. Per step the
passes run in the order **1, 2, 4, set `cells` and `images` to 0, 3**, with a barrier after each. Pass 0 runs
once at the start.

## Cost on Arm's graphics chips

Arithmetic is counted with Arm's offline compiler for the shaders below (Mali-G715, cycles of one core per
thread). Memory follows Arm's rule that a core reads or writes one line of 64 bytes per cycle; "sorted"
means that particles of the same cell lie next to each other. The slower of the two decides.

| Pass | Arithmetic | Memory | Counted per |
| --- | --- | --- | --- |
| Cells: add a particle to the 27 nodes around | 18.4 | about 10 | particle or mirror image |
| Nodes: add up 27 cells, divide | 11.7 | up to 61 | node in use, 0.2 to 0.35 per particle |
| Particles: gather 27 nodes, law, move | 14.8 | 10 sorted, 33 in random order | particle |
| One near wall and its mirror image | 1.6 | about 2 | |
| Forget the old lists | 0.2 | 0.2 | used cell |

One particle therefore costs 45 to 72 cycles per step, 270 to 435 per tick. 10,000 awake particles with
their images are 3 to 5 million core cycles: **0.5 to 0.8 ms** on the slowest phone the plan aims at
(Mali-G715 with 7 cores, 6.2 billion core cycles per second), plus 0.2 to 0.3 ms for 24 barriers. The budget
is 1.5 ms including moving pieces (`docs/PLAN.md` §5).

What moved these numbers, so that nobody has to find it again:

- **Registers decide.** The first gather used three nested loops. The phone's compiler ran out of registers
  and sent values through memory: 332 memory instructions. Nine lines of three nodes, and reading the rest
  of the state only after the gather, need 86 for the same work. Check "Spill region" in Arm's report after
  every change.
- **Sorting is free of risk.** Nothing depends on the order of the particles, so they may be sorted by cell
  every 30 ticks or so without any effect on the result.
- **Heat is only needed once per tick** in the game, not in all six steps as here.
- The SPIR-V optimiser changed nothing (12.67 cycles with it and without it; the phone's compiler does the
  same work). It is not in the toolchain.
- 32-bit whole-number maths instead of strict decimals is about 20 times slower for the same formulas.

## What the experiments taught

From side tests in C++ with the same law. The numbers are measured.

| Question | Tried | What the plan uses, and why |
| --- | --- | --- |
| How many steps and rounds? | 2 steps with 2 or 3 rounds; 3, 4, 6 steps with one round | **Six short steps, one round.** It costs the same as 2 × 3, needs no loop inside the step and keeps the water calmer |
| How fast may matter move? | limit of 0.9 cells per step | 0.9 × 360 / 16 = **20 m/s** for particles. Faster things are pieces |
| The volume of a particle | remembered; measured from the grid | **Measured** for liquids and grains, so that errors do not add up over minutes; **remembered** for matter that has a shape |
| Remembered pressure | carried from step to step | Rejected: the water starts to bounce |
| Walls | stop the motion on the grid; stop the particle; mirror images | **Mirror images, and the particle is stopped too.** Without images the water next to a wall is too thin and creeps up |
| Friction of water at walls | 0.5, as for solids | Rejected: a filled tank then stands like grain in a silo. Liquids slip |
| Two walls at a corner | one image per wall | Too thin at the edge. One more image for each pair (and three) of walls that stand square to each other |
| Cloth, ropes, nets | the law alone; links after the grid; links before the scatter | **Up to four links per particle, solved before the scatter.** After the grid they shake; without them cloth tears like dough. At most 13 % stretch over a hard corner |
| Stiff solids: wood, stone, metal | as particles; as one piece | **As one piece.** A door of 2 × 1 × 0.1 m is about 8,000 particles, a phone's whole budget, and still soft |

### Pieces: the method that worked

A piece has a place, a turn, a speed, a spin, a mass and an inertia. In each of the six steps:

1. **Fall and turn**, then find contacts with the ground and with other pieces: points on the surface of one
   piece are looked up in the stored distance of the other.
2. Every contact computes the push that would undo its depth, and a friction push of at most friction ×
   depth against the sliding. All pushes of a piece are **added up and divided by their number**, then
   applied at once. The order does not matter, so the graphics chip may do it in any order (sums in whole
   numbers).
3. New speed = new place − old place; the same for the spin.
4. Particles near a piece get mirror images at its surface, which moves with the piece. An image counts
   **only if the way back from it leads to the same spot of the surface**; otherwise edges and corners count
   twice.
5. The piece receives, equal and opposite, every push that its surface gave to a particle or to an image.
   (Pressure read from the grid's nodes was tried twice before this and gave wrong forces. Do not try it
   again.)

| Test | Measured | Expected |
| --- | --- | --- |
| Crate of 6 × 6 × 6 cells held under water: upward push, in cells of water | 193 | 216 |
| The same crate, partly under water | 81 | 79 |
| Floating crates of density 0.25, 0.5 and 0.8: height of the middle over the floor | 9.22, 8.19, 7.07 cells | in this order; density 1.5 sinks, and does |
| Five 1 m crates stacked, each shifted a little | stand, deepest contact 2.7 mm | stand |
| Tumbling crate dropped from 2 m | comes to rest, 0.15 mm | rest |
| Crate sliding at 5 m/s, friction 0.5 | stops after 2.54 m | 2.55 m |

## How the names map to the architecture

| Here | `docs/ARCHITECTURE.md` §4.1 | One unit |
| --- | --- | --- |
| `pos` | place, 11 + 20 bits | 1/1,048,576 cell |
| `move`, `grad_a` to `grad_c` | motion per step, and how it changes from place to place | 2^-24 cell; 2^-23 |
| `stretch_d`, `stretch_o`, `volume` | remembered shape and volume | 2^-22 |
| `heat`, `mass` | temperature, mass | 1/256 K; 1/65,536 |
| `Law` | the numbers of a recipe in one phase, after `matter::resolve` | |
| `ask`, `remember` | steps 2 to 4, and step 5 of the law (`ARCHITECTURE.md` §4.3) | |
| `mirror`, `stop`, `IMAGES` | walls (`ARCHITECTURE.md` §4.4) | |

Every stored value is below 2^24, so it goes into a single decimal and back without any loss.

## What is missing here, and is WS4's work

- Walls are seven planes in the listing. In the game they come from the **stored distance** of the world and
  of pieces, including corners. How an edge gives its two walls is the first thing to test.
- Links and pieces ran only in C++, not as shaders.
- One size of cell only. Several sizes side by side (`ARCHITECTURE.md` §4.7) and solids made of blocks with
  bonds (`ARCHITECTURE.md` §4.8) were designed after this test. WS4 step 2 and WS5 step 1 test them first.
- A fixed box of 32 cells instead of bricks found through a hash table; no regions, parking, damage,
  melting, gas or plasma.
- Heat moves by a simple blend. The game uses equal and opposite flows once per tick (`ARCHITECTURE.md` §4.4).
- 32-bit sums are enough for this scene. WS4 writes down the largest mass per cell that can never overflow.
- **No real graphics chip has run it.** The first thing WS4 does with a phone is this scene, through the page
  "Check this phone" (`docs/ARCHITECTURE.md` §9.4).

## Listings

### `common.glsl`

The small world of the test, once for both sides.

```glsl
// common.glsl: the small world of the test, once for both sides: a box of 26 cells with a slope in one corner.
// Cells per side of the grid, and walls.
const int N = 32, WALLS = 7;
const float P8 = 0.00390625, P16 = 0.0000152587890625, P20 = 0.00000095367431640625;
const float P22 = 0.0000002384185791015625, P23 = 0.00000011920928955078125, P24 = 0.000000059604644775390625;
vec3 part(ivec3 p) {
  return vec3(float(p.x & 1048575) * P20, float(p.y & 1048575) * P20, float(p.z & 1048575) * P20);
}
int cell(ivec3 p) { return ((p.x >> 20) * N + (p.y >> 20)) * N + (p.z >> 20); }
```

### `solver.glsl`

The law, the walls and one particle step: shared word for word by the shader and the C++ check.

```glsl
// solver.glsl: what one particle does in one matter step. Shared word for word by the shader and the C++ check.
// Strict single decimals: only + - *, comparisons and conversions, each rounded on its own, in this order.
// Three rows of a matrix.
struct Mat { vec3 a, b, c; };
// A symmetric matrix: xx yy zz, then xy xz yz.
struct Sym { vec3 d, o; };
// One matter. Only these numbers differ between water, rubber and sand.
struct Law {
  float shape, volume;  // how much of a wrong shape or volume one step takes back
  float flow;           // share of the shear motion that is lost: viscosity
  float yield, grow;    // limit of the stored stretch, and its growth under pressure
  float slip;           // friction at walls
  int pull;             // 0: only pushes apart, never pulls together
  int memory;           // 0: volume is measured from the grid, 1: remembered
};
Law law(int kind) {
  // 0: water
  Law L = Law(0.0, 1.0, 0.01, 0.0, 0.0, 0.0, 1, 0);
  // 1: rubber
  if (kind == 1) L = Law(0.9, 0.9, 0.0, 1.0, 0.0, 0.5, 1, 1);
  // 2: sand
  if (kind == 2) L = Law(0.9, 0.9, 0.0, 0.0, 2.4, 0.5, 0, 0);
  return L;
}
const float THIRD = 0.33333334;

float dot3(vec3 a, vec3 b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
// 1 / x for x > 0: a start value from whole numbers, then three Newton steps.
float exact_rcp(float x) {
  float r = intBitsToFloat(0x7EF311C7 - floatBitsToInt(x));
  r = r * (2.0 - x * r); r = r * (2.0 - x * r); return r * (2.0 - x * r);
}
// 1 / square root of x for x > 0.
float exact_rsq(float x) {
  float h = 0.5 * x, r = intBitsToFloat(0x5F3759DF - (floatBitsToInt(x) >> 1));
  r = r * (1.5 - h * r * r); r = r * (1.5 - h * r * r); return r * (1.5 - h * r * r);
}
float limit(float v, float most) { return v < -most ? -most : v > most ? most : v; }
float mean(Mat D) { return (D.a.x + D.b.y + D.c.z) * THIRD; }
Mat plus(Mat D, float s) { D.a.x = D.a.x + s; D.b.y = D.b.y + s; D.c.z = D.c.z + s; return D; }

// (1 + D) b (1 + D)^T, divided by its mean stretch.
Sym stretch(Mat D, Sym b) {
  D = plus(D, 1.0);
  vec3 x = vec3(b.d.x, b.o.x, b.o.y), y = vec3(b.o.x, b.d.y, b.o.z), z = vec3(b.o.y, b.o.z, b.d.z);
  vec3 p = D.a.x * x + D.a.y * y + D.a.z * z, q = D.b.x * x + D.b.y * y + D.b.z * z,
      r = D.c.x * x + D.c.y * y + D.c.z * z;
  Sym o; o.d = vec3(dot3(p, D.a), dot3(q, D.b), dot3(r, D.c));
  o.o = vec3(dot3(p, D.b), dot3(p, D.c), dot3(q, D.c));
  float t = (o.d.x + o.d.y + o.d.z) * THIRD; t = exact_rcp(t < 0.0625 ? 0.0625 : t);
  o.d = t * o.d; o.o = t * o.o; return o;
}
// Product of two symmetric matrices that commute.
Sym times(Sym a, Sym b) {
  vec3 a0 = vec3(a.d.x, a.o.x, a.o.y), a1 = vec3(a.o.x, a.d.y, a.o.z), a2 = vec3(a.o.y, a.o.z, a.d.z);
  vec3 b0 = vec3(b.d.x, b.o.x, b.o.y), b1 = vec3(b.o.x, b.d.y, b.o.z), b2 = vec3(b.o.y, b.o.z, b.d.z);
  Sym r; r.d = vec3(dot3(a0, b0), dot3(a1, b1), dot3(a2, b2));
  r.o = vec3(dot3(a0, b1), dot3(a0, b2), dot3(a1, b2)); return r;
}
// 1.5 - 0.5 k: one step toward the inverse square root.
Sym toward(Sym k) {
  k.d = vec3(1.5 - 0.5 * k.d.x, 1.5 - 0.5 * k.d.y, 1.5 - 0.5 * k.d.z); k.o = -0.5 * k.o; return k;
}

// Steps 2 to 4 of the law (ARCHITECTURE.md 4.3): the motion this particle asks its surroundings for.
Mat ask(Mat D, Sym b, float J, Law L) {
  float push = ((exact_rcp(J) - 1.0) - (D.a.x + D.b.y + D.c.z)) * THIRD;
  if (L.shape > 0.0) {
    // Y becomes 1 / square root of B; two steps are enough.
    Sym B = stretch(D, b), Y = toward(B); Y = times(Y, toward(times(B, times(Y, Y))));
    Y.d = vec3(Y.d.x - 1.0, Y.d.y - 1.0, Y.d.z - 1.0);
    Mat F = plus(D, 1.0), R;
    R.a = Y.d.x * F.a + Y.o.x * F.b + Y.o.y * F.c;
    R.b = Y.o.x * F.a + Y.d.y * F.b + Y.o.z * F.c;
    R.c = Y.o.y * F.a + Y.o.z * F.b + Y.d.z * F.c;
    R = plus(R, -mean(R)); D.a = D.a + L.shape * R.a; D.b = D.b + L.shape * R.b; D.c = D.c + L.shape * R.c;
  }
  push = L.volume * push; if (L.pull == 0 && push < 0.0) push = 0.0;
  D = plus(D, push);
  if (L.flow > 0.0) {
    float s = mean(D), f = L.flow, h = 0.5 * f;
    float xy = h * (D.a.y + D.b.x), xz = h * (D.a.z + D.c.x), yz = h * (D.b.z + D.c.y);
    D.a = vec3(D.a.x - f * (D.a.x - s), D.a.y - xy, D.a.z - xz);
    D.b = vec3(D.b.x - xy, D.b.y - f * (D.b.y - s), D.b.z - yz);
    D.c = vec3(D.c.x - xz, D.c.y - yz, D.c.z - f * (D.c.z - s));
  }
  return D;
}
// Step 5 and the volume: what the particle remembers of the motion that really happened.
struct Memory { Sym b; float J; };
Memory remember(Mat D, Sym b, float J, float fill, Law L) {
  float grown = 1.0 + (D.a.x + D.b.y + D.c.z);
  if (L.memory != 0) J = J * grown;
  else { J = grown * exact_rcp(fill < 0.0625 ? 0.0625 : fill); if (J > 1.0) J = 1.0; }
  J = J < 0.25 ? 0.25 : J > 3.9 ? 3.9 : J;
  Memory m; m.b = b;
  if (L.shape > 0.0) {
    Sym e = stretch(D, b); e.d = vec3(e.d.x - 1.0, e.d.y - 1.0, e.d.z - 1.0);
    float size2 = dot3(e.d, e.d) + 2.0 * dot3(e.o, e.o), pressed = J < 1.0 ? 1.0 - J : 0.0;
    float most = L.yield + L.grow * pressed;
    if (most > 1.0) most = 1.0;
    // What is over the limit stays as lasting deformation.
    if (size2 > most * most) { float s = most * exact_rsq(size2); e.d = s * e.d; e.o = s * e.o; }
    m.b.d = vec3(1.0 + e.d.x, 1.0 + e.d.y, 1.0 + e.d.z); m.b.o = e.o;
  }
  m.J = J; return m;
}

// Walls. A particle within 1.5 cells of one also counts as its mirror image behind it, so that nothing is
// missing there. Points with dot(n, p) >= at are free.
struct Wall { vec3 n; float at; };
// The box from 3 to 29 cells, and a slope.
Wall wall(int i) {
  Wall w; w.n = vec3(-0.6, 0.8, 0.0); w.at = -12.0; if (i == 6) return w;
  float s = i < 3 ? 1.0 : -1.0; int a = i % 3; w.n = vec3(a == 0 ? s : 0.0, a == 1 ? s : 0.0, a == 2 ? s : 0.0);
  w.at = i < 3 ? 3.0 : -29.0; return w;
}
// What the grid sees: a particle or one of its images.
struct Seen { ivec3 pos; vec3 v; Mat D; float mass, heat; };
vec3 place(ivec3 pos) { return vec3(float(pos.x) * P20, float(pos.y) * P20, float(pos.z) * P20); }
// Position, motion and its gradient, all reflected.
Seen mirror(Seen s, Wall w, float dist) {
  float k = 2.0 * dist * 1048576.0;
  s.pos = ivec3(s.pos.x - int(k * w.n.x), s.pos.y - int(k * w.n.y), s.pos.z - int(k * w.n.z));
  s.v = s.v - (2.0 * dot3(s.v, w.n)) * w.n;
  vec3 r = 2.0 * (w.n.x * s.D.a + w.n.y * s.D.b + w.n.z * s.D.c);
  s.D.a = s.D.a - w.n.x * r; s.D.b = s.D.b - w.n.y * r; s.D.c = s.D.c - w.n.z * r;
  s.D.a = s.D.a - (2.0 * dot3(s.D.a, w.n)) * w.n; s.D.b = s.D.b - (2.0 * dot3(s.D.b, w.n)) * w.n;
  s.D.c = s.D.c - (2.0 * dot3(s.D.c, w.n)) * w.n;
  return s;
}
// Never come closer than the wall is; friction for what was taken away.
vec3 stop(vec3 v, Wall w, float dist, float slip) {
  float vn = dot3(v, w.n), free = dist > 0.0 ? -dist : 0.0; if (vn >= free) return v;
  float took = free - vn; v = v + took * w.n; vec3 t = v - free * w.n; float t2 = dot3(t, t);
  if (slip > 0.0 && t2 > 0.000000000001) {
    float k = slip * took * exact_rsq(t2); v = v - (k > 1.0 ? 1.0 : k) * t;
  }
  return v;
}

// Between particle and grid: quadratic weights; the middle one is the rest to 1.
vec3 weights(float f) {
  float u = 1.0 - f, a = 0.5 * (u * u), c = 0.5 * (f * f); return vec3(a, 1.0 - a - c, c);
}
float pick(vec3 v, int i) { return i == 0 ? v.x : i == 1 ? v.y : v.z; }
struct Around { vec3 v, x, y, z; float fill, heat; };
// Motion, its gradient, fill and heat from the 27 nodes around, as nine lines of three. (Three nested
// loops need more registers than a phone has, and then every value goes through memory twice.)
Around gather(ivec3 pos) {
  int first = (((pos.x >> 20) - 1) * N + (pos.y >> 20) - 1) * N + (pos.z >> 20) - 1;
  vec3 f = part(pos), wx = weights(f.x), wy = weights(f.y), wz = weights(f.z), zero = vec3(0.0, 0.0, 0.0);
  vec3 oz = vec3(wz.x * (-0.5 - f.z), wz.y * (0.5 - f.z), wz.z * (1.5 - f.z));
  Around g; g.v = zero; g.x = zero; g.y = zero; g.z = zero; g.fill = 0.0; g.heat = 0.0;
  for (int k = 0; k < 9; k++) {
    int a = (k * 11) >> 5, b = k - 3 * a, i = first + (a * N + b) * N; float w = pick(wx, a) * pick(wy, b);
    vec3 v = w * (wz.x * NODE_V(i) + wz.y * NODE_V(i + 1) + wz.z * NODE_V(i + 2));
    g.v = g.v + v; g.x = g.x + (float(a) - 0.5 - f.x) * v; g.y = g.y + (float(b) - 0.5 - f.y) * v;
    g.z = g.z + w * (oz.x * NODE_V(i) + oz.y * NODE_V(i + 1) + oz.z * NODE_V(i + 2));
    g.fill = g.fill + w * (wz.x * NODE_FILL(i) + wz.y * NODE_FILL(i + 1) + wz.z * NODE_FILL(i + 2));
    g.heat = g.heat + w * (wz.x * NODE_HEAT(i) + wz.y * NODE_HEAT(i + 1) + wz.z * NODE_HEAT(i + 2));
  }
  return g;
}

// One particle, one step. What is stored are whole numbers; every value is brought into its range first.
struct State { ivec3 pos, move, grad_a, grad_b, grad_c, stretch_d, stretch_o; int volume, heat, mass, kind; };
ivec3 whole(vec3 v, float most, float scale) {
  return ivec3(int(limit(v.x, most) * scale), int(limit(v.y, most) * scale), int(limit(v.z, most) * scale));
}
vec3 real(ivec3 v, float unit) { return vec3(float(v.x) * unit, float(v.y) * unit, float(v.z) * unit); }
// `g` is what gather(s.pos) returned; a shader reads the rest of the state only after that.
State advance(State s, Around g, float gravity) {
  Law L = law(s.kind); vec3 at = place(s.pos), v = g.v;
  for (int i = 0; i < WALLS; i++) {
    Wall w = wall(i); float dist = dot3(w.n, at) - w.at; if (dist < 1.5) v = stop(v, w, dist, L.slip);
  }
  ivec3 step = whole(v, 0.9, 16777216.0); v = real(step, P24);
  Mat D; D.a = 4.0 * vec3(g.x.x, g.y.x, g.z.x); D.b = 4.0 * vec3(g.x.y, g.y.y, g.z.y);
  D.c = 4.0 * vec3(g.x.z, g.y.z, g.z.z);
  D.a = real(whole(D.a, 0.999, 8388608.0), P23); D.b = real(whole(D.b, 0.999, 8388608.0), P23);
  D.c = real(whole(D.c, 0.999, 8388608.0), P23);
  Sym b; b.d = real(s.stretch_d, P22); b.o = real(s.stretch_o, P22);
  Memory m = remember(D, b, float(s.volume) * P22, g.fill, L);
  s.stretch_d = whole(m.b.d, 3.9, 4194304.0); s.stretch_o = whole(m.b.o, 3.9, 4194304.0);
  s.volume = int(m.J * 4194304.0);
  s.pos = ivec3(s.pos.x + (step.x >> 4), s.pos.y + (step.y >> 4), s.pos.z + (step.z >> 4));
  b.d = real(s.stretch_d, P22); b.o = real(s.stretch_o, P22); D = ask(D, b, float(s.volume) * P22, L);
  s.grad_a = whole(D.a, 1.9, 8388608.0); s.grad_b = whole(D.b, 1.9, 8388608.0);
  s.grad_c = whole(D.c, 1.9, 8388608.0);
  s.move = whole(vec3(v.x, v.y - gravity, v.z), 0.9, 16777216.0);
  float T = float(s.heat) * P8; s.heat = int((T + 0.05 * (g.heat - T)) * 256.0);
  return s;
}
Seen seen(State s) {
  Seen o; o.pos = s.pos; o.v = real(s.move, P24); o.D.a = real(s.grad_a, P23); o.D.b = real(s.grad_b, P23);
  o.D.c = real(s.grad_c, P23);
  o.mass = float(s.mass) * P16; o.heat = float(s.heat) * P8; return o;
}
// The images of one particle: one per near wall, and one per pair or three of near walls that stand square to
// each other. Calls EMIT(image) for each.
#define IMAGES(s) { \
  vec3 at = place(s.pos); int near[3]; float dist[3]; int k = 0; \
  for (int i = 0; i < WALLS; i++) { \
    Wall w = wall(i); float d = dot3(w.n, at) - w.at; \
    if (d < 1.5 && k < 3) { near[k] = i; dist[k] = d; k = k + 1; } } \
  for (int m = 1; m < (1 << k); m++) { \
    Seen o = seen(s); bool square = true; \
    for (int i = 0; i < k; i++) if ((m >> i & 1) != 0) { \
      Wall w = wall(near[i]); \
      for (int j = 0; j < i; j++) if ((m >> j & 1) != 0) { \
        float c = dot3(w.n, wall(near[j]).n); if (c > 0.1 || c < -0.1) square = false; } \
      o = mirror(o, w, dist[i]); } \
    if (square) { EMIT(o) } } }
```

### `solver.comp`

The passes.

```glsl
#version 450
// solver.comp: one matter step in three passes: 1 cells, 2 nodes, 3 particles.
// PASS 0 enters all particles once at the start, PASS 4 forgets the lists of the last step.
#if PASS == 1
layout(local_size_x = 32) in;  // one group per used cell, one thread per node around it
#elif PASS == 2
layout(local_size_x = 4, local_size_y = 4, local_size_z = 4) in;
#else
layout(local_size_x = 64) in;
#endif
struct Entry { vec4 f, v, a, b, c; };  // place in the cell and mass; motion and heat; gradient
layout(std430, binding = 0) buffer States { ivec4 state[]; };  // 7 per particle: 25 whole numbers
layout(std430, binding = 1) buffer Entries { Entry entry[]; }; // particles, then their mirror images
layout(std430, binding = 2) buffer Nexts { int next[]; };      // next entry of the same cell
layout(std430, binding = 3) buffer Heads { int head[]; };      // first entry of a cell, -1: none
layout(std430, binding = 4) buffer Slots { int slot[]; };      // number of a used cell
layout(std430, binding = 5) buffer Used { int cells, images, pad0, pad1; int used[]; };
layout(std430, binding = 6) buffer Sums { ivec4 sum[]; };
// per used cell and node: momentum, mass | fill, heat
layout(std430, binding = 7) buffer Nodes { vec4 node[]; };     // motion, fill
layout(std430, binding = 8) buffer Heats { float warm[]; };
layout(push_constant) uniform Pc { int n; float gravity; };
#include "common.glsl"
#define NODE_V(i) node[i].xyz
#define NODE_FILL(i) node[i].w
#define NODE_HEAT(i) warm[i]
#include "solver.glsl"

State load(int i) {
  ivec4 a = state[i * 7], b = state[i * 7 + 1], c = state[i * 7 + 2], d = state[i * 7 + 3];
  ivec4 e = state[i * 7 + 4], f = state[i * 7 + 5], g = state[i * 7 + 6];
  return State(a.xyz, b.xyz, c.xyz, d.xyz, e.xyz, f.xyz, ivec3(c.w, d.w, e.w), a.w, b.w, g.x, g.y);
}
void store(int i, State s) {                        // mass and kind never change here
  state[i * 7] = ivec4(s.pos, s.volume); state[i * 7 + 1] = ivec4(s.move, s.heat);
  state[i * 7 + 2] = ivec4(s.grad_a, s.stretch_o.x); state[i * 7 + 3] = ivec4(s.grad_b, s.stretch_o.y);
  state[i * 7 + 4] = ivec4(s.grad_c, s.stretch_o.z); state[i * 7 + 5] = ivec4(s.stretch_d, 0);
}
// The only atomic operations of a step are here: one or two per entry.
void enter(int j, Seen o) {
  entry[j] = Entry(vec4(part(o.pos), o.mass), vec4(o.v, o.heat), vec4(o.D.a, 0.0), vec4(o.D.b, 0.0), vec4(o.D.c,
      0.0));
  int c = cell(o.pos), old = atomicExchange(head[c], j); next[j] = old;
  if (old < 0) { int s = atomicAdd(cells, 1); used[s] = c; slot[c] = s; }
}
#define EMIT(o) enter(n + atomicAdd(images, 1), o);

void main() {
  int id = int(gl_GlobalInvocationID.x);
#if PASS == 0
  if (id < n) { State s = load(id); enter(id, seen(s)); IMAGES(s) }
#elif PASS == 1  // cells: every thread adds up one node over the entries of its cell
  int s = int(gl_WorkGroupID.x), k = int(gl_LocalInvocationIndex); if (s >= cells || k >= 27) return;
  int a = k / 9, b = (k / 3) % 3, c = k % 3; vec3 at = vec3(float(a) - 0.5, float(b) - 0.5, float(c) - 0.5);
  ivec4 m0 = ivec4(0), m1 = ivec4(0);
  for (int j = head[used[s]]; j >= 0; j = next[j]) {
    Entry e = entry[j]; vec3 f = e.f.xyz, o = at - f;
    float w = pick(weights(f.x), a) * pick(weights(f.y), b) * pick(weights(f.z), c), m = w * e.f.w,
        q = m * 1048576.0;
    vec3 v = vec3(e.v.x + dot3(e.a.xyz, o), e.v.y + dot3(e.b.xyz, o), e.v.z + dot3(e.c.xyz, o));
    m0 += ivec4(int(q * v.x), int(q * v.y), int(q * v.z), int(q));
    m1.x += int(w * 131072.0); m1.y += int(m * e.v.w * 256.0);
  }
  sum[(s * 27 + k) * 2] = m0; sum[(s * 27 + k) * 2 + 1] = m1;
#elif PASS == 2  // nodes: add up the 27 cells around, divide
  ivec3 c = ivec3(gl_GlobalInvocationID); int i = (c.x * N + c.y) * N + c.z; ivec4 m0 = ivec4(0), m1 = ivec4(0);
  for (int k = 0; k < 27; k++) {
    ivec3 q = c + 1 - ivec3(k / 9, (k / 3) % 3, k % 3);
    if (any(lessThan(q, ivec3(0))) || any(greaterThan(q, ivec3(N - 1)))) continue;
    int s = slot[(q.x * N + q.y) * N + q.z]; if (s < 0) continue;
    int j = (s * 27 + k) * 2; m0 += sum[j]; m1.xy += sum[j + 1].xy;
  }
  if (m0.w <= 0) { node[i] = vec4(0.0); warm[i] = 0.0; return; }
  float r = exact_rcp(float(m0.w)); warm[i] = float(m1.y) * 4096.0 * r;
  node[i] = vec4(float(m0.x) * r, float(m0.y) * r, float(m0.z) * r, float(m1.x) * P20);
#elif PASS == 3  // particles: gather, law, move, enter the lists of the next step
  if (id >= n) return;
  Around g = gather(state[id * 7].xyz); State s = advance(load(id), g, gravity);
  store(id, s); enter(id, seen(s)); IMAGES(s)
#else  // forget the lists of the last step
  if (id < cells) { int c = used[id]; head[c] = -1; slot[c] = -1; }
#endif
}
```

### `check.cpp`

The same as plain loops.

```cpp
// check.cpp: the same solver.glsl compiled as C++, one plain loop after the other. Build:
//   c++ -std=c++20 -O2 -ffp-contract=off -fsingle-precision-constant check.cpp -o check && ./check 25
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <vector>
struct vec3 { float x, y, z; vec3() {} vec3(float a, float b, float c) : x(a), y(b), z(c) {} };
struct ivec3 { int x, y, z; ivec3() {} ivec3(int a, int b, int c) : x(a), y(b), z(c) {} };
static vec3 operator+(vec3 a, vec3 b) { return vec3(a.x + b.x, a.y + b.y, a.z + b.z); }
static vec3 operator-(vec3 a, vec3 b) { return vec3(a.x - b.x, a.y - b.y, a.z - b.z); }
static vec3 operator*(float s, vec3 a) { return vec3(s * a.x, s * a.y, s * a.z); }
static int floatBitsToInt(float f) { int i; memcpy(&i, &f, 4); return i; }
static float intBitsToFloat(int i) { float f; memcpy(&f, &i, 4); return f; }
#include "common.glsl"
static vec3 node_v[N * N * N]; static float node_fill[N * N * N], node_heat[N * N * N];
static int sum[N * N * N][6];
#define NODE_V(i) node_v[i]
#define NODE_FILL(i) node_fill[i]
#define NODE_HEAT(i) node_heat[i]
#include "solver.glsl"
#include "scene.h"

static void enter(Seen o) {
  int first = cell(ivec3(o.pos.x - 1048576, o.pos.y - 1048576, o.pos.z - 1048576));
  vec3 f = part(o.pos), wx = weights(f.x), wy = weights(f.y), wz = weights(f.z);
  for (int k = 0; k < 27; k++) {
    int a = k / 9, b = (k / 3) % 3, c = k % 3; vec3 e = vec3(a - 0.5, b - 0.5, c - 0.5) - f;
    float w = pick(wx, a) * pick(wy, b) * pick(wz, c), m = w * o.mass, q = m * 1048576.0;
    int *s = sum[first + (a * N + b) * N + c];
    vec3 v = vec3(o.v.x + dot3(o.D.a, e), o.v.y + dot3(o.D.b, e), o.v.z + dot3(o.D.c, e));
    s[0] += (int)(q * v.x); s[1] += (int)(q * v.y); s[2] += (int)(q * v.z); s[3] += (int)q;
    s[4] += (int)(w * 131072.0); s[5] += (int)(m * o.heat * 256.0);
  }
}
#define EMIT(o) enter(o);
int main(int argc, char **argv) {
  int ticks = argc > 1 ? atoi(argv[1]) : 2; std::vector<State> p = scene();
  for (int t = 1; t <= ticks; t++) {
    for (int k = 0; k < 6; k++) {
      memset(sum, 0, sizeof sum);
      for (State &s : p) { enter(seen(s)); IMAGES(s) }
      for (int i = 0; i < N * N * N; i++) {
        node_v[i] = vec3(0, 0, 0); node_fill[i] = node_heat[i] = 0; if (sum[i][3] <= 0) continue;
        float r = exact_rcp((float)sum[i][3]);
        node_v[i] = vec3((float)sum[i][0] * r, (float)sum[i][1] * r, (float)sum[i][2] * r);
        node_fill[i] = (float)sum[i][4] * P20; node_heat[i] = (float)sum[i][5] * 4096.0 * r;
      }
      for (State &s : p) s = advance(s, gather(s.pos), GRAVITY);
    }
    if (t == 1 || t == 2 || t == 10 || t == 25 || t == 60 || t == ticks) report(t, p);
  }
}
```

### `scene.h`

The scene, the hash and the report.

```cpp
// scene.h: a column of water falls on a hot floating block of rubber and a pile of sand; 25,536 particles.
// 9.81 m/s2 in cells per step of 1/360 s, for one step.
const float GRAVITY = 0.0012111111;
static void block(std::vector<State> &p, float x, float y, float z, int nx, int ny, int nz, int kind, float mass,
                  float heat) {
  for (int i = 0; i < nx; i++) for (int j = 0; j < ny; j++) for (int k = 0; k < nz; k++) {
    State s; memset(&s, 0, sizeof s);
    s.pos = ivec3((int)((x + 0.25 + i * 0.5) * 1048576.0), (int)((y + 0.25 + j * 0.5) * 1048576.0),
                  (int)((z + 0.25 + k * 0.5) * 1048576.0));
    s.stretch_d = ivec3(4194304, 4194304, 4194304); s.volume = 4194304; s.heat = (int)(heat * 256.0);
    s.mass = (int)(mass * 65536.0); s.kind = kind; p.push_back(s);
  }
}
static std::vector<State> scene() {
  std::vector<State> p; block(p, 4, 4, 4, 16, 28, 48, 0, 1.0, 300);
  block(p, 18, 14, 6, 12, 12, 12, 1, 0.625, 600); block(p, 18, 4, 18, 12, 16, 12, 2, 1.875, 300); return p;
}
static uint64_t mix(uint64_t h) {
  h ^= h >> 33; h *= 0xff51afd7ed558ccdULL; h ^= h >> 33; h *= 0xc4ceb9fe1a85ec53ULL; return h ^ (h >> 33);
}
// The sum of all particle hashes does not depend on their order.
static void report(int tick, const std::vector<State> &p) {
  uint64_t all = 0;
  double height[3] = {0, 0, 0}, squeeze = 0, count[3] = {0, 0, 0}, fast = 0, out = 0;
  for (const State &s : p) {
    const int *w = (const int *)&s; uint64_t h = 7; for (int i = 0; i < 25; i++) h = mix(h ^ (uint32_t)w[i]);
    all += h;
    height[s.kind] += s.pos.y / 1048576.0 - 3; count[s.kind]++;
    if (s.kind == 0) squeeze += s.volume / 4194304.0;
    double v = 0; const int *m = &s.move.x; for (int i = 0; i < 3; i++) v += m[i] * (double)m[i];
    if (v > fast) fast = v;
    vec3 at = place(s.pos);
    for (int i = 0; i < WALLS; i++) { Wall w = wall(i); double d = dot3(w.n, at) - w.at; if (-d > out) out = -d; }
  }
  printf("tick %3d  hash %016llx  heights water %.3f rubber %.3f sand %.3f  water volume %.3f  "
         "fastest %.2f m/s  deepest in a wall %.4f cells\n", tick, (unsigned long long)all,
         height[0] / count[0], height[1] / count[1], height[2] / count[2], squeeze / count[0],
         __builtin_sqrt(fast) / 16777216.0 * 360 / 16, out);
}
```

### `exact.py`

The exact pass. The real one is C, in `native/exact/`, and works on the binary form.

```python
#!/usr/bin/env python3
"""exact.py in.spvasm out.spvasm: makes a compute shader exact (planning version of native/exact/).
Every single float operation is marked "do not merge or reorder", rounding to even is asked for, and every
operation whose result Vulkan does not fix is refused. The input is the plain output of glslang."""
import re, sys
# "Correctly rounded" in Vulkan:
EXACT = {'OpFAdd', 'OpFSub', 'OpFMul', 'OpVectorTimesScalar', 'OpFNegate'}
REFUSED = {'OpFDiv', 'OpFRem', 'OpFMod', 'OpDot', 'OpMatrixTimesVector', 'OpVectorTimesMatrix',
           'OpMatrixTimesMatrix', 'OpMatrixTimesScalar', 'OpOuterProduct', 'OpQuantizeToF16',
           'OpImageSampleExplicitLod'}
ALLOWED_CALLS = {'FAbs', 'SAbs', 'SMin', 'SMax', 'UMin', 'UMax', 'SClamp', 'UClamp',
                 'FindILsb', 'FindSMsb', 'FindUMsb'}
lines = open(sys.argv[1]).read().split('\n'); marks, errors, main = [], [], None
for l in lines:
    if m := re.match(r'\s*(%\w+) = (Op\w+)', l):
        if m[2] in EXACT: marks.append(f'OpDecorate {m[1]} NoContraction')
        if m[2] in REFUSED: errors.append(l.strip())
    if (m := re.search(r'OpExtInst \S+ \S+ (\w+)', l)) and m[1] not in ALLOWED_CALLS:
        errors.append(l.strip())
    if m := re.search(r'OpEntryPoint GLCompute (%\w+)', l): main = m[1]
if errors: sys.exit('not exact:\n  ' + '\n  '.join(errors[:10]))
out, moded, decorated = [], False, False
for l in lines:
    if not decorated and re.match(r'\s*Op(Member)?Decorate ', l): out += marks; decorated = True
    out.append(l)
    if re.match(r'\s*OpCapability Shader', l):
        out += ['OpCapability RoundingModeRTE', 'OpExtension "SPV_KHR_float_controls"']
    if re.match(r'\s*OpExecutionMode ', l) and not moded:
        out.append(f'OpExecutionMode {main} RoundingModeRTE 32'); moded = True
open(sys.argv[2], 'w').write('\n'.join(out)); print(len(marks), 'operations made exact')
```
