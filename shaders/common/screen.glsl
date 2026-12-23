// shaders/common/screen.glsl (WS1): for the vertex shaders of the one render pass (final picture, UI).
// A phone's display may be turned against the way it is held. The last pass draws already turned, so that the phone needs
// no extra copy (docs/ARCHITECTURE.md §5.1). A shader never has to know: it places things as the player sees them.
#ifndef AGON_SCREEN
#define AGON_SCREEN
#include "bindings.glsl"

layout(std430, binding = AT_SCREEN) readonly buffer AgonScreen {
    vec4 turn;         // the turn as a 2 x 2 matrix
    vec2 size;         // pixels, upright
    vec2 points;       // logical points, upright
} agon_screen;

// p: 0 to 1 from the upper left corner of the upright screen.
vec4 on_screen(vec2 p) {
    vec2 q = p * 2.0 - 1.0;
    return vec4(q.x * agon_screen.turn.xy + q.y * agon_screen.turn.zw, 0.0, 1.0);
}

// For fragment shaders: gl_FragCoord.xy is turned like the display. This is the same pixel on the upright screen, counted
// from its upper left corner.
vec2 upright(vec2 pixel) {
    vec2 turned = agon_screen.turn.x != 0.0 ? agon_screen.size : agon_screen.size.yx;
    vec2 q = pixel / turned * 2.0 - 1.0;
    return (vec2(dot(q, agon_screen.turn.xy), dot(q, agon_screen.turn.zw)) * 0.5 + 0.5) * agon_screen.size;
}

#endif
