// src/matter/saves.goose (WS4): all matter as bytes, and back. For saved worlds and for guests that join.
//
// Three parts, one after the other:
//   what the processor knows     recipes, ground, regions, rules, how much fits, who looks from where
//   news on their way            what the last four ticks found out and nobody has read yet
//   what the graphics chip has   the particles, those that sleep and their beds, the accounts of mass
// The bytes of the same matter can differ between two devices, because particles lie in another order there. What comes of them is the same.
import binary;
import core;
import gfx;
import world;
namespace matter;

let SAVE_MARK: u32 = 0x54414d41;               // "AMAT"
let SAVE_VERSION: u32 = 7;                     // 7: the ground is that of the world. 6: loose pieces of the world that are matter. 5: every solid has a number that says which piece it belongs to. 4: light sensors take turns, so whose turn it is and what they said last belong to it
let PATIENCE: i32 = 64;                        // so many questions without an answer, then it waits for the chip

// ── What else belongs to it ─────────────────────────────────────────────────────────────
// Whoever keeps more than this file knows says it in these four functions and nowhere else.
struct Block { from: u64 = 0, bytes: u64 = 0 }                     // of the buffer links, a multiple of 4
fn save_blocks(m: const Matter&, out: Block[>..]&) { out.push(Block { from: MOST as u64 * 112, bytes: m.ties_sent as u64 * TIE as u64 * 4 }); }             // which parts of links[] must come back. It may only depend on the values below
fn save_more(m: const Matter&, out: u8[>..]&) { save_list(out, m.ties);  save_put(out, m.ties_sent);  save_list(out, m.names);
    save_put(out, m.tells);  save_put(out, m.mirror_tick);  save_list(out, m.mirror_rows);  save_list(out, m.mirror_keys);  save_list(out, m.told);  save_list(out, m.told_later);  save_list(out, m.lamps);  save_list(out, m.lit);  save_list(out, m.shone);
    save_list(out, m.strokes);  save_put(out, m.pieces);  save_list(out, m.loose);  save_list(out, m.heard);  save_put(out, m.shapes_near);
    save_put(out, m.land);  save_put(out, m.world_is);  save_put(out, m.world_orders);  save_put(out, m.world_sum); }                  // values of the processor
