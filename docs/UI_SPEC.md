# Agon — UI Spec: building with touch, gyroscope, mouse and keyboard

Binding design for WS7 (and every workstream that contributes UI). Requirement 7: building must be
the heart of the game — easy, fast, precise, intuitive, made for touch, as powerful as Blender
with as few UI elements as possible. It must feel like doing things with your hands. Use
multi-touch gestures and the gyroscope; use the gyroscope only where it is actually better. Be
thumb-friendly and one-hand friendly where possible. Sections 1 to 14 describe the phone; §15 says how
the same things work on a PC. Sizes, colours, texts, tools, slices, gestures and keys are data in
`mods/agon.base/{ui,text,tools,controls}/`, so that mods can change them (`MODDING.md` §3).

Design references: Trivox's touch-first spirit (inspired only; no Trivox code or chunked world is
used) and direct-manipulation sculpting tools. Everything below is on logical points (dp); scale
is `host::scale()`.

---

## 1. Principles

1. **The hand is the cursor.** Touch lands on the world; the world changes under it. The finger is
   never asked to drag a tiny slider for the main action.
2. **A thumb can do everything common.** Pie menu, brush stroke and undo are reachable by one
   thumb in the lower-right arc. One-hand mode moves the remaining chrome into the same arc.
3. **Almost no chrome.** While idle in Build mode at most four small elements are visible. Every
   other control appears only while the thumb is already pressing, then disappears.
4. **One gesture, one meaning** (except deliberate modifiers with a second finger while a stroke
   is captured). The gesture table in §4 is the single source of truth for WS7's recognizer.
5. **Precision on demand.** The coarse default is fast and forgiving; a loupe, snapping, haptics,
   the pad's dial and numeric readouts give Blender-grade precision without permanent UI.
6. **Non-destructive by default.** Every edit is a reversible history entry; past edits can be
   re-opened and re-parameterised. Nothing is baked away until you choose to.
7. **The screen stays readable.** UI never covers the point being edited: the cursor sits above
   the finger, panels dock to edges, pie menus open under the thumb outside the target.
8. **Gyro only where it wins.** Level/plumb and 1:1 camera aim; never for scroll, steer, shake or
   menus.

---

## 2. Screen layout

### 2.1 Landscape (primary)

```
┌──────────────────────────────────────────────────────────────────────────────┐
│ ⟳ Build · Granite ●            [ road/horizon ]              (history tick)  │  top: 0–48 dp
│                                                                              │
│                                                                              │
│                            T H E   W O R L D                                 │
│                  (full-bleed path-traced canvas, native res)                 │
│                                                                              │
│                                                                              │
│                                  (long-press halo & precision loupe appear   │
│                                   only while a finger edits)                 │
│                                                                              │
│ [≡]                                                              (  ◉  )      │  bottom arc
│ Build/Paint/Logic/Play                                       primary action   │
│ 4 × 48 dp, bottom-left                                      pad 88 dp, right  │
└──────────────────────────────────────────────────────────────────────────────┘
```

### 2.2 Portrait

```
┌───────────────────────────────┐
│ ⟳ Build · Granite ●           │  status pill, top-left
│                               │
│                               │
│      T H E   W O R L D        │
│                               │
│                               │
│                               │
│                      (  ◉  )  │  primary pad, bottom-right
│ [≡]                           │  mode pill, bottom-left
└───────────────────────────────┘
```

### 2.3 Persistent elements (idle, Build/Paint/Logic)

| Element | Place | Size | Shows | Action |
| --- | --- | --- | --- | --- |
| **Status pill** | top-left inside safe area | height 40 dp, ≤ 220 dp wide | mode glyph, active recipe swatch + name, transient value readouts (radius, blend, temperature, voltage) while adjusting | tap: quick menu (§11); hold: nothing. While others are in the world, a small badge with the number of players sits on it |
| **Primary action pad** | bottom-right inside safe area | 88 dp disc | active tool glyph (Sculpt, Remove, Smooth, Flatten, Grab, Paint, Eyedropper, Select, Wire, Place) and a thin recipe-colour ring | tap: open/close the **pie menu**; press-hold-drag: brush dial (radius vertical, blend horizontal); touch and flick outward > 24 dp: pie with the highlight under the finger (§5.2) |
| **Mode pill** | bottom-left, vertically stacked 4 targets | 4 × 48 dp | icons only: Build, Paint, Logic, Play (current one filled) | tap: switch mode (180 ms cross-fade of chrome, world stays); hold: mode wheel with names |
| **History tick** | top-right, small | 32 dp | thin progress notch of history position, red dot when redo is available | tap/drag down: opens **history ribbon** (§7) |

