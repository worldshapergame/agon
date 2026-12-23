// Throwaway probe, not Agon code: the host orders commands, every process computes the same whole numbers.
import std;
import os;
import binary;

extern fn nx_open(port: i64) -> i64;
extern fn nx_close(s: i64);
extern fn nx_send(s: i64, addr: i64, data: const u8[:]) -> i64;
extern fn nx_recv(s: i64, out: u8[>..]&) -> i64;
extern fn nx_wait(s: i64, ms: i64);

const CELLS = 4096;
const TICK_END = 600;
const CHECK = 60;
const MTU = 1200;

struct Cmd { player: u32, seq: u32, cell: u32, value: i32 }

var cells: i64[CELLS] = [0; CELLS];
var digest: u64 = 0;      // folds in the state after every tick, so one wrong tick is never forgotten

fn run_tick(cmds: const Cmd[:]) {
    for c in cmds {
        let i = c.cell as i64 % CELLS;
        cells[i] = (cells[i] * 3 + c.value) % 1000003;      // the order of two commands matters
    }
    for i in CELLS {
        let j = (i + 1) % CELLS;
        let f = (cells[i] - cells[j]) / 4;
        cells[i] -= f;
        cells[j] += f;
    }
    digest = hash_combine(digest, hash(bytes_of(cells)));
}

fn put_cmd(out: u8[>..]&, c: Cmd) {
    binary::write_u32le(out, c.player); binary::write_u32le(out, c.seq);
    binary::write_u32le(out, c.cell); binary::write_i32le(out, c.value);
}
fn get_cmd(r: binary::Reader&) -> Cmd, bool {
    let p, a = binary::read_u32le(r); let s, b = binary::read_u32le(r);
    let c, d = binary::read_u32le(r); let v, e = binary::read_i32le(r);
    return Cmd { player: p, seq: s, cell: c, value: v }, a && b && d && e;
}

struct Peer { player: u32, addr: i64, need: i64, seq: u32, checked: i64, equal: i64, different: i64 }

fn host(port: i64, loss: i64, want: i64) {
    let s = nx_open(port);
    if s < 0 { abort("host: cannot open the port"); }
    var peers: Peer[..8] = [];
    var queue: Cmd[..512] = [];
    var log: Cmd[>..] = [];
    var first: i64[>..] = [0];
    var digests: u64[>..] = [];
    var r = rng { 11 };
    var tick = 0; var sent = 0; var dropped = 0; var bad = 0;
    let t0 = clock();
    loop {
        nx_wait(s, 2);
        loop {
            var pkt: u8[>..] = [];
            let from = nx_recv(s, pkt);
            if from < 0 { break; }
            var rd = binary::reader(pkt);
            let kind, k0 = binary::read_u8(rd); let player, k1 = binary::read_u32le(rd);
            let need, k2 = binary::read_u32le(rd); let at, k3 = binary::read_u32le(rd);
            let dig, k4 = binary::read_u64le(rd); let n, k5 = binary::read_u8(rd);
            if !(k0 && k1 && k2 && k3 && k4 && k5) || kind != 67 { bad += 1; continue; }
            var who = -1;
            for p, i in peers { if p.player == player { who = i; } }
            if who < 0 {
                who = peers.len;
                peers.push(Peer { player: player, addr: from, need: 0, seq: 0, checked: 0, equal: 0, different: 0 });
            }
            let p .= peers[who];
            p.addr = from; p.need = need;                    // known by player, so a new address is fine
            for i in n {
                let c, ok = get_cmd(rd);
                if ok && c.seq == p.seq + 1 && queue.len < 500 { p.seq = c.seq; queue.push(c); }
            }
            if at > p.checked && at <= tick {
                p.checked = at;
                if digests[at as i64 / CHECK - 1] == dig { p.equal += 1; } else { p.different += 1; }
            }
        }
        let now = clock() - t0;
        var due = false;
        while tick < TICK_END && now * 60.0 > tick {
            for c in queue { log.push(c); }
            run_tick(queue[..]);
            queue.clear();
            first.push(log.len);
            tick += 1; due = true;
            if tick % CHECK == 0 { digests.push(digest); }
        }
        var finished = peers.len >= want;
        for p in peers { if p.checked < TICK_END { finished = false; } }
        if finished || now > 24.0 { break; }
        if !due && tick < TICK_END { continue; }
        for p in peers {
            var at = p.need;
            for burst in 8 {
                if at >= tick { break; }
                var out: u8[>..] = [];
                binary::write_u8(out, 72); binary::write_u32le(out, tick as u32); binary::write_u32le(out, at as u32);
                while at < tick && out.len + 1 + (first[at + 1] - first[at]) * 16 <= MTU {
                    binary::write_u8(out, (first[at + 1] - first[at]) as u8);
                    for i in first[at]..first[at + 1] { put_cmd(out, log[i]); }
                    at += 1;
                }
                if r.rand_int(100) < loss { dropped += 1; } else { nx_send(s, p.addr, out); sent += out.len; }
            }
        }
        if tick >= TICK_END { sleep_ms(16); }
    }
    print("host tick ", tick, " commands ", log.len, " sent_bytes ", sent, " dropped ", dropped, " bad ", bad, " digest ", digest);
    for p in peers { print("peer ", p.player, " reached ", p.checked, " equal ", p.equal, " different ", p.different, " last_seq ", p.seq); }
}