fn save_more_in(r: binary::Reader&, m: Matter&) -> bool {
    let known = save_list_in(r, m.ties, TIES as i64 * TIE_SENT) && save_get(r, m.ties_sent) && m.ties_sent >= 0 && m.ties_sent as i64 <= m.ties.len / TIE_SENT && save_list_in(r, m.names, 4096)
        && save_get(r, m.tells) && save_get(r, m.mirror_tick) && save_list_in(r, m.mirror_rows, 8 * MOST) && save_list_in(r, m.mirror_keys, REGIONS)
        && save_list_in(r, m.told, 16) && save_list_in(r, m.told_later, 128 * MOST) && save_list_in(r, m.lamps, LAMPS_MOST) && save_list_in(r, m.lit, SENSES) && save_list_in(r, m.shone, SENSES) && m.mirror_rows.len % 4 == 0
        && save_list_in(r, m.strokes, 256) && save_get(r, m.pieces) && m.pieces >= 0 && m.pieces <= PIECES
        && save_list_in(r, m.loose, LOOSE_MOST) && save_list_in(r, m.heard, 1024) && save_get(r, m.shapes_near) && m.shapes_near >= 0 && m.shapes_near <= m.shapes.len
        && save_get(r, m.land) && save_get(r, m.world_is) && save_get(r, m.world_orders) && save_get(r, m.world_sum);
    for t in m.told { if t.first < 0 || t.count < 0 || t.count > 2 * MOST || t.first > m.told_later.len || t.first + t.count * 4 > m.told_later.len { return false; } }
    for a in m.mirror_keys { if a.level < LOWEST || a.level >= LOWEST + LEVELS { return false; } }
    mirror_index(m);
    return known;
}                 // the same in the same order; false: they cannot be right
// ── Single values ───────────────────────────────────────────────────────────────────────
fn save_put(out: u8[>..]&, v: bool) { out.push(if v { 1 } else { 0 }); }
fn save_put(out: u8[>..]&, v: u8) { out.push(v); }
fn save_put(out: u8[>..]&, v: i8) { out.push(v as! u8); }
fn save_put(out: u8[>..]&, v: i16) { binary::write_i16le(out, v); }
fn save_put(out: u8[>..]&, v: i32) { binary::write_i32le(out, v); }
fn save_put(out: u8[>..]&, v: u32) { binary::write_u32le(out, v); }
fn save_put(out: u8[>..]&, v: i64) { binary::write_i64le(out, v); }
fn save_put(out: u8[>..]&, v: u64) { binary::write_u64le(out, v); }
fn save_put(out: u8[>..]&, v: f32) { binary::write_f32le(out, v); }
fn save_put(out: u8[>..]&, v: f64) { binary::write_f64le(out, v); }
// Lists have to be written out one by one: the language has no sizes as parameters.
fn save_put(out: u8[>..]&, v: const u8[4]&) { for &x in v { save_put(out, x); } }
fn save_put(out: u8[>..]&, v: const i16[3]&) { for &x in v { save_put(out, x); } }
fn save_put(out: u8[>..]&, v: const i16[4]&) { for &x in v { save_put(out, x); } }
fn save_put(out: u8[>..]&, v: const i32[3]&) { for &x in v { save_put(out, x); } }
fn save_put(out: u8[>..]&, v: const i32[24]&) { for &x in v { save_put(out, x); } }
fn save_put(out: u8[>..]&, v: const i64[3]&) { for &x in v { save_put(out, x); } }
fn save_put(out: u8[>..]&, v: const f32[3]&) { for &x in v { save_put(out, x); } }
fn save_put(out: u8[>..]&, v: const f32[8]&) { for &x in v { save_put(out, x); } }
fn save_put(out: u8[>..]&, v: const f32[24]&) { for &x in v { save_put(out, x); } }
fn save_put(out: u8[>..]&, v: const f64[3]&) { for &x in v { save_put(out, x); } }
fn save_put(out: u8[>..]&, v: const f64[4]&) { for &x in v { save_put(out, x); } }
fn save_put(out: u8[>..]&, v: const f64[8]&) { for &x in v { save_put(out, x); } }
fn save_put(out: u8[>..]&, v: const Load[16]&) { for &x in v { save_put(out, x); } }
fn save_put(out: u8[>..]&, v: const u8[..32]&) { save_list(out, v); }
fn save_put(out: u8[>..]&, v: const u8[..48]&) { save_list(out, v); }
fn save_put(out: u8[>..]&, v: const u8[..64]&) { save_list(out, v); }
fn save_put(out: u8[>..]&, v: const Share[..4]&) { save_list(out, v); }
fn save_put(out: u8[>..]&, v: const Reaction[..4]&) { save_list(out, v); }
fn save_put(out: u8[>..]&, v: Doing) { out.push(if v == Doing.Opens { 0 } else if v == Doing.Open { 1 } else { 2 }); }
fn save_put(out: u8[>..]&, v: world::EditOp) { var i: u8 = 0;  const for <N, V> in variants<world::EditOp> { if v == V { out.push(i); }  i += 1; } }
fn save_put(out: u8[>..]&, v: const world::EditShape&) {
    match v {
        Ball b => { out.push(0);  save_put(out, b.r); },
        Block b => { out.push(1);  save_put(out, b.half);  save_put(out, b.r); },
        Tube t => { out.push(2);  save_put(out, t.r);  save_put(out, t.half_len); },
        Ring r => { out.push(3);  save_put(out, r.r);  save_put(out, r.t); },
        Stroke s => { out.push(4);  save_put(out, s.first);  save_put(out, s.count); },
    }
}
fn save_put<T>(out: u8[>..]&, v: const T&) { const for <N, A> in fields<T> { save_put(out, v.A); } }
fn save_list<T>(out: u8[>..]&, all: const T[:]) { save_put(out, all.len as u32);  for &x in all { save_put(out, x); } }

