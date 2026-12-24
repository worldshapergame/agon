// src/mods/mods.goose (WS2): mods: what is installed, packs, the running set, the code of mods and its 52 functions, the manager.
// Contract: docs/ARCHITECTURE.md §10.9. For players and mod makers: docs/MODDING.md. Plan: docs/plans/ws2-manager-packs-and-bridge.md.
import audio;
import build;
import core;
import data;
import gfx;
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
import .hooks;
import .live;
import .memory;
import .turns;
import .bridge;
import .pages;
import .together;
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
    note_places(all.d);
    return true;
}
fn poll() -> bool {                                              // true: data changed, packages reload
    let all = reach;
    guard all else { return false; }
    if switch_now { use_coming(all); }
    left(all.lists.events);
    page_at = core::Rect { .. };
    let before = taken;
    let news = each_frame(all.d);
    hooks_poll(all.r);
    if taken != before { if visiting { check_visit(all); } else { after_take(all); } }
    if taken != noted { noted = taken; note_places(all.d); }
    return news;
}
fn frame() {                                                     // manager, packs and editor pages, while the page Mods is open
    let all = reach;
    guard all else { return; }
    pages_frame(all);
}
fn steps(events: host::Event[>..]&, open: bool) {                // Back and Esc go through our own pages first; those that are used up leave the list
    let all = reach;
    guard all else { return; }
    var i: i64 = 0;
    while i < events.len {
        let e = events[i];
        let back = match e { Back => true, Key k => k.down && !k.repeat && k.name == "esc", _ => false };
        if back && (open || somebody_asks()) && one_back(all) { events.remove_at(i); } else { i += 1; }
    }
}
fn closes() -> bool { let now = closing; closing = false; return now; }              // the cross of the first page: the page Mods is to be closed
fn room(free: core::Rect) { beside = free; beside_known = true; }                     // in every frame: the part of the screen that no page of others hides; panels of mods stay inside it
fn sync() {                                                      // in every frame: files from others, questions; serve, ask, fetch, switch (MULTIPLAYER.md §12)
    let all = reach;
    guard all else { return; }
    together(all);
    come_by_themselves(all);
}
fn manifest(out: u8[>..]&) {                                      // ids, versions, hashes, order, shared settings, choices
    let all = reach;
    out.clear();
    guard all else { return; }
    if used.id.len == 0 || !sharing && !visiting { make_set(all, used); used.world = hex16(data::world_hash(all.d)); }
    out.append(set_text(used));
}
var noted: u32 = 0;                                               // the state of `changes` whose places are known to the bridge
