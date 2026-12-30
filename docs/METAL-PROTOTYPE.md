# Native Metal prototype

Status: **experimental prototype**, branch `metal-prototype`, not merged into `main`.
The installer and the `main` branch still build and select the Vulkan → MoltenVK renderer.

This branch adds a renderer that talks to **Metal directly**. A Metal-only build
(`-DUSE_SYSTEM_VULKAN=OFF -DSS_METAL_PROTOTYPE=ON`) does not compile or link the Vulkan
backend and has no `libvulkan` / MoltenVK dependency: its rendering path is
**Serious Engine → native Metal → GPU**.

The rest of the game is unchanged: the same patched Serious Engine 1 (SDL2 window, sound,
input, game DLLs) and the same game data. The Metal backend is selected with
`sam_iGfxAPI=2`.

## Trying it

Base: `tx00100xt/SeriousSamClassic-VK` @ `510d36f901cbe883c56b155b53717e4efdeb6522` (1.10.7).
Both patches are required, in this order:

```sh
git clone https://github.com/tx00100xt/SeriousSamClassic-VK.git
cd SeriousSamClassic-VK
git checkout 510d36f901cbe883c56b155b53717e4efdeb6522
git apply /path/to/repo/patches/serioussamclassic-vk-macos.patch
git apply /path/to/repo/patches/serioussamclassic-metal-macos.patch

# The First Encounter
cmake -S SamTFE/Sources -B build/tfe-metal-arm64 -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DUSE_SYSTEM_VULKAN=OFF \
  -DSS_METAL_PROTOTYPE=ON \
  -DCMAKE_INSTALL_RPATH='@loader_path'
cmake --build build/tfe-metal-arm64 -j

# The Second Encounter
cmake -S SamTSE/Sources -B build/tse-metal-arm64 -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DUSE_SYSTEM_VULKAN=OFF \
  -DSS_METAL_PROTOTYPE=ON \
  -DCMAKE_INSTALL_RPATH='@loader_path'
cmake --build build/tse-metal-arm64 -j
```

The Metal build needs only the regular engine dependencies already used by the Vulkan
installer (`cmake ninja sdl2 bison flex libogg libvorbis zlib-ng`), plus the Metal framework
that ships with the macOS SDK. **No Vulkan loader, headers or MoltenVK are needed.**
`SS_METAL_PROTOTYPE` defaults to `OFF`; it is accepted only on Apple platforms.

Run the same way as the Vulkan build: put the built `SeriousSam` and its `*.dylib` files in a
`Bin/` subdirectory of the game data and start it from there. The test configuration was:

```ini
sam_iScreenSizeI=1280;
sam_iScreenSizeJ=720;
sam_iAspectSizeI=16;
sam_iAspectSizeJ=9;
sam_bFullScreen=0;
sam_bBorderLess=0;
sam_bWideScreen=0;
sam_iGfxAPI=2;                 /* 2 = GAT_MTL (Metal prototype) */
PlayDemo("auto-demo0001");     /* or a +level argument, see below */
```

```sh
cd .../TFE/Bin
./SeriousSam +script /absolute/path/to/MetalDemo.ini
# or start a level directly, e.g. TFE Oasis:
./SeriousSam +script /absolute/path/to/MetalTest.ini +level Levels/06_Oasis.wld
```

`sam_iGfxAPI` values: `0` = OpenGL, `1` = Vulkan (only when Vulkan is compiled in),
`2` = Metal prototype (only when `SS_METAL_PROTOTYPE=ON`).

The Video Options → Graphics API list is now built from the APIs that are actually
available, with a mapping both ways. The old code assumed the radio-button index equals the
`GfxAPIType` value, which breaks in a build where Vulkan is compiled out but Metal is not.
In a Metal-enabled build the list gets an extra **Metal (prototype)** entry.

## Implementation

New files, once per game (`SamTFE/Sources`, `SamTSE/Sources`):

