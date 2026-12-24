// tests/world/leisure_test.goose (WS3): the first look at a land, as the game makes it: in small hand-overs, spread over frames. The chip counts the work of each and
// never does more than it may, also when there was nothing to do in the ones before. It ends, and then the land looks as if all had been made at once.
import binary;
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
    var w = world::World { .. };
    setting::name_all(w);
    setting::open(w, styles[0], 7);
    let at = setting::place(0.0, setting::ground_at(w, 0, 0, -2) / 16.0 + 1.7, 0.0);
    let c = setting::eye(at, 90.0, -6.0, 60.0, setting::WIDE, setting::HIGH);
    let v = setting::view_of(at, c, 900);
    var once = setting::Seen { .. };
    setting::show(w, v, c, 1, once);
    let all = world::pages.counts[1] + world::pages.counts[3];

    world::limits(world::pages.limits);        // it begins anew
    world::pages.at_leisure = true;
    assert(!world::known(w));
    var frames = 0;
    var most: u32 = 0;
    var bytes: u8[>..] = [];
    while !world::known(w) && frames < 600 {
        gfx::frame_begin();
        world::prepare_frame(w, v, core::PieceId { .. });
        let ticket = gfx::read_later(world::pages.memory, ((world::P_LOOK + 8) * 4) as u64, 8);
        gfx::frame_end();
        bytes.clear();
        assert(gfx::read(ticket, bytes, true));
        let given = binary::u32le(bytes, 0);
        if given > most { most = given; }
        assert(given <= (world::STEP * 16) as! u32);
        frames += 1;
    }
    assert(world::known(w));
    world::pages.at_leisure = false;
    var slowly = setting::Seen { .. };
    setting::show(w, v, c, 1, slowly);
    var other = 0;
    var coarser = 0;
    for i in 0..once.far.len {
        let a = once.far[i];
        let b = slowly.far[i];
        if (a < 0.0) != (b < 0.0) || a >= 0.0 && abs(a - b) > 0.02 * a + 0.02 { other += 1; }
        if slowly.level[i] > once.level[i] { coarser += 1; }
    }
    print("ready after ", frames, " frames; the most work in one hand-over: ", most, " pages; ", other, " of ", once.far.len, " pixels are elsewhere, ", coarser, " coarser than with all at once");
    assert(other * 200 <= once.far.len);
    assert(coarser * 50 <= once.far.len);
}
