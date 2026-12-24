// shaders/matter/law.glsl (WS4): the one law. What a bit of matter asks its surroundings to do, and what it keeps.
// docs/ARCHITECTURE.md §4.3. Used by awake particles here and by the bonds of solids in shaders/solid (WS5).
//
// Strict 32-bit decimals: only + - *, comparisons and bit casts, each rounded on its own, in the written order.
// All numbers are in cells and steps of the level. There is no list of materials and no list of break types: water,
// rubber, sand, iron and glass differ only in the numbers of struct Law, which come from the recipe (matter::resolve).
#ifndef AGON_MATTER_LAW
#define AGON_MATTER_LAW
#include "../common/exact.glsl"

struct Mat { vec3 a, b, c; };                           // three rows
struct Sym { vec3 d, o; };                              // xx yy zz, then xy xz yz

struct Law {
    float room;               // cells that a unit of mass fills at rest
    float shape;              // how much of a wrong shape one step takes back
    float press;              // the push for every share of volume that is missing
    float flow;               // a liquid: share of the shear motion that one step takes away. A solid: above 0 its springing dies out, by this much; below 0
                              // it gives back so much more than the grid leaves it (see springs)
    float yield_, grow;       // most stretch it can carry before it stays bent; more of it for every share of pressure
    float pull;               // largest volume: 1 when it cannot pull together
    float slip;               // friction at walls
    float crack, open;        // stretch where it begins to crack; how fast the crack opens from there
    float tire;               // what every load leaves behind
    float help;               // how much pressure helps against cracking
    float split;              // above 0: it has a fibre, and is so much weaker across it. Below 0: it is brittle, and cracks from a blow of more than this speed (see blow)
    float tough;              // damage for each bit of lasting stretch
    float melt, melt_range;   // temperature where melting begins; 1 / its width
    float expand;             // growth for every kelvin above 293.15 K
    float boil, gas;          // above this temperature it is a gas; cells that a unit of mass then fills for every kelvin
    float thin;               // flow, when it is molten
    float drag;               // share of its motion that a gas loses to the air around it in one step; 0: not a gas
};

const float THIRD = 0.33333334;
const float FOLLOW = 0.05;    // how fast the remembered volume of loose matter follows the measured one
const float IN_PIECES = 0.99;    // damage from which on a bit is a loose piece. Not 1: it is kept as a whole number, and the largest is 0.99999
const float STRETCHED = 0.1; // share of volume by which a whole solid may be larger than the grid sees it
const float DAMP = 0.33333334;// takes ringing out of the volume
const float AIR = 0.0096;     // 8 x density of air, relative to water: what everything is lighter by
const float TINY = 0.00390625;// mass below which hot matter is a gas. More than that boils away little by little: it would fill a room at once
const float CALM = 0.3, CALM_BELOW = 10000.0;           // slow liquid is thicker: below 1/100 cell per step (1 / its square)

float mean(Mat m) { return (m.a.x + m.b.y + m.c.z) * THIRD; }
Mat plus(Mat m, float s) { m.a.x = m.a.x + s; m.b.y = m.b.y + s; m.c.z = m.c.z + s; return m; }
Mat scaled(Mat m, float s) { m.a = s * m.a; m.b = s * m.b; m.c = s * m.c; return m; }
Sym shifted(Sym s, float by) { s.d = vec3(s.d.x + by, s.d.y + by, s.d.z + by); return s; }
float size2_of(Sym e) { return exact_dot(e.d, e.d) + 2.0 * exact_dot(e.o, e.o); }

