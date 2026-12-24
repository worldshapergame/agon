// mods/philipi.guard/world.goose
// Protects everything within 20 m of the start: nobody can change it.
fn on_action(a: agon::Action&) -> bool {
    let near = a.at.x * a.at.x + a.at.z * a.at.z < 400.0;
    if near && a.doing != agon::Doing.Use {
        agon::tell(a.player, "This place is protected.");
        return false;                       // refuse the action
    }
    return true;
}