| File | Purpose |
|---|---|
| `Engine/Graphics/Metal/MtlMain.h` | `MtlMain` C++ interface, vertex/state structs; no Metal types in headers included by `.cpp` files |
| `Engine/Graphics/Metal/MtlMain.mm` | Metal device, command queue, `CAMetalLayer`, runtime-compiled MSL shaders, pipeline/depth/sampler caches, texture registry, frame recording, clear emulation |
| `Engine/Graphics/Gfx_Metal.mm` | `CGfxLibrary::*_Metal`, matrix helpers, texture parameter decoding and upload |
| `Engine/Graphics/Gfx_wrapper_Metal.cpp` | `gfx*` callbacks backed by `MtlMain`, mirrors `Gfx_wrapper_Vulkan.cpp` |

Modified engine code: `GfxLibrary.h/.cpp` (`GAT_MTL = 2`, `gl_MtlMain`, `GfxValidApi`,
`HasAPI`, viewport/raster lock/swap plumbing), `Gfx_wrapper.cpp` (texture branches and
function pointers), `DrawPort.cpp`, `DrawPort_RenderScene.cpp`, `DepthCheck.cpp`,
`Texture.cpp`, `ViewPort.cpp`, `Adapter.cpp`, `Render.cpp`, `Benchmark.cpp`,
`SeriousSam.cpp`, `MainWindow.cpp/.h`, `Menu.cpp`, and `CMakeLists.txt` for both games.
The full incremental diff is
[`patches/serioussamclassic-metal-macos.patch`](../patches/serioussamclassic-metal-macos.patch).

### Frame flow

- One frame in flight. `LockRaster` → `StartFrame()`; `SwapBuffers` → `EndFrame()` →
  present. `EndFrame` ends encoding, calls `presentDrawable:`, commits and waits with
  `waitUntilCompleted`; a non-nil command buffer error is fatal. One shared
  `MTLRenderCommandEncoder` records the whole scene.
- The pass begins with a color clear of 0.25 grey and a depth clear of 0.0, like the Vulkan
  backend. Depth is `MTLPixelFormatDepth32Float`, colour is a `BGRA8Unorm` `CAMetalLayer`.
- `StartFrame` normalises the drawable size from `SDL_Metal_GetDrawableSize`, recreates the
  depth texture when it changes, and resets two per-frame bump allocators (vertices and
  indices). Both are shared `MTLBuffer`s, written with offsets; a full buffer is replaced
  and the old one kept until the frame completes. MVP (64 B) and the texture-modulation
  scale (4 B) go through `setVertexBytes` / `setFragmentBytes`.
