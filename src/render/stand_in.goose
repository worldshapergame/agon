// src/render/stand_in.goose (WS6): STAND-IN for WS3's world, behind shaders/render/world.glsl. A few bodies, each what its
// parts have in common: balls, half spaces, round bars. The truth pictures of tests/render/truth are drawn of the same
// kind of bodies, so both can show the same scene. Goes when WS3's pages are there.
import vec;
import std;
import math;
namespace render;

struct StandInBody { ball: f32[4] = [0.0, 0.0, 0.0, -1.0], parts: i32[4] = [0; 4] }
struct StandInPart { at: f32[4] = [0.0; 4], way: f32[4] = [0.0; 4] }
struct StandIn {
    many: i32[4] = [0; 4],                             // bodies, parts
    bodies: StandInBody[32] = [StandInBody { .. }; 32],
    parts: StandInPart[256] = [StandInPart { .. }; 256],
}
let WAVES: i32 = 1;                                    // the first part of the body is a water surface with waves
let CLEAR: i32 = 2;                                    // light goes through

fn stand_in_part(s: StandIn&, kind: f32, at: float3, r: f32, way: float3) {
    if s.many[1] >= s.parts.len { return; }
    s.parts[s.many[1]] = StandInPart { [at.x, at.y, at.z, r], [way.x, way.y, way.z, kind] };
    s.many[1] += 1;
}
fn stand_in_half(s: StandIn&, way: float3, through: float3) { let n = normalize(way); stand_in_part(s, 0.0, through, dot(n, through), n); }
fn stand_in_ball(s: StandIn&, at: float3, r: f32) { stand_in_part(s, 1.0, at, r, float3 { 0.0, 1.0, 0.0 }); }
fn stand_in_bar(s: StandIn&, at: float3, way: float3, r: f32) { stand_in_part(s, 2.0, at, r, normalize(way)); }
// Makes a body of the parts added since the last one; a ball around `middle` holds all of it (`reach` below 0: no end, for one half space only)
fn stand_in_body(s: StandIn&, look: i32, middle: float3, reach: f32, kind: i32) {
    if s.many[0] >= s.bodies.len { return; }
    let last = s.bodies[max(s.many[0] - 1, 0)].parts;
    let first = if s.many[0] == 0 { 0 } else { last[0] + last[1] };
    s.bodies[s.many[0]] = StandInBody { [middle.x, middle.y, middle.z, reach], [first, s.many[1] - first, look, kind] };
    s.many[0] += 1;
}
fn stand_in_box(s: StandIn&, look: i32, at: float3, size: float3, turn: f32, kind: i32) {
    let a = float3 { cos(turn), 0.0, sin(turn) };
    let b = float3 { -sin(turn), 0.0, cos(turn) };
    let up = float3 { 0.0, 1.0, 0.0 };
    let half = size / 2.0;
    stand_in_half(s, up, at + up * half.y);            // the top first: that is where waves are
    stand_in_half(s, -up, at - up * half.y);
    stand_in_half(s, a, at + a * half.x);
    stand_in_half(s, -a, at - a * half.x);
    stand_in_half(s, b, at + b * half.z);
    stand_in_half(s, -b, at - b * half.z);
    stand_in_body(s, look, at, length(half) + 0.05, kind);
}
