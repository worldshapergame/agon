// src/main/sandbox.goose (sandbox): the root program of the matter sandbox: one tray with real matter and nothing else of the game. scripts/build_android.py builds the APK from it;
// with --game it builds the whole game (src/main/game.goose). Both have the same exports, so native/platform/main.c is the same for both.
import core from "../core";   import host from "../host";   import gfx from "../gfx";
import data from "../data";   import world from "../world";   import solid from "../solid";   import matter from "../matter";
import sandbox from "../sandbox";

var s = sandbox::Sandbox { .. };
var events: host::Event[>..] = [];
var goes_on = true;

export fn agon_boot() -> bool {
    gfx::deep_screen(sandbox::BACK[0], sandbox::BACK[1], sandbox::BACK[2]);
    return host::init() && gfx::init(false) && sandbox::open(s);
}
export fn agon_frame_begin() -> bool {
    gfx::frame_begin();                        // waits for a free place first, so that the input is fresh
    events.clear();
    host::poll(events);
    sandbox::frame_begin(s);
    goes_on = sandbox::input(s, events);
    return goes_on;
}
export fn agon_input() {}
export fn agon_tick_open() -> bool { return sandbox::tick_open(s); }
export fn agon_is_host() -> bool { return true; }
export fn agon_tick_run() { sandbox::tick_run(s); }
export fn agon_screen_begin() { sandbox::draw(s); }
export fn agon_frame_end() { gfx::frame_end(); }
export fn agon_close() { sandbox::close(s);  host::close_app(); }
fn main() {}
