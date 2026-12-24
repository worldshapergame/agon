// src/world/preview.goose (WS3): what a finger draws is in the picture at once, before it has become an edit.
// A preview lies in the shared memory like an edit, on top of all others. So the graphics chip draws it exactly as the real one will look.
// Everything that is asked on the processor leaves it out (`take_from` in index.goose): no body stands on it, it is in no file and in no
// number of the world. So it may differ from device to device.
// Plan: docs/plans/ws3-pages.md §8.
import .index;
import .region;
import .shape;
namespace world;

struct Preview { stroke: u32 = 0, slot: i64 = 0, order: u32 = 0 }             // stroke: the number the caller gave; slot: in `kept`

fn preview_at(w: const World&, stroke: u32) -> i64 { for i in 0..w.previews.len { if w.previews[i].stroke == stroke { return i; } } return -1; }
fn show_preview(w: World&, stroke: u32, e: const Edit&) {
    let known = preview_at(w, stroke);
    if known >= 0 {
        let slot = w.previews[known].slot;
        if same_edit(w.kept[slot].edit, e) { return; }         // nothing moved: nothing has to be made again
        change(w, slot, e);
        return;
    }
    // The first free place in the order above all edits. Two previews never share one: then they would be parts of the same stroke.
    var order = SHOWN;
    for i in 0..w.previews.len { if w.previews[i].order >= order { order = w.previews[i].order + 1; } }
    if order < SHOWN { return; }                               // 64 were begun on top of each other: nobody has so many fingers
    let kept = Kept { edit: e, order: order, shown: true, .. };
    var slot = w.kept.len;
    if w.spare.len > 0 { slot = w.spare.pop(); w.kept[slot] = kept; } else { w.kept.push(kept); }
    begin_again(w, slot);
    put_entries_in(w, slot);
    w.previews.push(Preview { stroke: stroke, slot: slot, order: order });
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
    w.kept[slot] = Kept { .. };
    w.spare.push(slot);
    w.previews[i] = w.previews[w.previews.len - 1];
    w.previews.pop();
}
fn same_edit(a: const Edit&, b: const Edit&) -> bool {
    return a.op == b.op && shape_number(a.shape) == shape_number(b.shape) && sizes(a.shape) == sizes(b.shape) && a.level == b.level && a.on.id == b.on.id && a.at == b.at && a.turn == b.turn
        && a.blend == b.blend && a.strength == b.strength && a.recipe == b.recipe;
}