fn drop_through(xs: Cmd[..64]&, seq: u32) {
    var kept = 0;
    for i in xs.len { if xs[i].seq > seq { xs[kept] = xs[i]; kept += 1; } }
    xs.resize(kept);
}
fn save_name(base: const u8[:]) -> u8[>..] { return str(base, ".save"); }
fn log_name(base: const u8[:], tick: i64) -> u8[>..] { return str(base, ".", tick, ".log"); }

fn client(port: i64, player: u32, loss: i64, break_at: i64, base: const u8[:], cheat: bool) {
    var s = nx_open(0);
    let home = (0x7F000001 << 16) + port;
    var need = 0; var next_seq: u32 = 1; var saved = 0; var breaks = 0; var restored = -1; var records = 0; var torn = 0;
    var pending: Cmd[..64] = [];
    var at: u32 = 0; var dig: u64 = 0;
    var r = rng { 100 + player as u64 };
    if base.len > 0 {
        var img: u8[>..] = [];
        if read_file(save_name(base), img) {
            var rd = binary::reader(img);
            let sum, a = binary::read_u64le(rd);
            if !a || hash(img[8..]) != sum { abort("save is damaged"); }
            let t, b = binary::read_u32le(rd); let q, c = binary::read_u32le(rd); let d, e = binary::read_u64le(rd);
            for i in CELLS { let v, ok = binary::read_i64le(rd); if !ok { abort("save is short"); } cells[i] = v; }
            need = t; next_seq = q; digest = d; saved = t; restored = t;
            var j: u8[>..] = [];
            read_file(log_name(base, saved), j);
            var jr = binary::reader(j);
            loop {
                let from = jr.pos;
                let n, ok = binary::read_u8(jr);
                if !ok { break; }
                var cmds: Cmd[..256] = [];
                var whole = true;
                for i in n { let c, good = get_cmd(jr); if good { cmds.push(c); } else { whole = false; } }
                let end = jr.pos;
                let check, has = binary::read_u64le(jr);
                if !whole || !has || hash(j[from..end]) != check { torn = j.len - from; break; }
                for c in cmds { if c.player == player { next_seq = c.seq + 1; } }
                run_tick(cmds[..]); need += 1; records += 1;
                if need % CHECK == 0 { at = need as u32; dig = digest; }
            }
        }
    }
    var host_tick = 0; var last_send = 0.0; var last_cmd = 0.0; var done_at = 0.0;
    let t0 = clock();
    loop {
        nx_wait(s, 4);
        loop {
            var pkt: u8[>..] = [];
            if nx_recv(s, pkt) < 0 { break; }
            var rd = binary::reader(pkt);
            let kind, a = binary::read_u8(rd); let ht, b = binary::read_u32le(rd); let start, c = binary::read_u32le(rd);
            if !(a && b && c) || kind != 72 { continue; }
            if ht > host_tick { host_tick = ht; }
            var t: i64 = start;
            loop {
                let from = rd.pos;
                let n, ok = binary::read_u8(rd);
                if !ok { break; }
                var cmds: Cmd[..256] = [];
                for i in n { let c, good = get_cmd(rd); if good { cmds.push(c); } }
                if t == need && cmds.len == n {
                    if base.len > 0 {
                        var rec: u8[>..] = [];
                        rec.append(pkt[from..rd.pos]);
                        let sum = hash(rec[..]);
                        binary::write_u64le(rec, sum);
                        append_file(log_name(base, saved), rec);
                    }
                    for c in cmds { if c.player == player { drop_through(pending, c.seq); } }
                    if cheat && need == 300 { cells[7] += 1; }
                    run_tick(cmds[..]); need += 1;
                    if need % CHECK == 0 { at = need as u32; dig = digest; }
                    if base.len > 0 && need % 150 == 0 {
                        var body: u8[>..] = [];
                        binary::write_u32le(body, need as u32); binary::write_u32le(body, next_seq); binary::write_u64le(body, digest);
                        for v in cells { binary::write_i64le(body, v); }
                        var img: u8[>..] = [];
                        binary::write_u64le(img, hash(body[..])); img.append(body[..]);
                        let old = saved;
                        if !write_file_atomic(save_name(base), img) { abort("not saved"); }
                        saved = need;
                        if old != saved { delete_file(log_name(base, old)); }
                    }
                }
                t += 1;
            }
        }
        let now = clock() - t0;
        if break_at > 0 && breaks == 0 && need >= break_at {
            breaks = 1; nx_close(s); sleep(2.0); s = nx_open(0);     // gone for 2 s, back on another port
        }
        if now - last_cmd > 0.05 && host_tick > 0 && host_tick - need < 5 && need < TICK_END - 30 && pending.len < 40 {
            last_cmd = now;
            pending.push(Cmd { player: player, seq: next_seq, cell: r.rand_int(CELLS) as u32, value: r.rand_int(100000) as i32 });
            next_seq += 1;
        }
        if now - last_send > 0.016 {
            last_send = now;
            var out: u8[>..] = [];
            binary::write_u8(out, 67); binary::write_u32le(out, player); binary::write_u32le(out, need as u32);
            binary::write_u32le(out, at); binary::write_u64le(out, dig); binary::write_u8(out, pending.len as u8);
            for c in pending { put_cmd(out, c); }
            if r.rand_int(100) >= loss { nx_send(s, home, out); }
        }
        if need >= TICK_END { if done_at == 0.0 { done_at = now; } if now - done_at > 0.8 { break; } }
        if now > 22.0 { break; }
    }
    print("client ", player, " tick ", need, " digest ", digest, " breaks ", breaks, " restored_from ", restored, " journal_ticks ", records, " torn_bytes ", torn);
}

fn main() {
    let a = args();
    fn num(s: const u8[:]) -> i64 { let v, ok = parse_int(s); if !ok { abort("bad number"); } return v; }
    if a.len == 5 && a[1] == "host" { host(num(a[2]), num(a[3]), num(a[4])); }
    else if a.len == 8 && a[1] == "client" {
        client(num(a[2]), num(a[3]) as u32, num(a[4]), num(a[5]), if a[6] == "-" { "" } else { a[6] }, a[7] == "cheat");
    } else { print("probe host PORT LOSS PEERS | probe client PORT PLAYER LOSS BREAK_AT SAVE|- ok|cheat"); }
}
