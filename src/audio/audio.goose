// src/audio/audio.goose (WS1): decides what sounds. The mixer thread in native/audio/ makes the samples.
// Contract: docs/ARCHITECTURE.md §8.2, §10.6.
import core;
import data;
import matter;
import logic;
namespace audio;

root struct Mixer { volume: f32 = 1.0 /* private: voices, event tables, decoded files */ }

fn create(a: Mixer&) -> bool { return true; }
fn reload(a: Mixer&, d: const data::Store&) { }                  // sounds/
fn play(a: Mixer&, name: const u8[:], at: core::CellPos, volume: f32 = 1.0) { }
fn frame(a: Mixer&, ear: const core::View&, matter_events: const matter::Event[:], signals: const logic::Signal[:],
         dt: f32) { }
