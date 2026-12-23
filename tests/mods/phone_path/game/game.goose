// A compiled Goose game with one good and four bad mods in its own process.
extern fn mod_open(path: const u8[:]) -> i32;
extern fn mod_do(id: i32, v: i32) -> i64;
extern fn mod_why(id: i32) -> i32;

fn main() {
    let good = mod_open("quiet");
    let bad = [mod_open("bad_index"), mod_open("recurse"), mod_open("runaway"), mod_open("forever")];
    var world: i64[>..] = [];                       // the game's own growing data, while mods run
    for tick in 200 {
        for i in 1000 { world.push(tick * 1000 + i); }
        assert(mod_do(good, 3) == (tick + 1) * 3);
        for b in bad { mod_do(b, 5); }
    }
    var sum: i64 = 0;
    for v in world { sum += v; }
    assert(sum == 199999 * 200000 / 2);
    assert(mod_why(good) == 0);
    for b in bad { assert(mod_why(b) != 0); }
    print("ok goose game: 200 ticks, ", world.len, " numbers right, 4 bad mods switched off");
}
