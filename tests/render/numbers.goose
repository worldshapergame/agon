// tests/render/numbers.goose (WS6): reads the light of an image back from the graphics chip.
namespace numbers;
import vec;
import std;
import binary;
import gfx;
struct Reader { pass: gfx::Handle, buffer: gfx::Handle, width: i32, height: i32, ticket: u32 }
fn reader(width: i32, height: i32) -> Reader { return Reader { gfx::compute("render/read.comp"), gfx::buffer(16 * width as u64 * height as u64), width, height, 0 }; }
fn ask(r: Reader&, image: gfx::Handle) {
    let nothing: u8[] = [];
    gfx::barrier();
    gfx::put(39, r.buffer);
    gfx::put(40, image);
    gfx::run(r.pass, nothing, (r.width as u32 + 7) / 8, (r.height as u32 + 7) / 8);
    gfx::barrier();
    r.ticket = gfx::read_later(r.buffer, 0, 16 * r.width as u64 * r.height as u64);
}
fn get(r: const Reader&, out: float4[>..]&) { read(r.ticket, out); }
fn read(ticket: u32, out: float4[>..]&) {
    var bytes: u8[>..] = [];
    assert(gfx::read(ticket, bytes, true));
    out.clear();
    fn one(bytes: const u8[:], at: i64) -> f32 { return binary::f32_of_bits(binary::u32le(bytes, at)); }
    for i in 0..bytes.len / 16 { out.push(float4 { one(bytes, 16 * i), one(bytes, 16 * i + 4), one(bytes, 16 * i + 8), one(bytes, 16 * i + 12) }); }
}
