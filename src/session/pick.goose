// src/session/pick.goose (WS8): selections: what a player has picked, and what becomes of it.
// Plan: docs/plans/ws8-session-core-and-replay.md §4.
import std;
import core;
import data;
import world;
import solid;
import matter;
import logic;
import binary;
import dictionary;
namespace session;

let MOST_PICKED = 16384;                // things in the selections of one player
let MOST_BOX = 4096;                    // bricks that one box may pick

struct Picked {
    who: u8 = 0, group: u32 = 0, kind: u8 = 0,                              // CELLS, SHAPE, PIECE, PART
    on: core::PieceId = core::PieceId { .. }, id: u32 = 0, brick: world::PickedBrick = world::PickedBrick { .. },
}
let CELLS: u8 = 0;   let SHAPE: u8 = 1;   let PIECE: u8 = 2;   let PART: u8 = 3;

struct Spot { x: i64, y: i64, z: i64, level: i8 }
fn hash(k: Spot) -> u64 { return hash_combine(hash_combine(::hash(k.x), ::hash(k.y)), hash_combine(::hash(k.z), ::hash(k.level))); }

// Which of the 8 x 8 x 8 cells of a brick lie in a box of cells of the same level; hi is the last cell inside.
fn cells_in(at: core::CellPos, box: core::CellBox) -> u64[8] {
    var bits: u64[8] = [0; 8];
    fn part(first: i64, lo: i64, hi: i64) -> i64, i64 { return max(lo - first, 0), min(hi - first, 7); }
    let x0, x1 = part(at.x, box.lo.x, box.hi.x);
    let y0, y1 = part(at.y, box.lo.y, box.hi.y);
    let z0, z1 = part(at.z, box.lo.z, box.hi.z);
    for z in z0..z1 + 1 { for y in y0..y1 + 1 { for x in x0..x1 + 1 { bits[z] = bits[z] | (1 << (y * 8 + x)); } } }
    return bits;
}
fn pick(s: Session&, w: world::World&, c: logic::Circuit&, o: const Order&, x: Command.Pick) -> Answer {
    let who = o.from.slot;
    // At most 4 groups per player: the oldest one makes room.
    var known: u32[..8] = [];
    var count = 0;
    var source = core::PieceId { .. };
    var has_cells = false;
    for &p in s.picks {
        if p.who != who { continue; }
        count += 1;
        if !contains(known, p.group) && known.len < 8 { known.push(p.group); }
        if p.group == x.group && p.kind == CELLS { has_cells = true;  source = p.on; }
    }
    if x.on && !contains(known, x.group) && known.len >= 4 {
        let oldest = min(known);
        s.picks.retain() { it.who != who || it.group != oldest };
    }
    if count >= MOST_PICKED && x.on { return Answer.Limit; }
    fn thing(s: Session&, who: u8, x: Command.Pick, kind: u8, id: u32, at: core::FinePos) {
        s.picks.retain() { it.who != who || it.group != x.group || it.kind != kind || it.id != id };
        if x.on { s.picks.push(Picked { who: who, group: x.group, kind: kind, id: id, .. });  if kind != PART { lies_at(s, id, at, true); } }
    }
    match x.what {
        Shape y => { reach(s, w, y.id.id);  let e, there = world::edit(w, y.id);  if x.on && !there { return Answer.Gone; }  thing(s, who, x, SHAPE, y.id.id, in_world(w, e.on, e.at)); },
        Piece y => {
            reach(s, w, y.id.id);
            let p, there = world::piece(w, y.id);
            if x.on && (!there || y.id.id <= 16) { return Answer.Gone; }
            thing(s, who, x, PIECE, y.id.id, p.at);
        },
        Part y => { let p, there = logic::part(c, y.id);  if x.on && !there { return Answer.Gone; }  thing(s, who, x, PART, y.id.id, p.at); },
        Cells y => {
            if x.on && has_cells && source.id != y.on.id { return Answer.Limit; }       // one selection cuts one thing
            if !stands(w, y.on) { return Answer.Gone; }
            let lo = core::CellPos { x: y.box.lo.x & -8, y: y.box.lo.y & -8, z: y.box.lo.z & -8 };
            let nx = ((y.box.hi.x - lo.x) >> 3) + 1;  let ny = ((y.box.hi.y - lo.y) >> 3) + 1;  let nz = ((y.box.hi.z - lo.z) >> 3) + 1;
            if nx < 1 || ny < 1 || nz < 1 || nx > MOST_BOX || ny > MOST_BOX || nz > MOST_BOX || nx * ny * nz > MOST_BOX { return Answer.Limit; }
            var bricks: world::PickedBrick[>..] = [];
            for z in 0..nz { for yy in 0..ny { for xx in 0..nx {
                let at = core::CellPos { x: lo.x + xx * 8, y: lo.y + yy * 8, z: lo.z + z * 8 };
                bricks.push(world::PickedBrick { at: at, level: y.level, cells: cells_in(at, y.box) });
            } } }
            s.left -= (bricks.len >> 4) as! i32;
            merge(s, who, x.group, y.on, bricks, x.on);
        },
        Connected y => {
            if x.on && has_cells && source.id != y.on.id { return Answer.Limit; }
            if !stands(w, y.on) { return Answer.Gone; }
            var bricks: world::PickedBrick[>..] = [];
            come(s, w, in_world(w, y.on, y.at));
            world::connected(w, y.on, y.at, y.same_recipe, y.reach, bricks);
            if bricks.len > MOST_BOX { return Answer.Limit; }
            merge(s, who, x.group, y.on, bricks, x.on);
        },
    }
    return Answer.Done;
}
fn stands(w: const world::World&, on: core::PieceId) -> bool {              // something that can be built on or cut: the ground or a piece that is no body
    if on.id == 0 { return true; }
    let p, there = world::piece(w, on);
    return there && on.id > 16;
}
fn merge(s: Session&, who: u8, group: u32, on: core::PieceId, bricks: const world::PickedBrick[:], add: bool) {
    var places = dictionary<Spot, i64> {};
    for &p, i in s.picks { if p.who == who && p.group == group && p.kind == CELLS { places.insert(Spot { p.brick.at.x, p.brick.at.y, p.brick.at.z, p.brick.level }, i); } }
    var count = 0;
    for &p in s.picks { if p.who == who { count += 1; } }
    for &b in bricks {
        let spot = Spot { b.at.x, b.at.y, b.at.z, b.level };
        let old = ::get(places, spot);
        if old { for k in 0..8 { s.picks[old].brick.cells[k] = if add { s.picks[old].brick.cells[k] | b.cells[k] } else { s.picks[old].brick.cells[k] & ~b.cells[k] }; } }
        else if add && count < MOST_PICKED { count += 1;  s.picks.push(Picked { who: who, group: group, kind: CELLS, on: on, brick: b, .. }); }
    }
    if !add { s.picks.retain() { it.kind != CELLS || it.brick.cells[0] | it.brick.cells[1] | it.brick.cells[2] | it.brick.cells[3] | it.brick.cells[4] | it.brick.cells[5] | it.brick.cells[6] | it.brick.cells[7] != 0 }; }
}

