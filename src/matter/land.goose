// src/matter/land.goose (WS4): what matter lies on in the game: the real world, that is land, hills, caves, and what was built or dug on it. shaders/matter/land.comp asks it.
//
// Scenes and tests that make a ground of their own (m.shapes) do not get the world as well. Everybody else gets it as soon as there is a world.
// When somebody changes the world, the ground is asked again only for the bricks near the change, and what rests near it wakes.
import core;
import std;
import world;
namespace matter;

fn land_follow(m: Matter&, w: const world::World&) {
    if m.births.len == 0 && !m.begun { return; }                   // there never was any matter: it costs nothing
    let there = w.ready && m.shapes.len == m.shapes_near;
    if there != m.land { m.land = there;  m.ground_new = true;  m.knows = false; }
    if !there { return; }
    world::feed(w);                            // what changed goes to the graphics chip; nothing when nothing did
    let now = world::hash(w);
    if now == m.world_is && m.knows { return; }
    ground_follow(m, w);
    if now == m.world_is { return; }
    if m.world_is != 0 {
        // Edits that are new, by their number. If the sum is not that of the old ones and these, something was taken away or changed: then nobody can say where, and everything wakes
        var sum = m.world_sum;
        for &k in w.kept {
            if !k.here || k.shown || (k.order as i64) <= m.world_orders { continue; }
            sum += k.sum;
            if k.edit.on.id != 0 { continue; }                     // on a piece
            if !plain(k.edit) { stir_all(m);  continue; }          // a stroke: nobody here knows its box
            let at = fine_place(k.edit.at);  let by = half_of(k.edit);
            stir(m, [at[0] - by[0] - 4.0, at[1] - by[1] - 4.0, at[2] - by[2] - 4.0], [at[0] + by[0] + 4.0, at[1] + by[1] + 4.0, at[2] + by[2] + 4.0]);
        }
        if sum != w.sum { stir_all(m); }
    }
    m.world_is = now;  m.world_orders = w.orders;  m.world_sum = w.sum;
}

// ── Which bricks have to ask again ──────────────────────────────────────────────────────

struct Box { lo: i64[3] = [0; 3], hi: i64[3] = [0; 3] }                 // whole cells of level 0
// What matter knows of one edit of the world: where it lies, and how far around it older matter counts for it (a fillet, or making flat), in cells of level 0.
struct Known {
    there: bool = false, sum: u64 = 0, box: Box = Box { .. }, wide: i64 = 0,
    head: u64 = 0, parts: i64 = 0,             // of a stroke: its number without its points, and of how many entries it consists
}

fn known_of(w: const world::World&, slot: i64, from: i64 = 0) -> Known {      // from: only its entries from this one on count for the box
    var o = Known { .. };
    let k .= w.kept[slot];
    if !k.here || k.shown || !k.seen { return o; }                       // not there, only in the picture, or on a piece that is not there
    var e = k.first;
    while e != 0 {
        if o.parts >= from {
            let r = world::reach_of(w, e);
            let one = Box { lo: r.from.cell, hi: [r.to.cell[0] + 1, r.to.cell[1] + 1, r.to.cell[2] + 1] };
            o.box = if o.there { both(o.box, one) } else { one };
            o.there = true;
            o.wide = larger(o.wide, world::need_of(w, e, 0) as i64);
        }
        o.parts += 1;
        e = w.mem[e + world::E_NEXT] as i64;
    }
    if o.there { o.sum = k.sum;  o.head = world::number_of(k); }
    return o;
}
fn both(a: Box, b: Box) -> Box {                                         // the smallest box around two
    var o = a;
    for i in 0..3 { if b.lo[i] < o.lo[i] { o.lo[i] = b.lo[i]; }  if b.hi[i] > o.hi[i] { o.hi[i] = b.hi[i]; } }
    return o;
}
fn space_of(b: Box) -> f64 { return ((b.hi[0] - b.lo[0]) as f64 * (b.hi[1] - b.lo[1])) * (b.hi[2] - b.lo[2]); }
// In this box the ground is asked again in the next tick. When there are eight, two become one: the one that grows least.
fn ask_there(m: Matter&, b: Box) {
    var best: i64 = -1;  var least_ = 0.0;
    for one, i in m.asks {
        let more = space_of(both(one, b)) - space_of(one);
        if more <= 0.0 { return; }                                       // it lies in that one
        if best < 0 || more < least_ { best = i;  least_ = more; }
    }
    if m.asks.len < 8 { m.asks.push(b);  return; }
    m.asks[best] = both(m.asks[best], b);
}
// Compares the world with what was known of it. Every edit that is new, gone, moved or grown: the ground is asked again where it was and where it is.
fn ground_follow(m: Matter&, w: const world::World&) {
    m.ground_near = true;
    if !m.knows || w.kept.len < m.known.len || m.known_seed != w.seed || m.known_style != w.style {        // the first time, or another land: everywhere
        m.known.clear();
        for i in 0..w.kept.len { m.known.push(known_of(w, i)); }
        m.knows = true;  m.known_seed = w.seed;  m.known_style = w.style;
        m.ground_new = true;
        return;
    }
    var all = Box { .. };  var some = false;
    for i in 0..w.kept.len {
        if i >= m.known.len { m.known.push(Known { .. }); }
        let old = m.known[i];
        let k .= w.kept[i];
        if k.group == 0 && old.there == (k.here && !k.shown) && (!old.there || old.sum == k.sum) { continue; }        // the same as before. Pieces can lie elsewhere with the same sum: they are looked at
        // A stroke that only became longer, as while a finger draws: all but its last entry is as before, so only the ground from there on counts. Not for making flat: there every point counts for all
        if k.group == 0 && old.there && k.here && !k.shown && old.head == world::number_of(k) && k.edit.op != world::EditOp.Flatten {
            let more = known_of(w, i, old.parts - 1);
            if more.there {
                ask_there(m, more.box);
                all = if some { both(all, more.box) } else { more.box };
                some = true;
                m.known[i] = Known { there: true, sum: more.sum, box: both(old.box, more.box), wide: larger(old.wide, more.wide), head: more.head, parts: more.parts };
                continue;
            }
        }
        let new = known_of(w, i);
        if new == old { continue; }
        m.known[i] = new;
        for one in [old, new] {
            if !one.there { continue; }
            ask_there(m, one.box);
            all = if some { both(all, one.box) } else { one.box };
            some = true;
        }
    }
    if !some { return; }
    // An edit with a fillet, or one that makes flat, looks farther than others at the matter that was there before. When that changed near it, the edit itself comes out differently
    for one in m.known {
        if !one.there || one.wide == 0 { continue; }
        var near = true;
        for a in 0..3 { if all.lo[a] > one.box.hi[a] + 5 * one.wide || all.hi[a] < one.box.lo[a] - 5 * one.wide { near = false; } }
        if near { ask_there(m, one.box); }
    }
}
