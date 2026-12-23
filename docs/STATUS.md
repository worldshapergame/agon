# Project status

Updated: 2026-12-23 (milestone M0: the program starts on Android, Windows and Linux; the start screen and all pages around the world are there)

| Item | State |
| --- | --- |
| Stage | Milestone M0 is reached by WS1: phone and PC start, all documents are in the APK. The game itself does not exist yet. |
| Version | `0.0.14` |
| Latest APK in the root | `Agon-v0.0.14.apk` |
| What it shows | Start screen, list of worlds with trash, new world, settings, About with all documents to read, and the page **Check this phone**, which tests the phone in about a minute. **In place of a world** runs a test scene of the matter solver: 25,536 particles of water, rubber and sand. Worlds can be made, named and deleted, but there is nothing in them yet. |
| PC builds | `python3 scripts/build_pc.py all` makes `Agon-v0.0.14-windows-x64.zip` and `Agon-v0.0.14-linux-x64.tar.gz`. They are not in Git. |
| Screenshots | `images/INDEX.md`, newest first. |
| Docs | All agree with `ARCHITECTURE.md`, contracts version 4. |
| Common base | Branch `freebuff-base`. Every new chat starts from it, `scripts/land.py` brings work into it. |
| Open decisions for Philipi | 8 items in `docs/PLAN.md` §10, all with a default that is used. None blocks the work. |

**Needed from Philipi:** install the newest APK on the phone, wait ten seconds on the start page, tap *Check this phone*, and send the
report (*Share*). The first report of a real phone (Adreno 810) said: the world is right, but far too slow. What was changed since
then: `docs/plans/ws1-speed.md`. No Windows PC and no graphics chip of a PC has run Agon yet.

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
