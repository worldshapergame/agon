// src/matter/land.goose (WS4): what matter lies on in the game: the real world, that is land, hills, caves, and what was built or dug on it. shaders/matter/land.comp asks it.
//
// Scenes and tests that make a ground of their own (m.shapes) do not get the world as well. Everybody else gets it as soon as there is a world.
// When somebody changes the world, all walls are looked for again, and what rests near the change wakes.
import core;
import std;
import world;
namespace matter;

fn land_follow(m: Matter&, w: const world::World&) {
    if m.births.len == 0 && !m.begun { return; }                   // there never was any matter: it costs nothing
    let there = w.ready && m.shapes.len == m.shapes_near;
    if there != m.land { m.land = there;  m.ground_new = true; }
    if !there { return; }
    world::feed(w);                            // what changed goes to the graphics chip; nothing when nothing did
    let now = world::hash(w);
    if now == m.world_is { return; }
    if m.world_is != 0 {
        m.ground_new = true;
        // Edits that are new, by their number. If the sum is not that of the old ones and these, something was taken away or changed: then nobody can say where, and everything wakes
        var sum = m.world_sum;
        for &k in w.kept {
            if !k.here || k.shown || (k.order as i64) <= m.world_orders { continue; }
            sum += k.sum;
            if k.edit.on.id != 0 { continue; }                     // on a piece
            if !plain(k.edit) { stir_all(m);  continue; }          // a stroke: nobody here knows its box
            let at = fine_place(k.edit.at);  let by = half_of(k.edit);
            stir(m, [at[0] - by[0] - 4.0, at[1] - by[1] - 4.0, at[2] - by[2] - 4.0], [at[0] + by[0] + 4.0, at[1] + by[1] + 4.0, at[2] + by[2] + 4.0]);
        }
        if sum != w.sum { stir_all(m); }
    }
    m.world_is = now;  m.world_orders = w.orders;  m.world_sum = w.sum;
}
