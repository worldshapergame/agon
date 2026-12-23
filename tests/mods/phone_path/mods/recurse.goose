// Calls itself without end.
recursive fn deep(n: i64) -> i64 { if n < 0 { return 0; } return deep(n + 1) + 1; }
export fn mod_tick(n: i32) -> i64 { return deep(n); }
fn main() {}
