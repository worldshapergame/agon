// tests/matter/chip_test.goose (WS4): the single operations that the solver rests on, chip against processor (src/matter/chip.goose).
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import world from "../../src/world";
import data from "../../src/data";
import solid from "../../src/solid";
import matter from "../../src/matter";
import matter.chip;
import std;
extern fn c_close() = "gfx_close";

fn main() {
    assert(gfx::init(true));
    var text: u8[>..] = [];
    let fine = matter::chip_told(text);
    print(text);
    assert(fine);
    c_close();
}
