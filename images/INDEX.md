# Screenshots

Every screenshot taken while working is stored here. `tools/screenshot.py` takes it and names it:

`<minutes left until 2036-01-01 UTC, 7 digits>-<YYYYMMDD>-<HHMM>-<what-it-checks>.png`

The first number gets smaller with every minute, so a normal sort by name shows the **newest first** in
every file browser. The date and time after it are for people. The last part says in a few words what the
picture checks. Example: `4745520-20261223-1200-water-against-slope.png`.

Each picture carries a sentence about what it shows. The list below is made of these sentences by the tool
(`--index`, and again with every landing), so nobody edits it by hand and two chats can add pictures at the same
time without a conflict.

Rules:

- Take screenshots yourself (phone over `adb`, emulator, or without a window through `tools/screenshot.py`)
  and look at them before saying that a visual change is correct. Compare them with `docs/UI_SPEC.md` and
  the feature plan.
- One screenshot per claim. If a screenshot shows an error, keep it and fix the cause; never present a
  broken screen as done.
- Never rename or delete a screenshot. PNG only.

## Pictures, newest first

- [`4744490-20261224-0509-render-fault-first-picture-white-on-phone.png`](4744490-20261224-0509-render-fault-first-picture-white-on-phone.png): WS6: FAULT, repaired since: the very first picture of the land on the virtual phone was 11 times too bright, because the eye began with a wrong value.
- [`4744490-20261224-0509-render-game-world-on-phone-ground-in-shade.png`](4744490-20261224-0509-render-game-world-on-phone-ground-in-shade.png): WS6: another new world on the virtual phone, 28 s after Start. STILL WRONG: with most of the ground in shade the eye takes the blue light of the sky as white, so the sky looks teal and the stones yellow. Hills by WS2's data layer, not in the base yet.
- [`4744493-20261224-0506-render-start-page-on-virtual-phone.png`](4744493-20261224-0506-render-start-page-on-virtual-phone.png): WS6: the start page on the virtual phone (Android 16), 17 s after the app was started, with stored shaders: the last world behind the buttons. The hills need WS2's data layer, which is not in the base yet.
- [`4744496-20261224-0503-render-game-world-on-virtual-phone.png`](4744496-20261224-0503-render-game-world-on-virtual-phone.png): WS6: the world inside the game on the virtual phone (Android 16, 1080 x 2400), 20 s after tapping Start, second start of the phone's driver with stored shaders. The hills need WS2's data layer, which is not in the base yet.
- [`4744501-20261224-0458-render-start-page-pc.png`](4744501-20261224-0458-render-start-page-pc.png): WS6: the start page of the PC program, 20 s after it appeared: the world of the player behind the buttons. In the first 6 to 10 s it is black. The hills need WS2's data layer, which is not in the base yet.
- [`4744505-20261224-0454-render-game-second-world-pc.png`](4744505-20261224-0454-render-game-second-world-pc.png): WS6: another new world in the real game on the PC program, 800 x 450: the land was there 9 s after Start, with stored shaders. Drawn by the processor, without a graphics chip.
- [`4744552-20261224-0407-render-players-bodies-with-shadows.png`](4744552-20261224-0407-render-players-bodies-with-shadows.png): WS6: tests/render/people_test: two players stand in the hills (above), and the same picture without them (below). Simple figures until bodies are pieces of the world; their shadows are the renderer's own.
- [`4744556-20261224-0403-render-game-first-world-pc.png`](4744556-20261224-0403-render-game-first-world-pc.png): WS6: the first picture of the real game with the world drawn: a new world on the PC program, 640 x 360, land from terrain/hills.json, sky and sun from the renderer. Drawn by the processor, without a graphics chip.
- [`4744628-20261224-0251-light-landscape-low-sun-strip-missing.png`](4744628-20261224-0251-light-landscape-low-sun-strip-missing.png): Sun 8 degrees high: the exact picture above, ours in the middle, below where ours is too dark (blue): the strip of sunlight is lost when the world gets coarse
- [`4744643-20261224-0236-together-mods-list.png`](4744643-20261224-0236-together-mods-list.png): Two real games with WS2's mods in a trial copy: Ben waits for the host's yes, Ben is in the world, and the question about the mods of Ana's world. The land behind is a flat grey plane, a known fault
- [`4744645-20261224-0234-light-one-scene-two-worlds-repaired.png`](4744645-20261224-0234-light-one-scene-two-worlds-repaired.png): The same bodies: above the renderer's own test world, below WS3's world, after the repairs: light through water, glass and from gold lies right
- [`4744654-20261224-0225-light-landscape-beside-exact-new-door.png`](4744654-20261224-0225-light-landscape-beside-exact-new-door.png): WS3's landscape from 60 m through the renderer's new door: the exact picture above, ours below
- [`4744654-20261224-0225-light-one-scene-two-worlds.png`](4744654-20261224-0225-light-one-scene-two-worlds.png): The same bodies: above as the renderer's own test world has them, below as WS3's world has them
- [`4744659-20261224-0220-together-clearer-words.png`](4744659-20261224-0220-together-clearer-words.png): The pages of Play together with the new words, from two real games: a world nearby, the host alone, the host with Ben, the page of Ben, and Ben after he was blocked
- [`4744659-20261224-0220-together-names-over-heads.png`](4744659-20261224-0220-together-names-over-heads.png): Two real games in a trial copy of everybody's newest branches: Ana alone, Ben joins, Ben has tapped Go to ana, Ana has tapped Go to ben. The names hang over the heads. No hills and no bodies to see: the renderer still draws its own stand-in world, not the real land the players stand on
- [`4744747-20261224-0052-light-landscape-evening-sun.png`](4744747-20261224-0052-light-landscape-evening-sun.png): WS3's landscape, sun 8 degrees high: exact; Agon's with the far world too coarse, the sunlit strip is nearly gone; Agon's with rays to the sun twice as fine
- [`4744751-20261224-0048-together-wide.png`](4744751-20261224-0048-together-wide.png): Two real games side by side in wide windows, joined copy of all branches: ben finds dunes of ana; ana's page with both names; ben's page with both names; dunes as played before, after ben was blocked. The water behind the pages is only decoration
- [`4744772-20261224-0027-light-landscape-repaired.png`](4744772-20261224-0027-light-landscape-repaired.png): WS3's landscape from 60 m: exact, Agon's after the repair (0.995 of the light), and the difference: red is too bright, blue too dark, full at a quarter
- [`4744790-20261224-0009-together-tools.png`](4744790-20261224-0009-together-tools.png): Two real games, joined copy of all branches: ben keeps a copy of the world dunes; the page of a person with Block; whoever is blocked is told so; the host's page with the blocked device. The water behind is only decoration
- [`4744796-20261224-0003-light-landscape-beside-exact.png`](4744796-20261224-0003-light-landscape-beside-exact.png): WS3's landscape from 60 m: the exact picture above, Agon's below. Agon's light is 0.989 of it; the slope on the right and deep hollows are too dark
- [`4744804-20261223-2355-together-names.png`](4744804-20261223-2355-together-names.png): Two real games side by side, joined copy of all branches of 23:33 UTC with ws8-for-ws1.patch: ben finds the world dunes of ana, ana is asked, both see each other's names. The water behind the pages is only decoration, each device has its own
- [`4744845-20261223-2314-light-water-moving-beside-truth.png`](4744845-20261223-2314-light-water-moving-beside-truth.png): Moving water after 1.6 s: the exact picture above, Agon's below. Mirrored wall with clean edges, floor in the shade in its true colours
- [`4744891-20261223-2228-together-door.png`](4744891-20261223-2228-together-door.png): The host is asked at the top of its screen whether somebody may come in; both screens show the same number; in a trial copy of the game (docs/status/ws8-for-ws1.patch), two windows on one computer, drawn with WS1's stand-in for ui
- [`4744891-20261223-2228-together-guest-wide.png`](4744891-20261223-2228-together-guest-wide.png): The same world as the guest sees it, in a wide window: who is here, and Leave; in a trial copy of the game (docs/status/ws8-for-ws1.patch), two windows on one computer, drawn with WS1's stand-in for ui
- [`4744891-20261223-2228-together-host.png`](4744891-20261223-2228-together-host.png): Playing together, as the host sees it: address, switches, everybody with role and delay; in a trial copy of the game (docs/status/ws8-for-ws1.patch), two windows on one computer, drawn with WS1's stand-in for ui
- [`4744891-20261223-2228-together-join-nearby.png`](4744891-20261223-2228-together-join-nearby.png): Join: the world of the other window stands under Nearby with its name, its host and how many play; in a trial copy of the game (docs/status/ws8-for-ws1.patch), two windows on one computer, drawn with WS1's stand-in for ui
- [`4744939-20261223-2140-android11-landed-apk-0013-check-done.png`](4744939-20261223-2140-android11-landed-apk-0013-check-done.png): Android 11, exactly the landed APK 0.0.13 (sha256 0eeafa9e…), Check this phone after its minute: same world, same matter. Its times say nothing about a real phone: software graphics on a slow computer.
- [`4744939-20261223-2140-android16-0013-list-of-worlds.png`](4744939-20261223-2140-android16-0013-list-of-worlds.png): Android 16, 0.0.13: the list of worlds with the world just begun; behind it the water starts to flow with the solver that moves a quarter less memory. Right.
- [`4744939-20261223-2140-android16-0013-turned.png`](4744939-20261223-2140-android16-0013-turned.png): Android 16, 0.0.13, the phone turned by 90 degrees: the wide start page stands upright and complete. Right.
- [`4744939-20261223-2140-linux-package-0013-worlds.png`](4744939-20261223-2140-linux-package-0013-worlds.png): The unpacked Linux package 0.0.13 in an empty folder: a second world was made, both are in the list. Right.
- [`4744939-20261223-2140-windows-package-0013-check-done.png`](4744939-20261223-2140-windows-package-0013-check-done.png): The unpacked Windows package 0.0.13 in Wine: Check this computer after its minute, everything right. Its times say nothing: software graphics while a virtual phone started beside it.
- [`4744983-20261223-2056-light-water-moving.png`](4744983-20261223-2056-light-water-moving.png): Moving water in the sun, 960 x 540: lines of light on the floor in the places where the exact renderer has them; ragged edges where the water mirrors the white wall
- [`4744984-20261223-2055-android11-landed-apk-0012-check-done.png`](4744984-20261223-2055-android11-landed-apk-0012-check-done.png): Android 11, the landed APK 0.0.12, Check this phone after its minute: the world and the matter are the same as everywhere. The virtual phone draws in software, so its times say nothing about a real phone.
- [`4744984-20261223-2055-android11-landed-apk-0012-start.png`](4744984-20261223-2055-android11-landed-apk-0012-start.png): Android 11, the landed APK 0.0.12 (sha256 ef7cfc4d…), first start: title, version, four buttons, the scene behind them. Right.
- [`4744984-20261223-2055-small-records-solver-check-done.png`](4744984-20261223-2055-small-records-solver-check-done.png): The solver that moves a quarter less memory (0.0.13), in a window of 1080 x 2400: same world, same matter, clean edges between water, rubber and sand.
- [`4745227-20261223-1652-matter-water-fire-solids-at-once.png`](4745227-20261223-1652-matter-water-fire-solids-at-once.png): Matter solver, 15,500 particles in one system, after 0, 0.4, 1 and 3 seconds: does the water wave run and come back, does the beam snap at its root, do both wood piles burn with smoke, does rubber stay whole and sand become a heap? Drawn from the numbers of the solver, not the game's own picture.
- [`4745449-20261223-1310-android16-check-this-phone-done.png`](4745449-20261223-1310-android16-check-this-phone-done.png): Android 16: the page Check this phone after its minute. All tests are ok, the world is the same as on the PC after 180 ticks. The speeds are those of software graphics.
- [`4745449-20261223-1310-android16-start-under-camera-hole.png`](4745449-20261223-1310-android16-start-under-camera-hole.png): Android 16 (virtual phone, 1080 x 2400, software graphics): the first page of the APK. The title stays below the camera hole.
- [`4745449-20261223-1310-android16-turned-beside-camera-hole.png`](4745449-20261223-1310-android16-turned-beside-camera-hole.png): The same page on the phone turned by 90 degrees: the wide layout stays right of the camera hole.