In **Play** mode the chrome switches to first-person controls (§9). In **Settings/Pause** the
world darkens behind a bottom-sheet card.

### 2.4 Safe areas, rotation, density

- Use `host::safe_insets()` (cutouts, rounded corners, gesture bar, and Android's keyboard while it is open: so every page stands above it). Persistent elements stay
  inside the safe area with 12 dp margin. The world draws under cutouts.
- Both orientations work. Rotation keeps the camera direction and running simulation; UI layout
  reflows. No letterboxing.
- Font sizes in dp: body 14, label 12 (small caps-style tracking), readout 16 tabular. Minimum
  touch target 48 × 48 dp, primary actions 56 dp, pad 88 dp. Nothing depends on hovering (a mouse gets
  extras, §15); pressed and disabled states are explicit.
- Left-handed mode mirrors the primary pad and mode pill horizontally for the whole app (one
  theme switch, stored in settings). One-hand mode (§8).

---

## 3. Modes

| Mode | What you do | Primary pad tools (pie slices) |
| --- | --- | --- |
| **Build** | Shape the world: add, remove, smooth, flatten, grab, select/move/copy, pick | Sculpt, Remove, Smooth, Flatten, Grab, Select, Eyedropper, **plus** Transforms in the secondary ring |
| **Paint** | Change matter parameters without changing shape: recipe, heat, charge, plasma torch | Recipe paint, Heat +, Heat −, Charge +, Charge −, Plasma torch, Freeze, Air/Smoke |
| **Logic** | Place components, draw wires, tune and test circuits | Place component, Wire, Select/Edit, Cut wire, Test toggle (sim run/pause) |
| **Play** | Walk, fly, swim, look, interact | (different controls, §9) |

Mode switch: tap the mode pill. Simulation keeps running in Build/Paint/Logic (live world); Play
is the same world from the player's eyes. Modes never hide the world; chrome swaps with a short
cross-fade. Long-press on a mode icon shows its name and a one-line hint.

---

## 4. Gesture vocabulary (the recognizer contract)

Coordinates are logical points, origin top-left. Pointer IDs come from `host::Event`. Thresholds
are defaults; they are stored in `mods/agon.base/controls/touch.json`, read into one table in
`src/ui/touch.goose`, and tested.

### 4.1 Recognition thresholds

| Name | Value | Notes |
| --- | --- | --- |
| Tap slop | 12 dp and 220 ms | release inside slop = tap |
| Long press | 450 ms | no movement beyond slop |
| Drag start | 10 dp | centroid moved beyond this |
| Two-finger start | second pointer down before 180 ms after first, or both down | begins multi-touch family |
| Pinch start | distance change > 24 dp or ratio > 0.08 | zoom |
| Twist start | angle change > 10° with centroid movement < 16 dp | roll |
| Fling | release speed > 600 dp/s | inertia on camera |
| Double tap | two taps ≤ 260 ms apart, ≤ 24 dp apart | focus view |
| Stroke capture | pointer that lands on matter/world with a world tool | owns that pointer until up/cancel |
| UI capture | pointer that lands on a widget | owns that pointer; world never sees it |

### 4.2 Camera gestures (anywhere outside widgets; also on sky while a tool is active)

| Gesture | Result |
| --- | --- |
| 1 finger drag on sky (no surface within reach) | Orbit around current focal point (yaw/pitch), inertia fling |
| 2 finger drag | Orbit around current focal point (works over any matter; never edits) |
| 2 finger pinch | Zoom / dolly toward focal point (exponential; 2 cm to 2 km per pinch range, then continues with log scaling — unbounded world) |
| 2 finger twist (centroid steady) | Roll the view ±45° (optional; on by default, toggle in Controls) |
| 3 finger drag | Pan the focal point in the view plane |
| Double tap on matter | Focus: set focal point there and dolly smoothly to a comfortable distance for the current brush |
| Double tap on sky | Reset roll and frame the horizon at eye height |
| 2 finger tap (no drag) | **Undo** |
| 3 finger tap (no drag) | **Redo** |

In Build/Paint/Logic the camera orbits around a **focal point** shown as a faint ring only while
the camera moves. In Play mode the camera is the player's eyes (§9).

### 4.3 World editing gestures (Build and Paint modes)

The **active tool** is chosen from the primary pad's pie and stays chosen. The world is captured
by the first pointer that starts on matter (raycast hit within reach of the camera, or stroke
continuation):

| Gesture | Result |
| --- | --- |
| 1 finger press-drag on matter | Apply the active tool along the stroke (§5). Press shows the brush preview immediately; drag lays a smooth stroke; release commits one history entry. |
| 1 finger tap on matter (no drag) | Single dab of the active tool (one stamp). |
| 1 finger drag on sky | Orbit camera (not a stroke). |
| 2nd finger tap while a stroke is captured | Toggle boolean of the stroke: Add ↔ Remove (Smooth/Flatten unaffected); subtle haptic and status readout. |
| 2nd finger horizontal slide while a stroke is captured | Live brush radius: right grows, left shrinks; preview ring updates; on release the new radius stays for the next stroke. |
| Touch on the primary pad during the same frame a stroke is captured | Never: the pad uses its own pointer ID and is captured as UI. |

### 4.4 Selection and transform gestures (Select tool, Build mode)

| Gesture | Result |
| --- | --- |
| Tap on matter | Select the connected component of the touched recipe (highlight outline + soft tint). Seen from close it is a stone, from far away a whole mountain: the reach of a tap follows the zoom. A tap on a piece selects the piece. |
| Tap on empty | Clear selection. |
| Long press on matter (450 ms) | Grow selection to all connected matter of the same recipe (one more long-press expands to all within brush radius). |
| 1 finger drag starting on empty | Lasso: free-form loop selects matter cells inside (projected). |
| 1 finger drag on a selection | Move it in the view plane; depth follows the touched surface; a preview shows it at the new place (no commit). The first move turns the selection into a **piece** (`ARCHITECTURE.md` §3.2), which keeps every detail and can be moved again at any time. |
| 2 finger twist on selection | Rotate selection about the view axis (snap to 15° with haptic when close, hold 300 ms for free). |
| 2 finger pinch on selection | Scale selection about its center. |
| Small up/down arrow on the selection ring (drag) | Lift / lower the selection along the view normal (10 cm per 100 dp; fine 1 cm with loupe). |
| Check pill near the pad / tap outside | Commit transform (one history entry). Back gesture or X pill cancels. |
| Pad while something is selected | The pie shows what can be done with it: **Duplicate**, **Delete**, **Pin / Let loose**, **Save as piece**, Mirror, Inspect. Two and three fingers keep their one meaning (undo, redo). |
| Pin / Let loose | *Pinned*: stays where it is, also in the air. *Loose*: falls, rolls, floats, can be carried, and breaks when too much is asked of it. New pieces start pinned. |

### 4.5 Global gestures

| Gesture | Result |
| --- | --- |
| Android Back | Cancel current gesture/tool sub-state → close panel → deselect → previous mode (Play → Build; Build at root → quick menu; from menu → background the app, activity kept). |
| 2 finger tap | Undo your own last action (except while a stroke is captured, where it is the boolean modifier). |
| 3 finger tap | Redo (same exception). |
| 2 finger hold on matter, 450 ms without movement | Only with others in the world: **ping**, a ring at this spot that everyone sees for 4 seconds. |
| Drag down on history tick | History ribbon (§7). |

### 4.6 Priority and disambiguation

1. Widget under pointer? UI captures that pointer. The world never gets it.
2. Pointer already captured by an active world stroke? Modifiers in §4.3 apply.
3. New pointer set of 2 or 3: wait 10 dp of movement or 120 ms; classify drag vs tap; tap
   counts when the fingers lift inside slop.
4. One pointer on sky: wait 10 dp; orbit rather than a dab (a dab on sky does nothing).
5. Never let a stroke start when a 2-finger camera gesture is already active; never let a camera
   gesture start from the pointer that began a stroke (the first pointer stays captured until up).
6. Palm: reject touches with contact size/pressure flagged as palm by SDL if available, and
   ignore pointers that land in the bottom 8 dp gesture area/notch insets.

---

## 5. Tools and the primary pad

### 5.1 Brush cursor and feedback

- **The brush keeps its size on the screen.** Zooming decides how big it is in the world: a fingertip on a
  pebble, the same fingertip on a mountain. So one gesture covers every size, and there is no largest or
  smallest brush.
- **Preview ring** projected onto the SDF surface at the hit point (radius = brush radius, colour
  by tool: green add, red remove, blue smooth, amber flatten, purple paint). Ring is depth-tested
  and drawn in the match of the world's SDF normal (it hugs the surface; it is not a 2D circle).
- **Finger offset**: the cursor is drawn at the hit point; a slim stem connects it to a small
  handle ring placed 48 dp above the touch point so the finger never hides the edit.
- **Precision loupe**: when the screen-space radius of the brush is < 14 dp, a 112 dp round
  magnifier appears at the top-right of the touch point showing a 2× inset of the SDF surface
  and ring. It fades in during the stroke and never takes input.
- **Haptics**: tick per grid snap (light), boolean toggle (medium), confirm (medium), cancel
  (light double), long-press grow (light). All optional in Controls.
- **Status readouts**: while the pad is dragged or modified: `R 0.42 m · Blend 0.12 m`, from `0.3 mm` to
  `4 km`.
- **What is about to give way shows it.** A beam bends, fine cracks appear, it creaks, the phone ticks
  lightly. There is no meter and no warning sign; the matter itself tells (`ARCHITECTURE.md` §4.8).

### 5.2 Primary pad and pie menu

- **Pad gestures (final rules):**
  - Tap (< 12 dp, < 220 ms): toggle the pie open/closed; choosing a slice closes it.
  - Press and hold, then drag: brush dial — vertical = radius (up bigger), horizontal = blend
    (right softer). Release commits; the pie does not open.
  - Touch and flick outward > 24 dp within 240 ms: pie opens at once with the highlight
    following the finger; release selects the slice under the thumb (fast one-gesture tool
    change).
- **Pie layout**: 8 slices in a ring of radius 112–168 dp around the pad (opens under the thumb,
  offset toward the screen center-left so the world being edited stays visible). Each slice:
  48 dp icon + 2-word label, active slice highlighted. First slice is always the last-used tool.
- **Secondary ring**: while the pie is open, tap the center dot to flip to the secondary page
  (transform tools, wire cut, simulation step). A small page dot shows which page is active; a
  flick inward closes.
- **One-gesture change while sculpting?** A two-finger twist while a stroke is captured? No —
  keep it simple: radius via second-finger slide; boolean via second-finger tap; everything else
  via pie.

### 5.3 Tool catalogue

| Tool | Mode | Stroke effect | Parameters (pad/dial + inspector) |
| --- | --- | --- | --- |
| **Sculpt** | Build | Adds matter of the active recipe along the surface in the brush radius (SDF union, smooth blend). | radius, blend, strength/flow, recipe |
| **Remove** | Build | Subtracts matter (SDF subtraction), any recipe. | radius, blend, strength |
| **Smooth** | Build | Smooth-unions nearby SDF surfaces (morphological closing) or, with second-finger modifier held, sharpens (erosion). | radius, blend, strength |
| **Flatten** | Build | Planes matter toward the tangent plane of the first touch point. | radius, blend, strength |
| **Grab** | Build | Pulls a soft sphere of matter along the finger drag (large radius deformation of the edit/terrain field). | radius, falloff |
| **Select** | Build | Selection and transforms (§4.4). | lasso/shape, snap |
| **Eyedropper** | Build (secondary) | Tap picks the recipe under the finger into the active slot; long press opens the Inspector on that matter. | — |
| **Sculpt modifiers (persistent, one tap on the tool's small badge)** | Build | Sharp / Smooth union; Snap to grid (off / 1 cm / 5 cm / 25 cm). | tap badge cycles; shown as tiny glyph on the ring |
| **Recipe paint** | Paint | Replaces the recipe of touched matter cells with the active recipe (keeps shape unless recipe's flow changes it). | radius, flow, recipe |
| **Heat + / Heat −** | Paint | Adds/removes thermal energy in kelvin per second inside the brush; heats resting bricks (wakes them) or active particles. | radius, ΔT/s |
| **Charge + / −** | Paint | Adds/removes electric charge / sets potential in the brush. | radius, volts |
| **Plasma torch** | Paint | Very hot narrow brush (8000–30 000 K) that ionizes gas into plasma. | radius, temperature |
| **Freeze** | Paint (secondary) | Cools toward cryogenic temperature (phase change to solid). | radius, K/s |
| **Air / Smoke** | Paint (secondary) | Injects a gas recipe burst (wind push, smoke, steam) — air is matter. | radius, density, velocity |
| **Place component** | Logic | Places the active component on the surface, oriented by the SDF normal. | component kind, parameters |
| **Wire** | Logic | Drag from a pin to a pin through air/surface: lays wire matter with auto-routing along the surface and connects both pins; drag on a surface without pins lays a live wire. | wire recipe (copper/insulated), gauge |
| **Cut wire** | Logic (secondary) | Drag across wires: cuts matter and removes the connection. | radius |
| **Test toggle** | Logic (secondary) | Pauses and resumes matter and circuits for everyone in the world; a tap on the small step sign beside it runs one tick. Building goes on while paused. | — |

Tools are data (`tools/`, `ui/pie_…`), so mods add slices without code. The base game keeps to 8 slices per
page and two pages; further pages appear only if mods bring that many tools.

---

## 6. Matter Inspector (all parameters editable, any time)

Reached by: long-press with Eyedropper; hold-press on a component (Logic); history chip long-press;
or the "Inspect" row in the status quick menu. Appears as a bottom sheet (landscape: right-side
sheet 360 dp wide) with the world still live and interactive behind it.

```
┌───────────────────────────────────────────────┐
│  GRANITE  (recipe #12)                   ✕    │
│  ●●●●●●●●  swatch         used by 1 204 cells │
│                                               │
│  MECHANICS                                    │
│  Shear modulus G          ▮▮▮▮▮▮▮▮▮▮░░  34 GPa │
│  Yield stress σy          ▮▮▮▮▮▮░░░░░░  130 MPa│
│  Viscosity η              ▮░░░░░░░░░░░  1e21   │
│  … (grouped, scrollable, a row for every      │
│     field of the material, with its unit)     │
│                                               │
│  THERMAL     ▸ (group)                        │
│  ELECTRICAL  ▸                                │
│  OPTICAL     ▸                                │
│  [ Reset to preset ]        [ Save as new… ]  │
└───────────────────────────────────────────────┘
```

- **Slider behaviour**: drag anywhere on the row (48 dp tall); value shown with units; fine step
  buttons − / + on the right of the row for 1% adjustments (tap) or 0.1% (long-press); long-press
  on the fill resets to the recipe's default; double-tap on the value opens a compact numeric
  keypad (only place a keyboard is allowed). Logarithmic scale for parameters spanning decades
  (viscosity, conductivity, σe, absorption) — toggle by tapping the unit.
- **Rows come from the data**: the card is built from the material struct and its `describe` function
  (`ARCHITECTURE.md` §13), so new fields appear by themselves. The same card shows tools, parts, rules and
  sky. If a mod set a value, a small tag names the mod.
- **Live editing**: every change is submitted as a command immediately; the world updates in the same
  frame (all cells/particles using the recipe). As a guest in someone else's world it updates after the
  network round trip, about a tenth of a second. This is requirement 1 visible in the UI.
- **Edits are history entries**: changing a recipe creates a history chip "Granite · G 34→20 GPa"
  that can be undone or re-edited.
- **Save as new**: clones the recipe into the library with a name (short text input) and selects
  it as the active recipe; it is saved with the world. **Save as mod** also writes it as a mod, so that it
  can be used in every world and shared.
- Groups collapsed by default except Mechanics and Thermal; group headers show the most-changed
  value. Swatch is the recipe's `color`, not photometric.

---

## 7. History ribbon (non-destructive edits)

Pulled down from the history tick (top-right). A horizontal strip of chips over the world:

```
   history tick ╲
   ┌───────────────────────────────────────────────────────────────────────┐
   │  ●1 Sculpt granite   ●2 Smooth   ●3 Heat +400 K   ●4 Wire   ●5 Recipe…│
   │  ▮▮▮▮▮▮▮▮▮▮▮▮▮▮▮▮▮▮▮▮▮▮▮▮●▮▮▮▮▮▮▮▮▮▮▮  (drag to scrub)             │
   └───────────────────────────────────────────────────────────────────────┘
```

- Each chip is one history entry: icon + tool + short description (recipe name, radius, heat
  amount). Chips before the current position are solid, later ones dimmed (redo available).
- **Tap** a chip: world jumps to the state after that entry (fast: dirty pages rebaked from the
  edit list). Scrub by dragging the bar.
- **Long-press** a chip: opens the Inspector for that entry's parameters (e.g. stroke radius,
  blend, recipe, heat amount) — editing it re-evaluates the world non-destructively; entries
  after it are replayed on the new parameters. The same card offers **Save as mod** for one or several
  chips (`MODDING.md` §1).
- **With others in the world** the ribbon shows your own entries, and going back undoes only yours. If
  someone changed the same place since, a short question says so (`MULTIPLAYER.md` §13).
- New edit while scrubbed back: the future branch is dropped (one undo can restore it? No — it
  is discarded like most editors; a 1.5 s "Branch dropped · Undo" toast allows immediate undo of
  the drop).
- Chip count limit in memory 512; older collapsed into a thumbnail group; the entries are part of the
  world file.

---

## 8. One-hand, thumb reach, left hand

- **Reach arcs**: the primary pad, mode pill and all choices in the pie sit within the bottom
  third of the screen for a right thumb (mirrored for left-handed mode). Panels slide from the
  bottom, never from the top, when opened by a thumb.
- **One-hand mode** (toggle in Controls, off by default): mode pill and primary pad move together
  into the bottom-right arc; the history tick moves to the bottom edge; a transparent **view
  strip** (a 56 dp tall region above the pad) orbits on drag and zooms on vertical two-step drag
  (drag up = in, down = out) for users who cannot comfortably pinch. This strip only exists in
  one-hand mode so normal gestures stay unambiguous.
- **Thumb-friendly dial**: the pad dial uses vertical drag for radius with a 2 dp haptic detent
  every 10% of the range so the value can be set without looking.
- **Hand preference** swaps the whole layout; camera orbit direction can be inverted (Controls).

---

## 9. Play mode controls

- **Left thumb landing anywhere on the left 45%**: a translucent virtual stick appears at the
  touch point; drag to move (walk), push to the rim and release to sprint toggle; drag down
  beyond 32 dp past the rim = sneak.
- **Right thumb drag**: look around (1:1, no inertia). A short tap on the right half interacts with logic
  buttons/doors/tools under the crosshair; double tap = jump. Press and hold on a loose piece carries it; it
  follows the look and is let go with the finger. Heavy things follow slowly or not at all.
- **Jump button** (bottom-right, 64 dp) while walking; **hold** = rise (fly/swim up) when flying
  or swimming; **drag down** on it = fly/walk toggle.
- **Mode pill** stays bottom-left; tap Build to return to orbit building at the player's current
  spot.
- **Back** from Play returns to Build at the player's position.
- No motion-controller or gyro input in Play; the world is the game.

---

## 10. Gyroscope: only where it is actually better

The gyro is optional (Controls → "Gyro assist", default on for Level, off for Aim). The sensor is
enabled only while the app is focused and in Build/Paint/Logic; disabled in Play and Settings to
save battery. Implemented in `src/build/gyro.goose` from `host::Event.Gyro`
(rate + gravity), fused with a complementary filter; no drift-sensitive absolute yaw.

1. **Plumb / Level (always useful).** When the phone is held within 12° of level or within 12° of
   upright, a faint horizon/plumb line and a small bubble level fade in near the status pill, and
   brush strokes/flatten planes softly snap to horizontal/vertical when within 3° (haptic tick
   when snap engages). This gives exact architectural alignment with hardware that touch alone
   cannot sense. It never moves the camera.
2. **Aim assist (1:1 window, off by default).** When enabled with the toggle in the Controls
   sheet or the Build pie's secondary page, small motions of the phone rotate the camera by the
   true angular rate about the view axes (scaled 1:1, low-passed 30 Hz, deadzone 0.3°/s). The
   thumb stays free to sculpt while the wrist aims; touch orbit remains additive. A double-tap on
   the status pill re-levels (sets the current phone pose as neutral). A small "GYRO" glyph lights
   in the status pill while active.
3. **Never used for**: scrolling panels, sliders, menus, camera roll, walking, steering, shake
   gestures, or pose-dependent UI. If a feature feels merely "cool" with tilt, it is cut.

---

## 11. Modes and panels: quick menu, settings, onboarding

- **Start screen**: the last world already runs behind it. Continue (largest), New world, Worlds, Join,
  Mods. A tap beside the buttons continues.
- **Status pill tap → quick menu** (bottom sheet): two large rows **Play together** and **Mods**, then
  Worlds, Settings, Save now, Reset view, About.
  Settings sheet tabs: Graphics (picture size, rays, frame rate, FPS overlay: values of the kind `light`),
  Controls (left-handed, one-hand mode, invert orbit, haptics, gyro assist, thresholds reset, keys on
  a PC), Audio (master, effects), Together (your name and colour, ask before someone joins, may others
  continue without me), About (version, device, licenses, **Check this phone**).
- **Play together** and **Join**: content and wording in `MULTIPLAYER.md` §14. **Mods**, **Packs**,
  **Make**: content in `MODDING.md` §16 to §18. All pages use the same sheet: search or title on top, rows
  of at least 56 dp, main button at the bottom under the thumb, the world stays visible behind it.
- **Panels of mods** open from the quick menu or as small cards at the left edge under the status pill, at
  most three at a time. They use the theme, can be folded and hidden, and never cover the point being
  edited.
- **Worlds**: card list with thumbnail (last screenshot or generated horizon thumbnail), name,
  edit count, last played; New World (seed field with "random" dice + style presets from `terrain/`), delete
  needs confirm (undo not possible for delete; keep a 7-day trash).
- **Onboarding** (first launch only, skippable): three ghost-hand animations over a small
  practice dune — 1) press-drag to sculpt a mound, 2) two-finger drag/pinch to orbit/zoom, 3)
  tap the pad and pick Remove from the pie. "Do it once" gates advance. A "?" in the quick menu
  replays the hints. Never blocks the main game after first launch.

