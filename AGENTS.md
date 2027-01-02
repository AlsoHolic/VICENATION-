# VICE NATION — Development Rules (`AGENTS.md`)

Permanent engineering rules for all contributors and AI coding sessions working on **VICE NATION** (*Solara Bay*).

## 1. Engine, Branch & IP Rules
- **Engine:** Godot **4.8-stable** (`GDScript`, Mobile Vulkan renderer on Android/Linux; `gl_compatibility` on Web export).
- **Primary Development Branch:** `dev/vice-nation-upgrade`. **Never commit, push, or force-push directly to `main`.**
- **Original IP Only:** All city districts, characters, vehicles, signage, dialogue, shaders, textures, and audio must remain 100% original (*Solara Bay*). Zero GTA / Rockstar names, logos, assets, or copyrighted media.
- **Asset Licensing:** Record any new asset source and license in `ASSETS.md`. Prefer procedural or verified CC0 assets.
- **Preserve Existing Work:** Do not restart the project from scratch or discard working systems. Isolate scratch files and never commit `builds/`, `dist/`, or `.agents/teamwork/`.

## 2. GDScript & Scene Architecture
- **Strict Type Safety:** Godot 4.8 treats inferred-from-Variant warnings as errors. Explicitly type loop variables (`for wx: float in ...`), `weakref()` results (`var ref: WeakRef = weakref(obj)`), and typed arrays (`Array[Vector2]`).
- **Canonical World Data:** `CityData` (`scripts/core/city_data.gd`) is the single source of truth for district bounds, roads, intersections, shop layouts (`get_shop_layout()`), building footprints (with `yaw`), A* road routing, and `get_safe_offroad_pos()`. Minimap, FullMap, InteriorsManager, BuildingFactory, TrafficManager, and MissionManager must read from `CityData` rather than hardcoding parallel coordinates.
- **Single-Owner UI Signals:** UI controls (`TouchControls`, `GameHUD`, `FullMapOverlay`, `GameMenus`) emit semantic signals only. Do not mutate gameplay state directly *and* emit a signal for the same button press, and do not use `call_group()` to duplicate signal handlers wired in `scripts/main.gd`.
- **Interiors & Coordinate Isolation:** Interior rooms live off the main island (`x >= 2200`). Never feed raw interior coordinates into district lookup or police wanted logic — always call `GameState.get_world_player_pos()` / `GameState.sync_district_now()`.
- **Audio Buses:** Route audio through `assets/audio/audio_bus_layout.tres` (`Master`, `Music`, `SFX`, `Ambience`, `Vehicle`, `UI`). Call `ProcAssets.stop_all_sfx()` during test teardown to prevent Dummy-driver exit leaks.
- **Android Landscape Touch First:** Keep touch controls strictly disjoint (left joystick vs right camera drag), respect `DisplayServer.get_display_safe_area()`, and ensure all on-foot and vehicle buttons fit inside `800x480` without overlapping.

## 3. Verification Commands
Always run and inspect logs after editing scripts, scenes, or shaders:

```bash
# 1. Headless editor import & parse check
godot4 --headless --path . --editor --quit

# 2. Full automated test suite
godot4 --headless --path . res://tests/TestRunner.tscn

# 3. 11-shot Vulkan software smoke capture (Linux without GPU)
VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json \
  xvfb-run -a -s "-screen 0 1280x720x24" \
  godot4 --audio-driver Dummy --path . \
  --rendering-method mobile --rendering-driver vulkan \
  -- --smoke-shot=/tmp/vn_shots

# 4. Android debug APK export + signature check
mkdir -p builds
godot4 --headless --path . --export-debug "Android" builds/vice_nation.apk
apksigner verify --verbose builds/vice_nation.apk

# 5. Web export (creates dist/.gdignore outside Vercel)
bash scripts/vercel_build.sh
```

Never claim a build, test, screenshot, deployment, or physical-device check succeeded without verifying the actual output.
