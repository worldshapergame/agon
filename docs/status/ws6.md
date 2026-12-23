# WS6 — Spectral Path Tracer ("Prism") — status

## Handover (read this first; refreshed 2026-12-23, 16:20 UTC)

- **Branch:** `freebuff/d4560a5ba9518a96c2095639`, here and on GitHub under the same name, with the same commit ids
- **Done:** exact truth renderer; spectral core, metals, glass, gloss and the eye in Goose; sky and sun beside the exact sky;
  eye rays, sun and soft shadows, bounced light, remembered light, filter, gathering; **caustics** (`caustics.comp`, colours parted);
  water with waves, light under water; **display as Specter's** (CAM16 as a colour cube, light meter, an eye that adapts);
  tests `spectral`, `sky`, `optics`, `display`, `calm`; `tests/render/budget.py` counts what every pass costs on a Mali-G715
- **Results:** beside the full truth with caustics, median colour difference: `noon` 0.52, `evening` 1.70, `optics` 0.46; light 0.999, 0.951, 0.989.
  Cost by the count (Mali-G715, 540×1200 inner pixels): 5.0 ms if neighbours read alike, 10.4 ms if each reads elsewhere; the plan gives 5.8 ms and 8.2 ms
- **Next, in this order:** the kind `light` (`src/render/light.goose`, `mods/agon.base/light/*.json`, `reload`); `budget.py` again with the new
  passes; `calm` in under a minute; bands on the rough copper ball in `optics`; glass details; plan file up to date; screenshots into
  `images/`; land in `freebuff-base`
- **To go on:**
  ```bash
  cd /workspace/chats/d4560a5ba9518a96c2095639 && git log --oneline | head -5 && git status --short
  python3 scripts/test.py render                                       # my tests
  python3 tests/render/picture.py noon 960 540 64 --exposure 0.00006   # draws build/pictures/noon-960x540.png
  python3 tests/render/budget.py --parts                               # milliseconds of every pass (needs Arm's malioc)
  python3 /workspace/homes/d4560a5ba9518a96c2095639/ws6-tools/send_to_github.py    # sends new commits to GitHub
  ```
  The plan with all decisions: `docs/plans/ws6-spectral-core-and-first-light.md`

---

Updated: 2026-12-23

- **State:** running
- **Gives to others:** `render`, the finished picture and its times, the kind `light`, hook points and passes for mods
- **Screenshots:** none in `images/` yet
