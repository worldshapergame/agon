// tests/world/live_test.goose (WS3): an eye that walks, turns, flies fast, rises and jumps far away: nowhere a hole, not even for one frame.
// How that is checked: setting/moving.goose. docs/plans/ws3-pages.md §6.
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
    var only: u8[>..] = [];
    let _ = env("AGON_ONLY", only);            // "moves", "rise" or "jumps": two can run side by side
    var seen = setting::Seen { .. };
    var w = world::World { .. };
    setting::name_all(w);
    setting::open(w, styles[0], 1);
    let ground = setting::ground_at(w, 0, 0, -2) / 16.0;

    if only.len == 0 || only == "moves" {
        for i in 0..25 {                       // running, 8 m/s
            let x = i * 0.133;
            setting::one_frame(w, setting::place(x, setting::ground_at(w, (x * 16.0) as! i64, 0, -2) / 16.0 + 1.7, 0.0), 90.0, -6.0, i, seen);
        }
        setting::say("running");
        for i in 0..25 { setting::one_frame(w, setting::place(3.3, setting::ground_at(w, 53, 0, -2) / 16.0 + 1.7, 0.0), 90.0 + i * 14.4, -6.0, i, seen); }        // once around in less than half a second
        setting::say("turning around");
        for i in 0..30 { setting::one_frame(w, setting::place(i * 5.0, ground + 90.0, i * 2.0), 80.0, -14.0, i, seen); }              // 320 m/s
        setting::say("flying fast");
    }
    if only.len == 0 || only == "rise" {
        for i in 0..25 {                       // ten times as high in every fifth frame
            let high = 2.0 * core::exact_exp(0.460517019 * i);
            setting::one_frame(w, setting::place(0.0, ground + high, 0.0), 40.0, -35.0, i, seen);
        }
        setting::say("up to 200 km in 25 frames");
    }
    if only.len == 0 || only == "jumps" {
        for i in 0..12 {                       // the first frame after a jump of up to 1,000,000 km
            setting::begin((i + 5) as u32);
            let far = [100.0, 1.0e4, 1.0e6, 1.0e9][i % 4];
            let x = setting::swing() * far;
            let z = setting::swing() * far;
            setting::one_frame(w, setting::place(x, setting::ground_at(w, (x * 16.0) as! i64, (z * 16.0) as! i64, -2) / 16.0 + 1.7 + 30.0 * (i % 3), z), 360.0 * setting::unit(), -10.0, i, seen);
        }
        setting::say("jumps");
    }
    print("alive");
}
