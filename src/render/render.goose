// The contract of `render` (docs/ARCHITECTURE.md §2 to §10) with bodies that return neutral values.
// An unfinished body never calls abort: that would hide mistakes in every caller.
import vec;
import core;
import data;
import gfx;
import logic;
import matter;
import world;
import .spectral;
import .optics;
import .display;
namespace render;

root struct Renderer { frame: i64 = 0 /* private: targets, pipelines, passes, history, inner size */ }
struct Stats { gpu_ms: f32 = 0.0, scale: f32 = 1.0, samples: f32 = 0.0 }

fn create(r: Renderer&, pixel_w: i32, pixel_h: i32) -> bool { return true; }
fn resize(r: Renderer&, pixel_w: i32, pixel_h: i32) { }
fn reload(r: Renderer&, d: const data::Store&) { }                  // light/: look and quality
fn lamp(r: Renderer&, at: float3, color: u32, lumens: f32) { }      // from a mod's screen code; this frame only
fn use_pipeline(r: Renderer&, pass: const u8[:], pipeline: gfx::Handle) { }   // a mod's version of a pass (§7.4)
fn add_pass(r: Renderer&, name: const u8[:], after: const u8[:], pipeline: gfx::Handle) { }
fn frame(r: Renderer&, w: const world::World&, m: const matter::Matter&, c: const logic::Circuit&, view: const core::View&,
         dt: f32) -> Stats { return Stats { .. }; }                                      // ends with the finished picture in the screen pass
