# Project status

Updated: 2026-12-23 (planning, third version: the engine rethought, matter at any size, solids that break)

| Item | State |
| --- | --- |
| Stage | Planning complete. Implementation not started. |
| Version | `0.0.3`: the version of the first APK. |
| Latest APK in the root | None yet. First will be `Agon-v0.0.3.apk` (milestone M0, WS1). |
| Implementation chats | Not launched. Launch list and order in `docs/WORKSTREAMS.md` §2. |
| Screenshots | None yet (no app to run). `images/INDEX.md` holds the naming rule. |
| Docs | All agree with `ARCHITECTURE.md`, contracts version 4. |
| Common base | Branch `freebuff-base`. Every new chat starts from it. |
| Open decisions for Philipi | 8 items in `docs/PLAN.md` §10, all with a default that is used. None blocks the start. |

## What changed in the third version of the plan

- **Matter at any size and complexity** (requirement 13, `ARCHITECTURE.md` §3.4, §4.7): every edit, brush,
  region and awake particle has a size level. Action, eye, speed and budget choose it. Too much at once
  becomes coarser, never refused.
- **Solids that bend and break** (`ARCHITECTURE.md` §4.8): blocks and bonds with the same law as water and
  cloth; new numbers `toughness`, `fatigue`, `grain` in every recipe; new package `solid`.
- **One representation for all distances** (`ARCHITECTURE.md` §6): pages calculated on the GPU from the
  edits. The copy of the world on the CPU and its transfer to the GPU are gone.
- **Fewer rays** (`ARCHITECTURE.md` §7): at most one shadow ray per pixel, a bounce ray for one pixel in
  four, remembered light, one filter, and the picture and the UI in one last pass.
- **Exactness made simpler** (`ARCHITECTURE.md` §11): normal decimals inside, whole numbers in storage and
  sums, a small tool that fixes the order of calculation in every simulation shader.
- **Mods compile in a child process** `agonc`, the same on phone and PC. No camera, no QR codes, no second
  service.
- **Split changed** (`WORKSTREAMS.md`): WS4 owns the sizes, WS5 the solids with electricity and logic, WS1
  also start screen, settings, sound and measuring.
- `docs/PLAN.md` §2.4 has the whole review: every layer, copy and pass with what was decided and why.

## What exists in the repo

- Planning docs (`docs/`), README, `THIRD_PARTY.md`, `.gitignore`.
- Empty folders with `.gitkeep` for the packages of the eight workstreams.
- No game code, no APK. This chat is plan-only by request.

## Known gaps of the plan (answered by the first tasks)

Budgets are calculated, not measured. Nothing has run on a real phone, a real GPU, Windows or a real network
yet.

| Question | Answered by | Where |
| --- | --- | --- |
| Do real phone and PC GPUs calculate the solver with equal results, and how fast? | WS4 step 1, WS1 step 6 | `ARCHITECTURE.md` §4.4, §11 |
| Does the same water on two size levels side by side stay exact and calm at the border? | WS4 step 2 | `ARCHITECTURE.md` §4.7 |
| Does a beam of blocks and bonds bend and snap as the textbook says, within the budget? | WS5 step 1 | `ARCHITECTURE.md` §4.8 |
| Is the picture calm with so few rays? | WS6 step 2 | `ARCHITECTURE.md` §7, `PLAN.md` §11 |
| Can mods be compiled and run inside the app on a real phone and on Windows? | WS2 step 1 | `MODDING.md` §26 |
| Does the Goose main loop run on Android as planned? | WS1 steps 3 and 7 | `ARCHITECTURE.md` §5.3, §9 |

If one of the two prototypes for requirement 13 fails, its owner reports it and changes the section named
here before going on.

## Next steps

1. Launch WS1, WS8 and WS2 (M0). They start from `freebuff-base`.
2. Launch WS3, WS6, WS4, WS7 and WS5 as soon as WS1's contract commit is in the common base.
3. Milestones M0–M6 in `docs/PLAN.md` §8 are the path from empty build to the playable game.

## Per-workstream state

See `docs/status/ws1.md` … `ws8.md`. Each workstream updates its own file every turn.
