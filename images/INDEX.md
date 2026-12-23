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

- [`4745172-20261223-1747-check-page-with-both-matter-rows.png`](4745172-20261223-1747-check-page-with-both-matter-rows.png): Check this phone, finished, at phone size: the new rows Same matter (the matter chat's solver gives the same numbers) and Water, fire, solids (what it costs). The times are those of software graphics on the build machine, not of a phone.
- [`4745172-20261223-1747-start-page-phone-size-no-strip-between-water-and-sand.png`](4745172-20261223-1747-start-page-phone-size-no-strip-between-water-and-sand.png): The start page at phone size (1080 x 2400) one second after the start: water, rubber and sand meet in clean edges.
- [`4745172-20261223-1747-strip-between-water-and-sand-before-above-after-below.png`](4745172-20261223-1747-strip-between-water-and-sand-before-above-after-below.png): The edge between water and sand, three times enlarged, the same moment. Above: before, with the thin noisy strip (left the fine picture, right the coarse one a slow phone gets). Below: now, a clean edge in both, and the coarse picture no longer half a pixel aside.
- [`4745217-20261223-1702-android11-real-apk-check-finished.png`](4745217-20261223-1702-android11-real-apk-check-finished.png): The real APK 0.0.8 on the virtual Android 11 (1080x2400), page Check this phone, finished: the known world; the driver does not promise equal rounding, and Agon says so. Software graphics, so the times are not those of a real phone.
- [`4745217-20261223-1702-windows-package-check-finished.png`](4745217-20261223-1702-windows-package-check-finished.png): The unpacked Windows package 0.0.8 (in Wine), page Check this computer, finished: the known world, all rows readable, the picture beside the list in a wide window. Software graphics, so the times are not those of a PC.
- [`4745227-20261223-1652-matter-water-fire-solids-at-once.png`](4745227-20261223-1652-matter-water-fire-solids-at-once.png): Matter solver, 15,500 particles in one system, after 0, 0.4, 1 and 3 seconds: does the water wave run and come back, does the beam snap at its root, do both wood piles burn with smoke, does rubber stay whole and sand become a heap? Drawn from the numbers of the solver, not the game's own picture.
- [`4745242-20261223-1637-check-page-upright-1080x2400-finished.png`](4745242-20261223-1637-check-page-upright-1080x2400-finished.png): The page Check this computer at phone size (1080x2400, 3 pixels per point), finished: all six sums right, the speed of each kind in words, letters without notches, no hole in the scene. Software graphics, so the times are not those of a phone.
- [`4745242-20261223-1637-start-page-upright-scene-does-not-hold-it-up.png`](4745242-20261223-1637-start-page-upright-scene-does-not-hold-it-up.png): The start page at phone size (1080x2400, 3 pixels per point): the scene behind it is calculated and drawn from what is left over of a picture (19 ms from picture to picture instead of 167), coarser, without holes; buttons and letters stay sharp.
- [`4745345-20261223-1454-android11-real-apk-plays-alone-message.png`](4745345-20261223-1454-android11-real-apk-plays-alone-message.png): The real APK (arm64) on Android 11 (virtual phone, software graphics), first start: a message in two lines says that this device plays alone, because its graphics driver does not promise exact numbers. Checks that a message fits on a phone and does not lie on the title.
- [`4745345-20261223-1454-android11-real-apk-second-start.png`](4745345-20261223-1454-android11-real-apk-second-start.png): The real APK (arm64) on Android 11, second start: Continue leads into the last world and says when it was played. Check this phone is gone from here because it was done once; it stays in About.
- [`4745362-20261223-1437-android16-check-plays-alone.png`](4745362-20261223-1437-android16-check-plays-alone.png): Android 16: Check this phone on a graphics driver that does not promise equal rounding. The row Exact numbers is orange and the sentence says that this phone plays alone, although all numbers were right.
- [`4745362-20261223-1437-android16-document-out-of-the-apk.png`](4745362-20261223-1437-android16-document-out-of-the-apk.png): Android 16: About, Documents, ARCHITECTURE. The text comes out of the APK. Checks that every document can be read on the phone and that lines break at spaces.
- [`4745362-20261223-1437-android16-start-screen.png`](4745362-20261223-1437-android16-start-screen.png): Android 16 (virtual phone, 1080 x 2400, software graphics): the start screen at the first start. A world is there already; Start leads into it with one tap. Behind the buttons runs the test scene of the solver, in place of a world. Checks that nothing covers the title, the camera hole or the scene.
- [`4745362-20261223-1437-linux-message-after-lost-graphics.png`](4745362-20261223-1437-linux-message-after-lost-graphics.png): Linux, a window like a phone: the graphics driver has just given up (a pretended loss). The message says it in two lines, and the world behind the pages is there again.
- [`4745362-20261223-1437-windows-list-of-worlds.png`](4745362-20261223-1437-windows-list-of-worlds.png): The Windows program (agon.exe in Wine, 1280 x 720): the list of worlds with one world that is open and one with its time. Checks that on a wide screen a page stands at the right edge and the world beside it.
- [`4745410-20261223-1349-android11-real-apk-check-done.png`](4745410-20261223-1349-android11-real-apk-check-done.png): The real APK (arm64) on Android 11 after the check: all results right, the six hashes of the world are the known ones, slow only because the graphics are software. Checks the verdict in words, the chart with its goal line and one margin for everything.
- [`4745410-20261223-1349-android11-real-apk-turned.png`](4745410-20261223-1349-android11-real-apk-turned.png): The real APK (arm64) on Android 11 with the phone turned. Checks that the page stands upright, the column with the button keeps its margin beside the camera and the scene fills the rest.
- [`4745410-20261223-1349-linux-check-this-computer-done.png`](4745410-20261223-1349-linux-check-this-computer-done.png): The Linux program after the check. Checks sharp small letters, smooth edges of the scene, the ground and the slope of the box, results with what they should be.
- [`4745420-20261223-1339-windows-window-title-and-icon.png`](4745420-20261223-1339-windows-window-title-and-icon.png): The Windows program in a window with title, icon and buttons, inside Wine; software graphics. Checks that the content fits the frame and the scene stands in the middle of the free space.
- [`4745443-20261223-1316-windows-check-this-computer-done.png`](4745443-20261223-1316-windows-check-this-computer-done.png): The Windows program (agon.exe in Wine, 1280 x 720, software graphics) after Check this computer: all tests ok, the same world as on Linux and Android.
- [`4745449-20261223-1310-android16-check-this-phone-done.png`](4745449-20261223-1310-android16-check-this-phone-done.png): Android 16: the page Check this phone after its minute. All tests are ok, the world is the same as on the PC after 180 ticks. The speeds are those of software graphics.
- [`4745449-20261223-1310-android16-start-under-camera-hole.png`](4745449-20261223-1310-android16-start-under-camera-hole.png): Android 16 (virtual phone, 1080 x 2400, software graphics): the first page of the APK. The title stays below the camera hole.
- [`4745449-20261223-1310-android16-turned-beside-camera-hole.png`](4745449-20261223-1310-android16-turned-beside-camera-hole.png): The same page on the phone turned by 90 degrees: the wide layout stays right of the camera hole.
