# WS6 — Spectral Path Tracer ("Prism") — status

## Handover (read this first; refreshed 2026-12-23, 15:35 UTC)

- **Branch:** `freebuff/d4560a5ba9518a96c2095639` (GitHub: `ws6-first-light`, if the push below worked)
- **Done:** exact truth renderer; spectral core, metals, glass, gloss and the eye in Goose; sky and sun beside the exact sky;
  eye rays, sun, bounced light, remembered light, filter, gathering; tests `spectral`, `sky`, `optics`, `calm`
- **In work:** the new filter (light of the rays gathered over 32 frames at a quarter of the inner size) is in and calm.
  Colour beside the truth without caustics: median 0.57 (`noon`), 1.73 (`evening`), 0.45 (`optics`)
- **Next, in this order:** find why shaded walls are 5 % too dark; cost of every pass in milliseconds
  (`tests/render/budget.py`); caustics; tone (CAM16) and the eye; the kind `light` and `mods/agon.base/light/`; glass details;
  screenshots into `images/`; land in `freebuff-base`
- **To go on:**
  ```bash
  cd /workspace/chats/d4560a5ba9518a96c2095639 && git log --oneline | head -5 && git status --short
  python3 scripts/test.py render                                   # my tests
  python3 tests/render/picture.py noon 960 540 64 --exposure 0.00006   # draws build/pictures/noon-960x540.png
  ```
  The plan with all decisions: `docs/plans/ws6-spectral-core-and-first-light.md`

---

Updated: 2026-12-23

- **State:** running
- **Gives to others:** `render`, the finished picture and its times, the kind `light`, hook points and passes for mods
- **Screenshots:** none in `images/` yet
