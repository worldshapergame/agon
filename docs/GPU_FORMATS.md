# Agon — Image formats on phone GPUs

Which image formats Android phones promise, and what that means for Agon. Read on 2026-12-23 from the
published files listed at the end. Nothing here was tested on a phone.

## Formats

"Write" means that a compute shader may write the image (storage image). "Smooth read" means reading with
linear filtering. Both columns say what the Android 2022 baseline promises ("functionality that is broadly
supported on Android"). The first column is the name in `gfx` (`ARCHITECTURE.md` §5.2).

| `gfx` | Vulkan format | Bytes | Write | Smooth read |
| --- | --- | --- | --- | --- |
| `Rgba8` | `R8G8B8A8_UNORM` | 4 | yes | yes |
| `Rgba16f` | `R16G16B16A16_SFLOAT` | 8 | yes | yes |
| `R32f` | `R32_SFLOAT` | 4 | yes | not promised |
| `R32ui` | `R32_UINT` | 4 | yes, atomic too | not promised |
| `Rgba32ui` | `R32G32B32A32_UINT` | 16 | yes | not promised |
| `R16f` | `R16_SFLOAT` | 2 | **not promised** | yes |
| `Rg16f` | `R16G16_SFLOAT` | 4 | **not promised** | yes |
| `Rg11b10f` | `B10G11R11_UFLOAT_PACK32` | 4 | **not promised** | yes |
| `Rgb10a2` | `A2B10G10R10_UNORM_PACK32` | 4 | **not promised** | yes |

## The feature that allows the last four

Writing the last four formats belongs to the Vulkan feature `shaderStorageImageExtendedFormats`.

| Source | What it says about the feature |
| --- | --- |
| Android 2022 baseline | does not name it |
| Android 15 minimums (chips that launch, or renew their Google requirements freeze, on Android 15) | required |
| Khronos Roadmap 2022 | required |
| Mesa's open drivers for Adreno, Mali, AMD, Intel and NVIDIA | on |
| lavapipe, the software driver for our tests | on when it supports images in shaders |

Not checked: the drivers that Qualcomm and Arm ship on phones themselves.

## What it means for Agon

- **`shaderStorageImageExtendedFormats` is required.** The page pool (`ARCHITECTURE.md` §6.1) is a 3D
  texture of `R16f` that a shader writes and rays read smoothly, and the picture images use `Rg11b10f` and
  `Rg16f`. The full list of what a device must have is in `ARCHITECTURE.md` §5.1. WS1 checks it at the first
  start on a real phone.
- The largest 3D texture the baseline promises is 512 per side. The phone's pool of 32,768 pages with 9³
  samples each (32 × 32 × 32 pages) is 288 per side and fits.

## Sources

- Khronos Vulkan-Profiles: `VP_ANDROID_baseline_2022.json`, `VP_ANDROID_15_minimums.json`,
  `VP_KHR_roadmap_2022.json` in <https://github.com/KhronosGroup/Vulkan-Profiles/tree/main/profiles>
- Mesa, main branch, <https://gitlab.freedesktop.org/mesa/mesa>, under `src/`: `freedreno/vulkan/tu_device.cc` (Adreno),
  `panfrost/vulkan/panvk_vX_physical_device.c` (Mali), `amd/vulkan/radv_physical_device.c`,
  `intel/vulkan/anv_physical_device.c`, `nouveau/vulkan/nvk_physical_device.c`,
  `gallium/frontends/lavapipe/lvp_device.c`
- Which formats the feature covers: the Vulkan specification, chapter "Features". Written from memory, not
  looked up again for this file.
