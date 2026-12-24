// What the players see of the game. It runs on every device.
fn on_ui(ui: agon::Ui&, f: agon::Frame, shared: const Shared&) {
    ui.card("Small game") {
        ui.label("Points: ", shared.points);
        if shared.running { ui.label("Seconds left: ", shared.left); }
        else if f.pointing && ui.button("Begin here") { agon::send("begin", 0.0, f.pointer); }
    }
}
