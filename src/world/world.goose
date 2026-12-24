// The contract of `world` (docs/ARCHITECTURE.md §2 to §10) with bodies that return neutral values.
// An unfinished body never calls abort: that would hide mistakes in every caller.
import vec;
import core;
import data;
import dictionary;
import gfx;
import .ask;
import .copy;
import .fall;
import .index;
import .memory;
import .number;
import .pages;
import .piece;
import .preview;
import .question;
import .region;
import .shape;
import .terrain;
namespace world;

let nothing_change: Change[] = [];

struct Edit {                  // whole numbers only: edits are part of the exact side (§2.3)
    op: EditOp = EditOp.Add,
    shape: EditShape = EditShape.Ball { r: 65536 },
    level: i8 = 0,             // all its sizes count in cells of this level: from a scratch to a mountain range
    on: core::PieceId = core::PieceId { .. },    // the piece it belongs to; place and turn are in that piece's own frame
    at: core::FinePos = core::FinePos { .. }, turn: core::Turn = core::Turn { .. },
    blend: i32 = 0,            // cells, 16+16 bits
    strength: i32 = 65536,     // 16+16: how much Smooth, Sharpen and Flatten change
    recipe: u32 = 0,
    by: core::PlayerId = core::PlayerId { .. },  // who made it: personal undo, "undo everything by ..."
}
enum EditOp { Add, Remove, Paint, Smooth, Sharpen, Flatten, Grab }
enum EditShape {               // all sizes in cells of its level, 16+16 bits; the four shapes of the mod API, and strokes
    Ball { r: i32 },
    Block { half: i32[3], r: i32 },              // r: rounding of the edges
    Tube { r: i32, half_len: i32 },              // round ends
    Ring { r: i32, t: i32 },
    Stroke { first: u32, count: u32 },           // a chain of balls: what a finger draws
}
struct StrokePoint { step: i16[3] = [0; 3], r: u16 = 0 }   // from the point before, 1/1024 cell; radius, 1/64 cell

struct Brick {                 // 8 x 8 x 8 stored cells
    on: core::PieceId = core::PieceId { .. }, at: core::CellPos = core::CellPos { .. },
    level: i8 = 0, same: bool = false,             // same: all cells are like the first; only the head is kept
    made_by: core::EditId = core::EditId { .. },   // 0: settled matter; else the Smooth or Sharpen stroke
    order: u32 = 0,            // place in the edit list: later edits lie on top
    recipes: u16[16] = [0; 16], kind: u8[512] = [0; 512],    // per cell: a place in recipes; 255: as the edits before it say
    shape: i16[512] = [0; 512],                  // distance to the surface, 1/4096 cell
    heat: u16[64] = [0; 64], fill: u8[64] = [0; 64],         // per 2 x 2 x 2 cells: 1/4 K; 0 to 255
}

struct Piece {
    at: core::FinePos = core::FinePos { .. }, turn: core::Turn = core::Turn { .. }, scale: i32 = 65536,   // 16+16
    loose: bool = false,       // false: stays where it was put; true: falls, rolls, floats, can be carried
    by: core::PlayerId = core::PlayerId { .. },
}

