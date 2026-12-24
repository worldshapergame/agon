// tests/world/regions_test.goose (WS3): what was built comes back after the world was closed. The same bits, the same numbers, in the same
// order, whole or region by region; removed edits come back to their old place; damaged bytes change nothing; one picture before and after.
// docs/plans/ws3-storage.md.
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import world from "../../src/world";
import setting from "./setting";
import binary;
import os;
import vec;

var failed = 0;
fn must(what: const u8[:], good: bool) { if !good { failed += 1; print("  WRONG: ", what); } }

// What a session remembers of the edits it made: enough to do them again.
struct Known { id: core::EditId = core::EditId { .. }, here: bool = true, one: setting::Drawn = setting::Drawn { .. } }
var known: Known[>..] = [];

let MIDDLES: i64 = 6;
fn middle(i: i64) -> world::Spot { return world::Spot { cell: [i * i * i * 40000 - 300000, i * 90 - 200, i * 777 - 1500], sub: [100, 200, 300] }; }       // also on both sides of 0

// So many steps of building, the same ones in every world that begins with the same number.
fn build(w: world::World&, steps: i64, seed: u32) {
    setting::begin(seed);
    var one = setting::Drawn { .. };
    for step in 0..steps {
        let what = setting::within(20);
        let soft = setting::within(2) == 0;
        if what < 11 || known.len < 10 {
            let about = setting::power(setting::within(24) - 8);
            setting::any_edit(setting::near(middle(setting::within(MIDDLES)), 200.0, 80.0, 200.0), about, setting::within(5), setting::any_op(soft), soft, one);
            one.e.by.slot = setting::within(3) as! u8;
            if setting::within(40) == 0 { one.e.on.id = 300; }         // on a piece
            var k = Known { id: core::EditId { id: (known.len as! u32 + 1) * 2654435761 }, .. };
            k.one = one;
            known.push(k);
            setting::put(w, k.id, one);
            continue;
        }
        let k = setting::within(known.len);
        let id = known[k].id;
        if what < 15 {
            if known[k].here { world::remove(w, id); } else { setting::put(w, id, known[k].one); }
            known[k].here = !known[k].here;
        } else if what < 18 {                  // another place, often in another region
            var e = known[k].one.e;
            e.at = world::fine_of(setting::near(world::spot_of(e.at), 400.0, 100.0, 400.0));
            e.blend = if e.blend == 0 { 65536 } else { 0 };
            world::set(w, id, e);
            if known[k].here { known[k].one.e = e; }
        } else if known[k].here && known[k].one.points.len > 0 && known[k].one.points.len < 34 {
            for i in 0..5 {
                let p = world::StrokePoint { step: [(setting::within(1000) - 500) as! i16, 500, 200], r: (90 + i) as! u16 };
                world::stroke_point(w, id, p);
                known[k].one.points.push(p);
            }
        }
    }
}
// What lies at many places, as one number.
fn answers(w: const world::World&, seed: u32) -> u64 {
    setting::begin(seed);
    var n = world::Near { .. };
    var h: u64 = 14695981039346656037;
    for i in 0..3000 {
        let k = setting::within(known.len);
        let size = setting::power(known[k].one.e.level) * 30.0;
        let level = known[k].one.e.level as i32 - 3 + setting::within(8) as i32;
        let l = if level < -14 { -14 } else if level > 28 { 28 } else { level };
        let f = world::frame_of(setting::near(world::spot_of(known[k].one.e.at), size, size, size), l, l);
        world::find(w, f, n);
        for j in 0..4 {
            let d, recipe = world::reach(w, n, [setting::within(262145) / 32768.0, setting::within(262145) / 32768.0, setting::within(262145) / 32768.0]);
            h = (h ^ binary::bits_of_f32(d)) * 1099511628211;
            h = (h ^ recipe) * 1099511628211;
        }
    }
    return h;
}
fn bytes_of_region(w: const world::World&, key: core::RegionKey, out: u8[>..]&) { out.clear();  let one = [key];  world::write(w, one, out); }
// Two worlds: the same number, the same regions, the same bytes for each of them, the same matter.
fn same(name: const u8[:], a: const world::World&, b: const world::World&) {
    var ra: world::RegionState[>..] = [];
    var rb: world::RegionState[>..] = [];
    world::regions(a, ra);
    world::regions(b, rb);
    var good = ra.len == rb.len && world::hash(a) == world::hash(b);
    must(str(name, ": number of the world"), world::hash(a) == world::hash(b));
    must(str(name, ": how many regions: ", ra.len, " and ", rb.len), ra.len == rb.len);
    var x: u8[>..] = [];
    var y: u8[>..] = [];
    var wrong = 0;
    for &r in ra {
        let i = rb.find_index() { it.key == r.key };
        if i < 0 || rb[i].hash != r.hash { wrong += 1; continue; }
        if r.key.level == world::REST { continue; }                    // its table has another order
        bytes_of_region(a, r.key, x);
        bytes_of_region(b, r.key, y);
        if x != y { wrong += 1; }
    }
    must(str(name, ": ", wrong, " regions differ"), wrong == 0);
    let equal = answers(a, 9) == answers(b, 9);
    must(str(name, ": matter differs"), equal);
    for &k in known {
        let e, here = world::edit(b, k.id);
        if here != k.here { wrong += 1; continue; }
        if !here { continue; }
        if e.at != k.one.e.at || e.recipe != k.one.e.recipe || e.by != k.one.e.by || e.on != k.one.e.on || e.blend != k.one.e.blend { wrong += 1; }
        if k.one.points.len == 0 { continue; }
        var points: world::StrokePoint[>..] = [];
        let _ = world::stroke(b, k.id, points);
        if points.len != k.one.points.len { wrong += 1; continue; }
        for i in 0..points.len { if points[i] != k.one.points[i] { wrong += 1; } }
    }
    must(str(name, ": ", wrong, " edits are not what was built"), wrong == 0);
    print(name, ": ", if good && equal && wrong == 0 { "the same" } else { "NOT the same" }, ", ", ra.len, " regions, ", known.len, " edits");
}

