// tests/world/setting/rays.goose (WS3): do rays through pages meet what is really there? Every pixel of small pictures is asked twice: through
// pages, as the renderer does it (world/check/view.comp: a beam for 8 x 8 pixels, a ray for each, one ray to the sun for all 64, one for
// each), and with `world::ray_from`, which walks through the exact world on the processor. docs/plans/ws3-pages.md §6.
//
// The two may differ by a pixel at every edge. So a ray counts as wrong only if all exact rays up to two pixels beside it say so:
//   through   it went on behind all of them: something at least 5 pixels wide was not seen
//   early     it ended before all of them: something that is not there
//   hole      it met nothing at all, and all of them did
// and for the light: the sun is seen where all of them are in the shade, or the other way round.
// What a ray costs has a limit too, about twice what the dearest of these pictures needs: a ray that goes in circles is not seen otherwise.
import vec;
import core;
import world;
import .setting;
import .through;
import .random;
namespace setting;

let WIDE: i32 = 112;
let HIGH: i32 = 72;
let ANGLE: f64 = 0.00214;                      // of a pixel on a phone held sideways: 540 of them are 60 degrees
var dear = 25.0;                               // so many looks to the sun are the most for a pixel
var rays_wrong = 0;                            // pictures in which too many rays were

root struct Exact { far: f64[>..] = [], sun: f64[>..] = [] }                // metres, -1: nothing; how far to something that shades it, -1: the sun is seen, -2: turned away from it
fn exact(w: const world::World&, at: core::FinePos, c: const Camera&, out: Exact&) {
    out.far.clear();
    out.sun.clear();
    let sun = normalize(float3 { c.sun[0], c.sun[1], c.sun[2] });
    for y in 0..c.height { for x in 0..c.width {
        let px = (x + 0.5 - c.width * 0.5) * c.angle;
        let py = (y + 0.5 - c.height * 0.5) * c.angle;
        let d = normalize(float3 { c.ahead[0] + c.right[0] * px - c.up[0] * py, c.ahead[1] + c.right[1] * px - c.up[1] * py, c.ahead[2] + c.right[2] * px - c.up[2] * py });
        let h, met = world::ray_from(w, at, d, 1.0e6);
        out.far.push(if met { h.t } else { -1.0 });
        if !met || dot(h.n, sun) <= 0.05 { out.sun.push(-2.0); continue; }
        let off = h.t * c.angle * 1.5 + 0.0002;
        let there = world::moved(world::spot_of(at), [(d.x as f64 * h.t * 524288.0) as! i64, (d.y as f64 * h.t * 524288.0) as! i64, (d.z as f64 * h.t * 524288.0) as! i64]);          // h.at counts in the frame of a piece
        let s, shaded = world::ray_from(w, world::fine_of(world::moved(if h.on.id == 0 { world::spot_of(h.at) } else { there }, [(h.n.x * off * 524288.0) as! i64, (h.n.y * off * 524288.0) as! i64, (h.n.z * off * 524288.0) as! i64])), sun, 20000.0);
        out.sun.push(if shaded { s.t } else { -1.0 });
    } }
}

fn compare_rays(name: const u8[:], w: world::World&, at: core::FinePos, turn: f64, tilt: f64, scale: f64, frames: i64) {
    var c = eye(at, turn, tilt, 10.0, WIDE, HIGH);
    c.angle = (ANGLE * scale) as f32;
    let v = view_of(at, c, 900);
    var seen = Seen { .. };
    var light = Seen { .. };
    show(w, v, c, frames, seen);
    var one: u8[>..] = [];
    if env("AGON_DEAR", one) {                 // the steps of the ray that costs most on its way to the sun
        var most = 0;  var which: i64 = 0;
        var count: i64[8] = [0; 8];
        for i in 0..seen.cost.len { let n = seen.cost[i] / 65536; count[if n < 70 { n / 10 } else { 7 }] += 1; if n > most { most = n; which = i; } }
        print("      looks to the sun, 0 to 9, 10 to 19, ...: ", count[0], " ", count[1], " ", count[2], " ", count[3], " ", count[4], " ", count[5], " ", count[6], " ", count[7], "; most ", most, " at ", which % WIDE, " ", which / WIDE, ", ", seen.far[which], " m away");
        c.finest = which as! i32;
        show(w, v, c, 1, light);
    }
    c.finest = -103;                           // only how much of the sun is seen
    show(w, v, c, 1, light);
    var right = Exact { .. };
    exact(w, at, c, right);
    var asked = 0;  var through = 0;  var early = 0;  var hole = 0;  var lit = 0;  var dark = 0;  var suns = 0;  var shown = 0;  var hits = 0;
    for y in 2..HIGH - 2 { for x in 2..WIDE - 2 {
        let i = y as i64 * WIDE + x;
        let far = seen.far[i] as f64;
        var low = 1.0e30;  var high = 0.0;  var none = 0;
        var free = 0;  var shut = 0;
        for b in -2..3 { for a in -2..3 {
            let k = i + b * WIDE + a;
            if right.far[k] < 0.0 { none += 1; } else { if right.far[k] < low { low = right.far[k]; } if right.far[k] > high { high = right.far[k]; } }
            if right.sun[k] == -1.0 { free += 1; } else if right.sun[k] >= 0.0 { shut += 1; }
        } }
        asked += 1;
        if right.far[i] >= 0.0 { hits += 1; }
        let slack = 0.02 * high + 4.0 * c.angle * high;
        var bad = "";
        if none == 0 && far < 0.0 { hole += 1; bad = "a hole"; }
        else if none == 0 && far > high + slack { through += 1; bad = "went through"; }
        else if far >= 0.0 && (none == 25 || none < 25 && far < low - slack) { early += 1; bad = "ends too early"; }
        if free == 25 || shut == 25 {
            suns += 1;
            let open = light.rgba[i * 4] as f64 / 255.0;
            if bad.len == 0 && free == 25 && open < 0.3 { dark += 1; bad = "in the dark, but the sun is free"; }
            if bad.len == 0 && shut == 25 && open > 0.7 { lit += 1; bad = "in the sun, but something is before it"; }
        }
        if bad.len > 0 && shown < 6 { shown += 1; print("      ", x, " ", y, ": ", bad, ": ", far, " m, exact ", low, " to ", high, " m, shade ", right.sun[i], ", level ", seen.level[i]); }
    } }
    print("  ", name, ": ", asked, " rays, ", hits, " meet matter; through ", through, ", early ", early, ", holes ", hole, "; ", suns, " to the sun: wrongly lit ", lit, ", wrongly dark ", dark, "; looks and samples ", seen.looks + seen.samples, ", to the sun ", seen.light);
    if through + early + hole > asked / 2000 || lit + dark > suns / 500 { rays_wrong += 1; print("  WRONG"); }
    else if seen.looks + seen.samples > 40.0 || seen.light > dear { rays_wrong += 1; print("  WRONG: right, but far too dear"); }
}

