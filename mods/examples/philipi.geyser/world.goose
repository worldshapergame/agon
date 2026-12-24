// mods/philipi.geyser/world.goose
struct State { next: f64 = 5.0, eruptions: i32 = 0 }   // the mod's memory: saved with the world
struct Shared { count: i32 = 0 }                       // every screen can read this

let VENT = agon::Pos { x: 12.0, y: 0.5, z: -8.0 };

fn on_tick(s: State&, shared: Shared&, t: agon::Tick) {
    if t.seconds < s.next { return; }
    s.next = t.seconds + agon::setting("pause");
    s.eruptions += 1;
    shared.count = s.eruptions;
    agon::pour(VENT, 0.6, "water", 368.0, agon::dir(0.0, 14.0, 0.0));
    agon::each_player() { p => agon::tell(p.id, "The geyser erupts!"); }
}
