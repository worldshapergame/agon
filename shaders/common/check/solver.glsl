// From docs/plans/ws4-solver-prototype.md, word for word: the reference scene of the self-test (docs/ARCHITECTURE.md §11 rule 9).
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
