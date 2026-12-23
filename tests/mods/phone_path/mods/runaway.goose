// Takes memory without end.
export fn mod_tick(n: i32) -> i64 {
    var a: i64[>..] = [];
    loop { a.push(n); }
}
fn main() {}
