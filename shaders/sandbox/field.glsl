// shaders/sandbox/field.glsl (sandbox): how full the tray is, once per cell: made anew for every picture by field.comp, read by the shaders of the blobs.
// With it neighbouring blobs get one common surface: they know where the matter around them ends, and which way that surface looks.
#ifndef SANDBOX_FIELD
#define SANDBOX_FIELD
#include "../common/bindings.glsl"
#define AT_GRID (AT_PICTURE + 3)
#define AT_FIELD (AT_PICTURE + 4)
const ivec3 NODES = ivec3(28, 44, 24);                    // as in src/sandbox/picture.goose
const vec3 CORNER = vec3(-2.0, -1.0, -3.0);               // where node 0 lies, in cells of the tray; one node per cell
const vec3 TRAY = vec3(24.0, 40.0, 18.0);
const int ALL = NODES.x * NODES.y * NODES.z;               // grid[]: per node how much matter (16 bits) and how much gas (16 bits); behind all of these, how much heat above WARM; behind these, how much of the matter is cracked
const float WARM = 700.0;                                 // kelvin
int node_of(ivec3 n) { return (n.z * NODES.y + n.y) * NODES.x + n.x; }
vec3 field_at(vec3 p) { return (p - CORNER + 0.5) / vec3(NODES); }                     // p in cells of the tray
// The same for the tray itself: its middle and half its size, with a tenth of a cell more; and the floor, in cells from the edge of the picture
const vec3 MIDDLE = (0.5 * TRAY - CORNER + 0.5) / vec3(NODES), HALF = (0.5 * TRAY + 0.1) / vec3(NODES);
const float FLOOR = 0.5 - CORNER.y;
const vec3 SHADES = vec3(0.05, 0.20, -0.03);               // how much lighter a surface is that looks along x, y, z
// xyz: where it gets fuller, per cell; w: how full (1: as full as water at rest). In the picture these are four numbers of 8 bits: a phone reads that at full speed
vec4 packed(vec4 f) { return vec4(clamp(f.xyz, -0.75, 0.75) * 0.66 + 128.0 / 255.0, f.w * 0.5); }
vec4 unpacked(vec4 t) { return vec4((t.xyz - 128.0 / 255.0) * (1.0 / 0.66), t.w * 2.0); }
#endif
