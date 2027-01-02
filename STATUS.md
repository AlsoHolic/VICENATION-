# VICE NATION — Implementation Status (`STATUS.md`)

**Branch:** `dev/vice-nation-upgrade` (base `origin/main` preserved untouched at `266e98a`)  
**Engine:** Godot `4.8.stable.official.6b1d9928d` (`Mobile` Vulkan on Android/Linux; `gl_compatibility` on Web)  
**IP:** 100% original *Solara Bay* world, characters, vehicles, signage, shaders, and synthesized CC0 audio.

## 1. Completed & Verified Systems
| Area | Status | Evidence / Commit |
| --- | --- | --- |
| **M1a — Environment, Exports & Audio Buses** | Complete | `ac7d849`, `0cff5b3` — 6-bus `audio_bus_layout.tres`, `export_presets.cfg`, `scripts/vercel_build.sh`, `.github/workflows/build-apk.yml` (`dev/**` trigger), `.agents/environment.json`. |
| **M1b — Core Data & SaveSystem v2** | Complete | `85cd5df` — `CityData` canonical rects/routes/footprints/A*/`get_safe_offroad_pos()`, `GameState` v2 + 6 audio bus volumes + `camera_mode`, `SaveSystem` v2 + standalone `user://settings.cfg` + corrupted-save recovery. |
| **M1c — Rendering, PBR+AO, Shaders & Audio** | Complete | `85cd5df`, M6 — 256px procedural PBR+AO textures, 20+ SFX, 6 looping ambience beds, 3 CC0 radio loops, `sky_tropical.gdshader`, `water.gdshader` (Reverse-Z/software depth guard + restrained foam), `foliage_wind.gdshader`, 6 district `ReflectionProbe`s, interior fog isolation. |
| **M2 — City World, Shops, Park & Interiors** | Complete | `7661c0c`, M6 — `ArchKit`, 9 bespoke exterior shop buildings (including `Shop_petrol_station` with pump-island columns), `PalmsRecreationPark` (with walkable cross-path colliders), 137 registered footprints with `yaw`, secondary roads/parking lots/bay markings/drain covers, open boardwalk railings (clear pier mouth at `z = 210`), 9 furnished interiors with `QuadMesh` neon signs. |
| **M3 — Characters, Vehicles, Traffic & NPC AI** | Complete | `96dcc00`, M6 — `HumanRig` (shared material cache, `set_head_visible()`, outfits), `VehicleMeshFactory` (sedan, sports, suv, truck, van, delivery, bus, bike, boat, taxi, police, swat_suv; corrected windshield/pillar rake & smooth wheel arches), `VehicleController` (`reset_for_pool()`, unified traffic signals, `refuel()`, camera profiles), `TrafficManager`, `NpcActor`, `NpcManager`. |
| **M4 — Single-Owner UI, Touch Controls & Maps** | Complete | `a50af12`, M6 — Disjoint touch joystick/camera zones, safe-area insets, `800x480` responsive buttons (`RELOAD`/`HEAL`/`CAM`/`LIGHTS`), reticle gated to `is_aiming`, toast cap `2` with typed `WeakRef`, indoor banner suppression, canonical `MinimapWidget` & `FullMapOverlay` with A* route and legend, scrollable `GameMenus` with 6 audio sliders & camera toggle. |
| **M5 — Gameplay Integration & Anti-Exploits** | Complete | `b57a8a0` — `AmbienceController` (6 beds), `ChunkStreamer` quality presets (`420/640/820/1050m`), 3P `SpringArm3D` + 1P camera (`z = -0.26` eye offset clears torso), magazine reload, surface-matched footsteps + jump/land SFX, gunshot witness + `mission_enemy` exemption, petrol station refuel/mart, dealer/gun/garage exploit guards, 10 mission world portals + safe off-road drops. |
| **M6 — Visual QA, Exports & Documentation** | Complete | `3ece6a2` — `284 PASSED, 0 FAILED`, 11/11 `1280x720` Vulkan screenshots visually inspected, signed `arm64-v8a` APK & Web `dist/` verified, `AGENTS.md`/`STATUS.md`/`CHANGELOG.md`/`TESTING.md`/`ASSETS.md` created. |
| **M7 — Lag, Stutter & Performance Optimization** | Complete | Draw calls `2,872 -> 801` (day) / `2,407 -> 640` (night rain), shadow casters `6,661 -> 1,453`, meshes `11,131 -> 4,485`, `avg_ms` `1,566 -> 842 ms` (day) / `3,475 -> 993 ms` (night rain), `max_ms` spikes `8.1s -> 1.6s` (day) / `24.5s -> 2.2s` (night rain), `mem_static_mb` `204.3 -> 176.2 MB`, `284 PASSED, 0 FAILED`, zero visual regressions. |

## 2. Minor Known Non-Blocking Issues
- **Backwall signage length clamp:** `ProcAssets.make_sign_material()` truncates labels longer than 18 characters (`scripts/core/proc_assets.gd`), so the 19-character dealership interior header renders as `"SOLARA AUTO GALLER"`.
- **Headless Dummy-audio exit warning:** `TestRunner.tscn` reports `WARNING: 6 ObjectDB instances were leaked at exit` after `284 PASSED, 0 FAILED` (Dummy audio driver teardown timing). Zero script errors or test failures occur.
- **Full-map label proximity:** Near `(0, 0)`, `Bayside Armory`, `DOWNTOWN TOWERS`, and `Tropico Diner` labels sit close together in `07_full_map.png` (legible, minor crowding).
- **Web GLSL runtime test:** Web export bundles cleanly (`dist/index.{html,pck,wasm,js}`), though live browser WebGL2 playback on a deployed host depends on Vercel deploying the branch.

## 3. Untested / Environment-Limited Items
- **Physical Android device testing:** Unavailable inside this remote Linux VM. Touch ergonomics, GPU frame-rate (60 FPS Medium target), thermal behavior, and device-specific Vulkan driver behavior have **not** been tested on a physical Android handset.
- **Live multi-minute human playthrough:** Automated suites cover unit/integration assertions and the 11-shot Vulkan smoke harness captures rendered scenes, but extended manual playthrough of all 10 missions end-to-end has not been performed on hardware.
