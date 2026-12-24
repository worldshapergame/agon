// tests/render/caustics_test.goose (WS6): sunlight by way of water. It counts the squares in which water was found, the paths of light and
// where each of them stops, and the cells that keep their light: so it is seen at once when no caustics land, and why.
import core from "../../src/core";     import host from "../../src/host";       import gfx from "../../src/gfx";
import data from "../../src/data";     import world from "../../src/world";     import solid from "../../src/solid";
import matter from "../../src/matter"; import logic from "../../src/logic";     import render from "../../src/render";
import .scene;
import .numbers;
import vec;
import std;
import math;
import binary;

// As shaders/render/caustics.comp PASS=3 counts them
let LOOKED = 0; let FOUND = 1; let STARTED = 2; let NOTHING_THERE = 3; let MATT_AT_ONCE = 4; let INTO_THE_SKY = 5; let TOO_MANY_FACES = 6; let LANDED = 7;
let UNDER_WATER = 8; let SMALL_CELL = 9; let NO_SMALL_CELL = 10; let LARGE_CELL = 11; let TABLE_FULL = 12; let MIRRORED_FIRST = 13; let NARROW = 14;
let LIGHT_SENT = 20; let LIGHT_LANDED = 21; let LIGHT_UNDER_WATER = 22; let LIGHT_SKY = 23; let LIGHT_MATT = 24;
let CELLS = 131072;

fn whole(ticket: u32, out: u32[>..]&) {
    var bytes: u8[>..] = [];
    assert(gfx::read(ticket, bytes, true));
    out.clear();
    for i in 0..bytes.len / 4 { out.push(binary::u32le(bytes, 4 * i)); }
}

fn count(r: render::Renderer&, counts: gfx::Handle, name: const u8[:], step: f32, frames: i64) {
    let view = scene::load(r, "../../../../tests/render/golden/pool.scene");
    render::resize(r, r.window[0], r.window[1]);
    let w = world::World { .. };
    let m = matter::Matter { .. };
    let c = logic::Circuit { .. };
    var tickets: u32[3] = [0; 3];
    for i in 0..frames {                                       // counted are the last twelve: in so many every square is looked at once
        gfx::frame_begin();
        if i == frames - 12 { let nothing: u32[32] = [0; 32]; gfx::write_buffer(counts, 0, bytes_of(nothing)); }
        gfx::put(56, counts);
        render::frame(r, w, m, c, view, step);
        if i == frames - 1 { tickets = [gfx::read_later(counts, 0, 128), gfx::read_later(r.tiles, 0, 16), gfx::read_later(r.cells, 0, 16)]; }
        gfx::frame_end();
    }
    var n: u32[>..] = [];
    var squares: u32[>..] = [];
    var cells: u32[>..] = [];
    whole(tickets[0], n);
    whole(tickets[1], squares);
    whole(tickets[2], cells);
    fn part(a: u32, b: u32) -> f64 { return round(1000.0 * a / max(b, 1)) / 10.0; }
    let small = part(n[SMALL_CELL], n[SMALL_CELL] + n[NO_SMALL_CELL]);
    print(name, ", ", r.outer[0], " x ", r.outer[1], ", frames ", frames - 11, " to ", frames);
    print("  squares: ", n[LOOKED], " looked at, water or something smooth in ", n[FOUND], "; with their neighbours ", squares[0], " in the list");
    print("  paths, each frame: ", n[STARTED] / 12, " started; met nothing ", n[NOTHING_THERE] / 12, ", stopped on the ground before any water ", n[MATT_AT_ONCE] / 12, ", mirrored into the sky ", n[INTO_THE_SKY] / 12,
          ", back and forth too often ", n[TOO_MANY_FACES] / 12, ", landed ", n[LANDED] / 12, ", of these under water ", n[UNDER_WATER] / 12);
    print("  light: ", part(n[LIGHT_LANDED], n[LIGHT_SENT]), " of 100 parts landed, under water ", part(n[LIGHT_UNDER_WATER], n[LIGHT_SENT]), "; ", part(n[LIGHT_MATT], n[LIGHT_SENT]), " met no water, ", part(n[LIGHT_SKY], n[LIGHT_SENT]), " went into the sky; the water took the rest");
    print("  cells: ", cells[0], " of ", CELLS, " in use; no place in the table ", n[TABLE_FULL], " times; ", small, " of 100 parts found a small cell (where the eye looks); each path that landed gave light to ", part(n[SMALL_CELL] + n[NO_SMALL_CELL], n[LANDED]) / 100.0, "; paths narrow, wider, widest: ", n[NARROW] / 12, ", ", n[NARROW + 1] / 12, ", ", n[NARROW + 2] / 12);
    assert(n[LOOKED] == 24576 && n[FOUND] > 200 && squares[0] > 400);
    assert(n[LANDED] > n[STARTED] / 2 && n[UNDER_WATER] > n[STARTED] / 2 && n[TOO_MANY_FACES] < n[STARTED] / 100);
    assert(n[TABLE_FULL] == 0 && small > 60.0 && cells[0] > 5000 && cells[0] < CELLS as u32 * 3 / 4);
}

// Floors at other heights: wherever a floor lies between the borders of cells, its light has to find the small ones. (Once it did not for
// 7 heights of 100, and the floor was dark there.)
fn heights(r: render::Renderer&, counts: gfx::Handle) {
    let view = scene::load(r, "../../../../tests/render/study/near.scene");
    assert(abs(r.stand_in.parts[0].at[1] + 1.3) < 1.0e-6);
    let w = world::World { .. };
    let m = matter::Matter { .. };
    let c = logic::Circuit { .. };
    var least: f64 = 100.0;
    for k in 0..8 {
        let height = -1.0 - 0.012 * k as f32;
        r.stand_in.parts[0].at[1] = height;
        r.stand_in.parts[0].at[3] = height;                    // (the shader looks at this one: how far the plane is from the origin)
        r.stand_in_changed = true;
        var ticket: u32 = 0;
        for i in 0..5 {
            gfx::frame_begin();
            if i == 4 { let nothing: u32[32] = [0; 32]; gfx::write_buffer(counts, 0, bytes_of(nothing)); }
            gfx::put(56, counts);
            render::frame(r, w, m, c, view, 0.0);
            if i == 4 { ticket = gfx::read_later(counts, 0, 128); }
            gfx::frame_end();
        }
        var n: u32[>..] = [];
        whole(ticket, n);
        let small = 100.0 * n[SMALL_CELL] / max(n[SMALL_CELL] + n[NO_SMALL_CELL], 1);
        least = min(least, small);
    }
    print("floors at 8 heights: at least ", least, " of 100 parts found a small cell");
    assert(least > 15.0);
}

fn main() {
    gfx::headless_width = 480;
    gfx::headless_height = 270;
    assert(gfx::init(true));
    var r = render::Renderer { shows_stand_in: true, .. };
    assert(render::create(r, 480, 270));
    r.fixed_exposure = 0.00004;
    let counts = gfx::buffer(128);
    render::use_pipeline(r, "caustics 1", gfx::compute("render/caustics.comp PASS=3 WORLD=0"));
    count(r, counts, "still water", 0.0, 40);
    count(r, counts, "moving water", 1.0 / 60.0, 40);
    heights(r, counts);
}
