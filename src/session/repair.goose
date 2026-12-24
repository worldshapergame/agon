// src/session/repair.goose (WS8): a guest whose world is not the host's any more gets only what is wrong, not the whole world again.
// Plan: docs/plans/ws8-packets-and-joining.md §6f.
//
// The guest names the regions and the files of pieces that it has, by their hashes. The host leaves out the bytes of all that are the same with itself:
// their entries stand in the index, without a record. The guest puts its own bytes there and then opens the state like any other.
import std;
import core;
import world;
import binary;
import dictionary;
namespace session;

let MOST_NAMED = 65536;
let SOON: i64 = 600;                     // ticks
struct Mine { slot: u8 = 0, piece: bool = false, key: core::RegionKey = core::RegionKey { .. }, hash: u64 = 0, from: i64 = 0, size: i64 = 0 }

// ── Guest ───────────────────────────────────────────────────────────────────────────────

// What this device has, at the tick in which it asks. The bytes are kept until the answer is there, because the world goes on meanwhile.
fn gather(s: Session&, w: const world::World&) {
    s.mine.clear();
    s.mine_bytes.clear();
    if s.tick >= s.repaired && s.tick - s.repaired < SOON { return; }                    // the last repair did not help: everything, please
    var states: world::RegionState[>..] = [];
    world::regions(w, states);
    for &r in states {
        if r.key.level == REST || s.mine.len >= MOST_NAMED { continue; }
        let from = s.mine_bytes.len;
        let i = section_index(s, "world", r.key);
        if i >= 0 && s.sections[i].away {
            let x = s.sections[i];
            if x.mem >= 0 { s.mine_bytes.append(s.stash[x.mem..x.mem + x.mem_size]); }
            else if !read_section(s.file, s.held, x, s.mine_bytes) { continue; }
        } else { let one = [r.key];  world::write(w, one, s.mine_bytes); }
        s.mine.push(Mine { key: r.key, hash: r.hash, from: from, size: s.mine_bytes.len - from, .. });
    }
    for &p in s.pieces { if s.mine.len < 2 * MOST_NAMED { s.mine.push(Mine { piece: true, hash: p.hash, .. }); } }
}
fn put_mine(out: u8[>..]&, s: const Session&) {                                        // behind the parcel "send it again"
    var pieces = 0;
    for &x in s.mine { if x.piece { pieces += 1; } }
    put_whole(out, (s.mine.len - pieces) as! u64);
    for &x in s.mine { if !x.piece { put(out, x.key);  put(out, x.hash); } }
    put_whole(out, pieces as! u64);
    for &x in s.mine { if x.piece { put(out, x.hash); } }
}
// The state that came: its empty places get the bytes that this guest has named. False: it is damaged, so everything has to come.
fn fill_in(s: Session&) -> bool {
    let place = if is_world_file("", s.arriving) { index_before("", s.arriving, s.arriving.len) } else { -1 };
    var i = Index { .. };
    var points: Point[>..<] = [];
    var sections: Section[>..<] = [];
    var table = dictionary<Spot, i64> {};
    if place < 0 || !load_index("", s.arriving, place, i, points, sections, table) { return false; }
    var regions = dictionary<Spot, i64> {};
    for &x, k in s.mine { if !x.piece { regions.insert(spot("world", x.key), k); } }
    var out: u8[>..] = [];
    put_start(out);
    for &x in sections {
        x.fresh = true;
        let to = out.len;
        if x.at >= 16 {
            if !get_bytes("", s.arriving, x.at, x.size, out) { return false; }
            x.at = to;
            continue;
        }
        if x.name == "world" {
            let k = ::get(regions, spot("world", x.key));
            if !k || s.mine[k].hash != x.hash { continue; }                              // the host does not have it either
            let m = s.mine[k];
            let bytes = s.mine_bytes[m.from..m.from + m.size];
            put_record(out, bytes);
            x.plain = m.size;                                                            // the same content, but its parts may lie in another order here
            x.sum = ::hash(bytes);
        } else {
            var found = -1;
            for &p, k in s.pieces { var name: u8[..56] = [];  format(name, "piece:", p.hash);  if name == x.name { found = k; } }
            if found < 0 { continue; }
            put_record(out, s.contents[s.pieces[found].at..s.pieces[found].at + s.pieces[found].size]);
        }
        x.at = to;
        x.size = out.len - to;
        s.filled += 1;
    }
    end_state(out, i, sections);
    s.arriving.clear();
    s.arriving.append(out);
    s.arriving_size = out.len;
    return true;
}

// ── Host ────────────────────────────────────────────────────────────────────────────────

fn take_mine(s: Session&, slot: u8, r: binary::Reader&, size: i64) -> bool {                      // false: damaged. An older device names nothing and gets everything
    let old = s.has.len;
    if r.pos == size { return true; }
    for piece in [false, true] {
        let count, ok = get_whole(r);
        if !ok || count > MOST_NAMED { s.has.resize(old);  return false; }
        for k in 0..count as! i64 {
            var x = Mine { slot: slot, piece: piece, .. };
            if !piece && !get(r, x.key) || !get(r, x.hash) { s.has.resize(old);  return false; }
            s.has.push(x);
        }
    }
    return true;
}
fn forget_named(s: Session&, slot: u8) { s.has.retain() { it.slot != slot }; }
fn named(s: const Session&, slot: i64) -> bool { for &x in s.has { if x.slot == slot { return true; } }  return false; }