// All parts that stand on a piece, or only those in picked cells of it, by their ids: the order in `logic` may differ between devices.
fn parts_on(s: const Session&, c: const logic::Circuit&, on: core::PieceId, only: bool, who: u8, group: u32, out: u32[>..]&) {
    var kind: u32 = 0;
    while kind < 65536 && logic::kind_name(c, kind).len > 0 {
        for id in logic::parts(c, kind) {
            let p, there = logic::part(c, id);
            if there && p.on.id == on.id && (!only || cell_is_picked(s, who, group, p.at)) { out.push(id.id); }
        }
        kind += 1;
    }
    sort(out);
}
fn cell_is_picked(s: const Session&, who: u8, group: u32, at: core::FinePos) -> bool {
    for &p in s.picks {
        if p.who != who || p.group != group || p.kind != CELLS { continue; }
        let d = less(core::CellPos { x: at_level(at.cell.x, p.brick.level), y: at_level(at.cell.y, p.brick.level), z: at_level(at.cell.z, p.brick.level) }, p.brick.at);
        let x = d.x;  let y = d.y;  let z = d.z;
        if x >= 0 && x < 8 && y >= 0 && y < 8 && z >= 0 && z < 8 && p.brick.cells[z] >> (y * 8 + x) & 1 != 0 { return true; }
    }
    return false;
}
fn at_level(cell: i64, level: i8) -> i64 { return if level >= 0 { cell >> level } else { (cell as! u64 << -level) as! i64 }; }

fn moved_edit(e: const world::Edit&, to: const world::Piece&) -> world::Edit {
    var n = copy(e);
    n.at = out_of(to, e.at);
    n.turn = turn_after(to.turn, e.turn);
    if to.scale == 65536 { return n; }
    fn big(v: i32, scale: i32) -> i32 { let x = (v as i64 * scale) >> 16;  return if x < 1 { 1 } else if x > 2147483647 { 2147483647 } else { x as i32 }; }
    match e.shape {
        Ball x => { n.shape = world::EditShape.Ball { r: big(x.r, to.scale) }; },
        Block x => { n.shape = world::EditShape.Block { half: [big(x.half[0], to.scale), big(x.half[1], to.scale), big(x.half[2], to.scale)], r: ((x.r as i64 * to.scale) >> 16) as! i32 }; },
        Tube x => { n.shape = world::EditShape.Tube { r: big(x.r, to.scale), half_len: ((x.half_len as i64 * to.scale) >> 16) as! i32 }; },
        Ring x => { n.shape = world::EditShape.Ring { r: big(x.r, to.scale), t: big(x.t, to.scale) }; },
        Stroke => {},                                                       // a stroke keeps its size
    }
    n.blend = ((e.blend as i64 * to.scale) >> 16) as! i32;
    return n;
}
fn moved_part(p: const logic::Part&, to: const world::Piece&) -> logic::Part {
    var n = copy(p);
    n.at = out_of(to, p.at);
    n.turn = turn_after(to.turn, p.turn);
    return n;
}

