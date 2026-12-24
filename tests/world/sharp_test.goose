// tests/world/sharp_test.goose (WS3): how sharp the picture is while the eye turns by 120 degrees in a second: setting/sharp.goose. AGON_ONLY="run", "space": two more ways to move.
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import world from "../../src/world";
import setting from "./setting";

fn main() { setting::sharp_on_the_way("turn"); }
