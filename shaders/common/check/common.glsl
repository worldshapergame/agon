// From docs/plans/ws4-solver-prototype.md, word for word: the reference scene of the self-test (docs/ARCHITECTURE.md §11 rule 9).
// common.glsl: the small world of the test, once for both sides: a box of 26 cells with a slope in one corner.
// Cells per side of the grid, and walls.
const int N = 32, WALLS = 7;
const float P8 = 0.00390625, P16 = 0.0000152587890625, P20 = 0.00000095367431640625;
const float P22 = 0.0000002384185791015625, P23 = 0.00000011920928955078125, P24 = 0.000000059604644775390625;
vec3 part(ivec3 p) {
  return vec3(float(p.x & 1048575) * P20, float(p.y & 1048575) * P20, float(p.z & 1048575) * P20);
}
int cell(ivec3 p) { return ((p.x >> 20) * N + (p.y >> 20)) * N + (p.z >> 20); }