---

## 12. Why this is as powerful as Blender, with almost no UI

| Blender power | Agon touch equivalent |
| --- | --- |
| Viewport orbit/pan/zoom | 1-finger sky orbit, 2-finger orbit, pinch zoom, 3-finger pan, double-tap focus |
| Sculpt mode brushes + radius/strength | Sculpt/Remove/Smooth/Flatten/Grab, pad dial radius/blend, second-finger live radius, zoom |
| Proportional editing / falloffs | Smooth SDF blend radius, grab falloff, smooth/ordinary boolean toggle |
| Modifier stack, non-destructive editing | Every stroke/edit is a history entry; history ribbon scrub + long-press re-parameterise replays the stack |
| Exact numeric control | Inspector sliders with fine step, numeric keypad on double-tap, readouts, snapping, loupe |
| Object/edit/vertex modes | Build / Paint / Logic / Play modes; Select tool gives component selection, lasso, connected-growth |
| Transform gizmo (move/rotate/scale) | Direct selection gestures: drag move, twist rotate, pinch scale, lift arrow; snap + haptic |
| Materials / shader node power | One parameter set per recipe, every field live-editable with sliders; save-as-new library |
| Snapping | Snap-to-grid + plumb/level gyro snap + 15° rotation snap, with haptic ticks |
| Undo history | 2-finger tap / 3-finger tap + full visual history ribbon with branching rule |
| Workspaces | Four modes on one pill; the world stays live in all of them |
| Logic editor / geometry nodes | Logic mode: components placed on matter, wires drawn by finger, formulas solved live; every component parameter editable in the Inspector |
| Add-ons / assets | Mods and modpacks, made in the game and shared as one file; saved pieces; world files `.agon`; building together |

