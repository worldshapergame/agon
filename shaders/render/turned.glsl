// shaders/render/turned.glsl (WS6): what a pixel keeps besides its images when its surface is seen through glass or water or
// in a mirror. Written and read for such pixels only: their distance has a minus sign.
#ifndef AGON_RENDER_TURNED
#define AGON_RENDER_TURNED
struct Turned {
    float x, y, z;       // where the surface is, whose light comes here
    uint way;            // the way the eye's light goes when it gets there
    float first;         // how far it is to the first face, if that mirrors something else (0: it does not)
    uint first_way;      // out of that face
    uint first_look;     // 12 bits; above them what clear thing the surface lies in, plus one
};
layout(std430, binding = AT_TURNED) buffer TurnedPixels { Turned turned_pixels[]; };
#endif
