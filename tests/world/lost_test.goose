// tests/world/lost_test.goose (WS3): the graphics driver gives up while a land is on the screen. In the very next frame the land is there
// again without a hole, both when the same world goes on and when the world is opened again, as src/main does it.
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import world from "../../src/world";
import setting from "./setting";

extern fn c_can() = "lose_can";
extern fn c_now() = "lose_now";

fn some_frames(w: world::World&, name: const u8[:], high: f64) {
    var seen = setting::Seen { .. };
    for i in 0..4 { setting::one_frame(w, setting::place(i * 0.133, high, 0.0), 90.0 + i * 5.0, -6.0, i, seen); }
    setting::say(name);
}

fn main() {
    c_can();
    assert(gfx::init(true));
    var styles: setting::Named[>..] = [];
    setting::read_styles("../../../../mods/agon.base/terrain/hills.json", styles);
    var w = world::World { .. };
    setting::name_all(w);
    setting::open(w, styles[0], 1);
    let high = setting::ground_at(w, 0, 0, -2) / 16.0 + 1.7;
    some_frames(w, "before the loss", high);
    c_now();
    some_frames(w, "after a loss, the same world goes on", high);
    assert(gfx::renewals() == 1);
    c_now();
    setting::open(w, styles[0], 1);
    some_frames(w, "after a loss, the world is opened again", high);
    assert(gfx::renewals() == 2);
    print("the land is there again");
}