The counts: while idle, **4 visible chrome elements**; while sculpting, **0 extra panels** (ring,
loupe and readout only while touching); the full power lives in gestures, the pie, the history
ribbon and the Inspector.

---

## 13. Implementation contract for WS7

- `src/ui/touch.goose`: pointer tracking, thresholds table (§4.1), gesture FSM emitting named
  gestures; no dependency on gfx. Headless tests enumerate the table in §4.
- `src/build/build.goose`: consumes gestures; tools read the world and submit commands to the session, with
  a preview until the command has taken effect; returns the page the player asked for. The command for every
  tool and gesture is listed in `ARCHITECTURE.md` §12.1.
- `src/ui/ui.goose`: immediate-mode widgets (status pill, pad + pie, mode pill, inspector rows, history
  ribbon, sheets, lists, search, chips, toasts, onboarding), ids and capture; fills its draw list in logical
  points, converted to native pixels at the end. `ui::draw` draws it in the screen pass. WS1, WS2 and WS8
  build their pages with these widgets.
- `shaders/ui/ui.vert/frag`: rounded SDF quads, text atlas glyphs, clipping; native resolution; one draw
  call over the finished picture, in the same render pass.
- Budgets: input handling ≤ 0.15 ms per frame (events), UI layout + draw list ≤ 0.5 ms CPU,
  UI on the GPU ≤ 0.2 ms, 60 FPS with the world running. No allocation per frame (Goose scope
  arrays); the pie, ribbon and inspector data come from fixed-capacity tables sized at startup.
