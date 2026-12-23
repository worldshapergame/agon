# Third-party software and licenses

Owner: WS1. Exact versions and SHA-256 sums will be in `tools/pins.json` (first task of WS1). Every
license text that ships goes into the APK and the PC builds and is shown in the About screen.

Licenses in this list were read from each project's own license file on 2026-12-23. This is a working
list for developers, not legal advice.

## 1. Part of the app on the player's device

| Component | Version | License | Use | Where |
| --- | --- | --- | --- | --- |
| Goose runtime and standard library | v2026.6 | Apache-2.0 | The game is written in Goose | `libagon` |
| SDL3 | pinned | zlib | Window, Vulkan surface, touch, mouse, keys, gamepad, sensors, haptics, sound device, Android activity | own library `libSDL3` |
| Monocypher | pinned | BSD-2-Clause or CC0-1.0 | Encryption of multiplayer, BLAKE2b hashes | `native/third/` |
| miniz | pinned | MIT | Zip files of mods and packs, compression of saves | `native/third/` |
| stb_image, stb_image_write, stb_vorbis | pinned | MIT or public domain | Pictures and `.ogg` sounds of mods, saving screenshots | `native/third/` |
| Goose compiler | v2026.6 | Apache-2.0 | Compiles code mods on the device | the program `agonc` (`libagonc.so` in the APK) |
| TinyCC (the copy inside the Goose source) | as in Goose v2026.6 | **LGPL-2.1** ("version 2 or later" in its files) | Turns the compiled mods into machine code | `libagonmod` |
| glslang | pinned | BSD-3-Clause, BSD-2-Clause, MIT, Apache-2.0; one generated file GPL-3 with the Bison exception, which allows any use | Compiles shader mods on the device | `agonc` |
| Bundled UI font | chosen by WS7 | SIL OFL 1.1 required | Texts | assets |

## 2. Algorithms and constants taken over, no linked code

| Source | Version | License | What Agon takes |
| --- | --- | --- | --- |
| Specter (`worldshapergame/specter`) | v0.1.9 (`8d0ef2e`) | MIT, Copyright (c) 2026 Specter contributors | Spectral model, atmosphere, optics, display, temporal logic, ported to Goose and GLSL |
| PB-MPM (`electronicarts/pbmpm`) | main, 2024 | BSD-3-Clause, Copyright (c) 2024 Electronic Arts Inc. | The idea of the position-based material point method; Agon's version with equal results on every GPU is written new |
| CIE tables inside Specter (`data/spectral/`) | v0.1.9 | CC BY-SA 4.0 | Used only by a test in Specter. **Do not copy the file into Agon**; compare with numbers computed by Specter instead |

## 3. Tools used to build, not shipped

| Tool | License | Use |
| --- | --- | --- |
| Goose compiler as a program, v2026.6 | Apache-2.0 | Goose → C |
| Android NDK r29, SDK build-tools 36, platform 36 | Android SDK License; `glslc` in the NDK is Apache-2.0 | Android build; `glslc` turns GLSL into SPIR-V |
| zig as C and C++ compiler | MIT | PC builds. Its Windows target adds small start-up parts of mingw-w64; keep the notice `lib/libc/mingw/COPYING` in the Windows build |
| Mesa lavapipe | MIT | Vulkan without a graphics chip, for tests on the build machine |
| Arm Mali Offline Compiler | Arm's own terms, free to use | Estimates of shader cost while developing. Not needed to build |
| Python 3, Java 17 | PSF, GPL with Classpath exception | Scripts, Android glue |

## 4. What has to happen with every release

| Duty | Owner |
| --- | --- |
| **TinyCC (LGPL).** It stays in the separate library `libagonmod`, never in `libagon`. Next to every published build lies `agonmod-source-v<version>.zip`: TinyCC as used, all of `native/mod/`, the pins of the other parts, and the build script, so that anyone can change TinyCC, build the library again and put it into the app. The About screen names TinyCC, its license and the place of that file. The app's terms must not forbid this or taking the library apart to debug such a change. | WS2 makes the file, WS1 publishes it |
| Every file ported from Specter starts with the Specter copyright line and the words "MIT License". | WS6 |
| The matter solver names the PB-MPM paper and repository in its header. | WS4 |
| Goose: the Apache-2.0 text ships with the app. | WS1 |
| `scripts/check_docs.py` compares `tools/pins.json` with this file; a component missing here fails the build. | WS1 |
| Mods are the work of their authors. `mod.json` has a field for the license; a pack keeps the license files of its mods. | WS2 |

## 5. Not used

- No NVIDIA DLSS or NGX, no DXVK, no Jolt Physics, no Trivox code.
- No Box3D, `goose_physics` or `goose_gfx`.
- This project is independent of the Specter, Goose, SDL and Electronic Arts projects. No endorsement is
  implied.
