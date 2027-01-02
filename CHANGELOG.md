# VICE NATION — Changelog (`CHANGELOG.md`)

All notable changes on branch `dev/vice-nation-upgrade` (preserving `origin/main` at `266e98a`).

## Unreleased — M7 Performance & Smoothness Optimization Pass
- **Vehicle Batching (`scripts/vehicles/vehicle_mesh_factory.gd`, `scripts/vehicles/vehicle_controller.gd`):** Merged 9-part wheel assemblies into 1 cached multi-surface `ArrayMesh` per `(radius, width)`; batched static `PrimitiveMesh` chassis parts into `MergedChassisBody` (shadow caster) + `MergedChassisDetails` (non-shadow) while keeping custom sculpted `ArrayMesh` shells, `body_mat` paint, and dynamic lights/indicators intact (`108.7 -> ~16` meshes/car); added distance-gated dynamic `SpotLight3D` beams (`<=55m` or player-driven), cached surface-type lookups (`0.25s`), and `16 Hz` distant wheel spin.
- **Character Batching & Shared Materials (`scripts/player/human_rig.gd`, `scripts/npc/npc_actor.gd`):** Clamped primitive sphere/capsule/cylinder tessellation, shared static palette & weapon materials across NPCs (`NpcManager` unique mats `496 -> 1` reported on direct overrides), batched static bone/accessory/weapon `MeshInstance3D`s (`119 -> 39` meshes/NPC, Player `73 -> 8` shadow casters), switched damage flash to a safe shared `material_overlay`, and added `20 Hz`/`10 Hz` distance-LOD physics ticking for distant peaceful NPCs.
- **Rendering, Sky, Water & Probes (`scripts/world/environment_ctrl.gd`, `shaders/sky_tropical.gdshader`, `shaders/water.gdshader`, `scripts/core/city_data.gd`):** Switched sky to `PROCESS_MODE_INCREMENTAL` with `RADIANCE_SIZE_64` on Low/Medium, cached `is_gles3`, throttled atmosphere/lamp shader pushes, replaced continuous probe re-bake timers with staggered phase/weather-triggered bakes (`Medium` keeps 2 active district probes, all 6 mounted), cut cloud FBM from 4 to 3 octaves + single-octave self-shading, replaced finite-difference water normals with analytical derivatives, and tuned `Medium` preset to `render_scale: 0.85, msaa: 0`.
- **World Geometry & Shadows (`scripts/world/city_terrain.gd`, `scripts/world/building_factory.gd`, `scripts/world/interiors.gd`):** Reduced terrain/collision grid (`180x184 -> 112x114`) and ocean `PlaneMesh` (`120x120 -> 64x64`), reduced under-deck boardwalk piling segments (`64 -> 8`), disabled shadows on flat ground/roads/sidewalks/lots/railings/pilings/streetlamps and small `MultiMesh` props (benches, hydrants, trash bins), and disabled processing on hidden interior rooms.
- **UI & Camera (`scripts/ui/minimap.gd`, `scripts/ui/full_map.gd`, `scripts/ui/hud.gd`, `scripts/player/player.gd`):** Precomputed rotated building footprints, cached boat markers (`0.35s`), throttled minimap redraws (`20 Hz` or player movement without redrawing static outer bezel), full-map idle pulse (`12 Hz`), HUD distance/telemetry (`10 Hz`/`20 Hz`), gated reticle redraws, and switched camera follow/FOV/shoulder blending to frame-rate-independent exponential damping (`1.0 - exp(-k * dt)`).
- **Measured Gains (`1280x720` Vulkan `llvmpipe`):** `draw` calls `2,872 -> 801` (day) / `2,407 -> 640` (night rain); `shadow_casters` `6,661 -> 1,453`; `mesh_instances` `11,131 -> 4,485`; `total_nodes` `16,374 -> 9,728`; `avg_ms` `1,566.5 -> 841.7 ms` (day) / `3,475.3 -> 992.6 ms` (night rain); `max_ms` spike `8,062.6 -> 1,614.8 ms` (day) / `24,485.8 -> 2,188.4 ms` (night rain); `mem_static_mb` `204.3 -> 176.2 MB`.

