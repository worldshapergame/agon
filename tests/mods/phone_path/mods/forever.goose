// Never returns.
export fn mod_tick(n: i32) -> i64 {
    var i: i64 = n;
    loop { i = (i + 1) % 1000; }
}
fn main() {}
