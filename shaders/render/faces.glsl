// shaders/render/faces.glsl (WS6): how light goes on at a face of something clear and at smooth metal.
#ifndef AGON_RENDER_FACES
#define AGON_RENDER_FACES
#include "world.glsl"
#include "optics.glsl"

// Where a ray goes at a face of something clear, or of a smooth metal. `luck` from 0 to 1 decides whether glass mirrors it or
// lets it through, as often as light does each; below 0: it goes through wherever more light does. `took`: what is left of the light.
void at_face(Look k, int what, vec3 out_, float luck, inout vec3 along, inout int inside, inout Bands took, out vec3 n) {
    n = dot(out_, along) > 0.0 ? -out_ : out_;
    float cosine = -dot(n, along);
    if (!is_clear(k)) {
        took = times(took, given_back(k, cosine));
        along = reflect(along, n);
        return;
    }
    bool leaves = inside == what;
    float eta = leaves ? 1.0 / k.body.x : k.body.x, on, back = dielectric(cosine, eta, on);
    bool mirrored = on <= 0.0 || (luck < 0.0 ? back > 0.5 && leaves : luck < back);
    if (luck < 0.0 && on > 0.0) took = took * (mirrored ? back : 1.0 - back);
    if (mirrored) along = reflect(along, n);
    else {
        along = normalize(along / eta + n * (cosine / eta - on));
        inside = leaves ? NOTHING : what;
    }
}
// Light that leaves something clear spreads out, so what lies in it looks darker by the square of its index. What comes from the
// eye's side goes in and out, and that cancels; sunlight that was followed from the sun into it only comes out.
float out_of(int inside) { float index = inside == NOTHING ? 1.0 : index_at(look_at(Met(0.0, inside, 0.0))); return 1.0 / (index * index); }
// How far the surface turns towards a place that is a little off
vec3 turn_to(Met met, vec3 p, vec3 off, vec3 out_) {
    vec3 other = normal_of(met, p + off);
    return dot(other, out_) > 0.7 ? other - out_ : vec3(0.0);                // (beyond an edge is another face)
}
// So far from the face it starts on, a ray no longer meets it. `wide`: how wide it is there; a surface counts as met from a quarter of that on
float off_face(vec3 along, vec3 n, float far, float wide) { return max(2.0e-4 + 1.0e-5 * far, 0.5 * wide) / max(abs(dot(along, n)), 0.05); }
#endif
