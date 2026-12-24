// mods/philipi.pond/world.goose
struct Fish { name: u8[..24] = "fish", speed: f32 = 1.5, material: u8[..48] = "water" }

fn on_start(all: const Fish[:]) {
    for f in all { agon::log("fish: ", f.name); }
}
