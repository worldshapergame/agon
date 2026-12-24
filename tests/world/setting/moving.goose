// tests/world/setting/moving.goose (WS3): the picture while something happens. Every frame is a real one: pages are made with the usual limits,
// and rays ask for the next. In every frame some rays are compared with the exact world. For world/live and world/building.
//   hole      nothing is seen where all exact rays around it meet matter
//   behind    more than twice as far as all of them: a wall that is not there yet. Coarser than it should be is allowed for a moment
import vec;
import core;
import world;
import .setting;
import .through;
import .rays;
namespace setting;

var holes = 0;
var behind = 0;
var rays_asked = 0;
var watched: i32 = 0;                          // the steps of the ray of this pixel are printed

fn far_to(w: const world::World&, at: core::FinePos, c: const Camera&, x: f64, y: f64) -> f64 {       // exact, metres; -1: nothing
    let px = ((x + 0.5 - WIDE * 0.5) * c.angle) as f32;
    let py = ((y + 0.5 - HIGH * 0.5) * c.angle) as f32;
    let d = normalize(float3 { c.ahead[0] + c.right[0] * px - c.up[0] * py, c.ahead[1] + c.right[1] * px - c.up[1] * py, c.ahead[2] + c.right[2] * px - c.up[2] * py });
    let h, met = world::ray_from(w, at, d, 1.0e6);
    return if met { h.t } else { -1.0 };
}
fn one_frame(w: world::World&, at: core::FinePos, turn: f64, tilt: f64, number: i64, seen: Seen&) {
    var c = eye(at, turn, tilt, 60.0, WIDE, HIGH);
    let v = view_of(at, c, 900);
    c.finest = watched;
    show(w, v, c, 1, seen);
    for n in 0..12 {                           // other places in every frame
        let x = 3 + ((n * 37 + number * 11) % (WIDE - 6)) as i32;
        let y = 3 + ((n * 23 + number * 7) % (HIGH - 6)) as i32;
        var most = 0.0;
        var none = false;
        for k in 0..5 {
            let far = far_to(w, at, c, x + [0.0, -2.0, 2.0, -2.0, 2.0][k], y + [0.0, -2.0, -2.0, 2.0, 2.0][k]);
            if far < 0.0 { none = true; break; }
            if far > most { most = far; }
        }
        if none { continue; }
        rays_asked += 1;
        let far = seen.far[y as i64 * WIDE + x];
        if far < 0.0 { holes += 1; if holes < 8 { print("      a hole in frame ", number, " at ", x, " ", y, ": exact ", most, " m"); } }
        else if far > 2.0 * most { behind += 1; if behind < 8 { print("      frame ", number, " at ", x, " ", y, " sees ", far, " m far, exact ", most, " m"); } }
    }
}
fn say(name: const u8[:]) {
    print("  ", name, ": ", rays_asked, " rays, holes ", holes, ", too far ", behind, "; ", world::pages.done.asked, " asked for and ", world::pages.done.baked, " made in the last frame");
    assert(holes == 0);
    assert(behind * 500 <= rays_asked);
    rays_asked = 0;  behind = 0;
}
