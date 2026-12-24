// mods/philipi.honey/world.goose
fn on_message(m: agon::Message) {
    if m.name == "pour_jar" { agon::pour(agon::above(m.at, 1.0), 0.15, "honey"); }
}
