// tests/world/building_test.goose (WS3): what is built is in the very next frame, and so is what is taken away: from close to the eye to far away.
// And when nothing changes, hardly anything is made. How frames are checked: setting/moving.goose. docs/plans/ws3-pages.md §6.
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import world from "../../src/world";
import setting from "./setting";

fn main() {
    assert(gfx::init(true));
    var styles: setting::Named[>..] = [];
    setting::read_styles("../../../../mods/agon.base/terrain/hills.json", styles);
    var seen = setting::Seen { .. };
    var w = world::World { .. };
    setting::name_all(w);
    setting::open(w, styles[0], 1);
    let ground = setting::ground_at(w, 0, 0, -2) / 16.0;

    let at = setting::place(0.0, ground + 1.7, 0.0);
    let middle = setting::HIGH as i64 / 2 * setting::WIDE + setting::WIDE / 2;
    var steps: u8[>..] = [];
    for n in 0..5 {
        let away = [0.4, 2.0, 12.0, 90.0, 900.0][n];               // a ball there, as large as 1/8 of the way to it
        let tilt = if n < 2 { 5.0 } else { 30.0 };                 // the first two before a hill, the others before the sky
        let c = setting::eye(at, 40.0, tilt, 60.0, setting::WIDE, setting::HIGH);
        for i in 0..20 { setting::one_frame(w, at, 40.0, tilt, i, seen); }
        var level: i64 = 0;
        while setting::power(level) * 2.5 > away * 2.0 && level > -15 { level -= 1; }
        while setting::power(level) * 40.0 < away * 2.0 { level += 1; }
        let e = world::Edit { shape: world::EditShape.Ball { r: setting::fixed(away * 2.0 / setting::power(level)) }, level: level as i8, at: setting::place(c.ahead[0] * away, ground + 1.7 + c.ahead[1] * away, c.ahead[2] * away), recipe: 13, .. };
        let before = setting::far_to(w, at, c, setting::WIDE / 2, setting::HIGH / 2);
        for round in 0..3 {
            world::add(w, core::EditId { id: (n + 1) as u32 }, e);
            if env("AGON_STEPS", steps) { setting::watched = middle as! i32; }
            setting::one_frame(w, at, 40.0, tilt, round, seen);
            let there = seen.far[middle];
            if round == 1 { assert(setting::check_pages(w, (n + 1) as u32, 500, false) == 0); }        // and every page tells the truth
            world::remove(w, core::EditId { id: (n + 1) as u32 });
            setting::one_frame(w, at, 40.0, tilt, round, seen);
            let gone = seen.far[middle];
            if round == 0 { print("    a ball ", away, " m away: seen at ", there, " m in the next frame, and ", gone, " m when it is gone (exact ", before, ")"); }
            assert(there > away * 0.86 && there < away * 0.90);
            assert(if before < 0.0 { gone < 0.0 } else { gone > before * 0.97 && gone < before * 1.03 });
        }
    }
    setting::say("building");
    for i in 0..90 { setting::one_frame(w, at, 40.0, 5.0, i, seen); }
    setting::say("standing still");
    assert(world::pages.done.asked < 60);  // hardly any work when nothing moves
    print("alive");
}