fn saving() {
    known.clear();
    var w = world::World { .. };
    world::create(w, 0, 3);
    build(w, 3000, 1);
    var removed = 0;
    for &k in known { if !k.here { removed += 1; } }
    must("there are removed ones", removed > 100);

    // Everything in one go.
    var all: u8[>..] = [];
    world::write(w, [], all);
    var b = world::World { .. };
    world::create(b, 0, 3);
    must("it can be read", world::read(b, all));
    print(known.len, " edits, ", removed, " of them removed: ", all.len, " bytes");
    same("read in one go", w, b);

    // As a session does it: first the table, then what the world asks for.
    var c = world::World { .. };
    world::create(c, 0, 3);
    var bytes: u8[>..] = [];
    bytes_of_region(w, core::RegionKey { level: world::REST, .. }, bytes);
    must("the table can be read", world::read(c, bytes));
    must("the number is known before the regions are there", world::hash(c) == world::hash(w));
    must("a tick has to wait", !world::begin_tick(c, 1));
    var keys: core::RegionKey[>..] = [];
    world::wanted(c, keys);
    let asked = keys.len;
    while keys.len > 0 {
        bytes_of_region(w, keys[keys.len / 2], bytes);
        must("a region can be read", world::read(c, bytes));
        keys.clear();
        world::wanted(c, keys);
    }
    must("a tick can begin", world::begin_tick(c, 1));
    same(str("read region by region (", asked, ")"), w, c);

    // Both go on, one of them with the bytes of the other: the order must be the same for new edits and for removed ones that come back.
    var before: Known[>..] = [];
    for &k in known { before.push(k); }
    build(w, 1500, 2);
    known.clear();
    for &k in before { known.push(k); }
    build(c, 1500, 2);
    same("both went on after that", w, c);

    // The same world again: nothing is left of the one before.
    let old = world::hash(c);
    must("it can be read over it", world::read(c, all));
    known.clear();
    for &k in before { known.push(k); }
    same("an older state over a newer one", b, c);
    world::create(c, 0, 3);
    var fresh = world::World { .. };
    world::create(fresh, 0, 3);
    var none: world::RegionState[>..] = [];
    world::regions(c, none);
    must("a new world is empty", world::hash(c) == world::hash(fresh) && none.len == 1 && c.mem.len == fresh.mem.len && answers(c, 5) == answers(fresh, 5));
    must("it was another one", old != world::hash(c));

    // A region that no file has.
    must("the table can be read", world::read(c, all[0..first_part(all)]));
    keys.clear();
    world::wanted(c, keys);
    for k in keys { bytes_of_region(c, k, bytes);  must("a region as if nobody had been there", world::read(c, bytes)); }
    none.clear();
    world::regions(c, none);
    must("they are empty then", none.len == 1 && world::begin_tick(c, 1));
}
fn first_part(all: const u8[:]) -> i64 {       // length of the first region in these bytes
    var at = 1;
    for i in 0..3 { while all[at] > 127 { at += 1; } at += 1; }
    return at + 5 + binary::u32le(all, at + 1);
}

