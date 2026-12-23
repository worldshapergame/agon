// tests/matter/wet_test.goose (WS4): water and heat. Burning boards go out under water; water boils on hot stone.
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
    fires::run([3, 5, 6], 450, p);
    let wet = p[0].char - p[0].char_150;  let dry = p[2].char - p[2].char_150;
    print("wood that became char after the water came: ", wet, " particles; without water: ", dry);
    assert(p[0].char_150 > 20 && dry > 40);            // both burned before, and the dry one goes on
    let cooled = p[0].mean_150 - p[0].warm / p[0].wood;  let warmed = p[2].warm / p[2].wood - p[2].mean_150;
    print("in 5 s under water the wood lost ", cooled, " K; without water it got ", warmed, " K hotter");
    assert(wet * 5 < dry && cooled > 200.0 && warmed > 200.0);  // under water the fire goes out and the wood cools
    assert(p[1].hottest < 374.0 && p[1].gas > 50);     // boiling water does not get hotter; it goes away as steam
    c_close();                                 // or a shader that is still being built in the background is cut off
}
