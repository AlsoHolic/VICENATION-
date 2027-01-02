# VICE NATION — Testing & Export Verification (`TESTING.md`)

All results below were produced on Linux (`Godot Engine v4.8.stable.official.6b1d9928d`, Android SDK build-tools `36.1.0`, OpenJDK `21`, Vulkan `1.4.318` `llvmpipe` software renderer) on branch `dev/vice-nation-upgrade`.

## 1. Headless Editor Import & Automated Test Suite
Command:
```bash
godot4 --headless --path . --editor --quit
godot4 --headless --path . res://tests/TestRunner.tscn
```
Result (post-M6 visual polish pass):
- Editor import & GDScript parse: **exit code 0**, zero parse/compile errors.
- Test suite (`tests/TestRunner.tscn`): **`=== RESULT: 284 PASSED, 0 FAILED ===`** (exit code 0).
  - Core/world/save/gameplay integration suites inside `tests/run_tests.gd`
  - `tests/unit/test_m1_contracts.gd`
  - `tests/unit/test_m1_rendering_audio.gd`
  - `tests/unit/test_m2_world.gd`
  - `tests/unit/test_m3_actors_vehicles.gd`
  - `tests/unit/test_m4_ui_maps.gd`
  - `tests/unit/test_m5_gameplay.gd`
- Expected warnings observed:
  - `WARNING: SaveSystem: invalid save JSON at user://test_m1b_save.json` (intentional corrupted-save recovery test).
  - `WARNING: 6 ObjectDB instances were leaked at exit` (Dummy audio driver shutdown warning; zero test failures).

## 2. Vulkan Mobile Renderer Screenshots (`1280x720`)
Command:
```bash
VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json \
  xvfb-run -a -s "-screen 0 1280x720x24" \
  godot4 --audio-driver Dummy --path . \
  --rendering-method mobile --rendering-driver vulkan \
  -- --smoke-shot=<output_dir>
```
Result: **exit code 0**, `SMOKE_SCREENSHOTS_COMPLETE`, all 11 PNGs generated (`err=0 size=1280x720`, ~7.3 MB total) and visually inspected:
- `01_main_menu.png` (512 KB) — Clear elevated skyline orbit, clean Main Menu panel, protagonist/quality/touch selectors.
- `02_downtown_player.png` (651 KB) — Balanced plaza stone, downtown towers, blue sedan with fixed rake & wheel arches, clean HUD & minimap.
- `03_sunset_rain_driving.png` (638 KB) — Wet-surface rain sunset driving view of Dorado GT with glowing lights & vehicle telemetry pill.
- `04_beach_boardwalk.png` (758 KB) — Clear pier mouth (no blocking bin/bench), open railings, twin benches, wood plank deck, warm sand & horizon.
- `05_shop_interior.png` (865 KB) — Dealership turntable showroom, `QuadMesh` signs (`PALMA SUV $7600` crisp; header shows `"SOLARA AUTO GALLER"` due to 18-char clamp).
- `06_touch_aim_downtown.png` (756 KB) — Disjoint touch joystick/buttons, aim reticle visible, no button overlap.
- `07_full_map.png` (190 KB) — Canonical tactical map, rotated building footprints, A* route, legend, side-job/venue drawer.
- `08_night_downtown.png` (699 KB) — Night lighting, starry sky, warm lit tower windows, no overexposure.
- `09_first_person.png` (684 KB) — First-person eye view clear of player head/shoulders/torso (`spring_arm.position.z = -0.26`).
- `10_petrol_station.png` (817 KB) — Drive-under canopy with columns aligned onto pump islands, wide open doorway sightline, `FUEL 93 $85` sign.
- `11_recreation_park.png` (812 KB) — Player grounded cleanly on central park cross-path, basketball court, soccer turf & goals, playground, palms & suburbs.

## 3. Android Debug APK Export & Verification
Command:
```bash
mkdir -p builds
godot4 --headless --path . --export-debug "Android" builds/vice_nation.apk
/opt/android-sdk/build-tools/36.1.0/apksigner verify --verbose builds/vice_nation.apk
sha256sum builds/vice_nation.apk
```
Result:
- Exit code: **0**
- File: `builds/vice_nation.apk` (gitignored)
- Size: **`28,561,289` bytes** (`28M`)
- SHA-256: **`8ff59e8d74323c3d19210fec83ca43b809c3b9a4fb4d6011c4f05643ca4d7c98`**
- Signature: **Verified** (`APK Signature Scheme v2: true`, `v3: true`, `Number of signers: 1`, debug keystore `androiddebugkey`)
- Architecture: **`arm64-v8a`** (`lib/arm64-v8a/libgodot_android.so`, `lib/arm64-v8a/libc++_shared.so`)
- Packaged contents: `AndroidManifest.xml`, `assets/scripts/**/*.gdc`, `assets/shaders/*.gdshader`, `assets/.godot/exported/.../*.scn` and `audio_bus_layout.res`
- Bloat check (`^assets/(dist|builds|\.agents)/`): **0 entries**

## 4. Web Export Verification
Command:
```bash
bash scripts/vercel_build.sh
```
Result: **exit code 0**, `VICE NATION Web export ready: .../dist/index.html`:
- `dist/index.html`: `5,441` bytes
- `dist/index.pck`: `782,940` bytes
- `dist/index.wasm`: `32,012,415` bytes
- `dist/index.js`: `282,807` bytes
- `dist/.gdignore`: present (0 bytes) to isolate `dist/` from Godot scans outside Vercel.

## 5. Untested Items
- Physical Android handset installation, touch latency, Vulkan driver compatibility, audio output, and 60 FPS Medium performance profiling (no physical device available in remote VM).
- Extended manual end-to-end playthrough of all 10 missions and all 3 side jobs.
