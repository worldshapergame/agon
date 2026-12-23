// src/world/ask.goose (WS3): how far the next solid surface is, and what it is made of: the exact world for the processor. The
// same as shaders/world/edits.glsl, operation by operation. Plan: docs/plans/ws3-exact-edits-terrain-regions.md.
import core;
import .number;
import .terrain;
namespace world;

struct Near {                                  // everything that matters in one frame
    frame: Frame = Frame { .. }, evens: Evens = Evens { .. },
    last: Column = Column { .. }, last_x: f32 = -1.0, last_z: f32 = -1.0,              // places above each other share it
}

fn find(w: const World&, f: Frame, out: Near&) {
    out.frame = f;
    even_out(w, f, out.evens);
    out.last_x = -1.0;
    out.last_z = -1.0;
}
fn reach(w: const World&, n: Near&, at: f32[3]) -> f32, u32 {
    if at[0] != n.last_x || at[2] != n.last_z { n.last = column(w, n.frame, n.evens, at[0], at[2]); n.last_x = at[0]; n.last_z = at[2]; }
    let d, recipe = ground(w, n.frame, n.evens, n.last, at);
    return if d > 4.0 { 4.0 } else if d < -4.0 { -4.0 } else { d }, recipe;
}
