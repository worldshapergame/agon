// Code for the screen. It runs on every device for itself. It can look at the world, draw and play sounds.
// To change the world it sends a message to world.goose: see the template "Small game".

// The game calls this for every picture.
fn on_ui(ui: agon::Ui&, f: agon::Frame) {
    if !f.pointing { return; }                              // no finger and no mouse on the world
    let here = agon::look(f.pointer);
    ui.card("Under the pointer") {
        ui.label("Temperature: ", agon::round(agon::celsius(here.temperature)), " °C");
        ui.label("Voltage: ", agon::round(here.voltage), " V");
        ui.label(if here.solid { "Solid" } else { "Not solid" });
    }
    if agon::setting("ring") > 0.0 { agon::ring(f.pointer, agon::dir(0.0, 1.0, 0.0), 0.3, 0xffcc00); }
}