## `3ece6a2` — M6 Visual QA Polish & Delivery Docs
- **Vehicles (`scripts/vehicles/vehicle_mesh_factory.gd`):** Corrected inverted X-axis rake angles on windshields, rear glass, and A/C-pillars across sedan, sports, truck, boat, SUV, van, and delivery bodies; fixed wheel-arch segment tangent angles (`ang` instead of `-ang`) and thickness (`0.055`).
- **Ocean Shader (`shaders/water.gdshader`):** Added zero-depth guard (`water_depth < 0.04` -> `8.0`) for Reverse-Z/software rasterizers, capped `foam_distance` at `1.25`, and softened surf/crest foam and Fresnel blend so coastal shallows render turquoise rather than white.
- **Materials (`scripts/core/proc_assets.gd`):** Softened `plaza_stone` grid contrast and `concrete` bump/scale; deepened and warmed coastal `sand`.
- **World & Interiors (`scripts/world/building_factory.gd`, `scripts/world/interiors.gd`):** Moved boardwalk trash bins off the pier centerline to `x = 345.6` beside the railing; replaced oversized `EXIT TO STREET` box with a glass exit door and proportioned header transom.
- **HUD & Harness (`scripts/ui/hud.gd`, `scripts/main.gd`):** Wrapped toast timer card capture in an explicitly typed `WeakRef` (`var card_ref: WeakRef = weakref(card)`) to eliminate freed-lambda errors and satisfy Godot 4.8 strict typing; raised `MenuCamera` orbit (`r=215, y=88`) clear of downtown towers; shortened `settle_frames` to `2.0`, snapped player to `dealer` doorway before entering in shot 4, and called `player._update_camera(0.8)` after each harness teleport.
- **Docs:** Added `AGENTS.md`, `STATUS.md`, `CHANGELOG.md`, `TESTING.md`; fixed `shaders/foliage_wind.gdshader` reference in `ASSETS.md`.

## `b57a8a0` — M5 Gameplay Integration, Cameras, Audio & Anti-Exploits
- Ordered `building_factory.build_world()` before `city_terrain.build_world()` so palms respect all 137 footprints; removed duplicate `sim_time += delta`.
- Added `AmbienceController` mixing 6 looping ambience beds on the `Ambience` bus with `_exit_tree()` cleanup; GPS auto-clear `<14m`; quality-preset `ChunkStreamer` draw distances (`420/640/820/1050m`).
- Upgraded `player.gd`: `SpringArm3D` & wall-guard exclusion of occupied vehicle RID, First-Person mode hiding head attachment, per-vehicle camera profiles & seat transforms, aim shoulder wall check, blocked touch left-click gunfire leak, magazine reload from `mag_ammo_by_weapon`, surface-matched footsteps + jump/land SFX, Wasted hospital fee + `trigger_heal()`, `KEY_V` camera toggle.
- Added gunshot witness & `mission_enemy` exemption (`projectile_pool.gd`), petrol station refueling/mart & duplicate/discount guards (`shop_system.gd`), `get_world_player_pos()` (`wanted_system.gd`), safe off-road portals for M1–M10 + M6 sports / M9 boat checks (`mission_manager.gd`), safe off-road drops (`job_manager.gd`), and `ProcAssets.stop_all_sfx()`.
- Expanded `--smoke-shot=` harness to 11 views; added `tests/unit/test_m5_gameplay.gd` (`284 PASSED, 0 FAILED`).