// The selection becomes a piece at `to`, or is moved, or deleted: a list of deeds, spread over ticks if it is long.
fn picked(s: Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&, o: const Order&, group: u32, id: core::PieceId, to: world::Piece, keep: bool, delete: bool) -> Answer {
    let who = o.from.slot;
    var list: u8[>..] = [];
    var cells: u8[>..] = [];
    var source = core::PieceId { .. };
    var place = core::FinePos { .. };
    var things = 0;
    var first = o.command;
    for &p in s.picks { if p.who == who && p.group == group { things += 1;  if p.kind == CELLS { source = p.on;  put(cells, p.brick);  place.cell = p.brick.at; } } }
    if things == 0 { return Answer.Gone; }
    if cells.len > 0 {
        if !stands(w, source) { return Answer.Gone; }
        if id.id != 0 && !free_id(s, w, c, id.id, who) { return Answer.Gone; }
        let new = if id.id != 0 { id } else { core::PieceId { id: next_id(s) } };
        var inside: u32[>..] = [];
        parts_on(s, c, source, true, who, group, inside);
        if delete { for k in inside { write_deed(list, Deed.RemovePart { id: core::PartId { id: k } }); } }
        var pose = copy(to);
        pose.by = o.from;
        if source.id != 0 { let p, there = world::piece(w, source);  pose = carried(to, p);  pose.loose = to.loose;  pose.by = o.from; }
        write_deed(list, Deed.Detach { id: new, from: source, to: pose, keep: keep }, cells);
        if delete { write_deed(list, Deed.RemovePiece { id: new }); }
        else {
            for k in inside {
                let p, there = logic::part(c, core::PartId { id: k });
                var on_new = copy(p);
                on_new.on = new;
                if keep { on_new.by = o.from;  write_deed(list, Deed.AddPart { id: core::PartId { id: next_id(s) }, part: on_new }); }
                else { write_deed(list, Deed.SetPart { id: core::PartId { id: k }, part: on_new }); }
            }
            first = Command.MovePicked { group: group, id: new, to: to, keep: keep };
        }
    }
    for i in 0..s.picks.len {
        let p = s.picks[i];
        if p.who != who || p.group != group || p.kind == CELLS { continue; }
        if p.kind == SHAPE {
            reach(s, w, p.id);
            let e, there = world::edit(w, core::EditId { id: p.id });
            if !there { continue; }
            place = in_world(w, e.on, e.at);
            if delete { write_deed(list, Deed.RemoveShape { id: core::EditId { id: p.id } });  continue; }
            var n = moved_edit(e, to);
            if !keep { write_deed(list, Deed.SetShape { id: core::EditId { id: p.id }, edit: n });  continue; }
            var points: u8[>..] = [];
            match e.shape { Stroke => { points_of(s, core::EditId { id: p.id }, points); }, _ => {} }
            n.by = o.from;
            write_deed(list, Deed.AddShape { id: core::EditId { id: next_id(s) }, edit: n }, points);
        }
        if p.kind == PIECE {
            reach(s, w, p.id);
            let e, there = world::piece(w, core::PieceId { id: p.id });
            if !there { continue; }
            place = e.at;
            if delete { remove_piece_list(s, c, core::PieceId { id: p.id }, list);  continue; }
            if !keep { write_deed(list, Deed.SetPiece { id: core::PieceId { id: p.id }, to: carried(to, e) });  continue; }
            var content: u8[>..] = [];
            world::piece_file(w, core::PieceId { id: p.id }, content);
            var n = carried(to, e);
            n.by = o.from;
            write_deed(list, Deed.AddPiece { id: core::PieceId { id: next_id(s) }, to: n }, content);
        }
        if p.kind == PART {
            let e, there = logic::part(c, core::PartId { id: p.id });
            if !there { continue; }
            place = e.at;
            if delete { write_deed(list, Deed.RemovePart { id: core::PartId { id: p.id } });  continue; }
            var n = moved_part(e, to);
            if keep { n.by = o.from;  write_deed(list, Deed.AddPart { id: core::PartId { id: next_id(s) }, part: n }); }
            else { write_deed(list, Deed.SetPart { id: core::PartId { id: p.id }, part: n }); }
        }
    }
    if list.len == 0 { return Answer.Gone; }
    s.picks.retain() { it.who != who || it.group != group };
    return many(s, w, m, c, o, place, first, list);
}
fn remove_piece_list(s: const Session&, c: const logic::Circuit&, id: core::PieceId, list: u8[>..]&) {     // its parts first
    var parts: u32[>..] = [];
    parts_on(s, c, id, false, 0, 0, parts);
    for k in parts { write_deed(list, Deed.RemovePart { id: core::PartId { id: k } }); }
    write_deed(list, Deed.RemovePiece { id: id });
}