- Shaders are embedded MSL source, compiled once at driver init. The fragment shader
  multiplies four texture samples by the vertex colour and the modulation scale; a second
  variant discards fragments with alpha < 0.5 (the engine's alpha test).
- Pipeline state is cached by a packed key of: depth test/write/function, depth bias,
  alpha test, blending, source/destination blend factors, culling, front-face winding,
  polygon mode and RGBA colour write masks. Depth-stencil states and samplers have their own
  small caches. Vertex winding was checked empirically: Metal's counter-clockwise winding
  matches the engine's `GFX_CCW`, so no inversion was needed.
- Geometry uses the same interleaved 80-byte vertex as the Vulkan path
  (position, colour, normal, tex01, tex23) and 32-bit indices. `GFX_LINE` expands each
  triangle to three line primitives; points and 3D lines without an index list are no-ops
  (the Vulkan backend behaves the same way).
- Textures: up to 4 units, each with its own sampler from filter / anisotropy / wrap
  settings (`MTLSamplerState` cache). Disabled units read a 1×1 white texture and do not
  contribute to the modulation scale. Textures are `RGBA8Unorm`, all supplied mip levels are
  uploaded with `replaceRegion`; `tp_bSingleMipmap` is respected. Same-size re-uploads only
  replace the regions, a changed size replaces the texture object, and deletion is deferred
  until the frame has completed.
- Matrices: the engine passes OpenGL-convention column-major matrices. The Metal backend
  builds the usual GL `glOrtho` / `glFrustum` projection, then remaps clip Z from
  `[-1,1]` to `[0,1]` with `z' = 0.5 z + 0.5 w` (row 2 = 0.5·row2 + 0.5·row3). Y, UV
  and texture row order are left as the engine builds them. Viewport and scissor are
  top-left pixel rectangles, as in the Vulkan path.
- Regional clears (`CDrawPort::Fill(F)` / `FillZBuffer` issue clears mid-frame) are done
  with a fullscreen triangle and two dedicated pipelines: depth clear writes the given
  value through `[[depth(any)]]` and masks colour writes. The triangle is restricted by the
  active viewport/scissor; the drawport state is restored afterwards.

### Build / language notes

`SS_METAL_PROTOTYPE=ON` enables the Objective-C++ compiler, adds `-DSE1_METAL=1`, compiles
the two `.mm` files with `-fobjc-arc`, and links `Metal`, `QuartzCore` and `Foundation`.
Engine headers define `BOOL` as `int32_t`; Apple Objective-C headers define it as `bool`
when compiled as C++. `MtlMain.mm` includes the engine headers first with `BOOL` renamed
to `SEBOOL`, then includes the Apple frameworks. `Engine/StdH.h` also drops
`TARGET_OS_MAC` on macOS; the file restores it before importing Foundation. Only
`<QuartzCore/CAMetalLayer.h>` is imported (the umbrella QuartzCore header pulls in
CoreImage → CoreVideo → OpenGL headers that collide with the engine's GL types).

## Verified on

Apple M1 Pro, macOS 26.5.2, arm64, 1280×720 windowed, Metal-only builds
(`USE_SYSTEM_VULKAN=OFF`, `SS_METAL_PROTOTYPE=ON`):

- **TFE** — recorded demo `auto-demo0001` reaches the Oasis flyover (scene geometry,
  textures, water, sky, transparency). A direct
  `+level Levels/06_Oasis.wld` run reaches first-person Oasis gameplay with the HUD,
  weapon, crosshair, health/ammo panels. Captures:
  [flyover 1](../screenshots/metal/tfe-oasis-flyover-1.png),
  [flyover 2](../screenshots/metal/tfe-oasis-flyover-2.png),
  [water](../screenshots/metal/tfe-oasis-water.png),
  [HUD](../screenshots/metal/tfe-oasis-hud.png).
- **TSE** — recorded demo `auto-demo0001` reaches the TechTest area (jungle, temple,
  stone geometry, sky). Captures:
  [1](../screenshots/metal/tse-techtest-1.png),
  [2](../screenshots/metal/tse-techtest-2.png),
  [3](../screenshots/metal/tse-techtest-3.png).
- `otool -L` on the Engine dylib lists `Metal.framework`, `QuartzCore.framework`,
  `Foundation.framework` and **no** `libvulkan` / MoltenVK. The Metal-only build does not
  compile the Vulkan sources.
- A run with the Metal API Validation layer enabled produced no validation errors or
  assertions once the initial bugs were fixed; the instrumented run was rendering about
  60 frames per second at 1280×720. This is not a benchmark.
- The menu/state plumbing, SDL_METAL window creation, canvas open/close/resize and
  Metal-only API list were exercised by these runs.
- Fullscreen smoke: TFE `+level Levels/06_Oasis.wld` with `sam_bFullScreen=1` rendered
  fullscreen at the display's 2560×1440; the Netricsa screen was closed with Esc and the
  first-person HUD, weapon and crosshair were visible.
  Capture: [fullscreen HUD](../screenshots/metal/tfe-oasis-fullscreen-hud.png).

### Not implemented / limits of the prototype

- No occlusion queries (the lens-flare visibility check returns not-visible, like the
  Vulkan port on Apple Silicon). No clip planes (mirrors/custom clips, same as Vulkan
  port), no truform, no texture LOD bias, no gamma/brightness adjustment.
- No MSAA and no render-to-texture / shadow-map render passes. One frame in flight;
  `waitUntilCompleted` every frame — correctness first, not tuned for performance.
- 2D points, 3D lines without index lists and `GrabScreen` are no-ops (same as the Vulkan
  port); only axis-aligned 2D lines are drawn.
- Windowed (1280×720) and one fullscreen smoke at 2560×1440 were tested. A full
  playthrough, long sessions, other Macs and other macOS versions are not verified for
  the Metal prototype.
- The prototype is not wired into the installer or the app bundles; `main` and the
  installer stay Vulkan.