root struct World {
    ready: bool = false,
    // the landscape (terrain.goose)
    style: u32 = 0, styles: data::Row<Style>[>..] = [],
    seed: u64 = 0, layers: Layer[>..] = [], covers: Cover[>..] = [], tables: f32[>..] = [], known: Known[>..] = [],
    columns: i64 = 0,                            // so many layers are asked once per column
    table_from: f32 = 0.0, table_by: f32 = 0.0,  // heights of the tables
    rag: Lattice = Lattice { .. },               // makes borders between materials uneven
    version: u32 = 0,                            // grows with every new style
    read: u32 = 0, renewed: u32 = 0,             // which state of terrain/ and of the graphics chip the land was made for
    // the memory that both halves read (memory.goose)
    number: u32 = 0,                             // which world this is: 1, 2, ...
    mem: u32[>..] = [], stamps: i64[>..] = [],   // stamps: the last change in every part of it
    clock: i64 = 0,                              // changes so far
    free: i64[32] = [0; 32], holes: u8[>..] = [],              // free pieces of every size
    land_at: i64 = 0, land_words: i64 = 0,       // where the records of the landscape lie
    anchor: core::CellPos = core::CellPos { .. },               // of the picture: places of the screen side count from here
    // the edits (index.goose)
    kept: Kept[>..] = [], ids: u64[>..] = [],    // ids: number -> slot in `kept`
    spare: i64[>..] = [], orders: i64 = 0,       // slots that are free again; the number of the newest edit in the order
    copied: u32 = 0,                            // so many edits came with a piece (copy.goose)
    cells: i64[64] = [0; 64], in_grid: i64[64] = [0; 64],      // how many cells are in every part of the table; how many entries in every grid
    // where they belong when they are saved (region.goose)
    regions: Region[>..] = [], region_at: dictionary<Home, i64> = dictionary<Home, i64> {},
    sum: u64 = 0, away: i64 = 0,                 // the sum over all regions; how many lie in the file and are not here yet
    // for the picture (pages.goose, preview.goose)
    pieces: Lying[>..] = [],                     // piece.goose; the place in this list + 1 is what an entry says
    own: Own[>..] = [], own_spare: i64 = 0,      // points of strokes on pieces; a free one, 0: none
    bodies: Body[>..] = [], marks: Feeler[>..] = [],             // fall.goose: what loose pieces are like, and where they touch
    previews: Preview[>..] = [],                 // what is drawn at the moment and has not arrived yet
    touched: Touched[>..] = [], quiet: bool = false,           // boxes that changed since the last frame; quiet: somebody tells it better
    clears: u32[>..] = [],                       // recipes that light goes through
    liquids: u32[>..] = [],                      // recipes that nobody can stand on
    top: i64 = 0,                                // above this height, in cells, there was never any matter: rays into the sky end there
}
struct RayHit {
    t: f32 = 0.0, p: float3 = float3 { 0.0, 0.0, 0.0 }, n: float3 = float3 { 0.0, 1.0, 0.0 }, recipe: u32 = 0,
    on: core::PieceId = core::PieceId { .. }, at: core::FinePos = core::FinePos { .. },   // the same place in the frame of that piece
    edit: core::EditId = core::EditId { .. },
}
struct PickedBrick { at: core::CellPos = core::CellPos { .. }, level: i8 = 0, cells: u64[8] = [0; 8] }   // 8 x 8 x 8 cells of that level, one bit each
struct Block { cell: u16 = 0, shift: i16[3] = [0; 3], turn: i16[3] = [0; 3], wear: u8 = 0 }   // a bent or worn cell of a piece (§4.8)
struct Change { on: core::PieceId = core::PieceId { .. }, box: core::CellBox = core::CellBox { .. }, level: i8 = 0 }
struct RegionState { key: core::RegionKey = core::RegionKey { .. }, hash: u64 = 0 }

