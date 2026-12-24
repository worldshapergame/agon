// tests/world/halves_edits_test.goose (WS3): the same as tests/world/halves, with edits: every shape and every operation, sharp and soft,
// from half a millimetre to 1,000 km, near and far, and more of them in one place than the chip can hold at a time.
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import world from "../../src/world";
import setting from "./setting";

fn main() {
    assert(gfx::init(true));
    var questions: setting::Question[>..] = [];
    var wrong = 0;
    {
        var w = world::World { .. };
        world::create(w, 0, 5);                // no style: endless flat ground
        setting::edited(w, 150, 7, 4, false, questions);
        wrong += setting::compare(w, "edits on flat ground", questions);
    }
    questions.clear();
    {
        var w = world::World { .. };
        world::create(w, 0, 5);
        setting::edited(w, 2, 400, 8, false, questions);
        wrong += setting::compare(w, "400 edits in one place", questions);
    }
    setting::pieces = 3;                       // the same, but most edits belong to one of three pieces
    questions.clear();
    {
        var w = world::World { .. };
        world::create(w, 0, 5);
        setting::open_pieces(w);
        setting::edited(w, 150, 7, 4, false, questions);
        wrong += setting::compare(w, "edits on flat ground, three pieces", questions);
    }
    questions.clear();
    {
        var w = world::World { .. };
        world::create(w, 0, 5);
        setting::open_pieces(w);
        setting::edited(w, 2, 400, 8, false, questions);
        wrong += setting::compare(w, "400 edits in one place, three pieces", questions);
    }
    assert(wrong == 0);
}