- Every gesture and tool ships with headless FSM tests and an on-device screenshot sequence in
  `images/` (named for what it checks). If a gesture conflicts with the rules above, this spec is
  the tie-breaker; propose changes in `docs/plans/ws7-*.md` and update this file in the same turn.

---

## 14. Accessibility and edge cases

- Minimum 48 dp targets, 12 dp gaps; Icon + label in the pie (never icon-only for destructive or
  rare actions); pressed state has a haptic and a visible 10% scale + brightness change.
- Colour never carries meaning alone: tool shapes differ, state also uses icons/labels. Optional
  high-contrast outline theme in Controls.
- Touch cancelled (system gesture, call, palm): treat as cancel of current stroke/transform;
  if a stroke was partially applied and cancelled, roll it back to the pre-stroke history entry.
- Focus loss (Android pause): finish or cancel the current gesture safely, save, stop sensors.
- Long operations (jump in history over a huge edit) show a determinate spinner in the status
  pill and keep input responsive; the world shows the old state until the new page set is ready.
- Stylus: pointer `tool == stylus` uses pressure for stroke strength/radius (linear 0.5–1.5×) and
  hover (if reported) shows the preview ring without touching; eraser tip acts as Remove.
- Very small and very large: brush, selection, handles, snapping grid and camera speed all follow the zoom,
  from millimetres to many kilometres. Nothing is clamped. A stroke on a mountain costs as much as one on a
  stone.
