// mods/philipi.geyser/screen.goose
fn on_ui(ui: agon::Ui&, shared: const Shared&) {
    if agon::setting("count") > 0.0 { ui.label("Eruptions: ", shared.count); }
}
