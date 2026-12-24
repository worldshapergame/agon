// Code for the world. It runs on one device, the one of the host, and everybody sees what it does.
// All functions of the game begin with agon:: and stand in mods/sdk/agon.goose, each with one line of explanation.

// What the mod remembers. It is saved with the world.
struct State { next: f64 = 2.0, showers: i32 = 0 }

// The game calls this 60 times a second.
fn on_tick(s: State&, t: agon::Tick) {
    if t.seconds < s.next { return; }                       // not yet
    s.next = t.seconds + agon::setting("pause");
    s.showers += 1;
    let what = if agon::setting("what") > 0.0 { "sand" } else { "water" };       // a choice is its number: 0, 1, …
    agon::each_player() { p =>
        let cloud = agon::above(p.at, 6.0);                 // 6 metres above this player
        agon::pour(cloud, 0.4, what);
    }
}
