// tests/sandbox/same_test.goose (sandbox): the sandbox makes only a part of the solver's shaders (Matter.lean). The same scene with all of them must give the same bits: this is the real solver, nothing simpler.
import core from "../../src/core";   import host from "../../src/host";   import gfx from "../../src/gfx";
import data from "../../src/data";   import world from "../../src/world";   import solid from "../../src/solid";   import matter from "../../src/matter";
import sandbox from "../../src/sandbox";
import std;
extern fn c_close() = "gfx_close";

var few = matter::Matter { .. };   var all = matter::Matter { .. };
fn run(m: matter::Matter&, lean: bool) -> u64 {
    m.lean = lean;  m.listens = false;  m.tells = false;
    matter::create(m, 0);
    matter::reload(m, sandbox::table);
    sandbox::scene_tray(m);  sandbox::scene_fill(m, 0);
    var hash: u64 = 0;
    for t in 0..90 {
        let w = matter::tick_whole(m, t, t % 30 == 29);
        assert(w.faults == 0);
        if t % 30 == 29 { hash = w.hash;  print(if lean { "few shaders" } else { "all shaders" }, ", tick ", t, ": ", w.particles, " particles, hash ", w.hash); }
    }
    return hash;
}
fn main() {
    assert(gfx::init(true));
    let base = data::Source { id: "agon.base", version: "", dir: "assets/base" };
    assert(data::open(sandbox::table, [base], ""));
    let a = run(few, true);  let b = run(all, false);
    assert(a == b && a != 0);
    c_close();
}
