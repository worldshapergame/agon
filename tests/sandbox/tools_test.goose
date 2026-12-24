// tests/sandbox/tools_test.goose (sandbox): every button of the matter sandbox is pressed, and what the real solver then holds is looked at: sand is erased, rubber lifted and thrown, wood lit,
// water frozen, weight taken away and given back, time stopped, the view turned. A picture of each is left in the folder of the test.
import core from "../../src/core";   import host from "../../src/host";   import gfx from "../../src/gfx";
import data from "../../src/data";   import world from "../../src/world";   import solid from "../../src/solid";   import matter from "../../src/matter";
import sandbox from "../../src/sandbox";
import finger;
import std;
extern fn c_close() = "gfx_close";

fn main() {
    finger::start();
    // Erase: a hole in the sand
    finger::press(sandbox::Act.Clear);  finger::choose("Sand");
    finger::stroke(12.0, 9.0, 18.0, 9.0, 60);  finger::frames(40);
    let sand = finger::many("sand");
    finger::press(sandbox::Act.Erase);  assert(finger::s.tool == sandbox::Act.Erase);
    finger::stroke(13.0, 9.0, 17.0, 9.0, 30);  finger::frames(3);
    let left = finger::many("sand");
    print("erase: ", sand, " grains of sand, then ", left);
    assert(left < sand * 3 / 4);
    finger::picture("tool-erase.png");  finger::clean("erase");
    // Grab: a block of rubber is lifted, carried and thrown
    finger::press(sandbox::Act.Clear);  finger::choose("Rubber");
    let x, y = finger::spot(12.0, 0.0, 9.0);  finger::tap(x, y);  finger::frames(4);
    finger::down(x, y);  for i in 0..4 { finger::move(x, y); }  finger::up(x, y);  finger::frames(40);
    let was = finger::middle("rubber");
    finger::press(sandbox::Act.Grab);
    let gx, gy = finger::spot(was[0], was[1], was[2]);
    finger::down(gx, gy);  for i in 0..5 { finger::move(gx, gy); }
    print("grab: holds the piece ", finger::s.work.piece);
    assert(finger::s.work.piece > matter::GRAINS);
    for i in 0..20 { finger::move(gx, gy - i as f32 * 8.0); }
    let high = finger::middle("rubber");
    print("grab: from ", round(was[1] * 10.0) / 10.0, " cells to ", round(high[1] * 10.0) / 10.0);
    assert(high[1] > was[1] + 2.0);
    finger::picture("tool-grab.png");
    for i in 0..6 { finger::move(gx + i as f32 * 14.0, gy - 160.0); }
    finger::up(gx + 84.0, gy - 160.0);  finger::frames(12);
    let thrown = finger::middle("rubber");
    print("thrown: from ", round(high[0] * 10.0) / 10.0, " to ", round(thrown[0] * 10.0) / 10.0);
    finger::clean("grab");
    // Heat: wood begins to burn. Cool: water freezes
    finger::press(sandbox::Act.Clear);  finger::choose("Wood");
    finger::down(x, y);  for i in 0..4 { finger::move(x, y); }  finger::up(x, y);  finger::frames(30);
    finger::press(sandbox::Act.Hot);
    finger::stroke(12.0, 9.0, 12.5, 9.0, 90);  finger::frames(20);
    let smoke = finger::many("smoke");  print("heat: wood burns, ", smoke, " particles of smoke");
    assert(smoke > 10);
    finger::picture("tool-heat.png");  finger::clean("heat");
    finger::press(sandbox::Act.Clear);  finger::choose("Water");
    finger::stroke(3.0, 12.0, 6.0, 12.0, 60);  finger::frames(40);
    finger::press(sandbox::Act.Cold);
    finger::stroke(3.0, 12.0, 6.0, 12.0, 90);
    var ice = 0;  matter::look(sandbox::stuff, finger::bits, finger::words);
    for &b in finger::bits { if b.kelvin < 272.0 { ice += 1; } }
    print("cool: ", ice, " of ", finger::bits.len, " particles of water are ice");
    assert(ice > 20);
    finger::picture("tool-cool.png");  finger::clean("cool");
    // Fire lights wood; it does not need the button for heat
    finger::press(sandbox::Act.Clear);  finger::choose("Wood");  finger::tap(x, y);  finger::frames(40);
    let wood = finger::many("wood");
    finger::choose("Fire");  finger::stroke(12.0, 9.0, 13.5, 9.0, 60);  finger::frames(60);
    let burnt = finger::many("wood");
    print("fire: ", wood, " particles of wood, then ", burnt, "");
    assert(burnt < wood);
    finger::picture("tool-fire.png");  finger::clean("fire");
    // A tap that is over before the chip has said what lies under it still does something, and one in the corner behind the rim puts nothing into a wall
    finger::press(sandbox::Act.Clear);  finger::choose("Granite");
    let cx, cy = finger::spot(10.8, 0.0, 6.6);
    finger::tap(cx, cy);  finger::frames(60);
    matter::look(sandbox::stuff, finger::bits, finger::words);
    var far = 0.0;  let m = finger::middle("granite");
    for &b in finger::bits { far = max(far, abs(b.at[0] * 16.0 - sandbox::TRAY[0] - m[0]) + abs(b.at[2] * 16.0 - sandbox::TRAY[2] - m[2])); }
    print("tap on the rim: ", finger::bits.len, " particles of granite, the farthest ", round(far * 10.0) / 10.0, " cells from their middle");      // it falls on the rim, and some may break off
    assert(finger::bits.len > 60 && finger::bits.len < 250);
    // One lump for one finger that stands still, and not a tower
    finger::press(sandbox::Act.Clear);  finger::choose("Granite");
    let hx, hy = finger::spot(17.0, 0.0, 9.0);
    finger::down(hx, hy);  for i in 0..40 { finger::move(hx, hy); }  finger::up(hx, hy);  finger::frames(5);
    print("a finger that stays where it is: ", finger::many("granite"), " particles");
    assert(finger::many("granite") < 250);
    // Paint while time stands still
    finger::press(sandbox::Act.Clear);  finger::choose("Sand");  finger::press(sandbox::Act.Pause);
    finger::stroke(14.0, 9.0, 18.0, 9.0, 60);
    let kept = finger::many("sand");  let then = finger::s.tick;  finger::frames(5);
    print("paint in a pause: ", kept, " grains of sand");
    assert(kept > 30 && finger::s.tick == then && finger::s.paused);
    finger::press(sandbox::Act.Pause);
    // On a phone that is so slow that time runs at a fifth, everything can still be painted
    finger::press(sandbox::Act.Clear);  finger::slow = true;
    finger::stroke(14.0, 9.0, 18.0, 9.0, 30);
    print("paint on a slow phone: ", finger::many("sand"), " grains of sand, time x", finger::s.rate / 60.0);
    assert(finger::many("sand") > 100 && finger::s.full <= 0.0);
    finger::slow = false;
    // Without weight, and with it again
    finger::press(sandbox::Act.Clear);  finger::press(sandbox::Act.Weight);  assert(finger::s.floats);
    finger::choose("Water");  finger::stroke(12.0, 9.0, 13.0, 9.0, 20);  finger::frames(30);
    let floats = finger::middle("water");
    finger::press(sandbox::Act.Weight);  finger::frames(40);
    let fell = finger::middle("water");
    print("float: ", round(floats[1] * 10.0) / 10.0, " cells high without weight, ", round(fell[1] * 10.0) / 10.0, " with it");
    // Pause, one tick, play
    finger::press(sandbox::Act.Pause);  finger::frames(6);  assert(finger::s.paused);
    let stands = finger::s.tick;  finger::frames(6);  assert(finger::s.tick == stands);
    finger::press(sandbox::Act.Step);  finger::frames(3);  assert(finger::s.tick == stands + 1 && finger::s.paused);
    finger::press(sandbox::Act.Pause);  finger::frames(6);  assert(!finger::s.paused && finger::s.tick > stands + 1);
    // The view: a finger beside the tray turns it, two fingers zoom it, and neither paints anything
    let before = finger::many("water");
    let yaw = finger::s.eye.yaw;  let far = finger::s.eye.far;
    finger::down(60.0, 200.0);  finger::frames(5);  for i in 0..10 { finger::move(60.0 + i as f32 * 12.0, 200.0); }  finger::up(168.0, 200.0);
    assert(abs(finger::s.eye.yaw - yaw) > 0.3);
    finger::down(250.0, 500.0, 1);  finger::down(330.0, 500.0, 2);
    for i in 0..10 { finger::move(250.0 - i as f32 * 6.0, 500.0, 1);  finger::move(330.0 + i as f32 * 6.0, 500.0, 2); }
    finger::up(196.0, 500.0, 1);  finger::up(384.0, 500.0, 2);
    print("view: turned by ", finger::s.eye.yaw - yaw, ", from ", far, " cells to ", finger::s.eye.far);
    assert(finger::s.eye.far < far * 0.7);
    finger::frames(4);
    assert(finger::many("water") <= before);
    finger::picture("view.png");
    // Everything as at the beginning
    finger::free = true;
    var r = core::Rect { .. };
    for &b in finger::s.buttons { if b.act == sandbox::Act.Reset { r = b.at; } }
    finger::down(r.x + 5.0, r.y + 5.0);
    assert(finger::s.tick == 1);               // the scene is there with the same picture
    finger::up(r.x + 5.0, r.y + 5.0);
    finger::free = false;
    finger::frames(60);
    print("reset: ", sandbox::stuff.last.particles, " particles");
    assert(sandbox::stuff.last.particles > 3000);
    finger::clean("reset");
    finger::picture("reset.png");
    c_close();
}