struct Hand { id: core::PieceId = core::PieceId { .. }, grip: core::FinePos = core::FinePos { .. }, to: core::FinePos = core::FinePos { .. } }                // carries a loose piece: grip: where, in the frame of the piece; to: there this point shall be
var worlds: u32 = 0;                           // so many were made since the start
fn create(w: World&, style: u32, seed: u64) {  // what was in the world before is gone
    worlds += 1;
    w.number = worlds;
    forget_edits(w);
    w.style = style;
    w.seed = seed;
    build_land(w);
    w.ready = true;
}
fn reload(w: World&, d: const data::Store&) {                       // terrain/ styles
    let now = data::version(d, "terrain");
    if w.ready && now == w.read && gfx::renewals() == w.renewed { return; }     // another folder changed: the land stays, nothing is baked again
    w.read = now;  w.renewed = gfx::renewals();
    data::table(d, "terrain", w.styles);
    if w.ready { build_land(w); }
}
fn build_land(w: World&) {
    let style = if w.style < w.styles.len { w.styles[w.style].value } else { Style { .. } };           // without a style: endless flat ground
    compile(w, style);
}
fn material(w: World&, name: const u8[:], recipe: u32) {            // which recipe number a material name of a style has
    var at = -1;
    for i in 0..w.known.len { if w.known[i].name == name { at = i; } }
    if at >= 0 && w.known[at].recipe == recipe { return; }
    if at < 0 { at = w.known.len; var k = Known { .. }; k.name.append(name); w.known.push(k); }
    w.known[at].recipe = recipe;
    if w.ready { build_land(w); }                                   // a land that is there already was made with the old number
}
fn materials(w: const World&, out: u8[..48][>..]&) {                // the names the styles use; who owns the recipes answers them
    for &s in w.styles {
        name_once(out, s.value.material);
        name_once(out, s.value.water);
        for &c in s.value.covers { name_once(out, c.material); }
        for &l in s.value.layers { if l.material.len > 0 { name_once(out, l.material); } }
    }
}
fn name_once(out: u8[..48][>..]&, name: u8[..48]) {
    for &n in out { if n == name { return; } }
    out.push(name);
}

// exact side: equal on every device
fn begin_tick(w: World&, tick: i64) -> bool { return w.away == 0; }              // [session] results of tick - LATE (Smooth, folds), regions that are needed; false: still on the way
fn add(w: World&, id: core::EditId, e: const Edit&) { stir_edit(w, slot_of(w, id), true);  add_edit(w, id, e);  stir_edit(w, slot_of(w, id), true); }          // [session] whoever lies where something changes wakes (fall.goose)
fn set(w: World&, id: core::EditId, e: const Edit&) { stir_edit(w, slot_of(w, id), true);  set_edit(w, id, e);  stir_edit(w, slot_of(w, id), true); }          // [session]
fn remove(w: World&, id: core::EditId) { stir_edit(w, slot_of(w, id), true);  remove_edit(w, id); }      // [session]
fn stroke_point(w: World&, id: core::EditId, p: const StrokePoint&) { add_point(w, id, p);  stir_edit(w, slot_of(w, id), false); }              // [session] grows a stroke
fn settle(w: World&, b: const Brick&) { }                           // [session] matter came to rest here, or woke and left a gap
fn detach(w: World&, id: core::PieceId, cells: const PickedBrick[:], from: core::PieceId, keep: bool,
          rough: i32 = 0, seed: u32 = 0) { }                        // [session] these cells become a piece; keep: a copy; rough: a crack, its unevenness in cells
fn bend(w: World&, id: core::PieceId, level: i8, how: const Block&) { }     // [session] one block of a piece stays bent or worn
fn add_piece(w: World&, id: core::PieceId, p: const Piece&, content: const u8[:]) -> bool { let ok = unpack_piece(w, id, p, content);  other_form(w, id);  stir_piece(w, id);  return ok; }   // [session] content: what piece_file wrote, or nothing; false: damaged, nothing has changed
fn set_piece(w: World&, id: core::PieceId, p: const Piece&) { if lying(w, id) >= 0 && w.pieces[lying(w, id)].there { stir_piece(w, id);  lay_piece(w, id, p);  stir_piece(w, id); } }     // [session]
fn remove_piece(w: World&, id: core::PieceId) { stir_piece(w, id);  take_piece(w, id); }                   // [session] its edits stay with its number: when it comes back they are there again
fn fall(w: World&, out: core::PieceId[>..]&, hands: const Hand[:]) { fall_all(w, out, hands); }          // [session] once per tick while time goes on: loose pieces fall, hands carry; out: which lie somewhere else now
fn changed(w: const World&) -> const Change[:] { return nothing_change; }                  // since begin_tick: matter wakes there

