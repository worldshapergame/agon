// The contract of `mods` (docs/ARCHITECTURE.md §2 to §10) with bodies that return neutral values.
// An unfinished body never calls abort: that would hide mistakes in every caller.
import audio;
import build;
import core;
import data;
import host;
import logic;
import matter;
import net;
import render;
import session;
import ui;
import world;
import .shapes;
import .library;
import .packs;
import .order;
import .search;
namespace mods;

root struct Lists { events: host::Event[>..] = [], signals: logic::Signal[>..] = [] }   // of this frame; one, owned by the main program
struct Reach {                                                   // everything the bridge to the mods may touch
    d: data::Store&, w: world::World&, m: matter::Matter&, c: logic::Circuit&, s: session::Session&, n: net::Net&,
    u: ui::Ui&, b: build::Builder&, r: render::Renderer&, a: audio::Mixer&, view: core::View&, lists: Lists&,
}
var reach: Reach? = null;                                        // state is global here: mx_ functions get no such parameter

fn boot(all: Reach&) -> bool { return true; }                                    // installed mods, active pack, data; safe start after a crash
fn poll() -> bool { return false; }                                               // true: data changed, packages reload
fn frame() { }                                                      // manager, packs and editor pages
fn sync() { }                                                       // serve, ask, fetch, switch (MULTIPLAYER.md §12)
fn manifest(out: u8[>..]&) { }                                      // ids, versions, hashes, order, shared settings, choices
