// mods/philipi.honey/screen.goose
struct Local { open: bool = false }

fn on_ui(ui: agon::Ui&, l: Local&, f: agon::Frame) {
    ui.toggle("Honey panel", l.open);
    if l.open {
        ui.card("Honey") {
            if ui.button("Pour a jar here") { agon::send("pour_jar", 0.0, f.pointer); }
        };
    }
}
