// src/mods/mods.goose (WS2): mods: what is installed, packs, the running set, the code of mods and its 52 functions, the manager.
// Contract: docs/ARCHITECTURE.md §10.9. For players and mod makers: docs/MODDING.md. Plan: docs/plans/ws2-manager-packs-and-bridge.md.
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
import .code;
import .live;
import .memory;
import .turns;
import .bridge;
import .pages;
namespace mods;

root struct Lists { events: host::Event[>..] = [], signals: logic::Signal[>..] = [] }   // of this frame; one, owned by the main program
struct Reach {                                                   // everything the bridge to the mods may touch
    d: data::Store&, w: world::World&, m: matter::Matter&, c: logic::Circuit&, s: session::Session&, n: net::Net&,
    u: ui::Ui&, b: build::Builder&, r: render::Renderer&, a: audio::Mixer&, view: core::View&, lists: Lists&,
}
var reach: Reach? = null;                                        // state is global here: mx_ functions get no such parameter

fn boot(all: Reach&) -> bool {                                   // installed mods, active pack, data; safe start after a crash
    reach .= all;
    start_all(all.d);
    return true;
}
fn poll() -> bool {                                              // true: data changed, packages reload
    let all = reach;
    guard all else { return false; }
    return each_frame(all.d);
}
fn frame() {                                                     // manager, packs and editor pages, while the page Mods is open
    let all = reach;
    guard all else { return; }
    pages_frame(all);
}
fn sync() {                                                      // in every frame: files from others, questions; serve, ask, fetch, switch (MULTIPLAYER.md §12)
    let all = reach;
    guard all else { return; }
    come_by_themselves(all);
}
fn manifest(out: u8[>..]&) { }                                      // ids, versions, hashes, order, shared settings, choices
