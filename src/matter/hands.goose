// src/matter/hands.goose (WS4): hands: a piece that somebody holds stays where it is held, and falls when it is let go. The work itself: shaders/matter/hand.comp.
//
// A hand is a joint of this tick (Acts.joints) of the kind Hand:
//   b      the number of the piece that is held. Only solids that are one piece have one: what is poured, and what place_box makes with a number.
//          Or a loose piece of the world: loose.goose makes matter of it when it is taken for the first time
//   at     where the hand is now. Move it, and the piece follows
//   to     where on the piece the hand holds it, counted from the middle of the piece: the same as long as it is held. 0: by its middle.
//          On a loose piece of the world: a place in its own frame, as world::RayHit.at says it
//   force  how strong the hand is, in newtons, beside carrying the weight. 0: as strong as HAND_FORCE says
//   a      the ground (0): the hand hangs in the world
// The list says it in every tick anew. A piece that is no longer in it is let go: it falls, and if the hand was moving it flies on like that.
// The piece does not turn in the hand: something that hits it turns it, but the hand stops that.
import core;
import gfx;
import solid;
import std;
import world;
namespace matter;

let HANDS: i64 = 32;                           // in one tick
let HAND: i64 = 40;                            // words for each: hand.comp
let HAND_FORCE: f64 = 1000.0;                  // N. So much can a strong person push. It moves a block of 25 cm of iron (123 kg) with 8 m/s2, one of granite (41 kg) with 24, and nothing with more than 60 (hand.comp)
let HAND_AT: u32 = 0xffffffff;                 // no recipe: a stroke with this one is a hand, not something poured
let HAND_WAKES: f64 = 24.0;                    // cells of level 0: whoever takes something wakes what rests so near to it. Larger things wake from there on, brick by brick
fn fine_place(p: core::FinePos) -> f64[3] { return [p.cell.x + p.sub[0] / 32768.0, p.cell.y + p.sub[1] / 32768.0, p.cell.z + p.sub[2] / 32768.0]; }        // in cells of level 0
fn hands_take(m: Matter&, w: const world::World&, all: const solid::Joint[:]) {
    m.hands.clear();
    var count: i64 = 0;
    for j in all {
        var piece = j.b.id;  var on = fine_place(j.to);
        let i = if j.kind == solid::JointKind.Hand { loose_of(m, piece) } else { -1 };
        if i >= 0 { on = loose_grip(m.loose[i], on);  piece = m.loose[i].piece as! u32; }
        else { let p, there = world::piece(w, j.b);  if there { continue; } }               // a piece of the world that is no matter: its number means something else here
        if j.kind != solid::JointKind.Hand || piece == 0 || piece > PIECES as! u32 || count >= HANDS { continue; }
        if count == 0 { for k in 0..4 { m.hands.push(0); } }
        count += 1;
        let hand = fine_place(j.at);
        let at: f64[3] = [hand[0] - on[0], hand[1] - on[1], hand[2] - on[2]];                 // here its middle belongs
        // Did it hold this one a tick ago already? The list of strokes knows it: it is saved with the world, so everybody wakes the same
        var before = false;
        for &s in m.strokes { if s.recipe == HAND_AT && s.piece == piece as! i32 && s.tick >= m.now - 1 { before = true;  s.tick = m.now; } }
        if !before {
            stir(m, [at[0] - HAND_WAKES, at[1] - HAND_WAKES, at[2] - HAND_WAKES], [at[0] + HAND_WAKES, at[1] + HAND_WAKES, at[2] + HAND_WAKES]);
            var stay: Stroke[>..] = [];
            for s in m.strokes { if s.tick + GOES_ON >= m.now && !(s.recipe == HAND_AT && s.piece == piece as! i32) { stay.push(s); } }
            if stay.len < 256 { stay.push(Stroke { tick: m.now, at: at, recipe: HAND_AT, piece: piece as! i32 }); }
            m.strokes = copy(stay);
        }
        hand_push(m, piece, if j.force > 0 { j.force as f64 } else { HAND_FORCE }, at);
    }
    for s in m.strokes {                       // held a tick ago, and not any more
        if s.recipe != HAND_AT || s.tick != m.now - 1 || count >= HANDS { continue; }
        if count == 0 { for k in 0..4 { m.hands.push(0); } }
        count += 1;
        hand_push(m, s.piece as! u32, -1.0, s.at);
    }
    if count > 0 { m.changed = m.now; }        // who holds something wakes it. Who only looks does not
    let held = count;
    // And where are those that nobody holds? First all that moved lately, then as many of the others as there is room for: they take turns
    for go in 0..2 { for n in 0..m.loose.len {
        if count >= HANDS { break; }
        let l .= m.loose[if go == 0 { n } else { (n + m.now * 8) % m.loose.len }];
        if (l.heard >= m.now - 16) != (go == 0) { continue; }
        var has = false;
        for k in 0..held { has = has || m.hands[4 + k * HAND] == l.piece as! u32; }
        if has { continue; }
        if count == 0 { for k in 0..4 { m.hands.push(0); } }
        count += 1;
        hand_push(m, l.piece as! u32, 0.0, l.at);
    } }
    if count > 0 { m.hands[0] = count as! u32; }
}
fn hand_push(m: Matter&, piece: u32, force: f64, at: f64[3]) {
    m.hands.push(piece);
    push_real(m.hands, force as f32);
    push_real(m.hands, (at[0] - m.origin.x) as f32);  push_real(m.hands, (at[1] - m.origin.y) as f32);  push_real(m.hands, (at[2] - m.origin.z) as f32);
    for k in 5..HAND { m.hands.push(0); }
}
fn hands_run(m: Matter&, push: Push) {         // when every particle knows its brick, before the steps
    let g .= m.gpu;
    for k in 0..3 {
        if k == 1 { gfx::run(g.hand[k], gfx::flat(push), 1); } else { gfx::run_indirect(g.hand[k], gfx::flat(push), g.work, W_ARGS * 4); }
        gfx::barrier();
    }
    m.hands.clear();
}
