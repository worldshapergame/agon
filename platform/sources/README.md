# The source of TinyCC for APKs that were published without it

TinyCC turns the code of mods into machine code. It lies only in `libagonmod.so`, and its licence (LGPL-2.1) asks for its source wherever we publish it (`THIRD_PARTY.md` §4).

| APK | Commit | `libagonmod.so` in it (sha256) | Its source |
| --- | --- | --- | --- |
| `Agon-v0.0.23.apk` | `31e3a28` | `3921307d99e5…` | `agonmod-source-v0.0.23-to-v0.0.27.zip` |
| `Agon-v0.0.24.apk` | `f466a0e` | `3921307d99e5…` | the same |
| `Agon-v0.0.25.apk` | `194cff6` | `3921307d99e5…` | the same |
| `Agon-v0.0.26.apk` | `6981ac3` | `3921307d99e5…` | the same |
| `Agon-v0.0.27.apk` | `d254057` | `3921307d99e5…` | the same |

One file is enough for all five, because the library in them is the same, bit for bit. Made from each of the five commits, the source files differ only in the number of the version (`version.txt`, `README.txt`).
0.0.22 and older have no TinyCC.

**Every APK that is built with `scripts/check_source.py` in the tree** has its source inside (`assets/docs/licenses/agonmod-source.zip`) and beside it (`agonmod-source-v<version>.zip` in the main folder). Nothing has to be done by hand.
Should an APK have been landed without it, these are the commands, at the commit of that APK:

    python3 native/mod/build.py source agonmod-source-v$(cat version.txt).zip                # makes the file
    python3 scripts/check_source.py Agon-v$(cat version.txt).apk agonmod-source-v$(cat version.txt).zip   # the proof: builds the library from it and compares
