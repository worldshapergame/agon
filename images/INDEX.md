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

- [`4744338-20261224-0741-android11-base-0026-land-true-try-1-black.png`](4744338-20261224-0741-android11-base-0026-land-true-try-1-black.png): Virtual Android 11, base v0.0.26 with only LAND = true changed, try 1: the screen is still black 10 to 59 s after the tap on Start
- [`4744338-20261224-0741-android11-base-0026-land-true-try-1-no-land.png`](4744338-20261224-0741-android11-base-0026-land-true-try-1-no-land.png): Virtual Android 11, base v0.0.26 with only LAND = true changed, try 1, 84 s after the tap on Start: sky and grey, no land (first picture seen after 61 s)
- [`4744338-20261224-0741-android11-base-0026-land-true-try-2-no-land.png`](4744338-20261224-0741-android11-base-0026-land-true-try-2-no-land.png): Virtual Android 11, base v0.0.26 with only LAND = true changed, try 2, 82 s after the tap on Start: sky and grey, no land (first picture seen after 67 s)
- [`4744338-20261224-0741-android11-base-0026-land-true-try-3-no-land.png`](4744338-20261224-0741-android11-base-0026-land-true-try-3-no-land.png): Virtual Android 11, base v0.0.26 with only LAND = true changed, try 3, 84 s after the tap on Start: sky and grey, no land (first picture seen after 63 s)
- [`4744338-20261224-0741-android11-test-build-0d47afc-shows-hills.png`](4744338-20261224-0741-android11-test-build-0d47afc-shows-hills.png): For comparison: the WS3 test build 0d47afc (v0.0.26 with the newest of WS3, WS4, WS6 and WS8) on the same virtual phone shows hills and stones
- [`4744444-20261224-0555-merged-with-ws1-two-windows-play-together.png`](4744444-20261224-0555-merged-with-ws1-two-windows-play-together.png): WS8 merged with WS1's branch (174a4e8, on the base 0.0.25), two real windows: Join on the start page, Play together in the menu, Ben finds dunes, Ana is asked, Ana's page with Ben, Ben's page with both. The base alone shows none of it: only WS1's landing is missing
- [`4744467-20261224-0532-android11-check-done-three-cuts-same-world.png`](4744467-20261224-0532-android11-check-done-three-cuts-same-world.png): no text
- [`4744478-20261224-0521-base-0024-two-windows-no-play-together.png`](4744478-20261224-0521-base-0024-two-windows-no-play-together.png): Exactly the base 0.0.24 (f466a0e) in two real windows (WS8): Ana's start page and menu, Ben's start page and menu. No Join and no Play together anywhere: the switch HAS_NET is still false, WS1 brings the last piece
- [`4744526-20261224-0433-android11-tick-48-ms-after-110-check-done.png`](4744526-20261224-0433-android11-tick-48-ms-after-110-check-done.png): Virtual Android 11, trial build on the base 0.0.22: Check this phone at its end, everything right; a tick takes 47.5 ms at full speed, with 0.0.18 minutes before 106.3
- [`4744576-20261224-0343-together-cable-out.png`](4744576-20261224-0343-together-cable-out.png): Two real games, each in a network of its own (WS8, windows.py --lan). From the left: the cable of ben is out, his page and that of ana; the connection is back; he has left and joined again over a line of 256 kbit/s: already in the world after 0.8 s; and his page there.
- [`4744582-20261224-0337-together-blue-next-step.png`](4744582-20261224-0337-together-blue-next-step.png): Play together in two real windows (WS8), always before and after: the list of worlds, the page of the host, the page of a person. Blue is now only the next step, and the address field begins with the own network.
- [`4744633-20261224-0246-android11-first-start-moves-after-2-seconds.png`](4744633-20261224-0246-android11-first-start-moves-after-2-seconds.png): Virtual Android 11, trial build of the sources joined with 0.0.19: the start page of a first start. It moves after 1.6 s, with 0.0.18 after 24.0 s
- [`4744633-20261224-0246-android11-join-opens-play-together.png`](4744633-20261224-0246-android11-join-opens-play-together.png): Virtual Android 11, trial build of the sources joined with 0.0.19: a tap on Join opens the page Play together
- [`4744643-20261224-0236-together-mods-list.png`](4744643-20261224-0236-together-mods-list.png): Two real games with WS2's mods in a trial copy: Ben waits for the host's yes, Ben is in the world, and the question about the mods of Ana's world. The land behind is a flat grey plane, a known fault
- [`4744659-20261224-0220-together-clearer-words.png`](4744659-20261224-0220-together-clearer-words.png): The pages of Play together with the new words, from two real games: a world nearby, the host alone, the host with Ben, the page of Ben, and Ben after he was blocked
- [`4744659-20261224-0220-together-names-over-heads.png`](4744659-20261224-0220-together-names-over-heads.png): Two real games in a trial copy of everybody's newest branches: Ana alone, Ben joins, Ben has tapped Go to ana, Ana has tapped Go to ben. The names hang over the heads. No hills and no bodies to see: the renderer still draws its own stand-in world, not the real land the players stand on
- [`4744751-20261224-0048-together-wide.png`](4744751-20261224-0048-together-wide.png): Two real games side by side in wide windows, joined copy of all branches: ben finds dunes of ana; ana's page with both names; ben's page with both names; dunes as played before, after ben was blocked. The water behind the pages is only decoration
- [`4744790-20261224-0009-together-tools.png`](4744790-20261224-0009-together-tools.png): Two real games, joined copy of all branches: ben keeps a copy of the world dunes; the page of a person with Block; whoever is blocked is told so; the host's page with the blocked device. The water behind is only decoration
- [`4744796-20261224-0003-android11-landed-apk-0017-check-done.png`](4744796-20261224-0003-android11-landed-apk-0017-check-done.png): Android 11, exactly the landed APK 0.0.17 (sha256 31a12f1a): Check this phone at its end, after a tap that ended 0.0.15 there
- [`4744796-20261224-0003-android16-0017-check-done.png`](4744796-20261224-0003-android16-0017-check-done.png): Android 16, 0.0.17 built for a PC chip: Check this phone at its end, everything right, too slow in software; its report says that the loudspeaker is open
- [`4744796-20261224-0003-linux-package-0017-worlds.png`](4744796-20261224-0003-linux-package-0017-worlds.png): The unpacked Linux package 0.0.17: the list of worlds after a second one was made
- [`4744796-20261224-0003-windows-package-0017-check-done.png`](4744796-20261224-0003-windows-package-0017-check-done.png): The unpacked Windows package 0.0.17 in Wine: Check this computer at its end, everything right; no loudspeaker there, and the game does not mind
- [`4744804-20261223-2355-together-names.png`](4744804-20261223-2355-together-names.png): Two real games side by side, joined copy of all branches of 23:33 UTC with ws8-for-ws1.patch: ben finds the world dunes of ana, ana is asked, both see each other's names. The water behind the pages is only decoration, each device has its own
- [`4744891-20261223-2228-together-door.png`](4744891-20261223-2228-together-door.png): The host is asked at the top of its screen whether somebody may come in; both screens show the same number; in a trial copy of the game (docs/status/ws8-for-ws1.patch), two windows on one computer, drawn with WS1's stand-in for ui
- [`4744891-20261223-2228-together-guest-wide.png`](4744891-20261223-2228-together-guest-wide.png): The same world as the guest sees it, in a wide window: who is here, and Leave; in a trial copy of the game (docs/status/ws8-for-ws1.patch), two windows on one computer, drawn with WS1's stand-in for ui
- [`4744891-20261223-2228-together-host.png`](4744891-20261223-2228-together-host.png): Playing together, as the host sees it: address, switches, everybody with role and delay; in a trial copy of the game (docs/status/ws8-for-ws1.patch), two windows on one computer, drawn with WS1's stand-in for ui
- [`4744891-20261223-2228-together-join-nearby.png`](4744891-20261223-2228-together-join-nearby.png): Join: the world of the other window stands under Nearby with its name, its host and how many play; in a trial copy of the game (docs/status/ws8-for-ws1.patch), two windows on one computer, drawn with WS1's stand-in for ui
- [`4744939-20261223-2140-android11-landed-apk-0013-check-done.png`](4744939-20261223-2140-android11-landed-apk-0013-check-done.png): Android 11, exactly the landed APK 0.0.13 (sha256 0eeafa9e…), Check this phone after its minute: same world, same matter. Its times say nothing about a real phone: software graphics on a slow computer.
- [`4744939-20261223-2140-android16-0013-list-of-worlds.png`](4744939-20261223-2140-android16-0013-list-of-worlds.png): Android 16, 0.0.13: the list of worlds with the world just begun; behind it the water starts to flow with the solver that moves a quarter less memory. Right.
- [`4744939-20261223-2140-android16-0013-turned.png`](4744939-20261223-2140-android16-0013-turned.png): Android 16, 0.0.13, the phone turned by 90 degrees: the wide start page stands upright and complete. Right.
- [`4744939-20261223-2140-linux-package-0013-worlds.png`](4744939-20261223-2140-linux-package-0013-worlds.png): The unpacked Linux package 0.0.13 in an empty folder: a second world was made, both are in the list. Right.
- [`4744939-20261223-2140-windows-package-0013-check-done.png`](4744939-20261223-2140-windows-package-0013-check-done.png): The unpacked Windows package 0.0.13 in Wine: Check this computer after its minute, everything right. Its times say nothing: software graphics while a virtual phone started beside it.
- [`4744984-20261223-2055-android11-landed-apk-0012-check-done.png`](4744984-20261223-2055-android11-landed-apk-0012-check-done.png): Android 11, the landed APK 0.0.12, Check this phone after its minute: the world and the matter are the same as everywhere. The virtual phone draws in software, so its times say nothing about a real phone.
- [`4744984-20261223-2055-android11-landed-apk-0012-start.png`](4744984-20261223-2055-android11-landed-apk-0012-start.png): Android 11, the landed APK 0.0.12 (sha256 ef7cfc4d…), first start: title, version, four buttons, the scene behind them. Right.
- [`4744984-20261223-2055-small-records-solver-check-done.png`](4744984-20261223-2055-small-records-solver-check-done.png): The solver that moves a quarter less memory (0.0.13), in a window of 1080 x 2400: same world, same matter, clean edges between water, rubber and sand.
- [`4745227-20261223-1652-matter-water-fire-solids-at-once.png`](4745227-20261223-1652-matter-water-fire-solids-at-once.png): Matter solver, 15,500 particles in one system, after 0, 0.4, 1 and 3 seconds: does the water wave run and come back, does the beam snap at its root, do both wood piles burn with smoke, does rubber stay whole and sand become a heap? Drawn from the numbers of the solver, not the game's own picture.
- [`4745449-20261223-1310-android16-check-this-phone-done.png`](4745449-20261223-1310-android16-check-this-phone-done.png): Android 16: the page Check this phone after its minute. All tests are ok, the world is the same as on the PC after 180 ticks. The speeds are those of software graphics.
- [`4745449-20261223-1310-android16-start-under-camera-hole.png`](4745449-20261223-1310-android16-start-under-camera-hole.png): Android 16 (virtual phone, 1080 x 2400, software graphics): the first page of the APK. The title stays below the camera hole.
- [`4745449-20261223-1310-android16-turned-beside-camera-hole.png`](4745449-20261223-1310-android16-turned-beside-camera-hole.png): The same page on the phone turned by 90 degrees: the wide layout stays right of the camera hole.
