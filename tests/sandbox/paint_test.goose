// tests/sandbox/paint_test.goose (sandbox): every material of the strip is looked for, tapped and painted with a stroke, and what the real solver then holds is counted.
// A picture of each is left in the folder of the test.
import core from "../../src/core";   import host from "../../src/host";   import gfx from "../../src/gfx";
import data from "../../src/data";   import world from "../../src/world";   import solid from "../../src/solid";   import matter from "../../src/matter";
import sandbox from "../../src/sandbox";
import finger;
import std;
extern fn c_close() = "gfx_close";

fn main() {
    finger::start();
    for i in 0..sandbox::PAINTS.len {
        let p = sandbox::PAINTS[i];
        finger::press(sandbox::Act.Clear);
        finger::choose(p.name);
        finger::stroke(13.0, 4.0, 19.0, 13.0, 24);
        finger::frames(26);
        let n = finger::many(p.recipe);
        finger::clean(p.name);
        print(p.name, ": ", n, " particles after a stroke of 24 pictures, ", sandbox::stuff.last.particles, " in all");
        assert(n >= 12);
        var name: u8[>..] = "paint-";  format(name, i, "-", p.name, ".png");
        finger::picture(name);
    }
    c_close();
}
