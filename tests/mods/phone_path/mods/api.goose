// Calls the game with text, with a struct, and with a list the game fills.
struct Cell { x: i32, y: i32, z: i32 }
extern fn game_say(text: const u8[:]);
extern fn game_heat(cell: Cell, amount: i32);
extern fn game_cells(count: i32, out: Cell[>..]&);

export fn mod_tick(n: i32) -> i64 {
    var near: Cell[>..] = [];
    game_cells(n, near);
    var sum: i64 = 0;
    for c in near { game_heat(c, 1000); sum += c.x + c.y + c.z; }
    game_say(str("heated ", near.len, " cells"));
    return sum;
}
fn main() {}