- Some phones use three fingers for screenshots. If the system takes three-finger touches away, Agon
  says so once and puts Redo and Pan on the second page of the pie.

---

## 15. PC: mouse, keyboard, gamepad

The same screen, modes, tools and pages as on the phone. Nothing exists only on one of them. A mouse adds
hovering: the preview ring follows the pointer before you press, and resting on a button for half a
second shows its name and key.

**Build, Paint, Logic**

| Action | Mouse and keys | On the phone |
| --- | --- | --- |
| Use the tool | left drag, left click | 1 finger drag, tap |
| Turn the opposite way for this stroke (Add ↔ Remove, Heat ↔ Cool) | hold Ctrl; X swaps for good | 2nd finger tap |
| Smooth for this stroke | hold Shift | Smooth tool |
| Radius / blend | Shift + wheel / Ctrl + wheel, or `[` `]` | pad dial, 2nd finger slide |
| Orbit / pan / zoom | right drag / middle drag / wheel toward the pointer | 1 or 2 fingers / 3 fingers / pinch |
| Fly through the world | hold right button + W A S D, Q down, E up, Shift faster | — |
| Pie menu | hold Space, move, release; or tap Space and click | pad |
| Slices directly | 1 to 8 | pie |
| Mode | Tab for the wheel, F1 to F4 directly | mode pill |
| Pick a material / Inspector | Alt + click / I | Eyedropper / long press |
| Focus / level the view | F / Home | double tap |
| Snap on and off | G | badge |
| Selection: move, rotate, scale, lift | drag; ring, corner and arrow handles appear around it; Alt + wheel rotates by 15° | drag, twist, pinch, arrow |
| Duplicate / delete / pin or let loose / accept / cancel | Ctrl + D / Delete / L / Enter / Esc | pie on the pad (three times) / check / Back |
| Undo / redo / history ribbon | Ctrl + Z / Ctrl + Y / H | 2 / 3 finger tap / history tick |
| Ping | middle click | 2 finger hold |

**Play**: W A S D and mouse look, Space jump or rise, Ctrl sneak or sink, Shift run, V walk or fly, E use,
left click uses what is in the crosshair, Esc frees the pointer.

**Everywhere**: M mods, P play together, Ctrl + S save, Esc back or quick menu, F11 full screen, F12
screenshot. Text fields take all keys while they are active.

- **Window**: any size from 960 × 540, also very wide; UI scale 75 to 200 %. Pages open as a sheet 420 dp wide
  at the right edge. The primary pad shrinks to 64 dp and shows the key of the active tool.
- **Files**: drop a mod, pack, world or piece onto the window to open it.
- **Gamepad** (M6, also for handheld PCs): left stick moves, right stick looks, right trigger uses the tool,
  left trigger turns it around, shoulder buttons change the radius, X holds the pie, Y Inspector, A choose,
  B back, directional pad undo, redo and modes.
- Every key and button is an item in `mods/agon.base/controls/`, can be changed in Settings → Controls, and
  mods can add their own. Two actions on one key are shown as a conflict.
