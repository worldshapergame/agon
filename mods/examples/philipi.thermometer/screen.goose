// mods/philipi.thermometer/screen.goose
// Shows the temperature under your finger or mouse.
fn on_ui(ui: agon::Ui&, f: agon::Frame) {
    if !f.pointing { return; }
    let c = agon::look(f.pointer);
    ui.label(agon::round(agon::celsius(c.temperature)), " °C");
}
