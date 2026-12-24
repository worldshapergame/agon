# Project status

Updated: 2026-12-24 (0.0.32: matter in the sandbox looks like matter, not like cubes)

| Item | State |
| --- | --- |
| Stage | **The matter sandbox** is the whole job for now, as Philipi asked: an APK that opens straight into the unified matter system. Worlds, land, light and building rest; what exists of them is in the repository, and `python3 scripts/build_android.py --game` still builds it. |
| Version | `0.0.32` |
| Latest APK in the root | `Agon-v0.0.32.apk`, the same file as `artifacts/Agon-v0.0.32-matter.apk` |
| What it shows | One tray with real matter: water in a basin, a column of sand, a rubber ball, a small wood fire. From 0.0.32 on every material has a smooth common surface, and smoke, steam and fire are soft clouds; 0.0.31 drew cubes. 25 materials to pour, throw, heat, cool, grab and erase; pause, one step, reset, clear, no gravity. No start page, no world list. Plan, decisions and everything that was measured: `docs/plans/matter-sandbox.md`. |
| Not tested | On a real phone: how fast it is there with the new picture (calculated: about 2 ms for a picture beside 5 to 7 ms for a tick, of 16.7 ms), how long the very first start takes the driver, and how it feels under a finger. All tests ran in software: `docs/plans/matter-sandbox.md`, "Measured". |
| PC builds | `python3 scripts/build_pc.py all` makes `Agon-v0.0.32-windows-x64.zip` and `Agon-v0.0.32-linux-x64.tar.gz`. They are not in Git. |
| Screenshots | `images/INDEX.md`, newest first. |
| Docs | All agree with `ARCHITECTURE.md`, contracts version 4. |
| Common base | Branch `freebuff-base`. Every new chat starts from it, `scripts/land.py` brings work into it. |
| Open decisions for Philipi | 8 items in `docs/PLAN.md` §10, all with a default that is used. None blocks the work. |

**Needed from Philipi:** install the APK, play with it for a few minutes, and say whether the matter feels right. The small line at the top left
says how many pictures per second the phone shows (it should stay near 60), how many particles there are, and `time x0.7` when time runs slower so that it stays smooth: a
screenshot of it with the first scene is the most useful report.

## What exists in the repo

- **WS1:** `core`, `host`, `gfx`, `app`, the main loop, the exact pass, the page *Check this phone*, all build and test scripts.
  State and gaps: `docs/status/ws1.md`.
- **All other packages** exist as stand-ins that the build makes from `ARCHITECTURE.md` (`scripts/contracts.py`), until
  their owners write them. So the whole program always compiles. Two of them work already in a plain way, so that pages can be
  used and tested: `ui` (buttons, lists, text fields) and `session` (writes and opens a small file for each world).
- The plan: `docs/`, `README.md`.

## Known gaps of the plan (answered by the first tasks)

Budgets are calculated, not measured. One real phone has run the solver scene; nothing has run on a graphics chip of a PC, a real
Windows PC or a real network yet.

| Question | Answered by | Where |
| --- | --- | --- |
| Do real phone and PC GPUs calculate the solver with equal results, and how fast? **Equal: yes** on an Adreno 810. **Speed: no**, 78.9 ms for a tick instead of 3.8 in the first arrangement; since then a third less arithmetic (0.0.12) and a quarter less memory traffic (0.0.13), not yet on the phone | WS4 step 1, WS1 step 6 | `ARCHITECTURE.md` §4.4, §11 |
| Does the same water on two size levels side by side stay exact and calm at the border? | WS4 step 2 | `ARCHITECTURE.md` §4.7 |
| Does a beam of blocks and bonds bend and snap as the textbook says, within the budget? | WS5 step 1 | `ARCHITECTURE.md` §4.8 |
| Is the picture calm with so few rays? | WS6 step 2 | `ARCHITECTURE.md` §7, `PLAN.md` §11 |
| Can mods be compiled and run inside the app on a real phone and on Windows? | WS2 step 1 | `MODDING.md` §26 |
| Does the Goose main loop run on Android as planned? **Yes**, on Android 11 and 16 in a virtual phone | WS1 steps 3 and 7 | `ARCHITECTURE.md` §5.3, §9 |

If one of the two prototypes for requirement 13 fails, its owner reports it and changes the section named
here before going on.

## Next steps

1. WS2 to WS8 can start: everything they compile against is in `freebuff-base`.
2. WS1 goes on with sound (buttons tick since 0.0.15; matter and circuits are still silent), and with the next report from the real phone.
3. Milestones M0 to M6 in `docs/PLAN.md` §8 are the path from here to the playable game.

## Per-workstream state

See `docs/status/ws1.md` … `ws8.md`. Each workstream updates its own file every turn.