fn save_get(r: binary::Reader&, v: bool&) -> bool { let x, ok = binary::read_u8(r);  v = x == 1;  return ok && x < 2; }
fn save_get(r: binary::Reader&, v: u8&) -> bool { let x, ok = binary::read_u8(r);  v = x;  return ok; }
fn save_get(r: binary::Reader&, v: i8&) -> bool { let x, ok = binary::read_i8(r);  v = x;  return ok; }
fn save_get(r: binary::Reader&, v: i16&) -> bool { let x, ok = binary::read_i16le(r);  v = x;  return ok; }
fn save_get(r: binary::Reader&, v: i32&) -> bool { let x, ok = binary::read_i32le(r);  v = x;  return ok; }
fn save_get(r: binary::Reader&, v: u32&) -> bool { let x, ok = binary::read_u32le(r);  v = x;  return ok; }
fn save_get(r: binary::Reader&, v: i64&) -> bool { let x, ok = binary::read_i64le(r);  v = x;  return ok; }
fn save_get(r: binary::Reader&, v: u64&) -> bool { let x, ok = binary::read_u64le(r);  v = x;  return ok; }
fn save_get(r: binary::Reader&, v: f32&) -> bool { let x, ok = binary::read_f32le(r);  v = x;  return ok && x - x == 0.0; }     // not endless, not invalid
fn save_get(r: binary::Reader&, v: f64&) -> bool { let x, ok = binary::read_f64le(r);  v = x;  return ok && x - x == 0.0; }
fn save_get(r: binary::Reader&, v: u8[4]&) -> bool { for &x in v { if !save_get(r, x) { return false; } }  return true; }
fn save_get(r: binary::Reader&, v: i16[3]&) -> bool { for &x in v { if !save_get(r, x) { return false; } }  return true; }
fn save_get(r: binary::Reader&, v: i16[4]&) -> bool { for &x in v { if !save_get(r, x) { return false; } }  return true; }
fn save_get(r: binary::Reader&, v: i32[3]&) -> bool { for &x in v { if !save_get(r, x) { return false; } }  return true; }
fn save_get(r: binary::Reader&, v: i32[24]&) -> bool { for &x in v { if !save_get(r, x) { return false; } }  return true; }
fn save_get(r: binary::Reader&, v: i64[3]&) -> bool { for &x in v { if !save_get(r, x) { return false; } }  return true; }
fn save_get(r: binary::Reader&, v: f32[3]&) -> bool { for &x in v { if !save_get(r, x) { return false; } }  return true; }
fn save_get(r: binary::Reader&, v: f32[8]&) -> bool { for &x in v { if !save_get(r, x) { return false; } }  return true; }
fn save_get(r: binary::Reader&, v: f32[24]&) -> bool { for &x in v { if !save_get(r, x) { return false; } }  return true; }
fn save_get(r: binary::Reader&, v: f64[3]&) -> bool { for &x in v { if !save_get(r, x) { return false; } }  return true; }
fn save_get(r: binary::Reader&, v: f64[4]&) -> bool { for &x in v { if !save_get(r, x) { return false; } }  return true; }
fn save_get(r: binary::Reader&, v: f64[8]&) -> bool { for &x in v { if !save_get(r, x) { return false; } }  return true; }
fn save_get(r: binary::Reader&, v: Load[16]&) -> bool { for &x in v { if !save_get(r, x) { return false; } }  return true; }
fn save_get(r: binary::Reader&, v: u8[..32]&) -> bool {
    let n, ok = binary::read_u32le(r);
    if !ok || n > 32 { return false; }
    v.clear();
    for i in 0..n { var x = default<u8>();  if !save_get(r, x) { return false; }  v.push(x); }
    return true;
}
fn save_get(r: binary::Reader&, v: u8[..48]&) -> bool {
    let n, ok = binary::read_u32le(r);
    if !ok || n > 48 { return false; }
    v.clear();
    for i in 0..n { var x = default<u8>();  if !save_get(r, x) { return false; }  v.push(x); }
    return true;
}
fn save_get(r: binary::Reader&, v: u8[..64]&) -> bool {
    let n, ok = binary::read_u32le(r);
    if !ok || n > 64 { return false; }
    v.clear();
    for i in 0..n { var x = default<u8>();  if !save_get(r, x) { return false; }  v.push(x); }
    return true;
}
fn save_get(r: binary::Reader&, v: Share[..4]&) -> bool {
    let n, ok = binary::read_u32le(r);
    if !ok || n > 4 { return false; }
    v.clear();
    for i in 0..n { var x = default<Share>();  if !save_get(r, x) { return false; }  v.push(x); }
    return true;
}
fn save_get(r: binary::Reader&, v: Reaction[..4]&) -> bool {
    let n, ok = binary::read_u32le(r);
    if !ok || n > 4 { return false; }
    v.clear();
    for i in 0..n { var x = default<Reaction>();  if !save_get(r, x) { return false; }  v.push(x); }
    return true;
}
fn save_get(r: binary::Reader&, v: Doing&) -> bool { let x, ok = binary::read_u8(r);  v = if x == 0 { Doing.Opens } else if x == 1 { Doing.Open } else { Doing.Closes };  return ok && x < 3; }
fn save_get(r: binary::Reader&, v: world::EditOp&) -> bool {
    let x, ok = binary::read_u8(r);
    var i: u8 = 0;
    const for <N, V> in variants<world::EditOp> { if ok && i == x { v = V;  return true; }  i += 1; }
    return false;
}
fn save_get(r: binary::Reader&, v: world::EditShape&) -> bool {
    let k, ok = binary::read_u8(r);
    var half: i32[3] = [0; 3];
    var a: i32 = 0;  var b: i32 = 0;
    if !ok || k > 4 || (k == 1 && !save_get(r, half)) || !save_get(r, a) || ((k > 1) && !save_get(r, b)) { return false; }
    v = if k == 0 { world::EditShape.Ball { r: a } } else if k == 1 { world::EditShape.Block { half: half, r: a } } else if k == 2 { world::EditShape.Tube { r: a, half_len: b } }
        else if k == 3 { world::EditShape.Ring { r: a, t: b } } else { world::EditShape.Stroke { first: a as! u32, count: b as! u32 } };
    return true;
}
fn save_get<T>(r: binary::Reader&, v: T&) -> bool { const for <N, A> in fields<T> { if !save_get(r, v.A) { return false; } }  return true; }
fn save_list_in<T>(r: binary::Reader&, all: T[>..]&, most: i64) -> bool {
    let n, ok = binary::read_u32le(r);
    if !ok || n as i64 > most { return false; }
    for i in 0..n { var x = default<T>();  if !save_get(r, x) { return false; }  all.push(x); }
    return true;
}
// Rows of words that are mostly 0: how many are 0, how many are not, then those.
fn save_words(out: u8[>..]&, from: const u8[:]) {
    let n = from.len / 4;
    save_put(out, n as! u32);
    var i: i64 = 0;
    while i < n {
        let start = i;
        while i < n && word(from, i) == 0 { i += 1; }
        let first = i;
        while i < n && (word(from, i) != 0 || (i + 1 < n && word(from, i + 1) != 0)) { i += 1; }
        save_put(out, (first - start) as! u32);
        save_put(out, (i - first) as! u32);
        out.append(from[first * 4..i * 4]);
    }
}
fn save_words_in(r: binary::Reader&, out: u8[>..]&, count: i64) -> bool {        // count: words in `out` afterwards
    let n, ok = binary::read_u32le(r);
    if !ok || n as i64 != count - out.len / 4 { return false; }
    while out.len < count * 4 {
        let none, a = binary::read_u32le(r);
        let some, b = binary::read_u32le(r);
        if !a || !b || none as i64 + some as i64 > count - out.len / 4 || none as i64 + some as i64 == 0 { return false; }
        for i in 0..none * 4 as i64 { out.push(0); }
        let bytes, c = binary::read_bytes(r, some as i64 * 4);
        if !c { return false; }
        out.append(bytes);
    }
    return true;
}
fn save_sum(bytes: const u8[:]) -> u64 {       // a check value over everything: finds a cut or changed file
    var h: u64 = 14695981039346656037;
    var i: i64 = 0;
    while i + 8 <= bytes.len { h = (h ^ binary::u64le(bytes, i)) * 1099511628211;  h = h ^ (h >> 29);  i += 8; }
    while i < bytes.len { h = (h ^ bytes[i]) * 1099511628211;  h = h ^ (h >> 29);  i += 1; }
    return h;
}

