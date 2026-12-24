# Third-party software and licenses

Owner: WS1. Exact versions, addresses and SHA-256 sums are in `tools/pins.json`; `scripts/fetch_toolchain.py` refuses
anything else. The license text of every part that ships lies in the APK and the PC builds, in `assets/docs/licenses/`
(`scripts/program.py` collects them), and the About screen shows it.

Licenses in this list were read from each project's own license file on 2026-12-23. This is a working
list for developers, not legal advice.

## 1. Part of the app on the player's device

| Component | Version | License | Use | Where |
| --- | --- | --- | --- | --- |
| Goose runtime and standard library | v2026.6 | Apache-2.0 | The game is written in Goose | `libagon` |
| SDL3 | 3.4.22 | zlib | Window, Vulkan surface, touch, mouse, keys, gamepad, sensors, haptics, sound device, Android activity | own library `libSDL3`. Android: built here from the source. Windows: the official DLL. Linux: the library of conda-forge (`tools/pins.json`), because a build needs the headers of a whole desktop |
| Monocypher | 4.0.3 | BSD-2-Clause or CC0-1.0 | Encryption of multiplayer, BLAKE2b hashes | `native/third/` |
| miniz | 3.1.2 | MIT | Zip files of mods and packs, compression of saves | `native/third/` |
| stb_image, stb_image_write, stb_vorbis | commit `2186693` | MIT or public domain | Pictures and `.ogg` sounds of mods, saving screenshots | `native/third/` |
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
| Vulkan-Headers 1.4.350 | Apache-2.0 or MIT | Declarations of Vulkan, only for compiling |
| Android NDK r29, SDK build-tools 36, platform 36 | Android SDK License; `glslc` in the NDK is Apache-2.0 | Android build; `glslc` turns GLSL into SPIR-V |
| zig 0.17.1 as C compiler | MIT | PC builds, tests, Windows resources. Its Windows target adds small start-up parts of mingw-w64; their notice is `licenses/mingw-w64.txt` |
| CMake 4.5, Ninja 1.13 | BSD-3-Clause, Apache-2.0 | Build SDL3 for Android |
| Mesa lavapipe 25.2.8, with Xvfb and X11 libraries of Ubuntu 24.04 | MIT and similar | Vulkan without a graphics chip and a screen without a monitor, for tests on the build machine |
| Vulkan validation layer | Apache-2.0 | Watches every call of the tests |
| Wine 11.23 | LGPL-2.1 | Starts the Windows program on the build machine |
| Android emulator 37.3, platform-tools 37, system images of Android 11 and 16 | Android SDK License | A virtual phone, `tools/phone.py`. Only fetched when used |
| Arm Mali Offline Compiler | Arm's own terms, free to use | Estimates of shader cost while developing. Not needed to build |
| Python 3, Java 17 | PSF, GPL with Classpath exception | Scripts, Android glue |

## 4. What has to happen with every release

| Duty | Owner |
| --- | --- |
| **TinyCC (LGPL).** It stays in the separate library `libagonmod`, never in `libagon`. The APK of the matter sandbox (from 0.0.31 on) has neither `libagonmod` nor `libagonc`: nothing of TinyCC is in it, and no source file lies beside it. For every other build: Next to every published APK lies `agonmod-source-v<version>.zip`, and the same file is inside it (`assets/docs/licenses/agonmod-source.zip`); for 0.0.23 to 0.0.28, which came without it, it is in `artifacts/`: TinyCC as used, all of `native/mod/`, the pins of the other parts, and the build script, so that anyone can change TinyCC, build the library again and put it into the app. The About screen names TinyCC, its license and the place of that file. The app's terms must not forbid this or taking the library apart to debug such a change. | WS2 makes the file, WS1 publishes it. `scripts/check_source.py` builds the library from it and compares; without that no APK is made |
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
