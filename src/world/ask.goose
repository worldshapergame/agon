// src/world/ask.goose (WS3): how far the next solid surface is, and what it is made of: the exact world for the processor. The
// same as shaders/world/edits.glsl, operation by operation. Plan: docs/plans/ws3-exact-edits-terrain-regions.md.
import core;
import .index;
import .number;
import .shape;
import .terrain;
namespace world;

root struct Near {                             // everything that matters in one frame
    frame: Frame = Frame { .. }, evens: Evens = Evens { .. },
    wide: bool = false, needs: Needs = Needs { .. },           // wide: a fillet nearby asks for matter that is farther away than 4 cells
    found: Found[>..] = [], items: Item[>..] = [],
    last: Column = Column { .. }, last_x: f32 = -1.0, last_z: f32 = -1.0, parts: Parts = Parts { .. },         // places above each other share it
}

fn find(w: const World&, f: Frame, out: Near&) {
    out.frame = f;
    even_out(w, f, out.evens);
    out.last_x = -1.0;
    out.last_z = -1.0;
    out.needs.count = 0;
    out.found.clear();
    gather(w, f, REACH, out.needs, out.found);
    order_them(out.found);
    for &e in out.found {
        let n = need_of(w, e.at, f.level);
        if n > REACH { needed(out.needs, e.order, n); }
    }
    out.wide = out.needs.count > 0;
    if out.wide {
        var most = REACH;
        for j in 0..out.needs.count { if out.needs.range[j] > most { most = out.needs.range[j]; } }
        out.found.clear();
        gather(w, f, most, out.needs, out.found);
        order_them(out.found);
    }
    make_items(w, f, out.found, out.items);
}
// The entries in their order become items. A stroke gives one for every part that is near, and then one that ends it.
fn make_items(w: const World&, f: const Frame&, list: const Found[>..]&, out: Item[>..]&) {
    out.clear();
    var s = Seen { .. };
    var item = Item { .. };
    var first: i64 = -1;                       // of the stroke that is going on: the first piece that is near
    for i in 0..list.len {
        let e = list[i].at;
        if first >= 0 && list[i].order != list[first].order { finish(w, f, list[first], out); first = -1; }
        if !see(w, f, e, list[i].range, s) { continue; }
        if ((w.mem[e + E_WHAT] >> 8) & 255) as i32 != STROKE {
            item_of(w, e, s, item);
            out.push(item);
            if item.op == FLATTEN { finish(w, f, list[i], out); }
            continue;
        }
        let points = (w.mem[e + E_SIZE + 3] & 255) as i64;
        let start = Pen { .. };
        var a = pen_at(w, e, 0, start);
        for k in 1..(if points > 1 { points } else { 2 }) {
            let b = if points > 1 { pen_at(w, e, k, a) } else { a };
            if link_of(w, e, s, a, b, item) { out.push(item); if first < 0 { first = i; } }
            a = b;
        }
    }
    if first >= 0 { finish(w, f, list[first], out); }
}
fn finish(w: const World&, f: const Frame&, one: const Found&, out: Item[>..]&) {
    var s = Seen { .. };
    var item = Item { .. };
    if !see(w, f, one.at, one.range, s) { return; }
    end_of(w, f, one.at, s, item);
    out.push(item);
}

fn reach(w: const World&, n: Near&, at: f32[3]) -> f32, u32 {
    let m = mixed(w, n, at);
    if m.d >= 4.0 { return 4.0, 0; }
    return if m.d < -4.0 { -4.0 } else { m.d }, m.recipe;
}
// Only what is solid: how far, and how far everything together, and what lies there.
fn solid(w: const World&, n: Near&, at: f32[3]) -> f32, f32, u32 {
    var any = false;
    for &i in n.items { if flows(w, i.recipe) { any = true; break; } }
    if !any { let d, recipe = reach(w, n, at); return d, d, recipe; }
    let c = column(w, n.frame, n.evens, at[0], at[2], n.wide, n.parts);
    n.last_x = -1.0;
    let d, recipe = ground(w, n.frame, n.evens, c, at, n.wide, n.parts);
    var m = Mix { d: d, recipe: recipe, .. };
    var s = d;
    var least = s;                             // of the pieces that are over
    for &i in n.items {
        if i.group != m.group { least = lesser(least, s); s = AIR; next_group(m, i.group); }
        let before = m.d;
        mix_in(m, i, at);
        if i.last { s = mix_solid(m, before, s, i, flows(w, i.recipe)); }
    }
    if m.group != 0 { s = lesser(least, s); all_groups(m); }
    return clamp(s, -4.0, 4.0), clamp(m.d, -4.0, 4.0), m.recipe;
}
fn flows(w: const World&, recipe: u32) -> bool { return w.liquids.len > 0 && contains(w.liquids, recipe); }
fn mixed(w: const World&, n: Near&, at: f32[3]) -> Mix {
    if at[0] != n.last_x || at[2] != n.last_z { n.last = column(w, n.frame, n.evens, at[0], at[2], n.wide, n.parts); n.last_x = at[0]; n.last_z = at[2]; }
    let d, recipe = ground(w, n.frame, n.evens, n.last, at, n.wide, n.parts);
    var m = Mix { d: d, recipe: recipe, .. };
    for &i in n.items { mix_in(m, i, at); }
    all_groups(m);
    return m;
}
