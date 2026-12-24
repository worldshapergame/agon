// tests/render/light_test.goose (WS6): the kind `light`. What mods/agon.base/light/ says is what the code has without it; every
// field has its words for the data editor; a mod's change reaches the renderer; other numbers of `quality` still give a picture; passes of mods run after the pass they name.
import core from "../../src/core";     import host from "../../src/host";       import gfx from "../../src/gfx";
import data from "../../src/data";     import world from "../../src/world";     import solid from "../../src/solid";
import matter from "../../src/matter"; import logic from "../../src/logic";     import render from "../../src/render";
import .scene;
import .numbers;
import vec;
import std;
import math;

fn has_words<T>(v: const T&, names: const u8[:][:]) {
    for name in names {
        let f = render::describe(v, name);
        if f.help.len < 10 || f.group.len == 0 || f.lo >= f.hi { print("no words for ", name); assert(false); }
    }
    assert(render::describe(v, "nothing").help.len == 0);
}

fn main() {
    let sky = render::Sky { .. };
    let sun = render::Sun { .. };
    let sight = render::Sight { .. };
    let look = render::ScreenLook { .. };
    let quality = render::Quality { .. };
    has_words(sky, ["haze", "haze_height", "haze_forward", "haze_keeps", "ozone", "air", "ground", "sun_size"]);
    has_words(sun, ["up", "around", "strength", "color"]);
    has_words(sight, ["exposure", "nerves", "pupil"]);
    has_words(look, ["screen", "room", "saturation", "lively", "knee"]);
    has_words(quality, ["scale", "short_side", "still_frames", "moving_frames", "waves_frames", "bounce_frames", "learns", "searches", "paths", "caustic_frames", "caustic_moving_frames", "extras"]);
    let limits = render::Weak { .. };
    has_words(limits, ["memory", "free", "first_pictures", "piece_ms", "good_pictures", "good_ms", "slow_ms", "slow_pictures", "settle", "software", "plain", "bricks", "lists", "pages", "blocks", "report"]);

    // The base game's files, over structs in which everything is another number
    assert(host::storage_write("mods/test.moon/light/moon.json", "{ \"change\": { \"sky\": { \"haze\": { \"times\": 0.1 }, \"sun_size\": \"1.2 deg\" }, \"eye\": { \"exposure\": 0.5 }, \"look\": { \"room\": \"dark\" }, \"quality\": { \"scale\": 0.25 } } }"));
    let base = data::Source { id: "agon.base", version: "0.0.3", dir: "assets/base" };
    let moon = data::Source { id: "test.moon", version: "1.0.0", dir: "mods/test.moon" };
    var d = data::Store { .. };
    let alone = [base];
    let real = data::open(d, alone, "") && data::version(d, "light") > 0;
    if real {
        var s = render::Sky { haze: 3.0, haze_height: 1.0, haze_forward: 0.0, haze_keeps: 0.0, ozone: 9.0, air: 9.0, ground: 0.0, sun_size: 9.0 };
        var u = render::Sun { up: 1.0, around: 1.0, strength: 9.0, color: [9.0; 3] };
        var e = render::Sight { exposure: 9.0, nerves: [9.0; 2], pupil: [9.0; 2] };
        var l = render::ScreenLook { screen: 9.0, room: render::Room.Dark, saturation: 9.0, lively: 9.0, knee: 9.0 };
        var q = render::Quality { scale: 0.9, short_side: 9, still_frames: 9.0, moving_frames: 9.0, waves_frames: 9.0, bounce_frames: 9.0, learns: 9, searches: 9, paths: 9, caustic_frames: 9.0, caustic_moving_frames: 9.0 };
        let all = render::read_light(d, "sky", s) && render::read_light(d, "sun", u) && render::read_light(d, "eye", e) && render::read_light(d, "look", l) && render::read_light(d, "quality", q);
        var less = render::Quality { .. };
        var weak = render::Weak { memory: 9, free: 9, first_pictures: 9, piece_ms: 9.0, good_pictures: 9, good_ms: 9.0, slow_ms: 9.0, slow_pictures: 9, bricks: 9, lists: 9, pages: 9, blocks: 9, settle: 9.0, software: 9, plain: 9, report: 9.0 };
        assert(render::read_light(d, "low", less) && render::read_light(d, "weak", weak));                                  // what a weak chip gets: src/render/weak.goose
        weak.report = 0.0;  weak.plain = 0;                                         // a test build asks for its log, and may have the plain picture
        assert(weak == render::Weak { .. } && less.extras == 0 && less.short_side < q.short_side && less.still_frames <= q.still_frames);
        var grounds: data::Row<render::Ground>[>..] = [];
        assert(data::table(d, "light/ground", grounds) && grounds.len >= 6);
        for &g in grounds { for v in g.value.gives { assert(v > 0.0 && v < 1.0); }  assert(g.value.rough == 1.0 && g.value.ior == 1.0); }       // all of them matt today
        for &p in data::problems(d) { print(p.file, " line ", p.line, ": ", p.text); }
        assert(all && data::problems(d).len == 0);
        assert(s == sky && u == sun && e == sight && l == look && q == quality);
    }
    else { print("the data layer is only a stand-in here: the files of mods/agon.base/light/ were not read"); }

    // In the renderer: with a mod over it, and with quality at its ends
    gfx::headless_width = 320;
    gfx::headless_height = 200;
    assert(gfx::init(true));
    var r = render::Renderer { shows_stand_in: true, .. };
    assert(render::create(r, 320, 200));
    let view = scene::load(r, "../../../../tests/render/golden/noon.scene");
    let shown = numbers::reader(320, 200);
    let w = world::World { .. };
    let m = matter::Matter { .. };
    let c = logic::Circuit { .. };
    if real {
        let both = [base, moon];
        assert(data::open(d, both, ""));
        render::reload(r, d);
        for &p in data::problems(d) { print(p.file, " line ", p.line, ": ", p.text); }
        assert(data::problems(d).len == 0);
        assert(abs(r.sky.haze - 0.1) < 1.0e-6 && abs(r.sky.sun_size - 1.2) < 1.0e-6 && r.sight.exposure == 0.5 && r.look.room == render::Room.Dark);
        assert(r.quality.scale == 0.25 && r.inner[0] == 80 && r.inner[1] == 50 && r.quality.paths == quality.paths);
    }
    for turn in 0..3 {
        if turn == 1 { r.quality = render::Quality { scale: 0.1, short_side: 100, still_frames: 1.0, moving_frames: 1.0, waves_frames: 0.25, bounce_frames: 1.0, learns: 256, searches: 64, paths: 0, caustic_frames: 1.0, caustic_moving_frames: 1.0 }; }
        if turn == 2 { r.quality = render::Quality { scale: 1.0, still_frames: 1000.0, moving_frames: 100.0, waves_frames: 100.0, learns: 16384, searches: 5000, paths: 20000, caustic_frames: 1000.0, caustic_moving_frames: 100.0 }; }
        render::resize(r, 320, 200);
        for i in 0..12 {
            gfx::frame_begin();
            render::frame(r, w, m, c, view, 1.0 / 60.0);
            if i == 11 { numbers::ask(shown, r.picture[1 - (r.frame & 1)]); }
            gfx::frame_end();
        }
        var seen: float4[>..] = [];
        numbers::get(shown, seen);
        var light = 0.0;
        for y in 0..r.outer[1] { for x in 0..r.outer[0] { light += seen[y * 320 + x].y / r.last_exposure * 1000.0 / (r.outer[0] * r.outer[1]); } }
        print("quality ", turn, ": inner size ", r.inner[0], " x ", r.inner[1], ", mean light ", light);
        assert(light > 500.0 && light < 20000.0);
    }

    // Passes of mods: after the one they name, whatever the order they came in; and the chip's time for all of it
    render::add_pass(r, "twice", "flat", gfx::compute("render/added.comp PASS=1"));
    render::add_pass(r, "flat", "gather", gfx::compute("render/added.comp PASS=0"));
    render::add_pass(r, "never", "no such pass", gfx::compute("render/added.comp PASS=1"));
    var stats = render::Stats { .. };
    for i in 0..4 {
        gfx::frame_begin();
        stats = render::frame(r, w, m, c, view, 1.0 / 60.0);
        if i == 3 { numbers::ask(shown, r.picture[1 - (r.frame & 1)]); }
        gfx::frame_end();
    }
    var seen: float4[>..] = [];
    numbers::get(shown, seen);
    for &light in seen { assert(light.x == 0.5 && light.y == 1.0 && light.z == 1.5); }
    print("passes of mods run where they should; ", stats.gpu_ms, " ms on this chip, ", stats.samples, " rays of the eye for each pixel");
    assert(stats.gpu_ms > 0.0 && stats.scale == 1.0 && stats.samples == 1.0);
}
