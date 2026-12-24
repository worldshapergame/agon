// mods/philipi.stone-block/world.goose
// A block of stone in front of every player, 2 metres wide. It is built once and stays in this world.
struct State { stands: bool = false }

fn on_tick(s: State&, t: agon::Tick) {
    if s.stands { return; }
    s.stands = true;
    agon::each_player() { p =>
        let front = agon::moved(p.at, agon::dir(p.looking.x * 6.0, 0.9, p.looking.z * 6.0));
        agon::build(agon::Shape.Block { size: agon::dir(2.0, 2.0, 2.0), round: 0.1 }, front, "granite");
    }
}