// (1 + G) b (1 + G)^T, divided by its mean stretch: how the shape looks after this motion.
Sym stretched(Mat G, Sym b) {
    G = plus(G, 1.0);
    vec3 x = vec3(b.d.x, b.o.x, b.o.y), y = vec3(b.o.x, b.d.y, b.o.z), z = vec3(b.o.y, b.o.z, b.d.z);
    vec3 p = G.a.x * x + G.a.y * y + G.a.z * z, q = G.b.x * x + G.b.y * y + G.b.z * z, r = G.c.x * x + G.c.y * y + G.c.z * z;
    Sym o;
    o.d = vec3(exact_dot(p, G.a), exact_dot(q, G.b), exact_dot(r, G.c));
    o.o = vec3(exact_dot(p, G.b), exact_dot(p, G.c), exact_dot(q, G.c));
    float t = (o.d.x + o.d.y + o.d.z) * THIRD;
    t = exact_rcp(t < 0.0625 ? 0.0625 : t);
    o.d = t * o.d; o.o = t * o.o;
    return o;
}
// Product of two symmetric matrices that commute.
Sym times(Sym a, Sym b) {
    vec3 a0 = vec3(a.d.x, a.o.x, a.o.y), a1 = vec3(a.o.x, a.d.y, a.o.z), a2 = vec3(a.o.y, a.o.z, a.d.z);
    vec3 b0 = vec3(b.d.x, b.o.x, b.o.y), b1 = vec3(b.o.x, b.d.y, b.o.z), b2 = vec3(b.o.y, b.o.z, b.d.z);
    Sym r;
    r.d = vec3(exact_dot(a0, b0), exact_dot(a1, b1), exact_dot(a2, b2));
    r.o = vec3(exact_dot(a0, b1), exact_dot(a0, b2), exact_dot(a1, b2));
    return r;
}
// One step toward the inverse square root: 1.5 - 0.5 k.
Sym toward(Sym k) { return Sym(vec3(1.5 - 0.5 * k.d.x, 1.5 - 0.5 * k.d.y, 1.5 - 0.5 * k.d.z), -0.5 * k.o); }

// ---- the numbers at this temperature and with this damage ------------------------------------------------------------
float melted(Law l, float heat) {
    float t = (heat - l.melt) * l.melt_range;
    return t < 0.0 ? 0.0 : t > 1.0 ? 1.0 : t;
}
// Heat takes the shape away until only a liquid is left. A liquid pushes harder: it has no shape to hold it together.
// Above the boiling point only its volume is left, and that follows the temperature.
Law law_warm(Law l, float heat, float mass) {
    float t = melted(l, heat), cold = 1.0 - t;
    l.room = l.room * (1.0 + l.expand * (heat - 293.15));
    l.shape = l.shape * cold; l.yield_ = l.yield_ * cold; l.crack = l.crack * (1.0 - 0.75 * t);
    if (t >= 1.0) { l.press = 3.0; l.pull = 1.0; l.slip = 0.0; l.flow = l.thin; }
    if (heat >= l.boil && (l.boil <= 0.0 || mass < TINY)) {
        l.room = l.gas * heat; l.shape = 0.0; l.press = 1.0; l.pull = 1.0; l.slip = 0.0; l.flow = 0.02; l.drag = 0.05;
    }
    return l;
}
// Weight, less what the air around it weighs. Hot gas rises.
float law_weight(Law l, float J) { return (l.shape == 0.0 ? J : 1.0) * (1.0 - AIR * l.room); }

// What a solid does with the work that was put into it. works: what its stress does in this step, above 0 while it springs back; stress2: square of that stress.
// A step can only hold solids that are thousands of times softer than iron or stone. A real block rings for less than a hundredth of a second after a blow; so soft
// it would swing for seconds, and everybody would see it. So its springing dies out (flow above 0): its stress is smaller while it springs back, by at
// most this share. Not larger while it is pressed: a step could not hold that, and a blow would not crack it any more.
// Rubber really is soft, and it really gives back more than half (flow below 0). But bits and grid lose that by handing the motion to and fro. So while it springs
// back it pushes harder. Only while it is pressed, and pressed far more than its own weight does: or it would never lie still.
const float LOSES = 0.6, WEAK = 0.0015, STRONG = 278.0;   // squares of stresses: what a layer or two of its own weight cause; 1 / what a hop of 6 cm does
float springs(float works, float stress2, float push, float flow) {
    if (flow < 0.0) {
        if (works <= 0.0 || push <= 0.0) return 0.0;
        float k = (stress2 - WEAK) * STRONG;
        return k > 0.0 ? -flow * (k > 1.0 ? 1.0 : k) : 0.0;
    }
    if (works <= 0.0 || stress2 < 1.0e-10) return 0.0;
    float k = -flow * works * exact_rcp(stress2);
    return k < -LOSES ? -LOSES : k;
}

