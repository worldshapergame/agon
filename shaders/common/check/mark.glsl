// shaders/common/check/mark.glsl (WS1): letters and boxes of the page "Check this phone". src/gfx/check.goose fills them.
#include "../screen.glsl"
struct Mark {                                            // layout: gfx.CheckMark
    vec2 at, size;                              // upper left corner and size, logical points
    uint glyph, colour;                         // 0: a box, else a letter; red in the lowest byte
    float unit, thick;                          // letter: points per unit of its grid, half width of a stroke in units; box: thick is the radius
};
layout(std430, binding = AT_CHECK + 12) readonly buffer Marks { Mark mark[]; };
layout(push_constant) uniform Part { vec4 clip; uint first, count; } part;        // left, top, right, bottom: nothing is drawn beyond; which marks. layout: gfx.CheckPart
