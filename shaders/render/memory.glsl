// Ported from Specter (MIT, Copyright (c) 2026 Specter contributors) — shaders/cells.slang, learn.slang: the idea, not the lines
//
// shaders/render/memory.glsl (WS6): remembered light. A patch is one of 6 sides in a cube of space: 0.25 m wide near the eye,
// twice as wide with each doubling of the distance, and a little more far away. It holds the light that arrives there, by eight wavelengths, but for the
// sun's; of the sun it holds which share is seen. (Under water the sun's light is in it too, as water changes its colour and its way; then it holds which
// share of all its light that is.) A ray that ends on a surface reads it instead of going on, so light goes
// from bounce to bounce, frame after frame. Patches are made where a ray asks for one, look around themselves (learn.comp),
// and are forgotten when nobody asks.
//
// They lie in a hash table: buckets of 8 keys, then 2 x 4 words for each patch. Four words are read as quickly as one. When WS3's
// pages can hold light, they go there.
#ifndef AGON_RENDER_MEMORY
#define AGON_RENDER_MEMORY
#include "common.glsl"
#include "random.glsl"

const uint PATCHES = 131072u, NO_PATCH = 0xFFFFFFFFu;
const float PATCH_NEAR = 8.0;                  // metres: up to here patches are the smallest
layout(std430, binding = AT_MEMORY) buffer Memory {
    uint patches_known, patches_asked;         // how many there were at the last count; how many are counted so far
    uint new_known, new_asked;                 // the same of those that have not looked around yet
    Bands open_sky;                            // the light of the whole sky on level ground, over pi: stands in where nothing is remembered yet
    uvec4 patch_keys[PATCHES / 4u];            // two of these are a bucket; 0: free
    uvec4 patch_light[PATCHES];                // light in three; sun, looks so far, last asked
    uvec4 patch_place[PATCHES];                // cube xy; cube z, level, side; place and normal; the clear thing in front of it, plus one
};

struct Patch { ivec3 cube; int level; uint side; bool wet; };           // wet: it lies in something clear. (Where a wall goes into water there are two)
float patch_size(int level) { return 0.25 * float(1 << level); }

// (p[axis] with an axis only known then would take a phone's chip a way through memory)
vec3 along_axis(uint axis) { return vec3(equal(uvec3(axis), uvec3(0u, 1u, 2u))); }
ivec3 cube_of(vec3 p, vec3 n, Patch k) {
    p += along_axis(k.side >> 1) * ((k.side & 1u) == 0u ? 0.3 * patch_size(k.level) : -0.3 * patch_size(k.level));       // (off the border between two cubes, where floors often lie)
    return (frame.anchor.xyz + ivec3(floor(p * 16.0))) >> (2 + k.level);            // cells of 1/16 m, counted from the world's origin
}
// The patch a surface belongs to. `luck`: three numbers from 0 to 1, for going over softly from side to side and from size to size
Patch patch_of(vec3 p, vec3 n, vec3 luck, bool wet) {
    Patch k;
    k.wet = wet;
    float far = max(distance(p, frame.eye.xyz) / PATCH_NEAR, 1.0);
    float level = log2(far);
    k.level = clamp(int(floor(level + max(level - 2.0, 0.0) * 0.33 + luck.x * 0.5)), 0, 15);              // (beyond 32 m they grow faster: a wide landscape needs half as many)
    vec3 n2 = n * n;
    uint axis = luck.y < n2.x ? 0u : luck.y < n2.x + n2.y ? 1u : 2u;
    k.side = axis * 2u + (dot(n, along_axis(axis)) < 0.0 ? 1u : 0u);
    k.cube = cube_of(p, n, k);
    return k;
}
uint key_of(Patch k) { return key_from(uvec3(k.cube), uint(k.level) * 8u + k.side + (k.wet ? 128u : 0u)); }
uint bucket_of(uint key) { return ((key * 0x2545f491u) >> 18) % (PATCHES / 8u) * 2u; }

// Which of eight keys is this one, or NO_PATCH
uint which_of(uvec4 a, uvec4 b, uint key) {
    bvec4 x = equal(a, uvec4(key)), y = equal(b, uvec4(key));
    return x.x ? 0u : x.y ? 1u : x.z ? 2u : x.w ? 3u : y.x ? 4u : y.y ? 5u : y.z ? 6u : y.w ? 7u : NO_PATCH;
}
// Eight numbers in 96 bits: 11 for each beside the largest, and 8 for how large that is. `luck` decides which way they are rounded, so that many small steps add up
uvec3 pack_bands(Bands b, float luck) {
    float most = max(most_of(b), 1.0e-9), power = clamp(ceil(log2(most)) + 100.0, 0.0, 255.0), scale = 2047.0 / exp2(power - 100.0);
    uvec4 a = uvec4(clamp(b[0] * scale + luck, 0.0, 2047.0)), c = uvec4(clamp(b[1] * scale + luck, 0.0, 2047.0));
    return uvec3(a.x | (a.y << 11) | (a.z << 22), (a.z >> 10) | (a.w << 1) | (c.x << 12) | (c.y << 23), (c.y >> 9) | (c.z << 2) | (c.w << 13) | (uint(power) << 24));
}
Bands unpack_bands(uvec3 v) {
    float scale = exp2(float(v.z >> 24) - 100.0) / 2047.0;
    return Bands(vec4(v.x & 2047u, (v.x >> 11) & 2047u, ((v.x >> 22) | (v.y << 10)) & 2047u, (v.y >> 1) & 2047u) * scale,
                 vec4((v.y >> 12) & 2047u, ((v.y >> 23) | (v.z << 9)) & 2047u, (v.z >> 2) & 2047u, (v.z >> 13) & 2047u) * scale);
}
// Which share of the sun is seen (8 bits), how many looks were taken (10; 1: only a ray's to the sun), in which frame a ray last asked (14)
uint pack_state(float sun, uint looks_, uint asked) { return uint(clamp(sun, 0.0, 1.0) * 255.0) | (min(looks_, 1023u) << 8) | ((asked & 16383u) << 18); }

