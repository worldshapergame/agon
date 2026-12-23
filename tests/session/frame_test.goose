// tests/session/frame (WS8): places in the frame of a piece: there and back, one turn after the other, the same bits in every build.
import std;
import vec;
import binary;
import core from "../../src/core";
import data from "./toy/data";
import world from "./toy/world";
import solid from "./toy/solid";
import matter from "./toy/matter";
import logic from "./toy/logic";
import session from "../../src/session";
import play from "./toy/play";

var r = rng { 5 };
fn cell(x: i64, y: i64, z: i64) -> core::FinePos { return core::FinePos { cell: core::CellPos { x: x, y: y, z: z }, .. }; }
fn apart(a: core::FinePos, b: core::FinePos) -> i64 {                       // the largest difference of an axis in 1/32768 cell
    let v = session::less(a.cell, b.cell);
    return max(max(abs(v.x * 32768 + a.sub[0] - b.sub[0]), abs(v.y * 32768 + a.sub[1] - b.sub[1])), abs(v.z * 32768 + a.sub[2] - b.sub[2]));
}
fn some_place(far: i64) -> core::FinePos {
    return core::FinePos { cell: core::CellPos { x: rand_range(r, -far, 2 * far), y: rand_range(r, -far, 2 * far), z: rand_range(r, -far, 2 * far) }, sub: [rand_int(r, 32768) as i16, rand_int(r, 32768) as i16, rand_int(r, 32768) as i16] };
}

fn there_and_back() {
    var worst = 0;
    for i in 0..20000 {
        let p = world::Piece { at: some_place(1 << 50), turn: play::turn(r), scale: rand_range(r, 32768, 200000) as i32, .. };
        let local = some_place(2000);
        let back = session::into(p, session::out_of(p, local));
        worst = max(worst, apart(back, local));
    }
    print("there and back, 2,000 cells away from the middle of a piece that lies 2^50 cells out: at most ", worst, " / 32768 cell off");
    assert(worst <= 4);
    // Not turned, not scaled: nothing is lost at all.
    for i in 0..2000 {
        let p = world::Piece { at: some_place(1 << 59), .. };
        let local = some_place(1 << 58);
        assert(apart(session::into(p, session::out_of(p, local)), local) == 0);
    }
}
fn turns() {
    let quarter = core::Turn { q: [0, 11585, 0, 11585] };                   // around y: +x goes to -z
    let p = world::Piece { at: cell(100, 0, 0), turn: quarter, .. };
    assert(apart(session::out_of(p, cell(10, 2, 0)), cell(100, 2, -10)) <= 1);
    let twice = session::turn_after(quarter, quarter);                      // half a turn
    let half = world::Piece { at: cell(0, 0, 0), turn: twice, .. };
    assert(apart(session::out_of(half, cell(10, 2, 3)), cell(-10, 2, -3)) <= 1);
    // One after the other is the same as both at once, within the 14 bits of a turn.
    var worst = 0;
    for i in 0..5000 {
        let a = world::Piece { at: some_place(5000), turn: play::turn(r), .. };
        let b = world::Piece { at: some_place(5000), turn: play::turn(r), .. };
        let x = some_place(100);
        let both = session::carried(a, b);
        worst = max(worst, apart(session::out_of(both, x), session::out_of(a, session::out_of(b, x))));
    }
    print("two turns at once or one after the other: ", worst, " / 32768 cell apart at 100 cells");
    assert(worst < 32768 / 20);
    // +y into any direction.
    let ways: i16[3][5] = [[0, 16384, 0], [16384, 0, 0], [0, 0, -16384], [0, -16384, 0], [9459, 9459, 9459]];
    for v in ways {
        let q = world::Piece { turn: session::along_y(v), .. };
        let tip = session::out_of(q, cell(0, 1000, 0));
        assert(apart(tip, cell(v[0] as i64 * 1000 / 16384, v[1] as i64 * 1000 / 16384, v[2] as i64 * 1000 / 16384)) < 65536);
    }
}
fn steps() {
    // 1,024 parts are one cell of the level; many small ones are the same as one long one.
    for level: i8 in -15..32 {
        let one = session::stepped(cell(7, 8, 9), [1024, -1024, 2048], level);
        let one_cell: i64 = 32768;
        let whole = if level >= 0 { one_cell << level } else { one_cell >> -level };
        assert(apart(one, core::FinePos { cell: session::plus(cell(7, 8, 9).cell, core::CellPos { .. }), .. }) == 2 * whole);
    }
    var sum: i64[3] = [0; 3];
    for i in 0..4096 { sum[0] += 3;  sum[1] -= 1; }
    let end = session::stepped(cell(0, 0, 0), sum, 0);
    assert(end.cell.x == 12 && end.cell.y == -4 && end.sub[0] == 0);
}
// The end of the numbers: places stay inside, nothing overflows.
fn edge() {
    let far = session::EDGE;
    let p = world::Piece { at: cell(far, far, -far), turn: play::turn(r), scale: 2147483647, .. };
    let q = session::out_of(p, cell(far, -far, far));
    let twice = session::carried(p, p);
    assert(session::sane(q) && session::sane(session::into(p, q)) && session::sane(twice.at));
    assert(session::sane(session::stepped(cell(far, far, far), [1 << 27, 1 << 27, -(1 << 27)], 31)));
}
// All of it in one number: must be the same in debug and release, on every processor and with every compiler.
fn bits() {
    var h: u64 = 1;
    var k = rng { 99 };
    r = k;
    for i in 0..20000 {
        let a = world::Piece { at: some_place(1 << 40), turn: play::turn(r), scale: rand_range(r, 1000, 200000) as i32, .. };
        let b = world::Piece { at: some_place(3000), turn: play::turn(r), scale: rand_range(r, 1000, 200000) as i32, .. };
        let x = session::carried(a, b);
        h = hash_combine(h, world::place_hash(x.at) ^ ::hash(x.turn.q[0] + (x.turn.q[1] as i64 << 16) + (x.turn.q[2] as i64 << 32) + (x.turn.q[3] as i64 << 48)) ^ ::hash(x.scale));
        h = hash_combine(h, world::place_hash(session::into(a, b.at)));
        let turn = session::heading((i * 7919) as! i16);
        h = hash_combine(h, ::hash(turn.q[1] as i64 * 65536 + turn.q[3]));
    }
    print("all results as one number: ", h);
    assert(h == BITS);
}
let BITS: u64 = 6905767241500215797;

fn ::main() { there_and_back();  turns();  steps();  edge();  bits(); }
