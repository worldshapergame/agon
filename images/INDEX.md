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

- [`4744891-20261223-2228-together-door.png`](4744891-20261223-2228-together-door.png): The host is asked at the top of its screen whether somebody may come in; both screens show the same number; in a trial copy of the game (docs/status/ws8-for-ws1.patch), two windows on one computer, drawn with WS1's stand-in for ui
- [`4744891-20261223-2228-together-guest-wide.png`](4744891-20261223-2228-together-guest-wide.png): The same world as the guest sees it, in a wide window: who is here, and Leave; in a trial copy of the game (docs/status/ws8-for-ws1.patch), two windows on one computer, drawn with WS1's stand-in for ui
- [`4744891-20261223-2228-together-host.png`](4744891-20261223-2228-together-host.png): Playing together, as the host sees it: address, switches, everybody with role and delay; in a trial copy of the game (docs/status/ws8-for-ws1.patch), two windows on one computer, drawn with WS1's stand-in for ui
- [`4744891-20261223-2228-together-join-nearby.png`](4744891-20261223-2228-together-join-nearby.png): Join: the world of the other window stands under Nearby with its name, its host and how many play; in a trial copy of the game (docs/status/ws8-for-ws1.patch), two windows on one computer, drawn with WS1's stand-in for ui
- [`4744984-20261223-2055-android11-landed-apk-0012-check-done.png`](4744984-20261223-2055-android11-landed-apk-0012-check-done.png): Android 11, the landed APK 0.0.12, Check this phone after its minute: the world and the matter are the same as everywhere. The virtual phone draws in software, so its times say nothing about a real phone.
- [`4744984-20261223-2055-android11-landed-apk-0012-start.png`](4744984-20261223-2055-android11-landed-apk-0012-start.png): Android 11, the landed APK 0.0.12 (sha256 ef7cfc4d…), first start: title, version, four buttons, the scene behind them. Right.
- [`4744984-20261223-2055-small-records-solver-check-done.png`](4744984-20261223-2055-small-records-solver-check-done.png): The solver that moves a quarter less memory (0.0.13), in a window of 1080 x 2400: same world, same matter, clean edges between water, rubber and sand.
- [`4745227-20261223-1652-matter-water-fire-solids-at-once.png`](4745227-20261223-1652-matter-water-fire-solids-at-once.png): Matter solver, 15,500 particles in one system, after 0, 0.4, 1 and 3 seconds: does the water wave run and come back, does the beam snap at its root, do both wood piles burn with smoke, does rubber stay whole and sand become a heap? Drawn from the numbers of the solver, not the game's own picture.
- [`4745449-20261223-1310-android16-check-this-phone-done.png`](4745449-20261223-1310-android16-check-this-phone-done.png): Android 16: the page Check this phone after its minute. All tests are ok, the world is the same as on the PC after 180 ticks. The speeds are those of software graphics.
- [`4745449-20261223-1310-android16-start-under-camera-hole.png`](4745449-20261223-1310-android16-start-under-camera-hole.png): Android 16 (virtual phone, 1080 x 2400, software graphics): the first page of the APK. The title stays below the camera hole.
- [`4745449-20261223-1310-android16-turned-beside-camera-hole.png`](4745449-20261223-1310-android16-turned-beside-camera-hole.png): The same page on the phone turned by 90 degrees: the wide layout stays right of the camera hole.