fn edit(w: const World&, id: core::EditId) -> Edit, bool { return edit_of(w, id); }            fn piece(w: const World&, id: core::PieceId) -> Piece, bool { let i = lying(w, id); return if i >= 0 { w.pieces[i].p } else { Piece { .. } }, i >= 0 && w.pieces[i].there; }
fn distance(w: const World&, at: core::FinePos) -> i32 { return far_of(w, at); }          // to the solid surface, pieces too, in cells, 16+16 bits; liquids are not solid
fn liquid(w: const World&, at: core::FinePos) -> u32 { return liquid_in(w, at); }         // which liquid is at this place; 0: none
fn connected(w: const World&, on: core::PieceId, from: core::FinePos, same_recipe: bool, reach: i32, out: PickedBrick[>..]&) {       // for selecting; reach: whole cells
    let s = spot_of(from);
    fill(w, s, same_recipe, reach, out);
}
fn piece_file(w: const World&, id: core::PieceId, out: u8[>..]&) { pack_piece(w, id, out); }   // the content of an .agonpiece: all that was built on this piece
fn regions(w: const World&, out: RegionState[>..]&) { all_regions(w, out); }             // of everything that was changed
fn write(w: const World&, only: const core::RegionKey[:], out: u8[>..]&) { write_regions(w, only, out); }   // empty list: everything in memory
fn read(w: World&, from: const u8[:]) -> bool { return read_regions(w, from); }  // [session] replaces the regions in these bytes; false: damaged, nothing has changed
fn wanted(w: const World&, out: core::RegionKey[>..]&) { all_wanted(w, out); }          // regions that come near and lie in the file (§3.4)
fn let_go(w: World&, out: u8[>..]&) -> core::RegionKey, bool { return core::RegionKey { .. }, false; }    // [session] a region nobody is near, as bytes for the file
fn hash(w: const World&) -> u64 { return world_number(w); }

// screen side: decimals, relative to the anchor
fn sdf(w: const World&, p: float3) -> f32 { let s = spot_of(core::cell_of(p, w.anchor)); return (far(w, s) * 0.0625) as! f32; }            // metres
fn raycast(w: const World&, o: float3, d: float3, reach: f32) -> RayHit, bool { let h, hit = ray(w, core::cell_of(o, w.anchor), o, d, reach); return h, hit; }
fn ray_from(w: const World&, from: core::FinePos, d: float3, reach: f32) -> RayHit, bool {                 // p relative to from: far from the camera
    let h, hit = ray(w, from, float3 { 0.0, 0.0, 0.0 }, d, reach);
    return h, hit;
}
fn preview(w: World&, stroke: u32, e: const Edit&, of: core::EditId = core::EditId { .. }) { show_preview(w, stroke, e, of); }    // only in the picture, until the real one arrives; again with the same number: other values, a stroke keeps its points; of: goes on where this real stroke ends
fn preview_point(w: World&, stroke: u32, p: const StrokePoint&) { longer_preview(w, stroke, p); }          // the stroke under the finger grows
fn preview_piece(w: World&, id: core::PieceId, to: const Piece&) { }   // a piece under the finger, drawn here
fn preview_end(w: World&, stroke: u32) { end_preview(w, stroke); }
fn warm() -> bool { return gfx::device_info().name.len == 0 || shaders_done(); }            // the shaders of the land are made, so prepare_frame waits for nothing; the first call begins them
fn prepare_frame(w: World&, view: const core::View&, hidden: core::PieceId) {              // windows and pages (§6); hidden: the own body
    if !w.ready { create(w, w.style, w.seed); }                        // none was opened yet, or its file is damaged: endless flat ground until there is one
    w.anchor = view.anchor;
    make_pages(w, view);
}
fn clear_recipes(w: World&, which: const u32[:]) { w.clears.clear(); w.clears.append(which); pages.clears = -1; }          // which recipes light goes through: whoever loads the recipes tells it
fn liquid_recipes(w: World&, which: const u32[:]) { w.liquids.clear(); w.liquids.append(which); }          // which recipes nobody can stand on: the same on every device
fn statistics(w: const World&) -> Statistics { return pages.done; }
struct Statistics { pages: i32 = 0, asked: i32 = 0, baked: i32 = 0 }
