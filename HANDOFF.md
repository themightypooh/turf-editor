# HANDOFF - turf-editor map3d island - 2026-12-11 08:20
## Goal
3D island map in TURF (Godot 4.7.2). Po (08:15): "wrap it up, focus on other areas of the map". Island trees/zoom/perf pass is CLOSED. Branch claude/island-map-tasks. Older detail: HANDOFF-MAP-PLAN-2026-12-10.md, evidence/2026-12-11-retopo/RESULTS.md.
## State (all true now)
- FULL bake: AIScratch\turf-editor\full\map3d\island. Do NOT rebake without Po's go.
- Desktop TURF.lnk -> AIScratch\turf-editor\full\build\TURF.exe, exported 08:01 with everything below.
- 9e57209 Zoom-out cap: island min zoom = PERSPECTIVE_ZOOM 0.66 (`ISLAND_MIN_ZOOM` in app/map3d.gd); no full-island overview any more. Shot: evidence/2026-12-11-finish/zoom_cap_limit.png.
- Fake far trees (Po OK'd fakes for TREES ONLY, never buildings/ground): at runtime the real leaf-card tree models are rendered to a 5x5 colour+normal atlas (55 deg pitch, `Foliage.capture`, app/map3d_foliage.gd). Far tiles draw camera-facing 2-tri cards with per-instance tint, and a 0.4 s complementary dither crossfade (`card_fade`) into the real trees (`Scenery.step/apply_lod`, app/map3d_scenery.gd). Far tiles now show every plant, not the canopy subset. Shots: evidence/2026-12-11-finish/fake_trees_park_z1.5.png, _z4.png.
- Gate 08:06 exit 0: holes 0, pops 0, unsettled 0. p95 ms (rep1): cap/overview 12.9, z0.7 9.5, z3 32.2 (max spikes ~100). Before this pass: overview 67.7, z0.7 64.6, z3 56.7.
## Map selection -> editing (2026-12-11 08:55, DONE)
- Debug pins on click removed. Left click = pink ring (Decal, ground/roofs only) + bottom bar (S/M/L/XL 20/40/80/150 m, placements count, Edit area). Right click / X / Esc clears. Edit area -> AreaLoad overlay -> editor (app/area_load.gd, shared with AreaOpen). Selection is a circle; AreaIndex.load_near loads by distance, so the ring matches.
- Desktop full\build is laid out like a user install: TURF.exe + sixng.exe + TURF-index.zip (built by tests/build-index-pack.gd into build\, gitignored). Probe select\select_probe.gd run4: FAILS 0, area ready 8.3 s.
## Not done (Po closed it)
- Step 3 perf: shadow pass draws ~2x the visible prims (31M vs 16.7M at park_z1.5), so cut shadow casters (far tiles/props, shorter max distance). Main-thread `_upload`/MultiMesh build spikes 40-170 ms while zooming: spread over frames with a ms budget (app/map3d_quadtree.gd). z3 spikes remain.
- Water checkerboard FIXED: sea-level harbour water planes baked into the building payload (WATER_SHALLOW, y~0.5) were lit over the ground ocean in tile pieces. map3d_blocks.gdshader now discards that colour below y 2 m; raised pools keep theirs. Proof: evidence/2026-12-11-finish/water_checker_before_after.png. Gate rep0 holes 0 pops 0; rep1 not run (one exit crash 0xC0000005 after rep0 - unclear, rerun gate once when TURF is closed).
- Probe flake: card_probe sometimes logs nothing and times out at startup (2 of 4 runs); a rerun works.
- `TURF_CARD_ATLAS` env var dumps the atlas PNGs (debug hook, harmless).
## How to test
- `AIScratch\turf-editor\full\regate.ps1` (export, copy to full\build, gate; RESULT in full\full.log). STOPs if Po's TURF has the exe locked: ask Po to close it, never kill it.
- Trees: `evidence\gate\run_probe.ps1 -Exe <full\build\TURF.exe> -Probe AIScratch\turf-editor\cards\card_probe.gd -Out cards\<name>`.
## Rules
Never touch map3d\island in the repo. No full bake without Po's go. Never commit bake output, exe, or images over 5 MB; no user name or C:\Users path in commits. Kill only processes you started (--turf-probe). Re-export after any code change. Commits end with Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>.
## Release plan (Po decided)
Pre-baked map pack as a separate download; later release-format pass (meshopt+zstd, baked AO), ~1-1.5 GB. Memory: project-release-plan.md.
