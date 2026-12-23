# WS6 — Spectral Path Tracer ("Prism") — status

## Handover (read this first; refreshed 2026-12-23, 16:10 UTC)

- **Branch:** `freebuff/d4560a5ba9518a96c2095639`, here and on GitHub under the same name, with the same commit ids
- **Done:** exact truth renderer; spectral core, metals, glass, gloss and the eye in Goose; sky and sun beside the exact sky;
  eye rays, sun and soft shadows, bounced light, remembered light, filter, gathering; tests `spectral`, `sky`, `optics`, `calm`;
  `tests/render/budget.py` counts what every pass costs on a Mali-G715
- **Results:** colour difference beside the truth without caustics, median: `noon` 0.50, `evening` 1.69, `optics` 0.42.
  Cost by the count: my own passes 2.5 ms, rays 2.2 ms more, together 4.7 ms; the plan gives the picture 5.8 ms
- **Next, in this order:** caustics (`shaders/render/caustics.comp`); tone (CAM16) and the eye that adapts; the kind `light` and
  `mods/agon.base/light/`; glass details; `calm` in under a minute; screenshots into `images/`; land in `freebuff-base`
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