## `a50af12` — M4 Single-Owner UI, Responsive Touch Controls & Canonical Maps
- Added `GameState.is_aiming` and enforced single-owner UI signal wiring across `touch_controls.gd`, `hud.gd`, `full_map.gd`, and `menus.gd`.
- Rebuilt `touch_controls.gd`: strictly disjoint joystick/camera zones, `DisplayServer.get_display_safe_area()` insets, compact `800x480` scaling, `sync_toggles()`, desktop drag look, `RELOAD`/`HEAL`/`CAM`/`LIGHTS` buttons.
- Updated `hud.gd` (reticle gated to `is_aiming`, toast cap `2`, indoor district banner suppression, touch-aware prompts, dialogue input blocking).
- Rebuilt `minimap.gd` & `full_map.gd` on canonical `CityData` rects with secondary/Outer Cay roads, parks, parking lots, rotated building footprints, A* route, active vehicles/boats, `"P"` petrol glyph, legend, and label de-overlap.
- Updated `menus.gd` with scrollable responsive Main Menu & Pause modal, 6 audio bus sliders, Camera Mode toggle, and `SaveSystem.save_settings()`.
- Added `tests/unit/test_m4_ui_maps.gd` (`269 PASSED, 0 FAILED`).

## `96dcc00` — M3 HumanRig, Vehicles, Pooling, Traffic Signals & NPC AI
- Advanced `GameState.sim_time` for unified traffic signals; updated `human_rig.gd` (shared static material cache, slimmed armor vest, `athletic`/`exec` outfits, `set_head_visible()`, one-shot actions).
- Added turn indicators, gauges, shifter, `suv`/`van`/`delivery`/`bus` meshes (`vehicle_mesh_factory.gd`), pooling reset (`reset_for_pool()`), yellow-light stop, intersection turns, pedestrian yield, `get_driver_lean_basis()`, `get_camera_profile()`, `refuel()`, and `Vehicle`-bus audio (`vehicle_controller.gd`).
- Updated `traffic_manager.gd`, `npc_actor.gd`, `npc_manager.gd`; added `tests/unit/test_m3_actors_vehicles.gd` (`240 PASSED, 0 FAILED`).

## `7661c0c` — M2 Architecture Kit, 9 Shop Buildings, Petrol Station & Interiors
- Added `scripts/world/arch/arch_kit.gd` and upgraded `building_factory.gd` with 9 bespoke exterior shops (including `Shop_petrol_station`), `PalmsRecreationPark`, and 137 registered building footprints with `yaw`.
- Upgraded `city_terrain.gd` with secondary roads, parking lots, bay stall markings, drain covers, open boardwalk railings, broadleaf trees (`MultiMesh`), and 5 bus shelters.
- Rebuilt `interiors.gd` with 9 richly furnished rooms derived from `CityData.get_shop_layout()`.
- Added `tests/unit/test_m2_world.gd` (`219 PASSED, 0 FAILED`).

## `85cd5df` — M1b/M1c Core Data Contracts, SaveSystem v2, PBR+AO & Audio
- Upgraded `city_data.gd` (canonical rects/routes, `petrol_station`, `suv`/`van`/`delivery`/`bus`, outfits, footprint registry, A* routing, `get_safe_offroad_pos()`).
- Upgraded `game_state.gd` & `save_system.gd` to schema v2 with 6 audio bus volumes, `apply_audio_volumes()`, `camera_mode`, and standalone `user://settings.cfg`.
- Upgraded `proc_assets.gd` to 256px PBR+AO textures, 20 new SFX, and 6 looping ambience beds; routed `radio_system.gd` to `Music` bus.
- Updated `shaders/water.gdshader`, `shaders/sky_tropical.gdshader`, and `environment_ctrl.gd` (6 district `ReflectionProbe`s + interior fog isolation).
- Added `ASSETS.md`, test auto-discovery (`tests/run_tests.gd`), `test_m1_contracts.gd`, and `test_m1_rendering_audio.gd` (`183 PASSED, 0 FAILED`).

## `ac7d849` & `0cff5b3` — M1a Environment, Audio Layout & Portable Exports
- Added `.agents/environment.json`, `assets/audio/audio_bus_layout.tres` (6 buses), `scripts/vercel_build.sh` (with `dist/.gdignore` outside Vercel), `export_presets.cfg`, `.gitignore`, and `.github/workflows/build-apk.yml` (`dev/**` trigger).
