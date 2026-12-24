// src/render/people.goose (WS6): the bodies of the other players, for shaders/render/people.glsl. STAND-IN until they are loose pieces of WS3's world:
// a head, a body, two arms and two legs that walk. The place and the look come from the session; every player has a shirt of another color.
import vec;
import std;
import math;
import core;
import session;
import .looks;
namespace render;

struct Limb { a: f32[4] = [0.0; 4], b: f32[4] = [0.0; 4] }                 // from, radius; to, number of its look
struct People { many: i32[4] = [0; 4], balls: f32[4][16] = [[0.0; 4]; 16], limbs: Limb[128] = [Limb { .. }; 128] }
let SKIN: i32 = 4032;                                                      // looks: skin, hair, trousers, shoes, then 16 shirts
let SHIRTS: u32[] = [0xC8402F, 0x2F6FC8, 0xE0A92B, 0x3F9A55, 0x8A4FBF, 0xE07B2F, 0x2FA7A7, 0xD65C94];

fn people_looks(out: Dressed[>..]&) {
    fn one(out: Dressed[>..]&, number: i32, rgb: u32, rough: f32, index: f32) {
        out.push(Dressed { number: number as! u32, look: look_polished(light_of([(rgb >> 16) as! u8, (rgb >> 8 & 255) as! u8, (rgb & 255) as! u8, 255]), index, rough) });
    }
    one(out, SKIN, 0xC99A7A, 0.6, 1.4);
    one(out, SKIN + 1, 0x3A2A1E, 0.7, 1.5);
    one(out, SKIN + 2, 0x39465C, 1.0, 1.0);
    one(out, SKIN + 3, 0x2B2725, 0.6, 1.4);
    for i in 0..16 { one(out, SKIN + 4 + i as! i32, SHIRTS[i % 8], 1.0, 1.0); }
}

// One body: its feet stand at `at` (metres from the anchor of the view), it looks along `turn` (radians, as the yaw of a player), `high` metres tall.
// step: how far its legs are apart, -1 to 1
fn add_person(all: People&, at: float3, turn: f32, high: f32, step: f32, shirt: i32) {
    if all.many[0] >= 16 { return; }
    let who = all.many[0] as i64;
    let k = high / 1.8;
    let ahead = float3 { -sin(turn), 0.0, -cos(turn) };
    let right = float3 { cos(turn), 0.0, -sin(turn) };
    let up = float3 { 0.0, 1.0, 0.0 };
    var i = who * 8;
    fn limb(all: People&, i: i64, a: float3, b: float3, r: f32, look: i32) { all.limbs[i] = Limb { [a.x, a.y, a.z, r], [b.x, b.y, b.z, look as f32] }; }
    let cloth = SKIN + 4 + shirt % 16;
    limb(all, i, at + up * (1.66 * k), at + up * (1.68 * k) + ahead * (0.01 * k), 0.115 * k, SKIN);                                          // the head
    limb(all, i + 1, at + up * (1.71 * k) - ahead * (0.02 * k), at + up * (1.70 * k) - ahead * (0.035 * k), 0.112 * k, SKIN + 1);            // hair
    limb(all, i + 2, at + up * (0.99 * k), at + up * (1.33 * k), 0.165 * k, cloth);                                                          // the body
    limb(all, i + 3, at + up * (1.36 * k) - right * (0.15 * k), at + up * (1.36 * k) + right * (0.15 * k), 0.075 * k, cloth);                // shoulders
    for side in 0..2 {
        let s: f32 = if side == 0 { -1.0 } else { 1.0 };
        let hip = at + up * (0.86 * k) + right * (0.09 * s * k);
        let foot = at + up * (0.085 * k) + right * (0.10 * s * k) + ahead * (0.32 * step * s * k);
        limb(all, i + 4 + side, hip, foot, 0.082 * k, SKIN + 2);
        let shoulder = at + up * (1.35 * k) + right * (0.225 * s * k);
        limb(all, i + 6 + side, shoulder, at + up * (0.84 * k) + right * (0.27 * s * k) - ahead * (0.26 * step * s * k), 0.05 * k, SKIN);
    }
    all.balls[who] = [at.x, at.y + 0.9 * k, at.z, 1.02 * k];
    all.many[0] += 1;
}

// Once in a picture, before render::frame: everybody else in this world, where the session has them now.
fn show_people(r: Renderer&, s: const session::Session&, view: const core::View&) {
    r.people.many[0] = 0;
    let high = session::rule(s, "height") as f32;
    for &x in session::people(s) {
        if x.who.slot == s.me.slot || x.who.slot > 15 { continue; }
        let at = core::metres(x.at, view.anchor);
        let turn = x.look[0] as f32 / 65536.0 * 6.2831853;
        let along = x.at.cell.x + x.at.cell.z;                             // walking: the legs go by the way that was made, 1.4 metres for two steps
        let walks = x.stance == 1 || x.stance == 2;
        let step = if walks { sin((along % 45) as f32 / 45.0 * 6.2831853) } else { 0.0 };
        add_person(r.people, at, turn, if high > 0.0 { high } else { 1.8 }, step, x.who.slot);
    }
}
