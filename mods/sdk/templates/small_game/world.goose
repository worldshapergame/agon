// A small game: an iron ball appears where you point, and it has to get hot before the time is over.
// world.goose decides what happens. screen.goose shows it, and sends a message when somebody taps the button.

// Remembered by the world, and saved with it.
struct State { begun: f64 = 0.0, place: agon::Pos = agon::Pos { .. }, ball: agon::ShapeId = agon::ShapeId { .. } }
// Every screen can read this.
struct Shared { running: bool = false, left: i32 = 0, points: i32 = 0 }

// Somebody tapped the button.
fn on_message(s: State&, shared: Shared&, m: agon::Message, t: agon::Tick) {
    if m.name != "begin" || shared.running { return; }
    s.begun = t.seconds;
    s.place = agon::above(m.at, 1.0);
    s.ball = agon::build(agon::Shape.Ball { radius: 0.5 }, s.place, "iron");
    shared.running = true;
    agon::tell(agon::ALL, "Heat the iron ball!");
}

// The game calls this 60 times a second.
fn on_tick(s: State&, shared: Shared&, t: agon::Tick) {
    if !shared.running { return; }
    let played = t.seconds - s.begun;
    shared.left = agon::round((agon::setting("seconds") - played) as f32);
    if played < 1.0 { return; }                             // look() is a moment late: the ball has to be there first
    if agon::celsius(agon::look(s.place).temperature) >= agon::setting("degrees") {
        shared.points += 1;
        finish(s, shared, "Hot enough: one point!");
    } else if played >= agon::setting("seconds") {
        finish(s, shared, "Too late.");
    }
}

fn finish(s: State&, shared: Shared&, text: const u8[:]) {
    shared.running = false;
    agon::remove(s.ball);
    agon::tell(agon::ALL, text);
}