// Every single value counts: it changes the number of the world, and comes back from the bytes.
fn values() {
    var plain = setting::Drawn { .. };
    plain.e = world::Edit { shape: world::EditShape.Block { half: [70000, 80000, 90000], r: 100 }, level: -3, at: setting::place(1.0, 2.0, 3.0), recipe: 5, .. };
    var numbers: u64[>..] = [];
    for i in 0..26 {
        var e = plain.e;
        match i {
            0 => {}, 1 => { e.op = world::EditOp.Paint; }, 2 => { e.op = world::EditOp.Grab; }, 3 => { e.level = -4; }, 4 => { e.on.id = 77; },
            5 => { e.at.cell.x += 1; }, 6 => { e.at.cell.y -= 1; }, 7 => { e.at.cell.z += 1152921504606846900; }, 8 => { e.at.sub[0] += 1; }, 9 => { e.at.sub[1] = 32767; }, 10 => { e.at.sub[2] += 1; },
            11 => { e.turn.q[0] = -3; }, 12 => { e.turn.q[1] = 3; }, 13 => { e.turn.q[2] = 3; }, 14 => { e.turn.q[3] = -32768; }, 15 => { e.blend = 1; }, 16 => { e.strength = -2147483648; }, 17 => { e.recipe = 4294967295; },
            18 => { e.by.slot = 255; }, 19 => { e.shape = world::EditShape.Block { half: [70000, 80000, 90001], r: 100 }; }, 20 => { e.shape = world::EditShape.Block { half: [70000, 80000, 90000], r: 101 }; },
            21 => { e.shape = world::EditShape.Ball { r: 2147483647 }; }, 22 => { e.shape = world::EditShape.Tube { r: 7, half_len: 0 }; }, 23 => { e.shape = world::EditShape.Ring { r: 7, t: 0 }; }, 24 => { e.shape = world::EditShape.Stroke { first: 0, count: 0 }; },
            _ => { e.shape = world::EditShape.Ball { r: -5 }; },
        }
        var w = world::World { .. };
        world::create(w, 0, 3);
        world::add(w, core::EditId { id: 4000000000 }, e);
        let h = world::hash(w);
        must(str("value ", i, " changes the number"), !contains(numbers, h));
        numbers.push(h);
        var bytes: u8[>..] = [];
        world::write(w, [], bytes);
        var b = world::World { .. };
        world::create(b, 0, 3);
        let good = world::read(b, bytes);
        let back, here = world::edit(b, core::EditId { id: 4000000000 });
        let fits = back.at == e.at && back.turn == e.turn && back.level == e.level && back.on == e.on && back.by == e.by && back.blend == e.blend && back.strength == e.strength && back.recipe == e.recipe;
        must(str("value ", i, " comes back"), good && here && fits && world::hash(b) == h);
    }
    print("every value counts and comes back: ", numbers.len, " edits that differ in one of them");
}

// Bytes that are not what was written: nothing may crash, and what is refused changes nothing.
fn damaged() {
    known.clear();
    var w = world::World { .. };
    world::create(w, 0, 3);
    build(w, 60, 4);
    var all: u8[>..] = [];
    world::write(w, [], all);
    let was = world::hash(w);
    var refused = 0;
    var taken = 0;
    var changed = 0;
    setting::begin(77);
    for i in 0..6000 {
        var bad: u8[>..] = [];
        if i % 10 == 0 { for k in 0..setting::within(200) { bad.push(setting::within(256) as! u8); } if i % 20 == 0 && bad.len > 0 { bad[0] = world::FORMAT; } }
        else if i % 10 == 1 { bad.append(all[0..setting::within(all.len)]); }
        else {
            bad.append(all);
            for k in 0..1 + setting::within(3) { let at = setting::within(bad.len); bad[at] = if setting::within(2) == 0 { bad[at] ^ (1 << setting::within(8)) as! u8 } else { setting::within(256) as! u8 }; }
        }
        if bad.len == 0 { continue; }
        if world::read(w, bad) {
            taken += 1;
            // What it took must be something it can write and read again.
            var again: u8[>..] = [];
            world::write(w, [], again);
            var b = world::World { .. };
            world::create(b, 0, 3);
            must("what was taken can be written and read", world::read(b, again) && world::hash(b) == world::hash(w));
            world::create(w, 0, 3);
            must("the good bytes", world::read(w, all) && world::hash(w) == was);
        } else {
            refused += 1;
            if world::hash(w) != was { changed += 1; }
        }
    }
    must(str(changed, " times refused bytes changed the world"), changed == 0);
    must("many were refused", refused > 1000);
    print("damaged bytes: ", refused, " refused, ", taken, " taken as another world, none crashed");
}

