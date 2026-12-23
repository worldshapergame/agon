// mods/philipi.fireworks/world.goose
// Anything that catches fire throws sparks. A part of this mod pulses with its own power pin.
struct State { sparks: i32 = 0 }

fn on_event(s: State&, e: agon::Event) {
    match e {
        CaughtFire fire => {
            s.sparks += 1;
            agon::pour(agon::above(fire.at, 0.5), 0.1, "ember", 1400.0, agon::dir(0.0, 6.0, 0.0));
            agon::sound("fire_crackle", fire.at);
        },
        _ => {},
    }
}

fn on_part(p: agon::Part, t: agon::Tick) {
    if agon::volts(p, "power") > 6.0 && t.number % 60 == 0 { agon::heat(p.at, 0.3, 200.0); }
}
