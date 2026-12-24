// tests/session/slow_guest_test.goose (WS8): a guest that draws 5 pictures a second, in a world with loose matter, on the real solver. A tick needs what the chip found out four ticks before, and the work goes to the
// chip at the end of a picture. So without waiting for the chip only four ticks run in a picture, and 12 are needed: the guest falls behind for ever, however quick the chip is.
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import logic from "../../src/logic";
import matter from "../../src/matter";
import session from "../../src/session";
import solid from "../../src/solid";
import world from "../../src/world";
import std;
import vec;
import files from "../matter";
extern fn c_close() = "gfx_close";

var d = data::Store { .. };   var w = world::World { .. };   var m = matter::Matter { .. };   var c = logic::Circuit { .. };   var s = session::Session { .. };
var signals: logic::Signal[>..] = [];
let PICTURE = 200.0;                            // milliseconds
let PICTURES = 20;

fn cells(metres: f64) -> i32 { return matter::half_up(metres * 16.0 * 65536.0); }
fn tick() {
    s.due = 1;
    gfx::frame_begin();
    while !session::open_tick(s, w, m) { gfx::flush(); }
    session::run_tick(s, w, m, c, signals);
    gfx::frame_end();
    signals.clear();
}
// How far behind the host the guest is after its pictures, and how many ticks ran in one at most. The time of the pictures is played, that of the ticks is real.
fn plays(waits: bool) -> i64, i64 {
    let none: session::Order[..1] = [];
    while s.ahead_to < s.tick + 4 { session::take_list(s, s.ahead_to + 1, none); }
    let first = s.ahead_to;  var now = 1000.0;  var most = 0;
    s.last_ms = -1.0;  s.spent = 0.0;
    for i in 0..PICTURES {
        now += PICTURE;
        while s.ahead_to - first < ((now - 1000.0) * 0.06) as! i64 { session::take_list(s, s.ahead_to + 1, none); }
        gfx::frame_begin();
        session::clock(s, now, 60.0);
        if !waits { s.hurries = false; }
        var ran = 0;
        while session::open_tick(s, w, m) { session::run_tick(s, w, m, c, signals);  signals.clear();  ran += 1; }
        gfx::frame_end();
        assert(m.fault == 0);
        most = max(most, ran);
        sleep(0.03);                            // the chip gets time to end what a picture gave it, as on a phone
        s.spent = 0.0;                          // the played pictures do not contain the real time of the ticks
    }
    return s.ahead_to - s.tick, most;
}
fn ::main() {
    assert(gfx::init(true));
    var rows: data::Row<matter::MaterialRecipe>[>..] = [];
    assert(files::read("assets/base/matter", rows));
    matter::create(m, 60000);
    matter::materials_take(m, rows);
    if file_exists("slow_guest.agon") { delete_file("slow_guest.agon"); }
    assert(session::open(s, w, m, c, d, "slow_guest.agon", true));
    if m.recipes.len < 3 { matter::materials_take(m, rows); }
    tick();
    session::set_role(s, session::Role.Host);
    let sand, there = matter::find(m, "sand");
    assert(there);
    session::submit(s, session::Command.Matter { brush: matter::Brush { at: matter::as_fine([0.0, 1600.0, 0.0]), radius: cells(0.2), amount: 65536, recipe: sand, heat: 290 * 256, move: [0, 0, 0] } });     // it falls from 100 m, so it does not come to rest
    for i in 0..10 { tick(); }
    session::set_role(s, session::Role.Guest);
    let far, most = plays(false);
    print("without waiting for the chip: after ", PICTURES, " pictures of ", PICTURE, " ms ", far, " ticks behind, at most ", most, " ticks in a picture");
    let far2, most2 = plays(true);
    print("as the game does it:          after ", PICTURES, " pictures of ", PICTURE, " ms ", far2, " ticks behind, at most ", most2, " ticks in a picture");
    print(m.loads[(s.tick - 5) % 16].particles, " bits, awake ", m.awake);
    assert(m.awake > 0 && far > 60 && far2 < 30);
    matter::solver_close(m);
    c_close();
    print("ok");
}
