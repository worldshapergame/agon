// tests/world/halves_test.goose (WS3): the exact world exists twice, for the processor and for the chip. Both must give the same
// bits at every place, or two devices would play in different worlds. docs/plans/ws3-exact-edits-terrain-regions.md §7.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import data from "../../src/data";
import world from "../../src/world";
import setting from "./setting";

// Frames near the ground, of every level, near and far from the middle of the world.
fn frames(w: const world::World&, count: i64, out: setting::Question[>..]&) {
    for i in 0..count {
        var q = setting::Question { seed: setting::next(), .. };
        q.level = (setting::within(33) - 12) as i32;
        q.detail = if setting::within(4) == 0 { q.level - 2 } else { q.level };
        let far = [1000, 1000000, 1000000000, 1000000000000000][setting::within(4)];
        q.cell[0] = setting::within(2 * far) - far;
        q.cell[2] = setting::within(2 * far) - far;
        for k in 0..3 { q.sub[k] = setting::within(32768) as i32; }
        let f = world::Frame { at: world::Spot { cell: q.cell, sub: q.sub }, level: q.level, detail: q.level };
        let c = world::below(w, f);
        let off = (setting::within(13) - 7) * (if q.level >= 0 { (1 << q.level) as f64 } else { 1.0 / (1 << -q.level) as f64 });
        let y = c.high + off;
        q.cell[1] = y as! i64 - 1;
        out.push(q);
    }
}

fn main() {
    assert(gfx::init(true));
    var w = world::World { .. };
    setting::land(w);
    var questions: setting::Question[>..] = [];
    frames(w, 700, questions);
    var wrong = setting::compare(w, "landscape", questions);
    questions.clear();
    setting::edited(w, 80, 5, 4, true, questions);
    wrong += setting::compare(w, "edits on the landscape", questions);
    assert(wrong == 0);
}
