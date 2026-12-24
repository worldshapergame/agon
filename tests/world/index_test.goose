// tests/world/index_test.goose (WS3): the index finds exactly the edits that a search through all of them finds, whatever was
// added, changed, removed and brought back; undo and redo give the same bits; and a question costs the same in a world of
// 100 edits as in one of 100,000. docs/plans/ws3-exact-edits-terrain-regions.md §5.
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import world from "../../src/world";
import setting from "./setting";
import binary;

var failed = 0;

struct Old { gone: bool = false, e: world::Edit = world::Edit { .. }, first: i64 = 0, count: i64 = 0 }      // what the undo list of a session keeps of a removed edit
var old: Old[>..] = [];
var old_points: world::StrokePoint[>..] = [];
fn take_away(w: world::World&, k: i64) {       // k: its place in w.kept
    let e, here = world::edit(w, w.kept[k].id);
    assert(here);
    let first = old_points.len;
    let _ = world::stroke(w, w.kept[k].id, old_points);
    if old.len < w.kept.len { old.resize(w.kept.len, Old { .. }); }
    old[k] = Old { gone: true, e: e, first: first, count: old_points.len - first };
    world::remove(w, w.kept[k].id);
    let _, still = world::edit(w, w.kept[k].id);
    assert(!still);
}
fn bring_back(w: world::World&, k: i64) {
    world::add(w, w.kept[k].id, old[k].e);
    for i in 0..old[k].count { world::stroke_point(w, w.kept[k].id, old_points[old[k].first + i]); }
    old[k].gone = false;
}

fn frame_near(w: const world::World&) -> world::Frame {        // of any level, near any edit
    let k = w.kept[setting::within(w.kept.len)];
    let at = world::spot_of(k.edit.at);
    let size = setting::power(k.edit.level) * 40.0;
    let s = setting::near(at, size, size, size);
    let level = (k.edit.level - 6 + setting::within(16)) as i32;
    let l = if level < -14 { -14 } else if level > 28 { 28 } else { level };
    return world::frame_of(s, l, if setting::within(4) == 0 { l - 1 } else { l });
}
// The same search without an index.
fn through_all(w: const world::World&, f: const world::Frame&, needs: const world::Needs&, out: world::Found[>..]&) {
    out.clear();
    var s = world::Seen { .. };
    for &k in w.kept {
        if !k.here { continue; }
        var e = k.first;
        while e != 0 {
            let what = w.mem[e + world::E_WHAT];
            let range = if (what & 255) as i32 <= world::REMOVE { world::range_for(needs, k.order) } else { world::REACH };
            let part = if ((what >> 8) & 255) as i32 == world::STROKE { w.mem[e + world::E_SIZE + 3] >> 8 } else { 0 };
            if world::see(w, f, e, range, s) { out.push(world::Found { order: k.order, part: part, at: e, range: range }); }
            e = w.mem[e + world::E_NEXT];
        }
    }
}
struct Counted { asked: i64 = 0, found: i64 = 0, wrong: i64 = 0 }
fn check(w: const world::World&, n: world::Near&, times: i64, c: Counted&) {
    var all: world::Found[>..] = [];
    for i in 0..times {
        let f = frame_near(w);
        world::find(w, f, n);
        // How far matter counts comes from the edits within 4 cells; then everything within that distance.
        var needs = world::Needs { .. };
        through_all(w, f, needs, all);
        for &e in all { let r = world::need_of(w, e.at, f.level); if r > world::REACH { world::needed(needs, e.order, r); } }
        through_all(w, f, needs, all);
        c.asked += 1;
        c.found += all.len;
        var same = all.len == n.found.len && needs.count == n.needs.count;
        if same { for k in 0..all.len { if all[k].at != n.found[k].at || all[k].range != n.found[k].range { same = false; } } }
        if !same { c.wrong += 1; if c.wrong < 5 { print("  frame of level ", f.level, ": found ", n.found.len, " instead of ", all.len); } }
    }
}
// Many places near the edits, as one number.
fn answers(w: const world::World&, n: world::Near&, seed: u32) -> u64 {
    setting::begin(seed);
    var h: u64 = 14695981039346656037;
    for i in 0..400 {
        let f = frame_near(w);
        world::find(w, f, n);
        for k in 0..8 {
            let d, recipe = world::reach(w, n, [setting::within(262145) / 32768.0, setting::within(262145) / 32768.0, setting::within(262145) / 32768.0]);
            h = (h ^ binary::bits_of_f32(d)) * 1099511628211;
            h = (h ^ recipe) * 1099511628211;
        }
    }
    return h;
}

