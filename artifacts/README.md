# Trial apps, and the source of TinyCC

**Trial apps** (`Agon-…try….apk`, `Agon-…TEST….apk`) lie here so that a phone can fetch them. They belong to the workstream in their name.
`Agon-v0.0.31-matter.apk` is the matter sandbox for Philipi, the same file as `Agon-v0.0.31.apk` in the main folder (`docs/plans/matter-sandbox.md`). It has no TinyCC in it.

## The source of TinyCC

TinyCC turns the code of mods into machine code. It lies only in `libagonmod.so`, and its licence (LGPL-2.1) asks for its source wherever we publish it (`THIRD_PARTY.md` §4).

| APK | Commit | `libagonmod.so` in it (sha256) | Its source |
| --- | --- | --- | --- |
| `Agon-v0.0.23.apk` | `31e3a28` | `3921307d99e5…` | `agonmod-source-v0.0.23-to-v0.0.28.zip` |
| `Agon-v0.0.24.apk` | `f466a0e` | `3921307d99e5…` | the same |
| `Agon-v0.0.25.apk` | `194cff6` | `3921307d99e5…` | the same |
| `Agon-v0.0.26.apk` | `6981ac3` | `3921307d99e5…` | the same |
| `Agon-v0.0.27.apk` | `d254057` | `3921307d99e5…` | the same |
| `Agon-v0.0.28.apk` | `c58c7d9` | `3921307d99e5…` | the same |

One file is enough for all six, because the library in them is the same, bit for bit. 0.0.22 and older have no TinyCC.
Looked at on 2026-12-24, 09:55 UTC, with `check_source.py`: 0.0.25 to 0.0.28 are right with this file. For 0.0.23 and 0.0.24 it says `NOT RIGHT`: the text of the licence is in those two (`assets/sdk/licenses/TinyCC.txt`), but not yet among the licences that the About page shows (`assets/docs/licenses/`). Their library is the same as in the others.

**From 0.0.29 on every APK** has its source inside (`assets/docs/licenses/agonmod-source.zip`) and beside it (`agonmod-source-v<version>.zip` in the main folder). Nothing has to be done by hand.
Should an APK have been landed without it, these are the commands, at the commit of that APK:

    python3 native/mod/build.py source agonmod-source-v$(cat version.txt).zip                # makes the file
    python3 scripts/check_source.py Agon-v$(cat version.txt).apk agonmod-source-v$(cat version.txt).zip   # the proof: builds the library from it and compares
