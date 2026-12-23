// Reads outside its list.
export fn mod_tick(n: i32) -> i64 {
    var a: i32[4] = [1, 2, 3, 4];
    var i = n * 20;
    return a[i];
}
fn main() {}
