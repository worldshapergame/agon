// shaders/common/check/rate.glsl (WS1): what this chip can do in a second. The page Check this phone runs it, so that a report says why
// something is slow: arithmetic, the shared memory of a group, or waiting for the big memory. One run: 1024 groups of 64 threads.
#include "../bindings.glsl"
layout(local_size_x = 64) in;
layout(std430, binding = AT_CHECK) readonly buffer From { uvec4 from[]; };     // all zero, and the compiler does not know
layout(std430, binding = AT_CHECK + 1) writeonly buffer To { uvec4 to[]; };
layout(push_constant) uniform Pc { int n; float gravity; };  // layout: gfx.CheckPush
#if KIND == 1
shared int here[1024];
#endif
void main() {
    int id = int(gl_GlobalInvocationID.x), t = int(gl_LocalInvocationIndex);
#if KIND == 0                                  // 1024 products and sums for each thread
    float a = 0.75 + gravity;
    vec4 v = vec4(t, t + 1, t + 2, t + 3), w = vec4(t + 4, t + 5, t + 6, t + 7);
    for (int i = 0; i < 16; i++) {
        v = v * a + gravity; w = w * a + gravity; v = v * a + gravity; w = w * a + gravity;
        v = v * a + gravity; w = w * a + gravity; v = v * a + gravity; w = w * a + gravity;
    }
    v = v + w;
    to[id & 65535] = floatBitsToUint(v);
#elif KIND == 1                                // 256 sums in the shared memory
    for (int i = 0; i < 256; i += 4) {
        atomicAdd(here[t * 17 + i * 5 & 1023], i); atomicAdd(here[t * 13 + i * 7 & 1023], t);
        atomicAdd(here[t * 11 + i * 3 & 1023], i); atomicAdd(here[t * 7 + i * 9 & 1023], t);
    }
    barrier();
    to[id & 65535] = uvec4(here[t]);
#elif KIND == 2                                // 64 times 16 bytes from places all over half a megabyte, as the particles read the nodes
    uvec4 all = uvec4(0);
    for (int i = 0; i < 64; i++) all += from[id * 7919 + i * 12289 & 32767];
    to[id & 65535] = all;
#else                                          // the same 32 times, each place known only when the one before has arrived
    int at = id * 7919 & 32767;
    for (int i = 0; i < 32; i++) at = at * 5 + 12289 + int(from[at].x) & 32767;
    to[id & 65535] = uvec4(at);
#endif
}
