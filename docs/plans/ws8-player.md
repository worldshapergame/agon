# WS8 plan: the player's body (step 4)

Owner: WS8. Written before the code and brought up to date with it, 2026-12-23. Design: `docs/ARCHITECTURE.md` §3.2, §10.12, `docs/MULTIPLAYER.md` §4 to §6, `docs/UI_SPEC.md` §9; if this file
seems to say something else, they win.

## 1. What it does

`player::frame` moves the own body at once and tells the others about it with `Pose`, 30 times per second. The place of a body is decided by its own device, so
nothing here is part of the exact side: it may use normal decimals and the time of the frame. Everybody else only gets the rounded place.

| Part | File in `src/player/` |
| --- | --- |
| Moving: walk, run, sneak, jump, climb, fly, slide, step up | `walk.goose` |
| Keys, mouse and fingers become a wish | `controls.goose` |
| The frame, the picture's eye, `Pose`, names of the others | `player.goose` |

`Pose.at` is the place of the **feet**. `look` is yaw and pitch in 1/65536 turn; yaw 0 looks along -z, like the camera. `stance`: 0 stands, 1 walks, 2 runs, 3 sneaks,
4 in the air, 5 climbs, 6 flies, 7 builds (the camera of Build mode; the head is where the camera is).

## 2. The body

A row of balls from the step height up to the head. What is lower than the step height never blocks; the feet follow the ground.

- **Body:** balls of half the width, from `step_height` + radius to `height` - radius. Where the distance of the world is smaller than the radius, the ball is pushed out along the
  steepest way, and the speed into the surface is gone. So one glides along walls. Pinched between two bodies, where no way leads out, it stays where it was.
- **Feet:** a smaller ball is let down from the lowest ball of the body until it touches. That is the ground. On the ground the feet follow it up and down by at most
  the step height per step; in the air they land when they reach it.
- **Too steep** (more than `slope`): not ground, one slides down. An edge looks steep to a ball, too. So the feet also ask a quarter of a metre further in: if it is flat
  there, it is a step and not a slope.
- **Climbing** (rule `climbs`): whoever pushes against a wall goes up it with `climb_speed`. At its end the body is above the edge and the feet find the top.
- **Jump:** the speed follows from `gravity` and `jump_height`, so the height is right with any gravity. It still counts a tenth of a second after an edge.
- **Any speed, any frame rate:** a frame is cut into steps of at most half a radius of way. Between two steps the fall is worked out exactly, so 30 and 240 Hz jump
  equally high. If the next surface is farther than the way of the whole frame, one question to the world is enough.
- **Any place:** all sums are relative to a cell near the body, so 2^50 cells away it is the same walk.

All numbers are the rules `world`, `player` and `avatar`; they are read every frame, so a changed rule counts at once.

## 3. What the others get

Places are rounded to 1/256 cell, looks to 1/4,096 turn: then the short forms of the lists fit (`MULTIPLAYER.md` §4). A pose is only sent when it is another one. When world code or
the start of a world moves the player (`Person.placed`), the body jumps there.

## 4. Controls

As in `UI_SPEC.md` §9: W A S D, mouse, Space, Ctrl, Shift, V; left thumb a stick, right thumb looks, double tap jumps. When the window loses the focus, all keys are up.
`Player.playing` says whether Play mode is on (the main program sets it from `build.mode`), `Player.jumps` is the jump button of the UI, `player::fingers` tells which
fingers the UI has. Fingers fly where they look; keys go up with Space and down with Ctrl. Whoever may not fly (rule `fly`) keeps its place while the camera of Build mode moves.

## 5. Not in this step

- **Swimming:** nothing on the CPU says yet where a liquid is (request to WS3 and WS4).
- **Standing on what moves:** `world::distance` does not say which piece it is.
- **The look of the body:** needs an `.agonpiece` from the data layer. Then `world::distance` must leave out the bodies 1 to 16, else everybody stands in their own.
- `Use` and `Hold`: the tools of WS7 know parts and pieces.

## 6. Verification: `tests/player/`

`walk`: speeds, and jump height at 30 to 240 Hz with three kinds of gravity; steps, stairs, slopes, walls, ceilings, a tunnel; a fall of 400 m onto a plate of 5 cm, a flight at 60 m/s
against one; 60,000 frames at random between 200 bodies, never more than 1 cm inside of one; 2^50 cells away exactly the same walk. `play`: keys, mouse and fingers through the real session; at
most 30 poses per second at 30 to 144 Hz; 4.7 bytes for each in a minute of walking, looking and jumping; moved by world code; flying and who may; the camera in both modes.

The body asks the world for 8 to 25 distances per frame, 19 on average between many bodies. A frame of a tenth of a second at 60 m/s next to a wall may ask for 2,000.