// ---- before the grid: what this bit asks for ------------------------------------------------------------------------
// slow: square of its own motion. The answer replaces the gradient of the motion that it hands to the grid.
Mat law_ask(Mat G, Sym b, float J, float damage, Law l, float slow) {
    Mat D = G;
    float push = l.press * (exact_rcp(J) - 1.0), wide = G.a.x + G.b.y + G.c.z;
    if (push < 0.0) push = push * (1.0 - damage);       // a crack cannot pull
    float held_ = push;
    push = push - DAMP * wide;
    if (l.shape > 0.0) {
        // Y becomes 1 / square root of the shape after this motion: what would undo the shear. Two steps are enough.
        Sym B = stretched(G, b), Y = toward(B);
        Y = shifted(times(Y, toward(times(B, times(Y, Y)))), -1.0);
        Mat F = plus(G, 1.0), R;
        R.a = Y.d.x * F.a + Y.o.x * F.b + Y.o.y * F.c;
        R.b = Y.o.x * F.a + Y.d.y * F.b + Y.o.z * F.c;
        R.c = Y.o.y * F.a + Y.o.z * F.b + Y.d.z * F.c;
        R = plus(R, -mean(R));
        if (l.flow != 0.0 && damage < IN_PIECES) {          // springs back more, or less, than it was pressed; not rubble, that slides
            float more = springs(held_ * wide + l.shape * (exact_dot(R.a, G.a) + exact_dot(R.b, G.b) + exact_dot(R.c, G.c)),
                3.0 * held_ * held_ + l.shape * l.shape * (exact_dot(R.a, R.a) + exact_dot(R.b, R.b) + exact_dot(R.c, R.c)), held_, l.flow);
            push = push + more * held_; R = scaled(R, 1.0 + more);
        }
        D.a = D.a + l.shape * R.a; D.b = D.b + l.shape * R.b; D.c = D.c + l.shape * R.c;
    }
    float f = l.shape > 0.0 ? 0.0 : l.flow;
    if (l.shape == 0.0) { float s = 1.0 - slow * CALM_BELOW; if (s > 0.0) f = f + CALM * s; }
    if (f > 0.0) {
        if (f > 1.0) f = 1.0;
        float s = mean(D), h = 0.5 * f, xy = h * (D.a.y + D.b.x), xz = h * (D.a.z + D.c.x), yz = h * (D.b.z + D.c.y);
        D.a = vec3(D.a.x - f * (D.a.x - s), D.a.y - xy, D.a.z - xz);
        D.b = vec3(D.b.x - xy, D.b.y - f * (D.b.y - s), D.b.z - yz);
        D.c = vec3(D.c.x - xz, D.c.y - yz, D.c.z - f * (D.c.z - s));
    }
    return plus(D, push);
}

// Loose grains: they hold a shape only while something presses on them. How far they came apart stands where solids keep their damage. Without that
// a heap would push itself apart for ever: every little tremble opens it for nothing and closes it against pressure.
const float LOOSE = 1.15;
bool is_grains(Law l) { return l.shape > 0.0 && l.pull < 2.0; }