// How long it takes with 100,000 edits.
fn speed() {
    known.clear();
    var w = world::World { .. };
    world::create(w, 0, 4);
    var one = setting::Drawn { .. };
    setting::begin(5);
    let count = 100000;
    for i in 0..count {
        setting::any_edit(setting::near(world::Spot { .. }, 19000.0, 10.0, 19000.0), setting::power(setting::within(9) - 3), setting::within(4), setting::any_op(false), false, one);
        setting::put(w, core::EditId { id: (i + 1) as u32 }, one);
    }
    var bytes: u8[>..] = [];
    let a = host::now_ms();
    world::write(w, [], bytes);
    let b = host::now_ms();
    var c = world::World { .. };
    world::create(c, 0, 4);
    let good = world::read(c, bytes);
    let d = host::now_ms();
    var states: world::RegionState[>..] = [];
    let e = host::now_ms();
    world::regions(w, states);
    let f = host::now_ms();
    must("the large world", good && world::hash(c) == world::hash(w));
    print(count, " edits in ", states.len, " regions: ", bytes.len / count, " bytes each; written in ", b - a, " ms, read in ", d - b, " ms; the table of all regions: ", f - e, " ms");
    must("reading is not slow", d - b < 5000.0);
}

// The picture, too: the chip must not keep what was in the world before.
fn picture() {
    if !gfx::init(true) { print("no chip here: no picture"); failed += 1; return; }
    known.clear();
    var w = world::World { .. };
    world::create(w, 0, 5);
    let eye = setting::eye(setting::place(0.0, 1.7, 0.0), 0.0, -10.0, 60.0, 96, 54);
    let v = setting::view_of(setting::place(0.0, 1.7, 0.0), eye, 0);
    let ball = world::Edit { shape: world::EditShape.Ball { r: 16 * 65536 }, at: setting::place(0.0, 0.0, -6.0), recipe: 1, .. };
    world::add(w, core::EditId { id: 1 }, ball);
    var seen = setting::Seen { .. };
    var first: f32[>..] = [];
    setting::show(w, v, eye, FRAMES, seen);
    let with_ = seen.far[27 * 96 + 48];
    first.append(seen.far);
    var bytes: u8[>..] = [];
    world::write(w, [], bytes);
    world::create(w, 0, 5);
    setting::show(w, v, eye, FRAMES, seen);
    let without = seen.far[27 * 96 + 48];
    must("it can be read", world::read(w, bytes));
    setting::show(w, v, eye, FRAMES, seen);
    let other, most = apart(first, seen.far);
    setting::show(w, v, eye, FRAMES, seen);
    let other2, most2 = apart(first, seen.far);
    print("a ball in front: ", with_, " m; in the empty world: ", without, " m; after reading: ", seen.far[27 * 96 + 48], " m, ", other, " of ", first.len, " pixels differ, at most ", most * 1000.0, " mm; later ", other2, ", ", most2 * 1000.0, " mm");
    must("the picture is the same again", most < 0.03 && with_ < 6.0 && without > 7.0);
}
let FRAMES: i64 = 8;
fn apart(a: const f32[:], b: const f32[:]) -> i64, f64 {       // how many pixels show another distance, and by how much at most
    var count = 0;
    var most = 0.0;
    for i in 0..a.len { if a[i] != b[i] { count += 1; } let d = abs(a[i] - b[i]) as f64; if d > most { most = d; } }
    return count, most;
}

fn main() {
    var only: u8[>..] = [];
    let _ = env("AGON_ONLY", only);            // one part alone: they can run side by side
    if only == "" || only == "saving" { saving(); }
    if only == "" || only == "values" { values(); }
    if only == "" || only == "damaged" { damaged(); }
    if only == "" || only == "speed" { speed(); }
    if only == "" || only == "picture" { picture(); }
    assert(failed == 0);
    print("saved and back");
}