fn main() {
    var n = world::Near { .. };
    var one = setting::Drawn { .. };
    {
        // Everything that a session does, at random.
        var w = world::World { .. };
        world::create(w, 0, 3);
        var c = Counted { .. };
        let middle = setting::any_place(1000000000);
        var next: u32 = 1;
        for step in 0..3000 {
            let about = setting::power(setting::within(20) - 6);
            let what = setting::within(20);
            let soft = setting::within(2) == 0;
            if what < 10 || w.kept.len < 20 {
                let at = setting::near(middle, 300.0, 100.0, 300.0);
                setting::any_edit(at, about, setting::within(5), setting::any_op(soft), soft, one);
                setting::put(w, core::EditId { id: next * 7919 }, one);
                next += 1;
            } else {
                let k = setting::within(w.kept.len);
                let id = w.kept[k].id;
                let e, here = world::edit(w, id);
                if what < 13 { if here { take_away(w, k); } }
                else if what < 16 { if !here { bring_back(w, k); } }   // undo of a removal
                else if what < 18 {
                    var other = e;             // moved, and made soft or sharp
                    other.at = world::fine_of(setting::near(world::spot_of(e.at), about, about, about));
                    other.blend = if e.blend == 0 { 65536 } else { 0 };
                    world::set(w, id, other);
                } else {
                    let p = world::StrokePoint { step: [500, (setting::within(1000) - 500) as i16, 200], r: 90 };
                    for i in 0..5 { world::stroke_point(w, id, p); }
                }
            }
            if step % 20 == 0 { check(w, n, 6, c); }
        }
        print("random work: ", w.kept.len, " edits, ", c.asked, " frames, ", c.found, " entries found, ", c.wrong, " frames wrong, memory ", w.mem.len / 256, " KB");
        if c.wrong > 0 || c.found < 5000 { failed += 1; }

        // Undo everything, then bring it back in another order: the same bits.
        let before = answers(w, n, 99);
        var was: bool[>..] = [];
        for &k in w.kept { was.push(k.here); }
        let number = world::hash(w);
        for i in 0..w.kept.len { if was[i] { take_away(w, i); } }
        c = Counted { .. };
        check(w, n, 50, c);
        let empty = c.found == 0 && c.wrong == 0;
        let words = w.mem.len;
        for i in 0..w.kept.len {
            let k = (i * 7) % w.kept.len;
            if w.kept.len % 7 == 0 || !was[k] { continue; }
            bring_back(w, k);
        }
        if w.kept.len % 7 == 0 { for i in 0..w.kept.len { if was[i] { bring_back(w, i); } } }
        let after = answers(w, n, 99);
        print("all removed: ", if empty { "empty" } else { "NOT empty" }, "; all back: ", if before == after && number == world::hash(w) { "the same bits" } else { "OTHER bits" }, ", memory grew by ", w.mem.len - words, " words");
        if !empty || before != after || number != world::hash(w) || w.mem.len > words * 5 / 4 { failed += 1; }

        // A device that comes later gets only what is left, and must have the same world.
        var late = world::World { .. };
        world::create(late, 0, 3);
        for i in 0..w.kept.len {
            let e, here = world::edit(w, w.kept[i].id);
            var points: world::StrokePoint[>..] = [];
            let _ = world::stroke(w, w.kept[i].id, points);
            world::add(late, w.kept[i].id, e);
            for &p in points { world::stroke_point(late, w.kept[i].id, p); }
            if !was[i] { world::remove(late, w.kept[i].id); }
        }
        let same = answers(late, n, 99) == before && world::hash(late) == number;
        print("a world that got the same edits in one go: ", if same { "the same bits" } else { "OTHER bits" });
        if !same { failed += 1; }
    }

    // The price of a question and of an edit. The world grows, the density stays.
    var w = world::World { .. };
    world::create(w, 0, 4);
    var first = 0.0;
    var last = 0.0;
    var count = 0;
    for size in [100, 1000, 10000, 100000] {
        let started = host::now_ms();
        let fresh = size - count;
        while count < size {
            let side = sqrt(size as f64) * 60.0;
            let at = setting::near(world::Spot { .. }, side, 10.0, side);
            setting::any_edit(at, setting::power(setting::within(9) - 3), setting::within(4), setting::any_op(false), false, one);
            count += 1;
            setting::put(w, core::EditId { id: count as u32 }, one);
        }
        let added = host::now_ms();
        var entries = 0;
        for i in 0..3000 { let f = frame_near(w); world::find(w, f, n); entries += n.found.len; }
        let asked = host::now_ms();
        last = (asked - added) / 3000.0 * 1000.0;
        if size == 100 { first = last; }
        print(size, " edits: ", (added - started) / fresh * 1000.0, " us for a new one, ", last, " us for a question, ", entries / 3000.0, " entries in a frame, ", w.mem.len / 262144.0, " MB");
    }
    if last > first * 12.0 { print("  a question gets slower"); failed += 1; }       // some: the world does not fit into the cache any more
    assert(failed == 0);
}
