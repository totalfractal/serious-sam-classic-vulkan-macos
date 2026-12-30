# Serious Sam Classic Vulkan on Apple Silicon

**The First Encounter** and **The Second Encounter** built as **native arm64** macOS binaries from
[tx00100xt/SeriousSamClassic-VK](https://github.com/tx00100xt/SeriousSamClassic-VK) 1.10.7
(commit [`510d36f`](https://github.com/tx00100xt/SeriousSamClassic-VK/commit/510d36f901cbe883c56b155b53717e4efdeb6522)).
This is the Vulkan fork's renderer running on macOS through
[**MoltenVK**](https://github.com/Brenwill/MoltenVK): the path is **Vulkan → MoltenVK → Metal**.
It is **not** a native Metal renderer, an OpenGL renderer, a web build, Wine or a virtual machine.

The engine is compiled by Apple Clang for **arm64** and uses SDL2, but all rendering goes through
Vulkan. This repository contains only a macOS patch, installer, launcher files, icons and
screenshots — **no game data and no prebuilt binaries**. You need your own copy of the game(s).

> **Branch `metal-prototype`:** this branch additionally contains an experimental
> [native Metal prototype renderer](#native-metal-prototype) that does **not** use
> Vulkan or MoltenVK. The default Vulkan installation and the `main` branch are unchanged.

- Primary repository: [GitHub](https://github.com/totalfractal/serious-sam-classic-vulkan-macos)
- Mirror: [GitVerse](https://gitverse.ru/fractal_dev/serious-sam-classic-vulkan-macos)

| The First Encounter — Oasis demo | The Second Encounter — TechTest demo |
|---|---|
| ![TFE Vulkan demo](screenshots/vulkan/tfe-vk-demo-oasis-1.png) | ![TSE Vulkan demo](screenshots/vulkan/tse-vk-demo-techtest-1.png) |

*In-game captures: arm64 Vulkan build through MoltenVK on an Apple M1 Pro, macOS 26.5.2,
1280×720 windowed.*

<details>
<summary>More in-game captures</summary>

| The First Encounter | The Second Encounter |
|---|---|
| ![TFE Vulkan demo, second frame](screenshots/vulkan/tfe-vk-demo-oasis-2.png) | ![TSE Vulkan demo, second frame](screenshots/vulkan/tse-vk-demo-techtest-2.png) |

</details>

## Native Metal prototype

This branch adds an experimental third rendering path: **Serious Engine → native Metal**
(no Vulkan, no MoltenVK). It is built only when explicitly enabled:

```
-DUSE_SYSTEM_VULKAN=OFF -DSS_METAL_PROTOTYPE=ON
```

and is selected with `sam_iGfxAPI=2` (the Video Options list gets a **Metal (prototype)**
entry). A Metal-only build links `Metal.framework` and has no `libvulkan` dependency.
The game, SDL window, sound, input and data are the same; the installer below is still
the Vulkan installer.

| TFE — Oasis flyover (Metal) | TFE — Oasis gameplay HUD (Metal) | TSE — TechTest (Metal) |
|---|---|---|
| ![TFE Metal Oasis flyover](screenshots/metal/tfe-oasis-flyover-1.png) | ![TFE Metal Oasis HUD](screenshots/metal/tfe-oasis-hud.png) | ![TSE Metal TechTest](screenshots/metal/tse-techtest-1.png) |

*Native Metal prototype, arm64, 1280×720 windowed, Apple M1 Pro / macOS 26.5.2. More captures
in [`screenshots/metal/`](screenshots/metal/) and the build recipe, design notes and the list of
prototype limitations in [`docs/METAL-PROTOTYPE.md`](docs/METAL-PROTOTYPE.md).*

The prototype needs both patches, in this order: the Vulkan macOS patch then
[`patches/serioussamclassic-metal-macos.patch`](patches/serioussamclassic-metal-macos.patch).
Only the usual engine dependencies (SDL2, libogg, libvorbis, zlib, cmake, ninja, bison, flex)
and the macOS SDK are required — no Vulkan SDK / MoltenVK.

```sh
cmake -S SamTFE/Sources -B build/tfe-metal-arm64 -G Ninja \
  -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DUSE_SYSTEM_VULKAN=OFF -DSS_METAL_PROTOTYPE=ON \
  -DCMAKE_INSTALL_RPATH='@loader_path'
cmake --build build/tfe-metal-arm64 -j
```

**Scope of the prototype:** geometry, depth, textures with mips and filtering, alpha
blending, alpha test, colour masks, culling/winding, depth bias, HUD, weapon and the
game's 2D polygon fill paths were exercised by the demo and Oasis captures. Occlusion
queries, clip planes, truform, texture LOD bias, gamma, MSAA and dedicated
shadow/render-to-texture passes are not implemented. One frame in flight with a wait for
completion each frame; this is not a performance-tuned renderer and is not benchmarked.
A 2560×1440 fullscreen run worked as a smoke test (screenshot in the document); a full
playthrough was not verified for Metal. See the document for details.

## Requirements

- Apple Silicon Mac (arm64), macOS 11 or newer. **Tested on M1 Pro / macOS 26.5.2 only.**
- Xcode Command Line Tools: `xcode-select --install`.
- [Homebrew](https://brew.sh) on Apple Silicon (`/opt/homebrew`). The installer installs missing
  formulae: `cmake ninja sdl2 bison flex libogg libvorbis zlib-ng
  vulkan-loader vulkan-headers molten-vk` (and `git` if needed).
- Your own purchased game data:
  - **Steam 41050** — Serious Sam Classic: The First Encounter — a folder containing `1_00c.gro`;
  - **Steam 41060** — Serious Sam Classic: The Second Encounter — a folder containing `SE1_00.gro`.
- About 2 GB of free disk space. The game data is copied into the build tree.

You can install either game alone: use `--only tfe` or `--only tse`. Without it, every game whose
data is found gets built.

The Windows Steam versions contain the data. Copy the folders from an existing Windows install,
or obtain them with SteamCMD on a supported platform, for example:

```sh
steamcmd +@sSteamCmdForcePlatformType windows +login <steam-login> \
  +app_update 41050 validate +app_update 41060 validate +quit
```

Only the gathered game folders (with `*.gro`, `Levels/`, `Help/` and the rest of the content) are
needed. The installer never downloads the games and never asks for your Steam password.

## Installation

One line in Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/totalfractal/serious-sam-classic-vulkan-macos/main/quick-install.sh | bash
```

The script looks for game data in the usual locations (Steam, `~/Downloads`, `~/Desktop`,
`~/Documents`, `~/Games`) and in an already-installed source tree. If the folders are somewhere
else, pass them explicitly — a folder with `1_00c.gro` / `SE1_00.gro`, or a parent folder that
contains both:

```sh
curl -fsSL https://raw.githubusercontent.com/totalfractal/serious-sam-classic-vulkan-macos/main/quick-install.sh \
  | bash -s -- "/path/to/Serious Sam Classic TFE" "/path/to/Serious Sam Classic TSE"
```

Only one game:

```sh
curl -fsSL https://raw.githubusercontent.com/totalfractal/serious-sam-classic-vulkan-macos/main/quick-install.sh \
  | bash -s -- --only tfe -- "/path/to/Serious Sam Classic TFE"
```

Or clone the repository and run the local installer:

```sh
git clone https://github.com/totalfractal/serious-sam-classic-vulkan-macos.git
cd serious-sam-classic-vulkan-macos
bash quick-install.sh
```

Options:

```
--res 2560x1440   set the initial video mode (WxH)
--only tfe|tse    build only one part
--root DIR        install/build directory
--no-links        do not create shortcuts in ~/Applications
--skip-deps       do not run brew install for missing dependencies
--clean           remove build/ and stage/ and rebuild from scratch
--help
```

The GitVerse mirror has the same files. Its web interface can download the source archive; the
`quick-install.sh` one-liner above downloads from GitHub.

### What the installer does

1. Checks Apple Silicon, the Command Line Tools and the Homebrew dependencies, including the
   Vulkan loader/headers and MoltenVK.
2. Clones `tx00100xt/SeriousSamClassic-VK` at commit `510d36f901cb…` into
   `~/Library/Application Support/SeriousSamClassic-Vulkan-macOS/source/SeriousSamClassic`.
3. Applies [`patches/serioussamclassic-vk-macos.patch`](patches/serioussamclassic-vk-macos.patch)
   (25 files, both games).
4. Copies your game data into `SamTFE/` and/or `SamTSE/` (without your Windows `Bin/`), configures
   with CMake **Ninja**, Release, `arm64`, `USE_SYSTEM_VULKAN=ON`, builds and installs the binaries
   into `Bin/`, then links the data files from `Bin/`.
5. Creates `apps/SeriousSamTFE-Vulkan.app` and/or `apps/SeriousSamTSE-Vulkan.app` with icons,
   start scripts, `Info.plist`, an ad-hoc signature and the usual `~/Applications` shortcuts.
6. Generates `Scripts/MacSettings.ini` with `sam_iGfxAPI=1;` (**Vulkan**) and a video mode based on
   the main display.

Resulting layout with both games installed (default root):

```
~/Library/Application Support/SeriousSamClassic-Vulkan-macOS/
  source/SeriousSamClassic/       # patched fork source + your game data
    SamTFE/ ...
    SamTSE/ ...
  build/                          # Ninja build trees
  apps/SeriousSamTFE-Vulkan.app
  apps/SeriousSamTSE-Vulkan.app
  logs/tfe-vulkan-last.log
  logs/tse-vulkan-last.log
  logs/build-tfe.log
  logs/build-tse.log
~/Applications/Serious Sam Classic Vulkan - The First Encounter.app  → symlink
~/Applications/Serious Sam Classic Vulkan - The Second Encounter.app → symlink
```

The `Vulkan` suffix is deliberate: these app bundles, bundle IDs, shortcuts and installation
directory are separate from the native OpenGL build and leave it in place. The engine's own
saves and profiles in its standard directories are common to both builds.

## Video mode and the Vulkan choice

The launcher starts the engine from `Bin/` and passes the generated settings with `+script` on
**every** launch:

```
~/Library/Application Support/SeriousSamClassic-Vulkan-macOS/source/SeriousSamClassic/SamTFE/Scripts/MacSettings.ini
~/Library/Application Support/SeriousSamClassic-Vulkan-macOS/source/SeriousSamClassic/SamTSE/Scripts/MacSettings.ini
```

They therefore override choices made in the in-game menu on the next start. Change the values in
that file, or re-run the installer with `--res WxH`, for example:

```sh
bash quick-install.sh --res 3456x2160
```

The generated file contains:

```
sam_iGfxAPI=1;                 // 1 = Vulkan; 0 would be the fork's OpenGL path
sam_iScreenSizeI=...;
sam_iScreenSizeJ=...;
sam_iAspectSizeI=...;
sam_iAspectSizeJ=...;
sam_bFullScreen=1;
sam_bBorderLess=0;
sam_bWideScreen=0;
```

`sam_iGfxAPI=1` is what makes this a Vulkan build. `sam_bWideScreen` is intentionally `0`: it is
the old 4:3 letterbox switch, not a 16:9 option; the engine detects the display aspect itself.
The installer uses the main display's resolution and snaps 16:9 / 16:10 sizes (for example
3456×2234 → 3456×2160). For the best chance of a usable first launch, the installer starts in
fullscreen with the native resolution; edit the generated file to choose a window manually.

MoltenVK is selected by the standard Vulkan loader through Homebrew's
`/opt/homebrew/etc/vulkan/icd.d/MoltenVK_icd.json`; no `VK_ICD_FILENAMES` override is needed with
the current Homebrew packages. The launcher adds Homebrew's SDL/Sound libraries to
`DYLD_LIBRARY_PATH`, as required by the upstream build.

## What is changed for macOS

Base: `tx00100xt/SeriousSamClassic-VK` @ `510d36f901cbe883c56b155b53717e4efdeb6522` (1.10.7,
2026-01-14). Full diff: [`patches/serioussamclassic-vk-macos.patch`](patches/serioussamclassic-vk-macos.patch).
The fork itself is based on [sultim-t/Serious-Engine-Vk](https://github.com/sultim-t/Serious-Engine-Vk).

1. **Vulkan portability on macOS, both games.** MoltenVK exposes a Vulkan *portability subset*
   device. The old loader rejected it unless the application explicitly enumerated portability
   drivers and enabled `VK_KHR_portability_subset` on the device.
   `Gfx_Vulkan.cpp` now adds `VK_KHR_portability_enumeration` and its instance-create flag when
   the loader offers it, and enables `VK_KHR_portability_subset` on Apple platforms. The temporary
   instance used by `Adapter.cpp` for adapter enumeration got the same treatment. Without this the
   M1 GPU was not found at all.
2. **arm64 CMake flags and rpaths, both games.** The fork treated Apple Silicon as 32-bit ARM and
   forced `-O0` from that branch. The patch takes the arm64 path instead, removes the forced
   debug flags, keeps the normal Release flags (`-O2 -fno-delete-null-pointer-checks
   -fno-unsafe-math-optimizations`) and makes the built executables/dylibs find one another via
   `@loader_path` for both Ninja and Unix Makefiles. Homebrew libraries are found by their usual
   paths.
3. **Collision grid on arm64, both games.** `WorldCollisionGrid.cpp` gets an `__aarch64__` branch
   using `isfinite()` before converting floats to integers. An infinite collision-sphere radius in
   the Intro (an empty `MovingBrush "Serious Sam Below"`) otherwise saturates to `INT_MAX`, the
   grid scan becomes effectively endless, and TFE cannot reach the menu. This is the same guard
   the existing 32-bit ARM path already had.
4. **Keyboard input, both games.** The SDL key table maps physical scancodes rather than
   layout-dependent keycodes. WASD, strafing and `[` / `]` weapon keys therefore work with a
   Russian (or any other) layout, including after switching layout while the game runs. Tilde is
   mapped, both bracket keys are distinct, and console / `Ctrl+G` handling checks physical Grave
   and G. Text entry still follows the active layout.
5. **Blood and gore, both games.** Restores the **Single Player → Game Options → Blood and gore**
   setting (None / Green / Red / Hippie) and adds a **GAME OPTIONS** entry to the in-game Options
   menu (`Esc → Options → Game Options`). In local single-player and split-screen sessions the
   live values are re-synced each frame, so a change applies without restarting the level.
   Network sessions keep the original behaviour.
6. **OpenGL edge clamp, both games.** Kept for the fork's optional OpenGL path: macOS exposes
   `GL_SGIS_texture_edge_clamp`, so that extension now also selects `GL_CLAMP_TO_EDGE`. The
   installed configuration selects Vulkan (`sam_iGfxAPI=1`) and does not use OpenGL.

Plus this repository's glue: app bundles, launcher, icons, generated settings and the installer.
The existing native OpenGL port and its installer are a separate repository and are not changed.

## Verified

- Both **TFE** and **TSE** compile as native `arm64` Mach-O binaries in a clean end-to-end
  installer run: fresh clone of the pinned fork → patch → Ninja Release build → staging → app
  bundles.
- Both render through Vulkan on MoltenVK without Rosetta: recorded **TFE** demo playback reaches
  the **Oasis** level with textures, HUD and weapon; recorded **TSE** playback passes the Intro
  and reaches **TechTest** with HUD and weapon. Captures are in `screenshots/vulkan/`.
- The tested video mode was **1280×720, windowed** at 16:9 on an Apple M1 Pro / macOS 26.5.2.
- The interactive build was reported working by the owner of the test machine. Demo playback
  was the automated runtime evidence used here.
- Not verified: a full playthrough, multiplayer, every menu/video option, other Mac models or
  macOS versions, and performance/frame-rate comparisons. No benchmark has been made.

The upstream macOS code prints a number of `STUBBED:` diagnostics to the engine log (window icon,
some legacy Mac APIs, sound device naming); they were present during the observed successful
runs. The log is not a clean-room zero-warning build.

## Rebuilding and uninstalling

Re-run the installer for an incremental rebuild; `--clean` starts over. The manual equivalent is:

```sh
ROOT="$HOME/Library/Application Support/SeriousSamClassic-Vulkan-macOS"
SRC="$ROOT/source/SeriousSamClassic"
cmake -S "$SRC/SamTFE/Sources" -B "$ROOT/build/tfe" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release -DUSE_SYSTEM_VULKAN=ON -DCMAKE_INSTALL_RPATH='@loader_path' \
  -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=11.0
cmake --build "$ROOT/build/tfe" --parallel 8
```

All build/launch logs are under `~/Library/Application Support/SeriousSamClassic-Vulkan-macOS/logs/`.
The engine's own saves and profiles use its standard directories:
`~/Library/Application Support/Serious-Engine/serioussam/` for TFE and `.../serioussamse/` for TSE.

To uninstall the Vulkan installation (this does not remove your original game folders):

```sh
rm -rf "$HOME/Library/Application Support/SeriousSamClassic-Vulkan-macOS"
rm -f "$HOME/Applications/Serious Sam Classic Vulkan - The First Encounter.app" \
      "$HOME/Applications/Serious Sam Classic Vulkan - The Second Encounter.app"
```

## License and credits

The Serious Engine source is distributed under **GPL v2** by Croteam; the SeriousSamClassic
maintainers keep the multiplatform build alive. The fork and this patch/installer are under the
same GPL v2. See [LICENSE](LICENSE), the
[upstream fork](https://github.com/tx00100xt/SeriousSamClassic-VK) and
[its Vulkan ancestor](https://github.com/sultim-t/Serious-Engine-Vk).

- [tx00100xt/SeriousSamClassic-VK](https://github.com/tx00100xt/SeriousSamClassic-VK) — Vulkan fork source
- [sultim-t/Serious-Engine-Vk](https://github.com/sultim-t/Serious-Engine-Vk) — original Vulkan port
- [MoltenVK](https://github.com/Brenwill/MoltenVK) — Vulkan-to-Metal translation layer
- [Croteam](https://www.croteam.com/) — original games and Serious Engine
- The app icons are derived from the official Steam library covers (© Croteam), included as fan
  art for identification; sources are listed in [`icons/SOURCES.txt`](icons/SOURCES.txt).

This is an unofficial fan build. It is not affiliated with, sponsored by, or endorsed by Croteam,
Devolver Digital or Take-Two Interactive. Serious Sam is a trademark of its owners. Game assets
are **not** included or downloaded by this repository — buy the games to use them.
