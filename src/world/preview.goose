// src/world/preview.goose (WS3): what a finger draws is in the picture at once, before it has become an edit.
// A preview lies in the shared memory like an edit, on top of all others. So the graphics chip draws it exactly as the real one will look.
// Everything that is asked on the processor leaves it out (`take_from` in index.goose): no body stands on it, it is in no file and in no
// number of the world. So it may differ from device to device.
// Plan: docs/plans/ws3-pages.md §8.
import core;
import .index;
import .piece;
import .region;
import .shape;
namespace world;

struct Preview { stroke: u32 = 0, slot: i64 = 0, order: u32 = 0, of: u32 = 0 }                // stroke: the number the caller gave; slot: in `kept`; of: the real stroke it goes on from

fn preview_at(w: const World&, stroke: u32) -> i64 { for i in 0..w.previews.len { if w.previews[i].stroke == stroke { return i; } } return -1; }
fn show_preview(w: World&, stroke: u32, e: const Edit&, of: core::EditId) {
    let known = preview_at(w, stroke);
    if known >= 0 && w.previews[known].of == of.id {
        let slot = w.previews[known].slot;
        if of.id != 0 || same_edit(w.kept[slot].edit, e) { return; }           // nothing moved: nothing has to be made again
        change(w, slot, e);
        return;
    }
    // The real stroke has begun, and this one already shows its beginning: from now on both are parts of one stroke. Where they lie on each other nothing changes.
    let there = if of.id != 0 { slot_of(w, of) } else { -1 };
    if known >= 0 && w.previews[known].of == 0 && there >= 0 && w.kept[there].here && is_stroke(w.kept[there].edit) && is_stroke(w.kept[w.previews[known].slot].edit) {
        let slot = w.previews[known].slot;
        take_entries_out(w, slot);
        w.kept[slot].order = w.kept[there].order;
        var e = w.kept[slot].first;
        while e != 0 { put(w, e + E_ORDER, w.kept[slot].order);  put(w, e + E_SIZE + 3, w.mem[e + E_SIZE + 3] + (GOES_ON as u32 << 8));  e = w.mem[e + E_NEXT]; }
        put_entries_in(w, slot);
        w.previews[known].of = of.id;  w.previews[known].order = 0;
        return;
    }
    end_preview(w, stroke);
    // The first free place in the order above all edits. Two previews never share one: then they would be parts of the same stroke.
    var order = SHOWN;
    for i in 0..w.previews.len { if w.previews[i].order >= order { order = w.previews[i].order + 1; } }
    if order < SHOWN { return; }                               // 64 were begun on top of each other: nobody has so many fingers
    var kept = Kept { edit: e, order: order, shown: true, .. };
    // It goes on where a real stroke ends: then it takes the place of that one in the order, so both are parts of one stroke and nobody sees where one ends.
    let real = if of.id != 0 { slot_of(w, of) } else { -1 };
    let joins = real >= 0 && w.kept[real].here && is_stroke(w.kept[real].edit);
    if of.id != 0 && !joins { return; }                        // somebody took it away
    if joins { kept.edit = w.kept[real].edit;  kept.order = w.kept[real].order;  kept.end = w.kept[real].end;  kept.widest = w.kept[real].widest;  kept.own_end = w.kept[real].own_end; }
    var slot = w.kept.len;
    if w.spare.len > 0 { slot = w.spare.pop(); w.kept[slot] = kept; } else { w.kept.push(kept); }
    belong(w, slot, w.kept[slot].edit.on);
    if !joins { begin_again(w, slot); }
    put_entries_in(w, slot);
    if joins && w.kept[real].points > 0 {
        var last = point_at(w, w.kept[real].last, points_in(w, w.kept[real].last) - 1);
        if w.kept[real].own_last != 0 { last = w.own[w.kept[real].own_last - 1].p; }
        last.step = [0; 3];
        longer(w, slot, last);
    }
    w.previews.push(Preview { stroke: stroke, slot: slot, order: if joins { 0 } else { order }, of: of.id });
}
fn longer_preview(w: World&, stroke: u32, p: const StrokePoint&) {
    let i = preview_at(w, stroke);
    if i >= 0 && is_stroke(w.kept[w.previews[i].slot].edit) { longer(w, w.previews[i].slot, p); }
}
fn end_preview(w: World&, stroke: u32) {
    let i = preview_at(w, stroke);
    if i < 0 { return; }
    let slot = w.previews[i].slot;
    take_entries_out(w, slot);
    drop_entries(w, slot);
    drop_own(w, slot);
    w.kept[slot] = Kept { .. };
    w.spare.push(slot);
    w.previews[i] = w.previews[w.previews.len - 1];
    w.previews.pop();
}
fn same_edit(a: const Edit&, b: const Edit&) -> bool {
    return a.op == b.op && shape_number(a.shape) == shape_number(b.shape) && sizes(a.shape) == sizes(b.shape) && a.level == b.level && a.on.id == b.on.id && a.at == b.at && a.turn == b.turn
        && a.blend == b.blend && a.strength == b.strength && a.recipe == b.recipe;
}
