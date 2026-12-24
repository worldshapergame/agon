// tests/matter/fire_test.goose (WS4): fire needs fuel, air and heat. The same glowing stone beside a pile of sticks that burns,
// beside a block buried in sand (no air), beside sticks of stone (no fuel); and a pile without a glowing stone (no heat).
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import world from "../../src/world";
import data from "../../src/data";
import solid from "../../src/solid";
import matter from "../../src/matter";
import std;
import .fires;
extern fn c_close() = "gfx_close";

fn main() {
    var p: fires::Place[>..] = [];
    fires::run([0, 1, 2, 4], 600, p);
    assert(p[0].char >= 30 && p[0].hot > p[0].was_burning && p[0].gas > 100);          // burns, spreads, leaves char and smoke
    assert(p[1].char == 0 && p[1].gas == 0 && p[1].hottest < 294.0);                   // no heat
    assert(p[2].most_hot > 20 && p[2].char <= 3);                                      // hot enough, but no air
    assert(p[3].char == 0 && p[3].gas == 0);                                           // no fuel
    c_close();                                 // or a shader that is still being built in the background is cut off
}