// ---- after the grid: what stays of the motion that really happened -------------------------------------------------------
struct Kept { Sym b; float J, damage; };
// fill: how full its surroundings are, measured on the grid; below 0: not measured in this step. fibre: direction of the fibre, length 1.
Kept law_keep(Mat G, Kept k, float fill, vec3 fibre, Law l, float follow) {
    float grown = 1.0 + (G.a.x + G.b.y + G.c.z);
    bool grains = is_grains(l), loose = grains || l.pull <= 1.0 || k.damage >= IN_PIECES;
    float back = k.J;
    k.J = k.J * grown;
    if (grains && k.J < back) {                          // first the grains close up again, then they push
        back = back - k.J;
        if (back > k.damage) back = k.damage;
        k.J = k.J + back; k.damage = k.damage - back;
    }
    if (loose) {
        if (fill >= 0.0) {
            // Grains only when they are pressed too close: else the pressure that friction needs would leak away.
            float off = grown * exact_rcp(fill < 0.0625 ? 0.0625 : fill) - k.J;
            if (l.shape == 0.0 || off < 0.0) k.J = k.J + (FOLLOW * follow) * off;
        }
        if (k.J > 1.0 && !grains) k.J = 1.0;
    } else if (fill > 0.0 && k.J > 1.0 + STRETCHED) {
        // A solid that rings after a blow: a few of its particles add up small errors of the grid until they believe that they are twice as large,
        // though they lie where they always lay. That would crack iron. What nobody can see around it is forgotten again.
        float off = grown * exact_rcp(fill < 0.0625 ? 0.0625 : fill) + STRETCHED - k.J;
        if (off < 0.0) k.J = k.J + 0.5 * off;
    }
    if (k.J > l.pull) {
        if (grains) { k.damage = k.damage + (k.J - l.pull); if (k.damage > 0.9) k.damage = 0.9; }
        k.J = l.pull;
    }
    if (k.J < 0.25) k.J = 0.25;
    if (l.shape == 0.0) { k.b = Sym(vec3(1.0), vec3(0.0)); k.damage = 0.0; return k; }

    Sym e = shifted(stretched(G, k.b), -1.0);
    float size2 = size2_of(e), pressed = k.J < 1.0 ? exact_rcp(k.J) - 1.0 : 0.0, load2 = size2;
    if (l.split > 0.0) {
        // Along the fibre it is strong. The rest of the stretch counts more, so cracks run along the fibre.
        vec3 t = vec3(e.d.x * fibre.x + e.o.x * fibre.y + e.o.y * fibre.z, e.o.x * fibre.x + e.d.y * fibre.y + e.o.z * fibre.z,
                      e.o.y * fibre.x + e.o.z * fibre.y + e.d.z * fibre.z);
        float along = exact_dot(t, fibre), a2 = 1.5 * along * along, rest = size2 - a2;
        if (rest > 0.0) load2 = a2 + rest * l.split;
    }
    float size = size2 > 1.0e-12 ? size2 * exact_rsq(size2) : 0.0, load = load2 == size2 ? size : load2 * exact_rsq(load2);
    float most = l.yield_;
    if (grains && fill >= 0.0) {                        // too far apart to touch: they neither push nor cling
        float apart = (exact_rcp(fill < 0.0625 ? 0.0625 : fill) - LOOSE) * 2.0;
        if (apart > 0.0) {
            if (apart > 1.0) apart = 1.0;
            k.J = k.J + (apart * 0.25) * (1.0 - k.J); pressed = k.J < 1.0 ? exact_rcp(k.J) - 1.0 : 0.0;
            if (k.damage < 0.5 * apart) k.damage = 0.5 * apart;
            most = most * (1.0 - apart);
        }
    }
    if (l.open > 0.0) {
        // Pressure closes cracks, pulling apart opens them. What the load is over the limit opens the crack by as much, and
        // an open crack carries less: so the stretch gathers in the weakest place and runs from there by itself.
        // A little growth does not count: when a corner lands, the grid lets the layer above it seem 4 % larger, though it is pressed.
        float grown = k.J - 1.0;
        if (grown > 0.0) grown = grown > 0.05 ? grown - 0.05 : 0.0;
        float limit = l.crack - l.help * grown;
        if (limit < 0.0) limit = 0.0;
        if (l.tire > 0.0 && load > 0.5 * limit) {
            float before2 = size2_of(shifted(k.b, -1.0)), before = before2 > 1.0e-12 ? before2 * exact_rsq(before2) : 0.0;
            if (size > before) k.damage = k.damage + l.tire * (size - before);
        }
        float over = load - (1.0 - k.damage) * limit;
        if (over > 0.0) k.damage = k.damage + l.open * over;
        if (k.damage > 1.0) k.damage = 1.0;
        float left = (1.0 - k.damage) * limit;
        if (load > size) left = left * size * exact_rcp(load);
        if (left < most) most = left;
    }
    most = most + l.grow * pressed;
    if (most > 1.4) most = 1.4;
    if (size > most) {                                  // what is over the limit stays as lasting deformation
        float s = most * exact_rcp(size);
        e.d = s * e.d; e.o = s * e.o;
        k.damage = k.damage + l.tough * (size - most);
        if (k.damage > 1.0) k.damage = 1.0;
    }
    k.b = shifted(e, 1.0);
    return k;
}
// ---- a blow: how thick glass cracks -------------------------------------------------------------------------------------------
// What stops at once is pressed with density x speed of sound x speed, however thick it is. A scratch in it is pulled apart by as much as presses on it (Kirsch), so
// glass cracks from strength / (density x speed of sound) on: 44 MPa / (2500 kg/m3 x 5600 m/s) = 3.1 m/s, a fall of half a metre (matter::resolve). The law
// above never sees that: it knows the mean stretch, and in a flat fall that is all pressure. The crack runs along the blow (axial splitting), at 1500 m/s, so
// through the whole block in one step. That is why every bit finds out by itself, from its place alone, whether it lies on one.
// How hard the blow was: a bit keeps its motion from before it in the word that has the fibre in other materials, three times 10 bits in 1/511 cell per step, and
// the bit 30 as a sign that there is something. It forgets one unit per step, 16 m/s2: more than a fall brings, and next to nothing in the 3 to 5 steps that a
// jump takes on the grid.
// The wave that runs into the block has half of (the jump in speed + speed of sound x pressing together). In the middle these two are alike, at a free
// surface the jump is twice as large and nothing is pressed: so the sum is the same everywhere. What only lies under a heavy load has no jump, and it does not count.
// The grid shows a little less of it: 0.94 of the speed in the second layer of a block, 0.75 to 0.82 in those above, whatever the height (measured: falls from 0.25 to 2 m).
// So a crack begins low in the block a little below the real height, and has run through all of it a little above it. In the lowest layer it shows 0.64, for the
// ground takes the push there, and not the bits.
const float SHOWN = 1.2987013, SHOWN_LOW = 1.6129032;       // 1 / 0.77, 1 / 0.62
// How many cracks: the scratches that begin to run grow as the 7th power of the stress (Weibull; 7 for window glass, ASTM E1300). One for every 25 cm just at the limit:
// so long are the panes between the rollers that the strength is measured with (20 cm, EN 1288-3). With every doubling of their number the next family
// joins in: along one side, along the other, then both twice as close. No closer than 12.5 cm: a crack is one bit wide here, and the pieces between them shall stay
// larger than the 5 cm that the recipe gives as its grain.
const float PER = 0.25;       // one in four cells
bool on_plane(float s, float per, float wide) { s = per * s + 1024.0; s = s - float(int(s)); return s < per * wide; }
bool blow(vec3 v, inout int extra, float J, Law l, bool lands, vec3 at_, uint dice) {
    vec3 now = 511.0 * vec3(v.x < -1.0 ? -1.0 : v.x > 1.0 ? 1.0 : v.x, v.y < -1.0 ? -1.0 : v.y > 1.0 ? 1.0 : v.y, v.z < -1.0 ? -1.0 : v.z > 1.0 ? 1.0 : v.z);
    vec3 was = (extra & 0x40000000) == 0 ? now : vec3(float(extra << 22 >> 22), float(extra << 12 >> 22), float(extra << 2 >> 22)), jump = now - was;
    vec3 goes;
    for (int k = 0; k < 3; k++) goes[k] = jump[k] < -1.0 ? -1.0 : jump[k] > 1.0 ? 1.0 : jump[k];
    ivec3 keeps = near(was + goes) & 1023;
    extra = 0x40000000 | keeps.x | keeps.y << 10 | keeps.z << 20;
    float j2 = 0.0000038296846 * exact_dot(jump, jump), least_ = l.split * l.split;                     // 1 / 511^2
    if (j2 <= least_ * 0.25) return false;               // most of the time: at rest, or falling
    float faster = j2 * exact_rsq(j2), c2 = 0.25 * l.press + 0.16666667 * l.shape, pressed = J < 1.0 ? (exact_rcp(J) - 1.0) * (c2 * exact_rsq(c2)) : 0.0;
    float hard = 0.5 * (lands ? SHOWN_LOW : SHOWN) * (faster + (pressed < faster ? pressed : faster));
    if (hard <= -l.split) return false;
    float r = hard * exact_rcp(-l.split), r2 = r * r, many = r2 * r2 * r2 * r;
    // Along the blow: the axis that it follows most. The planes are turned around it and moved, for each piece differently.
    vec3 j = abs(jump);
    int k = j.y >= j.x && j.y >= j.z ? 1 : j.x >= j.z ? 0 : 2;
    float x = k == 0 ? at_.y : at_.x, y = k == 2 ? at_.y : at_.z;
    float turn = float(dice & 1023u) * 0.0009765625 - 0.5, n = exact_rsq(1.0 + turn * turn), c = n, s = n * turn;           // up to 27 degrees to either side
    float wide = 0.5 * (c + abs(s));                    // one layer of bits, so that no two bits touch across it
    float a = c * x + s * y + float(dice >> 10 & 1023u) * 0.00390625, b = c * y - s * x + float(dice >> 20 & 1023u) * 0.00390625;
    return on_plane(a, many < 4.0 ? PER : 2.0 * PER, wide) || (many >= 2.0 && on_plane(b, many < 8.0 ? PER : 2.0 * PER, wide));
}
// The fibre turns with the matter.
vec3 law_fibre(Mat G, vec3 f) {
    f = vec3(f.x + exact_dot(G.a, f), f.y + exact_dot(G.b, f), f.z + exact_dot(G.c, f));
    return exact_rsq(exact_dot(f, f) + 1.0e-12) * f;
}

#endif
