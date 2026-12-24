// src/net/wire.goose (WS8): sockets, addresses, keys and the form of a packet. This is the only file of the package that calls C.
// Plan: docs/plans/ws8-packets-and-joining.md §3. C side: native/net/net.h.
import std;
import core;
import session;
import binary;
namespace net;

struct Address { ip: u8[16] = [0; 16], port: u16 = 0 }                      // IPv6, or IPv4 as ::ffff:a.b.c.d
struct Mix { bytes: u8[64] = [0; 64] }
extern fn c_open(port: i32, beacon: bool) -> i32 = "net_open";
extern fn c_port(socket: i32) -> i32 = "net_port";
extern fn c_close(socket: i32) = "net_close";
extern fn c_send(socket: i32, to: const Address&, bytes: const u8[:]) -> bool = "net_send";
extern fn c_hear_refusals(socket: i32, on: bool) = "net_hear_refusals";
extern fn c_refusals(socket: i32, of: const Address&) -> i32 = "net_refusals";
extern fn c_receive(socket: i32, from: Address&, out: u8[>..]&) -> i32 = "net_receive";
extern fn c_shout(socket: i32, port: i32, bytes: const u8[:]) -> bool = "net_shout";
extern fn c_own_addresses(out: Address[>..]&) = "net_own_addresses";
extern fn c_look_up(name: const u8[:], port: i32) -> i32 = "net_look_up";
extern fn c_found(question: i32, out: Address[>..]&) -> i32 = "net_found";
extern fn c_public_key(secret: const core::Hash&, out: core::Hash&) = "net_public_key";
extern fn c_shared_key(secret: const core::Hash&, other: const core::Hash&, out: core::Hash&) = "net_shared_key";
extern fn c_mix(key: const u8[:], text: const u8[:], out: Mix&) = "net_mix";
extern fn c_lock(key: const core::Hash&, direction: u8, number: i64, head: const u8[:], text: const u8[:], out: u8[>..]&) = "net_lock";
extern fn c_unlock(key: const core::Hash&, direction: u8, number: i64, head: const u8[:], locked: const u8[:], out: u8[>..]&) -> bool = "net_unlock";

let VERSION: u8 = 3;                    // of everything in this package; other versions do not understand each other
let MOST_PACKET = 1200;                 // bytes, so that no router ever splits one
let HEAD = 13;                          // kind and version, connection, packet number
let TAG = 16;
enum Kind { None, Hello, Retry, Welcome, Data, Close }

fn same(a: const Address&, b: const Address&) -> bool { return a.port == b.port && a.ip == b.ip; }
fn same(a: const core::Hash&, b: const core::Hash&) -> bool {               // takes as long however much is equal
    var x: u8 = 0;
    for i in 0..32 { x = x | (a.bytes[i] ^ b.bytes[i]); }
    return x == 0;
}
fn public_key(secret: const core::Hash&) -> core::Hash { var k = core::Hash { .. };  c_public_key(secret, k);  return k; }
fn shared_key(secret: const core::Hash&, other: const core::Hash&) -> core::Hash { var k = core::Hash { .. };  c_shared_key(secret, other, k);  return k; }
fn mix(key: const u8[:], text: const u8[:]) -> Mix { var m = Mix { .. };  c_mix(key, text, m);  return m; }
fn first_half(m: const Mix&) -> core::Hash { var k = core::Hash { .. };  for i in 0..32 { k.bytes[i] = m.bytes[i]; }  return k; }
fn second_half(m: const Mix&) -> core::Hash { var k = core::Hash { .. };  for i in 0..32 { k.bytes[i] = m.bytes[32 + i]; }  return k; }

// ── Packets ─────────────────────────────────────────────────────────────────────────────

fn put_head(out: u8[>..]&, kind: Kind, connection: u64, number: i64) {
    let k: u8 = match kind { None => 0, Hello => 1, Retry => 2, Welcome => 3, Data => 4, Close => 5 };
    out.push(VERSION << 3 | k);
    binary::write_u64le(out, connection);
    binary::write_u32le(out, number as! u32);
}
// The head of a packet. Kind.None: none of ours, or of another version (then `version` says which).
fn get_head(bytes: const u8[:]) -> Kind, u64, u32, u8 {
    if bytes.len < HEAD { return Kind.None, 0, 0, VERSION; }
    let connection, a = binary::read_u64le(bytes, 1);
    let number, b = binary::read_u32le(bytes, 9);
    let version = bytes[0] >> 3;
    if version != VERSION { return Kind.None, connection, number, version; }
    let kind = match bytes[0] & 7 { 1 => Kind.Hello, 2 => Kind.Retry, 3 => Kind.Welcome, 4 => Kind.Data, 5 => Kind.Close, _ => Kind.None };
    return kind, connection, number, version;
}
fn put_key(out: u8[>..]&, k: const core::Hash&) { out.append(k.bytes[..]); }
fn get_key(r: binary::Reader&, k: core::Hash&) -> bool {
    for &b in k.bytes { let v, ok = binary::read_u8(r);  if !ok { return false; }  b = v; }
    return true;
}

// ── Addresses as text ───────────────────────────────────────────────────────────────────

let FOUR: u8[12] = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 255, 255];
fn is_four(a: const Address&) -> bool { return a.ip[0..12] == FOUR[..]; }
fn put_address(out: u8[>..]&, a: const Address&) {
    if is_four(a) { format(out, a.ip[12], ".", a.ip[13], ".", a.ip[14], ".", a.ip[15]); }
    else {
        out.push('[');
        for i in 0..8 { if i > 0 { out.push(':'); }  let v = a.ip[i * 2] as i64 * 256 + a.ip[i * 2 + 1];  hex(out, v); }
        out.push(']');
    }
    if a.port != 0 { format(out, ":", a.port); }
}
fn hex(out: u8[>..]&, v: i64) {
    let digits = "0123456789abcdef";
    var begun = false;
    for i in 0..4 { let d = (v >> (12 - i * 4)) & 15;  begun = begun || d != 0 || i == 3;  if begun { out.push(digits[d]); } }
}
// "192.168.1.20", "192.168.1.20:4000", "[2001:db8::1]:4000", "2001:db8::1", "pc.local:4000" into name and port.
fn split_address(where: const u8[:], otherwise: i32) -> const u8[:], i32 {
    var name = trim(where);
    var port = otherwise;
    var colons = 0;
    var last: i64 = -1;
    for c, i in name { if c == ':' { colons += 1;  last = i; } }
    let closed = name.len > 0 && name[0] == '[';
    let end = if closed { name.find_index() { it == ']' } } else { -1 };
    if last > 0 && (colons == 1 || (closed && last == end + 1)) {
        let n, ok = parse_int(name[last + 1..]);
        if ok && n > 0 && n < 65536 { port = n as! i32;  name = name[..last]; }
    }
    if closed && name.len > 2 && name[name.len - 1] == ']' { name = name[1..name.len - 1]; }
    return name, port;
}
