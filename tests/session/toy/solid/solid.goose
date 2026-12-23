// tests/session/toy/solid (WS8): only the shapes; what moves is calculated in the toy of matter. See ../README.md.
import std;
import core;
import data;
import world;
namespace solid;

enum JointKind { Weld, Hinge, Slide, Ball, Rope, Hand }
struct Joint {
    a: core::PieceId = core::PieceId { .. }, b: core::PieceId = core::PieceId { .. }, kind: JointKind = JointKind.Weld,
    at: core::FinePos = core::FinePos { .. }, to: core::FinePos = core::FinePos { .. },
    axis: i16[3] = [0; 3], lo: i32 = 0, hi: i32 = 0, speed: i32 = 0, force: i32 = 0,
}
struct Moved { id: core::PieceId = core::PieceId { .. }, at: core::FinePos = core::FinePos { .. }, turn: core::Turn = core::Turn { .. } }
struct Bent { id: core::PieceId = core::PieceId { .. }, level: i8 = 0, how: world::Block = world::Block { .. } }
struct Broken {
    from: core::PieceId = core::PieceId { .. }, cells: world::PickedBrick = world::PickedBrick { .. },
    at: core::FinePos = core::FinePos { .. }, turn: core::Turn = core::Turn { .. }, rough: i32 = 0, seed: u32 = 0,
}
fn hash(tick: i64) -> u64, bool { return tick as! u64 * 7, true; }
