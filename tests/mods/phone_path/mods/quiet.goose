// A mod that behaves: its own list and total, kept between calls.
struct Ember { x: i32, heat: i32 }
var embers: Ember[>..] = [];
var total:  i64        = 0;

export fn mod_tick(n: i32) -> i64 {
    embers.push(Ember { n, 1 });
    total += n;
    return total;
}
export fn mod_zero(n: i32) -> i64 { return n; }
export fn mod_work(n: i32) -> i64 {
    var h: i64 = 1469598103;
    for i in n { h = (h * 31 + (i % 97)) % 1000000007; }
    return h;
}
fn main() {}