uint pack_place(vec3 inside, vec3 n) { uvec3 q = uvec3(clamp(inside, 0.0, 0.999) * 64.0); return q.x | (q.y << 6) | (q.z << 12) | (pack_way(n, 7u) << 18); }

// Light as a white matt surface would send it on (what falls on it, over pi); which share of the sun is seen; which of both is known; made: the patch
// here that knows nothing yet, or NO_PATCH
struct Remembered { Bands light; float sun; bool known, sun_known; uint made; };

// The light on a surface out in the open that faces this way, but for the sun's: a first guess
Bands in_the_open(vec3 n) {
    Bands ground = (open_sky + frame.sunlight * (max(frame.sun.y, 0.0) / PI)) * frame.air_facts.z;
    return open_sky * (0.5 + 0.5 * n.y) + ground * (0.5 - 0.5 * n.y);
}

// The light that falls on a surface where a ray ends. `inside`: the clear thing in front of the surface, or NOTHING (-1). `asks`: makes the patch
// there if there is none, and says that it is still needed.
Remembered remembered(vec3 p, vec3 n, uvec3 seed, bool asks, int inside) {
    uvec3 luck_bits = mixed(seed);
    vec3 luck = vec3(luck_bits >> 16) * (1.0 / 65536.0), luck2 = vec3(luck_bits & 0xFFFFu) * (1.0 / 65536.0) - 0.5;
    Patch k = patch_of(p, n, luck, inside >= 0);
    // Read at a place up to half a patch away, so that no borders are seen
    float size = patch_size(k.level);
    vec3 off = luck2 * size;
    off -= n * dot(n, off);
    Patch near = k;
    near.cube = cube_of(p + off, n, k);
    uint key = key_of(near), first = bucket_of(key), slot = which_of(patch_keys[first], patch_keys[first + 1u], key);
    Remembered r = Remembered(in_the_open(n), 0.0, false, false, NO_PATCH);
    uvec4 kept = slot == NO_PATCH ? uvec4(0u) : patch_light[first * 4u + slot];
    if (((kept.w >> 8) & 1023u) == 0u) {                                    // no surface is there, as beyond an edge: then what this place itself remembers
        key = key_of(k); first = bucket_of(key); slot = which_of(patch_keys[first], patch_keys[first + 1u], key);
        kept = slot == NO_PATCH ? uvec4(0u) : patch_light[first * 4u + slot];
    }
    uint looks_ = (kept.w >> 8) & 1023u;
    if (looks_ > 0u) { r.sun = float(kept.w & 255u) / 255.0; r.sun_known = true; }
    if (looks_ > 1u) { r.light = unpack_bands(kept.xyz); r.known = true; }
    if (asks) {                                                             // the patch here is needed, whichever was read
        key = key_of(k); first = bucket_of(key);
        uvec4 a = patch_keys[first], b = patch_keys[first + 1u];
        slot = which_of(a, b, key);
        if (slot == NO_PATCH) {
            uint free_ = which_of(a, b, 0u);
            if (free_ != NO_PATCH) {
                uint before = atomicCompSwap(patch_keys[first + (free_ >> 2)][free_ & 3u], 0u, key);
                if (before == 0u) {
                    patch_place[first * 4u + free_].xy = uvec2((uint(k.cube.x) & 0xFFFFu) | (uint(k.cube.y) << 16), (uint(k.cube.z) & 0xFFFFu) | (uint(k.level) << 16) | (k.side << 20));
                    patch_light[first * 4u + free_].w = pack_state(0.0, 0u, frame.count.x);
                }
                if (before == 0u || before == key) slot = free_;
            }
        }
        if (slot != NO_PATCH) {
            uint state = patch_light[first * 4u + slot].w;
            if (((state >> 8) & 1023u) == 0u) r.made = first * 4u + slot;
            vec3 low = vec3((k.cube << (2 + k.level)) - frame.anchor.xyz) / 16.0;
            patch_place[first * 4u + slot].zw = uvec2(pack_place((p - low) / size, n), uint(inside + 1));      // (from now on it looks around from here)
            patch_light[first * 4u + slot].w = (state & 0x3FFFFu) | ((frame.count.x & 16383u) << 18);
        }
    }
    return r;
}
// The same without the sun's
Bands without_sun(Remembered r, int inside) { return inside >= 0 ? r.light * (1.0 - r.sun) : r.light; }
// The ray that asked for a patch which knows nothing has looked at the sun from there itself. What it saw stands in until the patch looks around:
// so only the first ray that comes to a place needs one more to the sun. (One look: only the sun is known.)
void remember_sun(Remembered r, float sun) { if (r.made != NO_PATCH) patch_light[r.made].w = pack_state(sun, 1u, frame.count.x); }
#endif
