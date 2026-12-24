// src/session/shown.goose (WS3, for WS8): what the own hand does is in the picture before its tick has come. Whoever draws only submits commands.
// A guest's command goes to the host and back, 50 to 200 ms. Until then the picture shows it as a preview: nobody stands on it, it is in no file and in no
// number of the world. A stroke of which the host has answered one half goes on where the real half ends. Plan: docs/plans/ws3-pages.md §8.
import core;
import world;
namespace session;

let OF_STROKES: u32 = 2147483648;       // numbers of these previews: from here on; tools that call world::preview themselves take smaller ones
let OF_SHAPES: u32 = 3221225472;
struct Wanted {
    key: u32 = 0, last: u32 = 0,        // last: the number of the newest point that is in it
    of: core::EditId = core::EditId { .. }, edit: world::Edit = world::Edit { .. }, brush: Stroke = Stroke { .. },
}
var wanted: Wanted[..64] = [];
var before: Wanted[..64] = [];          // what the last picture showed
var before_in: u32 = 0;                 // in which world

fn find_wanted(list: const Wanted[:], key: u32) -> i64 { for i in 0..list.len { if list[i].key == key { return i; } } return -1; }
fn want(s: const Session&, w: world::World&, o: const Order&) {
    if o.from.slot != s.me.slot { return; }
    match o.command {
        StrokeStart x => {
            if on_matter(x.brush.act) || x.on.id != 0 || wanted.len == 64 { return; }
            wanted.push(Wanted { key: OF_STROKES | x.stroke, edit: edit_of(x.brush, x.on, x.at, s.me), brush: x.brush, .. });
            show_one(w, wanted.len - 1);
        },
        StrokePoint x => {
            let key = OF_STROKES | x.stroke;
            var i = find_wanted(wanted[..], key);
            if i < 0 {
                let open = open_stroke(s, s.me.slot, x.stroke);
                if open < 0 || wanted.len == 64 { return; }
                let k = s.seats[s.me.slot].strokes[open];
                if on_matter(k.brush.act) || k.on.id != 0 { return; }
                i = wanted.len;
                wanted.push(Wanted { key: key, of: k.id, edit: edit_of(k.brush, k.on, k.at, s.me), brush: k.brush, .. });
                show_one(w, i);
            }
            if o.seq <= wanted[i].last { return; }             // it is there already
            wanted[i].last = o.seq;
            let p = point_of(wanted[i].brush, Dab { step: x.step, pressure: x.pressure });
            world::preview_point(w, key, p);
        },
        AddShape x => {
            if x.edit.on.id != 0 || wanted.len == 64 { return; }
            wanted.push(Wanted { key: OF_SHAPES | o.seq, edit: x.edit, .. });
            show_one(w, wanted.len - 1);
        },
        _ => {},
    }
}
// Its first points may be real by now: the preview keeps them, for as a part of the same stroke they change nothing. Taking them out in every tick would be too much for one picture.
fn show_one(w: world::World&, i: i64) {
    let old = find_wanted(before[..], wanted[i].key);
    if old >= 0 { wanted[i].last = before[old].last; }
    world::preview(w, wanted[i].key, wanted[i].edit, wanted[i].of);
}
// Once in a picture, before world::prepare_frame.
fn show_own(s: const Session&, w: world::World&) {
    if before_in != w.number { before.clear();  before_in = w.number; }                  // another world knows nothing of them
    wanted.clear();
    for &o in s.inbox { want(s, w, o); }                       // alone or as host: they wait for the next tick
    for &o in s.waiting { want(s, w, o); }                     // as guest: they wait for the host
    for &b in before { if find_wanted(wanted[..], b.key) < 0 { world::preview_end(w, b.key); } }           // real by now, or refused
    before = wanted;
}