// ── Writing ─────────────────────────────────────────────────────────────────────────────

fn save_head(m: const Matter&, out: u8[>..]&) {
    save_put(out, SAVE_MARK);  save_put(out, SAVE_VERSION);
    save_put(out, m.now);  save_put(out, m.seed);  save_put(out, m.begun);  save_put(out, m.began);  save_put(out, m.limit);
    save_put(out, m.budget);  save_put(out, m.finest);  save_put(out, m.swell);  save_put(out, m.awake);  save_put(out, m.fault);
    save_put(out, m.rests);  save_put(out, m.sleeps);  save_put(out, m.changed);  save_put(out, m.quiet);  save_put(out, m.last_share);  save_put(out, m.last_less);
    save_put(out, m.rules);  save_put(out, m.rules_were);  save_put(out, m.origin);
    save_put(out, m.last);  save_put(out, m.loads);
    save_list(out, m.recipes);  save_list(out, m.shapes);  save_list(out, m.areas);  save_list(out, m.windows);
    save_list(out, m.eyes);  save_list(out, m.sources);  save_list(out, m.stirs);  save_list(out, m.looked);  save_list(out, m.births);
    save_put(out, m.steady);  save_list(out, m.needs);  save_put(out, m.listens);  save_list(out, m.asked);  save_list(out, m.felt);  save_list(out, m.happened);
    save_more(m, out);
}
// What a tick found out has just arrived. A save that was asked for before that needs it too.
fn save_news(m: Matter&, tick: i64, on: const Late1&, found: const u8[:], work: const u8[:], felt: const u8[:], events: const u8[:], told: const u8[:]) {
    if !m.save_open || tick > m.save_tick { return; }
    save_put(m.save_news, tick);  save_put(m.save_news, on.still);  save_put(m.save_news, on.hash);  save_put(m.save_news, on.senses);  save_put(m.save_news, felt.len > 0);  save_put(m.save_news, events.len > 0);  save_put(m.save_news, (told.len / 16) as! i32);
    m.save_news.append(found);  m.save_news.append(work);  m.save_news.append(felt);  m.save_news.append(events);  m.save_news.append(told);
    m.save_count += 1;
}
fn save_waits(m: const Matter&) -> bool {      // is there news of a tick before the save that nobody has read?
    for g in m.going_on { if g.tick >= 0 && g.tick <= m.save_tick { return true; } }
    return false;
}
fn save_write(m: Matter&, out: u8[>..]&) -> bool {
    var work = Work { .. };
    if !m.save_open {
        m.save_head.clear();  m.save_news.clear();  m.save_state_is.clear();  m.save_work_is.clear();  m.save_top_is.clear();
        m.save_open = true;  m.save_tick = m.now;  m.save_asked = 0;  m.save_count = 0;
        save_head(m, m.save_head);
        m.save_state = 0;  m.save_work = 0;  m.save_top = 0;  m.save_rows.clear();  m.save_rows_is.clear();
        if m.gpu.open && m.began >= 0 {
            m.save_state = gfx::read_later(m.gpu.state, 0, MOST as u64 * 224);
            m.save_work = gfx::read_later(m.gpu.work, W_REST as u64 * 4, (W_WORDS - W_REST) as u64 * 4);
            m.save_top = gfx::read_later(m.gpu.work, 0, 512);
            var blocks: Block[>..] = [];
            save_blocks(m, blocks);
            for b in blocks { if b.bytes > 0 { m.save_rows.push(gfx::read_later(m.gpu.links, b.from, b.bytes)); } }
        }
    }
    m.save_asked += 1;
    let wait = m.save_asked > PATIENCE;
    let there = m.gpu.open && m.began >= 0;
    if there {
        for t in m.save_tick - GOING_ON + 1..m.save_tick + 1 { if t >= 0 && m.going_on[t % GOING_ON].tick == t { tick_result(m, t, wait, work); } }
        if save_waits(m) { return false; }
        if m.save_top != 0 && !gfx::read(m.save_top, m.save_top_is, wait) { return save_again(m, wait); }
        m.save_top = 0;
        if m.save_work != 0 && !gfx::read(m.save_work, m.save_work_is, wait) { return save_again(m, wait); }
        m.save_work = 0;
        if m.save_state != 0 && !gfx::read(m.save_state, m.save_state_is, wait) { return save_again(m, wait); }
        m.save_state = 0;
        for &t in m.save_rows {
            if t == 0 { continue; }
            var rows: u8[>..] = [];
            if !gfx::read(t, rows, wait) { return save_again(m, wait); }
            t = 0;
            save_words(m.save_rows_is, rows);
        }
        if m.save_state_is.len == 0 || m.save_work_is.len == 0 || m.save_top_is.len == 0 { return save_again(m, true); }     // the chip had no room for the answer
    }
    let start = out.len;
    out.append(m.save_head);
    save_put(out, m.save_count);
    out.append(m.save_news);
    save_put(out, there);
    if there {
        let work_is .= m.save_work_is;
        let count = least(word(m.save_top_is, W_COUNT), MOST) as! i64;
        let top = word(work_is, W_SLEEP - W_REST + 1) as i64;                         // behind the last place of a sleeper
        save_put(out, word(m.save_top_is, W_FAULT));
        save_words(out, work_is[0..(W_STIR - W_REST) as i64 * 4]);                     // accounts of mass and of the sea
        save_words(out, work_is[(W_SLEEP - W_REST) as i64 * 4..(W_SLOTS - W_REST) as i64 * 4]);
        let bed_of = (W_SLOTS + MOST - W_REST) as i64 * 4;
        save_put(out, top as! u32);
        save_words(out, work_is[bed_of..bed_of + top * 4]);
        save_words(out, work_is[(W_BED_FREE + BEDS - W_REST) as i64 * 4..]);           // beds, how they are found, regions that sleepers need
        out.append(m.save_rows_is);
        save_put(out, count as! u32);
        out.append(m.save_state_is[0..(count + 15) / 16 * 1792]);
        out.append(m.save_state_is[MOST as i64 * 112..MOST as i64 * 112 + (top + 15) / 16 * 1792]);
    }
    save_put(out, save_sum(out[start..]));
    m.save_open = false;
    m.save_head.clear();  m.save_news.clear();  m.save_state_is.clear();  m.save_work_is.clear();  m.save_top_is.clear();  m.save_rows.clear();  m.save_rows_is.clear();
    return true;
}
fn save_again(m: Matter&, failed: bool) -> bool { if failed { m.save_open = false; }  return false; }      // an answer that was lost: the next call asks again

