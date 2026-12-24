# READ FIRST — Agon project documentation

You are reading the entry point of the Agon project. Agon is a creative building sandbox
game for Android phones and PCs on a new signed-distance-field (SDF) engine, written in the Goose
language. Everything in it can be changed by mods, and phones and PCs play together.

If you received only an APK: unzip it, it is a normal zip. This text lies in its root as `AI_READ_FIRST.md`,
and all documents lie once in `assets/docs/`. The paths below are those of the repository; `docs/` there is
`assets/docs/` in the APK. Read them in this order:

1. `docs/READ_FIRST.md` (this file)
2. `docs/STATUS.md` — where the build stands, what the newest APK contains, known gaps
3. `docs/PLAN.md` — what the game is, the toolchain, the design review, budgets, milestones, open decisions
4. `docs/ARCHITECTURE.md` — how every part is built: data models, matter, light, sessions, APIs, build. **If
   two documents disagree, this one is right.**
5. `docs/WORKSTREAMS.md` — the 8 parallel workstreams, file ownership, interfaces, launch order
6. `docs/MODDING.md` — mods, mod manager, modpacks: for mod authors (§1–§15), players (§16–§19) and
   engine developers (§20–§26)
7. `docs/MULTIPLAYER.md` — playing together: protocol, joining, saves, budgets
8. `docs/UI_SPEC.md` — building with touch and gyroscope, mouse, keyboard and gamepad
9. `docs/GPU_FORMATS.md` — image formats and Vulkan features of phones, with sources
10. `docs/status/ws1.md` … `ws8.md` — per-workstream state and next steps
11. `docs/plans/` — `contract-mod-api-v1.md` (exact text of the mod API), `ws4-solver-prototype.md` (the
    matter calculation tested during planning, with its known results), later one plan per feature
12. `THIRD_PARTY.md` — licenses, origins, and what must happen with every release

**If you are one of the eight implementation chats:** read all of the above, then your own section in
`WORKSTREAMS.md` and your `docs/status/wsN.md`. Your first file is the feature plan named there.

Facts that matter most:

- **What the APK is now:** from 0.0.31 on it is the **matter sandbox**, one tray with real matter and nothing else of the game
  (`docs/plans/matter-sandbox.md`, `src/main/sandbox.goose`, `src/sandbox/`). Everything below about worlds, land, light, mods and
  playing together describes the whole game, which is in the repository and rests: `python3 scripts/build_android.py --game` builds it.
- **Version:** see `version.txt` (or the file name `Agon-v<major>.<minor>.<build>.apk`).
- **Language:** Goose for all game logic. Native C only for the main loop, Vulkan 1.1, SDL3, sockets, sound
  device and Android glue. Use the documentation inside the pinned Goose release, not the newer one online.
- **Every change to the world is a command** that goes through the session, also in single player. That is
  what makes undo, saves, replays, mods and multiplayer one system.
- **The simulation is exact:** everything stored or summed is a whole number, and the decimals in between
  give the same bits on every GPU (`ARCHITECTURE.md` §11). The host decides the order of commands, every
  device calculates the same result.
- **Any size, any complexity** (requirement 13): one grain, a mountain, a growing ocean, by the same rules.
  Detail follows the eye and the action, the cost follows what changed. No limit a player can reach
  (`ARCHITECTURE.md` §3.4, §4.7).
- **Matter:** one law and one list of numbers per material for every phase, with air as matter, plus heat and
  electricity. Solids bend, crack, splinter and break by the same law (`ARCHITECTURE.md` §4.8).
- **Infinite distance:** Agon's own pages, calculated on the GPU on every size level (`ARCHITECTURE.md` §6).
  Trivox distant-terrain chunks are deliberately not used.
- **Light:** spectral path tracer (8 wavelengths) with formulas from Specter, few rays, remembered light, one
  filter, an upscaler, **no frame generation**.
- **The base game is data:** its numbers and content are files in `mods/agon.base/`. A feature is finished
  when mods can change it.
- **Build commands:** `python3 scripts/build_android.py` (the sandbox; `--game` the whole game) and `python3 scripts/build_pc.py`. **Test:**
  `python3 scripts/test.py`. **Bring work into the common base:** `python3 scripts/land.py`, which does all
  of it in the right order.

Rules kept by every change:

- Write the feature plan in `docs/plans/` before the code.
- Update the docs in the same change as the code. Never let docs describe a behavior the code lacks.
- Every turn ends with a working build, an updated APK in the root (old one deleted), screenshots
  in `images/` whose names sort newest first, and a short, plain-language report.
- No placeholders as final work. No stubs presented as features. What was not tested is named as such.
