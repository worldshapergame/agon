// tests/host/shapes_test.goose (WS1): every struct that crosses between Goose and C, in both directions. A field that is
// added on one side only, or a changed order, is found here and not as strange behaviour in the game.
import vec;
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";

extern fn c_fill(events: host::RawEvent[>..]&, window: host::Window&, size: int2&, hash: core::Hash&, handle: gfx::Handle&,
                 device: gfx::DeviceInfo&, times: gfx::PassTime[>..]&) = "shapes_fill";
extern fn c_same(event: const host::RawEvent&, window: const host::Window&, handle: const gfx::Handle&, device: const gfx::DeviceInfo&,
                 time: const gfx::PassTime&, text: const u8[:]) -> i32 = "shapes_same";

fn size<T>(one: const T&) -> i64 { let all = [one]; return bytes_of(all).len; }

fn main() {
    var events: host::RawEvent[>..] = [];
    var times: gfx::PassTime[>..] = [];
    var window = host::Window { .. };
    var pair = int2 { 0, 0 };
    var hash = core::Hash { .. };
    var handle = gfx::Handle { .. };
    var device = gfx::DeviceInfo { .. };
    events.push(host::RawEvent { kind: 99 });            // C adds behind what is already there
    c_fill(events, window, pair, hash, handle, device, times);
    assert(size(events[0]) == 61 && size(window) == 41 && size(pair) == 8 && size(hash) == 32);
    assert(size(handle) == 8 && size(device) == 122 && size(times[0]) == 29);

    assert(events.len == 4 && events[0].kind == 99);
    let e = events[1];
    assert(e.kind == 1 && e.tool == 2 && e.flags == 3 && e.held == 4 && e.id == -5 && e.bits == 0x89ABCDEF);
    let numbers: f32[6] = [1.5, -2.5, 3.5, 4.5, 5.5, 6.5];
    let edges: f32[4] = [1.0, 2.0, 3.0, 4.0];
    assert(e.v == numbers && e.t_ms == 1234567.125 && e.name == "0123456789abcdef");
    assert(events[2].name == "page_down" && events[3].kind == 3 && events[3].id == -7);
    assert(window.width == 360.5 && window.height == 800.25 && window.scale == 3.0 && window.hz == 120.0);
    assert(window.insets == edges && window.pixel_w == 1080 && window.pixel_h == 2400 && window.pc);
    assert(pair.x == -7 && pair.y == 8);
    for i in 0..32 { assert(hash.bytes[i] == 200 + i); }
    assert(handle.index == 11 && handle.generation == 0xFFFFFFF0);
    assert(device.name == "Adreno (TM) 750" && device.vendor == 0x5143 && device.driver == 0xF0000001 && device.discrete);
    assert(device.memory == 0x123456789ABC && device.free == 0x23456789ABCD && device.largest_buffer == 0x3456789ABCDE && device.largest_piece == 0x456789ABCDEF);
    assert(device.group == 1024 && device.shared == 32768 && device.side_2d == 16384 && device.side_3d == 2048);
    assert(times.len == 2 && times[0].name == "a name with 24 letters.." && times[0].ms == 0.25 && times[1].name == "matter" && times[1].ms == 1.25);

    let wrong = c_same(events[2], window, handle, device, times[0], "Grüße"[..5]);
    if wrong != 0 { print("wrong on the way back: ", wrong); assert(false); }

    // From the flat event to the one that the game matches on.
    var game: host::Event[>..] = [];
    let kinds: u8[..] = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 0];
    for kind in kinds {
        let raw = host::RawEvent { kind: kind, tool: 3, flags: 1, held: 2, id: 7, bits: 5, v: [1.0, 2.0, 3.0, 4.0, 5.0, 6.0], t_ms: 9.0, name: "esc" };
        host::translate(raw, game);
    }
    assert(game.len == 14);                              // kinds that nobody knows are left out
    var seen = 0;
    for &g in game {
        match g {
            PointerDown p => { assert(p.p.id == 7 && p.p.x == 1.0 && p.p.y == 2.0 && p.p.pressure == 3.0 && p.p.tool == host::MOUSE); seen += 1; },
            PointerMove p => { assert(p.p.id == 7 && p.p.y == 2.0); seen += 1; },
            PointerUp p => { assert(p.p.id == 7 && p.cancelled); seen += 1; },
            Mouse m => { assert(m.x == 1.0 && m.y == 2.0 && m.wheel == 3.0 && m.buttons == (host::LEFT | host::MIDDLE)); seen += 1; },
            Key k => { assert(k.name == "esc" && k.down && !k.repeat && k.held == host::CTRL); seen += 1; },
            Pad p => { assert(p.axis[5] == 6.0 && p.buttons == 5); seen += 1; },
            Gyro y => { assert(y.g.rate.z == 3.0 && y.g.gravity.x == 4.0 && y.g.t_ms == 9.0); seen += 1; },
            Back => { seen += 1; },
            Focus f => { assert(f.focused); seen += 1; },
            Resize r => { assert(r.width == 1.0 && r.height == 2.0); seen += 1; },
            Refresh r => { assert(r.hz == 1.0); seen += 1; },
            File f => { assert(f.text == 5); seen += 1; },
            Link l => { assert(l.text == 5); seen += 1; },
            Network n => { assert(n.kind == 5); seen += 1; },
        }
    }
    assert(seen == 14);
}
