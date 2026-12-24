// shaders/render/looks.glsl (WS6): the table of looks. One is 64 bytes: 32 numbers of 16 bits (render::packed_look). Every surface needs the first
// 32 bytes; what only metals and clear things have, and what only glowing ones have, is read for those alone. (A phone's chip reads 16 bytes at once.
// With 128 bytes for each, this table was two thirds of all that the pass for the pixels' light read.)
#ifndef AGON_RENDER_LOOKS
#define AGON_RENDER_LOOKS
#include "common.glsl"

struct Look {                      // one recipe as light sees it; render::Look has the same fields
    Bands give;                    // matt: what comes back of each wavelength; metal: the same of light falling straight on it
    Bands more;                    // metal: how much less than Schlick's curve comes back near the edge; clear: what a metre takes, as e^-this
    vec4 body;                     // how many times slower light goes in it, at 542.5 nm; how many times as much as window glass it parts light; roughness; how much of it is metal
    vec4 face;                     // what a clear face gives back straight on; its parts of Hoffman's term and of `besides`; 1: light goes through
    Bands glow;                    // light it gives off itself
};
layout(std430, binding = AT_LOOKS) readonly buffer Looks { uvec4 look_words[]; };          // four for each: give; body and face; more; glow

vec4 halves(uvec2 w) { return vec4(unpackHalf2x16(w.x), unpackHalf2x16(w.y)); }
Bands bands_in(uint word) { uvec4 w = look_words[word]; return Bands(halves(w.xy), halves(w.zw)); }
Bands give_of(uint look) { return bands_in(look * 4u); }
Bands more_of(uint look) { return bands_in(look * 4u + 2u); }
float index_at(uint look) { return 1.0 + unpackHalf2x16(look_words[look * 4u + 1u].x).x; }
Look look_of(uint look) {
    Look k;
    uvec4 w = look_words[look * 4u + 1u];
    k.give = give_of(look);
    k.body = halves(uvec2(w.x, w.y & 0xFFFF7FFFu));
    k.body.x += 1.0;
    k.face = halves(w.zw);
    k.more = k.glow = bands(0.0);
    if (k.body.w > 0.0 || k.face.w > 0.5) k.more = more_of(look);
    if ((w.y & 0x8000u) != 0u) k.glow = bands_in(look * 4u + 3u);
    return k;
}
#endif
