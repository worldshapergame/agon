// src/world/copy.goose (WS3): a piece as bytes, to copy it, to keep it, to give it to somebody. `session` wraps them into an .agonpiece file, together with
// the parts and wires that belong to it (src/session/piece.goose).
// In the bytes: 1 (the format); how many materials, and the number of each, 4 bytes; how many edits, and each as in a world file, but without the piece and without
// who made it. An edit names its material by the place in that list, from 1 on. So whoever gives a piece into another game, where materials have
// other numbers, only has to exchange the numbers in front. Plan: docs/plans/ws3-pieces.md, step 4.
import binary;
import core;
import .index;
import .memory;
import .number;
import .piece;
import .region;
import .shape;
namespace world;

let PIECE_FORMAT: u8 = 1;
// Edits that come with a piece get numbers of their own, counted in the world: the session gives out one number for the whole piece. From here on they are for these edits.
let FROM_COPIES: u32 = 0xc0000000;

fn edits_on(w: const World&, id: core::PieceId, out: i64[>..]&) {              // their slots, in their order
    let rest = region_known(w, core::RegionKey { level: REST, .. });
    if rest < 0 || id.id == 0 { return; }
    var s = w.regions[rest].first as i64;
    while s >= 0 { if w.kept[s].here && w.kept[s].edit.on.id == id.id { out.push(s); }  s = w.kept[s].after; }
    sort(out) { a, b => w.kept[a].order < w.kept[b].order };
}
fn pack_piece(w: const World&, id: core::PieceId, out: u8[>..]&) {             // nothing, if there is nothing on it
    var slots: i64[>..] = [];
    edits_on(w, id, slots);
    if slots.len == 0 { return; }
    var recipes: u32[>..] = [];
    for s in slots { let r = w.kept[s].edit.recipe;  if r != 0 && !contains(recipes, r) { recipes.push(r); } }
    out.push(PIECE_FORMAT);
    put_n(out, recipes.len as! u64);
    for r in recipes { binary::write_u32le(out, r); }
    put_n(out, slots.len as! u64);
    for s in slots {
        var e = w.kept[s].edit;
        e.on = core::PieceId { .. };
        e.by = core::PlayerId { .. };
        for r, i in recipes { if r == e.recipe { e.recipe = (i + 1) as! u32;  break; } }
        write_edit(w, s, e, [0; 3], out);
    }
}
// Puts the piece down with what is in the bytes. false: they are damaged, and nothing has changed. A piece that was taken away and comes back still has its edits: then the bytes are not needed.
fn unpack_piece(w: World&, id: core::PieceId, p: const Piece&, from: const u8[:]) -> bool {
    var has: i64[>..] = [];
    edits_on(w, id, has);
    if from.len == 0 || has.len > 0 { return lay_piece(w, id, p); }
    var parcel = Parcel { .. };
    var recipes: u32[>..] = [];
    if id.id == 0 || !look_at_piece(from, recipes, parcel) || w.orders + parcel.edits.len >= SHOWN { return false; }
    lay_piece(w, id, p);
    let rest = region_of(w, core::RegionKey { level: REST, .. });
    for &c in parcel.edits {
        let new = core::EditId { id: FROM_COPIES + w.copied };
        if slot_of(w, new) >= 0 { forget_edit(w, slot_of(w, new)); }           // nobody else may use these numbers
        w.orders += 1;
        let slot = new_slot(w, new, w.orders as u32);
        w.copied += 1;
        c.edit.on = id;
        c.edit.by = p.by;
        if c.edit.recipe != 0 { c.edit.recipe = recipes[c.edit.recipe - 1]; }
        arrive(w, slot, rest, c, parcel.points);
    }
    return true;
}
fn look_at_piece(from: const u8[:], recipes: u32[>..]&, p: Parcel&) -> bool {
    var r = binary::reader(from);
    var ok = true;
    if get_u8(r, ok) != PIECE_FORMAT { return false; }
    let many = get_n(r, ok);
    if !ok || many > (from.len / 4) as! u64 { return false; }
    for i in 0..many as! i64 { let v, there = binary::read_u32le(r);  if !there { return false; }  recipes.push(v); }
    let n = get_n(r, ok);
    var i: u64 = 0;
    while ok && i < n {
        var c = Coming { .. };
        if !look_at_edit(r, [0; 3], c, p) || !c.here || c.edit.on.id != 0 || c.edit.recipe > many { return false; }
        p.edits.push(c);
        i += 1;
    }
    return ok && r.pos == from.len;
}