// ── Reading ─────────────────────────────────────────────────────────────────────────────

fn save_head_in(r: binary::Reader&, m: Matter&) -> bool {
    var mark: u32 = 0;  var version: u32 = 0;
    if !save_get(r, mark) || !save_get(r, version) || mark != SAVE_MARK || version != SAVE_VERSION { return false; }
    let one = save_get(r, m.now) && save_get(r, m.seed) && save_get(r, m.begun) && save_get(r, m.began) && save_get(r, m.limit)
        && save_get(r, m.budget) && save_get(r, m.finest) && save_get(r, m.swell) && save_get(r, m.awake) && save_get(r, m.fault)
        && save_get(r, m.rests) && save_get(r, m.sleeps) && save_get(r, m.changed) && save_get(r, m.quiet) && save_get(r, m.last_share) && save_get(r, m.last_less)
        && save_get(r, m.rules) && save_get(r, m.rules_were) && save_get(r, m.origin) && save_get(r, m.last) && save_get(r, m.loads);
    if !one { return false; }
    let lists = save_list_in(r, m.recipes, 4096) && save_list_in(r, m.shapes, 65536) && save_list_in(r, m.areas, REGIONS) && save_list_in(r, m.windows, WINDOWS)
        && save_list_in(r, m.eyes, 4) && save_list_in(r, m.sources, 60) && save_list_in(r, m.stirs, 8) && save_list_in(r, m.looked, 4096) && save_list_in(r, m.births, MOST as i64 * WORDS)
        && save_get(r, m.steady) && save_list_in(r, m.needs, 65536) && save_get(r, m.listens) && save_list_in(r, m.asked, 65536) && save_list_in(r, m.felt, 65536) && save_list_in(r, m.happened, 65536) && save_more_in(r, m);
    for a in m.needs { if a.area < 0 || a.area as i64 >= m.areas.len { return false; } }
    for a in m.asked { if a.parts < 0 || a.parts > 128 { return false; } }
    if !lists || m.now < 0 || m.births.len % WORDS != 0 { return false; }
    for a in m.areas { if a.key.level < LOWEST || a.key.level >= LOWEST + LEVELS { return false; } }
    for w in m.windows { if w.recipe as i64 >= m.recipes.len || w.level < LOWEST || w.level >= LOWEST + LEVELS || w.size[0] < 1 || w.size[1] < 1 || w.size[2] < 1 || w.size[0] > 256 || w.size[1] > 256 || w.size[2] > 256 { return false; } }
    for i in 0..m.births.len / WORDS { if !save_kind_ok(m, m.births[i * WORDS + 25]) { return false; } }
    return true;
}
fn save_kind_ok(m: const Matter&, kind: i32) -> bool { return ((kind & 0xfff) as i64) < m.recipes.len && ((kind >> 16 & 0xff) as i64) < m.areas.len; }
// Everything is read and looked at before anything of `m` changes. false: these are no such bytes, and `m` is as it was.
fn save_read(m: Matter&, from: const u8[:]) -> bool {
    if from.len < 16 || binary::u64le(from, from.len - 8) != save_sum(from[..from.len - 8]) { return false; }
    var r = binary::reader(from[..from.len - 8]);
    var n = Matter { .. };
    if !save_head_in(r, n) { return false; }
    // news on their way
    var news: u32 = 0;
    if !save_get(r, news) || news > GOING_ON as u32 { return false; }
    for i in 0..news {
        var tick: i64 = 0;  var still = false;  var hash = false;  var senses: i32 = 0;  var felt = false;  var events = false;  var told: i32 = 0;
        if !save_get(r, tick) || !save_get(r, still) || !save_get(r, hash) || !save_get(r, senses) || !save_get(r, felt) || !save_get(r, events) || !save_get(r, told) || told < 0 || told > 2 * MOST + 1 || senses < 0 || senses as i64 > SENSES || tick < 0 || tick > n.now || tick <= n.now - GOING_ON { return false; }
        let bytes, ok = binary::read_bytes(r, (if still { 0 } else { F_WORDS as i64 * 4 + 256 }) + (if felt { senses as i64 * 32 } else { 0 }) + (if events { (1 + EVENTS) * 16 } else { 0 }) + told as i64 * 16);
        if !ok { return false; }
        n.going_on[tick % GOING_ON] = Late1 { tick: tick, still: still, hash: hash, from: n.came.len, senses: if felt { senses } else { 0 }, felt: if felt { 1 } else { 0 }, events: if events { 1 } else { 0 }, told: if told > 0 { 1 } else { 0 }, told_most: told };
        n.came.append(bytes);
    }
    var there = false;
    if !save_get(r, there) { return false; }
    var fault: u32 = 0;  var top: u32 = 0;  var count: u32 = 0;
    var mass: u8[>..] = [];  var sleep: u8[>..] = [];  var bed_of: u8[>..] = [];  var beds: u8[>..] = [];
    var rows: u8[>..] = [];  var blocks: Block[>..] = [];
    var awake: i64 = 0;  var asleep: i64 = 0;                      // where they begin in `from`
    if there {
        if !save_get(r, fault) || !save_words_in(r, mass, W_STIR - W_REST) || !save_words_in(r, sleep, W_SLOTS - W_SLEEP) { return false; }
        if !save_get(r, top) || top > MOST as u32 || top != word(sleep, 1) || !save_words_in(r, bed_of, top) || !save_words_in(r, beds, W_WORDS - W_BED_FREE - BEDS) { return false; }
        save_blocks(n, blocks);
        for b in blocks { if b.from + b.bytes > L_WORDS as u64 * 16 || (b.bytes > 0 && !save_words_in(r, rows, rows.len / 4 + (b.bytes / 4) as i64)) { return false; } }
        if !save_get(r, count) || count > MOST as u32 { return false; }
        awake = r.pos;
        let a, ok_a = binary::read_bytes(r, (count as i64 + 15) / 16 * 1792);
        asleep = r.pos;
        let b, ok_b = binary::read_bytes(r, (top as i64 + 15) / 16 * 1792);
        if !ok_a || !ok_b { return false; }
        for i in 0..count as i64 { if !save_bit_ok(n, a, i) { return false; } }
        for i in 0..top as i64 {
            let bed = word(bed_of, i);
            if bed > BEDS as u32 || (bed != 0 && (!save_bit_ok(n, b, i) || word(beds, (bed as i64 - 1) * 5) == 0)) { return false; }
        }
        for i in 0..BEDS as i64 { if (word(beds, i * 5) >> 15) as i64 > n.areas.len { return false; } }
        for i in 0..8192 { if word(beds, BEDS as i64 * 5 + i * 3 + 1) > BEDS as u32 { return false; } }
    }
    if r.pos != from.len - 8 { return false; }

    // From here on nothing can go wrong.
    if !m.gpu.open { solver_open(m); } else { solver_empty(m); }
    if there {
        var head: u32[>..] = [count, count];
        gfx::write_buffer(m.gpu.work, 0, bytes_of(head));
        head.clear();  head.push(fault);
        gfx::write_buffer(m.gpu.work, W_FAULT as u64 * 4, bytes_of(head));
        gfx::write_buffer(m.gpu.work, W_REST as u64 * 4, mass);
        // Free places and free beds: any order is right.
        var free: u32[>..] = [];
        for i in 0..MOST { free.push(0); }
        var left = 0;
        for i in 0..MOST as i64 { let k = MOST as i64 - 1 - i;  if k >= top as i64 || word(bed_of, k) == 0 { free[left] = k as! u32;  left += 1; } }
        let own .= sleep;
        for i in 0..4 { own[i] = (left >> (8 * i as! i64)) as! u8; }
        gfx::write_buffer(m.gpu.work, W_SLOTS as u64 * 4, bytes_of(free));
        if top > 0 { gfx::write_buffer(m.gpu.work, (W_SLOTS + MOST) as u64 * 4, bed_of); }
        free.clear();
        for i in 0..BEDS as i64 { if word(beds, i * 5) == 0 { free.push(i as! u32); } }
        for i in 0..4 { own[8 + i] = (free.len >> (8 * i as! i64)) as! u8; }
        gfx::write_buffer(m.gpu.work, W_SLEEP as u64 * 4, own);
        gfx::write_buffer(m.gpu.work, W_BED_FREE as u64 * 4, bytes_of(free));
        gfx::write_buffer(m.gpu.work, (W_BED_FREE + BEDS) as u64 * 4, beds);
        var row: i64 = 0;
        for b in blocks { if b.bytes > 0 { gfx::write_buffer(m.gpu.links, b.from, rows[row..row + b.bytes as! i64]);  row += b.bytes as! i64; } }
        if count > 0 { gfx::write_buffer(m.gpu.state, 0, from[awake..asleep]); }
        if top > 0 { gfx::write_buffer(m.gpu.state, MOST as u64 * 112, from[asleep..from.len - 8]); }
    }
    m.now = n.now;  m.seed = n.seed;  m.begun = n.begun;  m.began = n.began;  m.limit = n.limit;  m.budget = n.budget;  m.finest = n.finest;  m.swell = n.swell;
    m.awake = n.awake;  m.fault = n.fault;  m.rests = n.rests;  m.sleeps = n.sleeps;  m.changed = n.changed;  m.quiet = n.quiet;  m.last_share = n.last_share;  m.last_less = n.last_less;
    m.rules = n.rules;  m.rules_were = n.rules_were;  m.origin = n.origin;  m.last = n.last;  m.loads = n.loads;  m.going_on = n.going_on;
    m.recipes = copy(n.recipes);  m.shapes = copy(n.shapes);  m.areas = copy(n.areas);  m.windows = copy(n.windows);  m.eyes = copy(n.eyes);  m.sources = copy(n.sources);
    m.stirs = copy(n.stirs);  m.looked = copy(n.looked);  m.births = copy(n.births);  m.came = copy(n.came);
    m.steady = n.steady;  m.needs = copy(n.needs);  m.listens = n.listens;  m.asked = copy(n.asked);  m.felt = copy(n.felt);  m.happened = copy(n.happened);
    // The same as in save_more. Here and not in a function of its own: there the language could not tell that n is not m
    m.ties = copy(n.ties);  m.ties_sent = n.ties_sent;  m.names = copy(n.names);
    m.tells = n.tells;  m.mirror_tick = n.mirror_tick;  m.mirror_rows = copy(n.mirror_rows);  m.mirror_keys = copy(n.mirror_keys);  mirror_index(m);  m.told = copy(n.told);  m.told_later = copy(n.told_later);  m.lamps = copy(n.lamps);  m.lit = copy(n.lit);  m.shone = copy(n.shone);  m.lit_by.clear();  m.strokes = copy(n.strokes);  m.pieces = n.pieces;  m.loose = copy(n.loose);  m.heard = copy(n.heard);  m.shapes_near = n.shapes_near;
    m.recipes_new = true;  m.areas_new = true;  m.save_open = false;  m.knows = false;
    return true;
}
fn save_bit_ok(m: const Matter&, bytes: const u8[:], i: i64) -> bool {                  // its recipe and region exist, and it lies in or near the region
    let s = (i >> 4) * 112 + (i & 15);
    if (word(bytes, (s + 96) * 4) as! i32) <= 0 { return true; }                         // an empty place
    for a in 0..3 { if word(bytes, s * 4 + a) + 67108864 >= 402653184 { return false; } }        // or on its way into the next one
    return save_kind_ok(m, word(bytes, (s + 96) * 4 + 1) as! i32);
}
