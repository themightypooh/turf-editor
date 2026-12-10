# HANDOFF - turf-editor map3d island CLEAN REBUILD - 2026-12-10
## Task / goal
Clean rebuild of the 3D island map, steps 1-6: 1 stream gate, 2 repull absent resources + props P2/P7, 3 look (grey clay, glass, ground P1, P3/P4 walls, P6 roads), 4 rip-out list, 5 full bake + gate, 6 deliver (exe path, what to zoom/click, screenshots incl. P1-P7 re-shots in `deliver\map3d-island`, honest flaw list). Never declare done before Po has looked.
## State
- DONE step 0: exe probe hook. `TURF.exe -- --turf-probe <abs.gd> [args] [--turf-probe-timeout s]`; the probe's `run(main,args)` returns the exit code; the watchdog exits 124.
- DONE step 1 (local commits dcb2383, 3751511, d473cb0): quadtree stream with prefetch, 0.5 s dither cross-fade, double-sided skirts, loading screen preloads 40M tris; shadows fade in from zoom 1 to 2 and are off in the overview (Po: "much better").
- DONE steps 2-3 (commit 2916470, details in `HANDOFF-MAP-PLAN-2026-12-10.md` "Execution"): ingest 23,036/23,055 found, prop filter reach >= 0.75 m, region rebake 716 MB, all-grey clay #C8C4B8, glass 3 variants (Po to pick; `step3\glass_variants_side_by_side.png`). Ground 8 px/m and P6 NOT landed (report-only). Outskirts = only coarse L0 nodes baked there; full bake is the fix.
- 2026-12-10 ~16:00 Opus check session: desktop `TURF.lnk` -> `AIScratch\turf-editor\exe\build\TURF.exe` (3:15 PM, newest code + region bake 3:14 PM). Look-check probe `AIScratch\turf-editor\check-20261210\` (10 views). Po looking himself next.
- 2026-12-10 late, variants+cost session: sheets in `AIScratch\turf-editor\variants-20261210\` (sheet1 building colour, sheet2 ground, sheet4 water OK; sheet3 glass INVALID: bake has almost no glass, 2_39_43 glass 6.5% of tris, 2_38_42 0.5%; curtain walls baked as opaque clay -> fix 4 must reclassify glass in the bake first). Cost: format B (indexed, 16-bit pos) 11 B/tri VRAM vs 60 today, ~4.7 GB VRAM whole island at full detail; impostors rejected.
- 2026-12-10 ~16:40 GLASS FIX (fix 4) DONE, code only: curtain walls use shader `standard_2lyr_interior` (and other `*_interior` / `standard_glass*` shaders; vehicles excluded). Their class is "opaque", so they baked as clay because glass came only from alpha BLEND. `cache.rs` `is_window_shader` now sends them to LAYER_GLASS, and the cache magic is TMC4 (TMC2/3 still read, but ingest re-pulls them, so the full bake re-pulls ~100k files, about 1.5 h at 4,197 per 230 s). Patch bake (scratch `AIScratch\turf-editor\glass-patch\`, region -100,-950,0,-850, 286 nodes, 301 s) changed glass share from before to after: node 2_39_43 6.5%->9.8%, 1_19_21 8.2%->24.8%, 1_18_20 2.1%->15.1%, 0_9_10 2.3%->9.9%. Total tris unchanged. cargo test passes 34/34. The new `variants-20261210\sheet3_glass.png` is valid and shown to Po. PICKS PENDING (glass, building colour, ground, water, asked one at a time); Po has not answered yet.
- PENDING steps 4-6. Po grilled 2026-12-10 evening: "Final bake spec" in HANDOFF-MAP-PLAN-2026-12-10.md is binding (5 baked fixes + outskirts proof patch, then one full bake).
## Decisions + why
- SSE_PX 6 (was 12): detail swaps sooner, so less visible change per swap.
- PREFETCH 0.4, FADE_S 0.5: children load before they're needed; the dither cross-fade hides the swap. Leavers stay until all arrivals have fade >= 1 (an earlier leaver-hide bug caused 90 hole frames).
- Preload 40M tris (4.7 GB VRAM of 8 GB): Po wants the loading screen to load everything; zooming never waits on the disk. The full island (~10x the region) won't fit, so the rest streams.
- Shadows are off in ortho/overview: the ortho camera sits up to 46 km up, so a 2600 m shadow range swept in from one edge, and tiny buildings cast smudges. Bias 0.02 / normal bias 0.5 (was 0.035 / 1.1) because shadows were detached from the bases.
- Coarse levels drop small buildings, so they appear on zoom. Fix in the step 5 bake: keep every building (simplified) in the coarse levels.
## Proof (step1-h gate: exe, 5 reps, zoom path + cold z8 jump)
hole_frames 0, settle_px 0, open_px 0, pops 0, fallback_frames 0, unsettled 0; p95 ~17 ms (out_overview 21.4); load 4.8 s; 466/466 nodes resident; 39,236,692 tris; VRAM 4668 MB; cold jumps settle in ~0.82 s. Motion video: `deliver\map3d-island\zoom-motion.mp4` (23 s, before the shadow fix).
## Next step
Whoever takes step 2 follows `HANDOFF-MAP-STEP2.md`. Then Opus verifies: count the ids in `AIScratch\turf-editor\absent_ids.txt` that have `build\map\cache\<offset>.tmc`, look at the P2/P7 before/after screenshots, and check the commit diff. Then step 3.
## Tools / paths
- Export: `AIScratch\turf-editor\gate\export.ps1` -> `AIScratch\turf-editor\exe\build\TURF.exe`. Region bake: `AIScratch\turf-editor\exe\map3d\island` (format 4, 466 nodes, 521 MB).
- `gate\run_probe.ps1` (Probe, Out, TimeoutSec, Extra; hard-kill), `gate\step1_probe.gd` (gate), `gate\motion_probe.gd` + `gate\record.ps1 -Out <dir>` (ffmpeg gdigrab 60 fps real-time video; diff via tblend+signalstats).
- Absent ids: `AIScratch\turf-editor\absent_ids.txt` (23,055 `levels.rpf@<offset>`); cache `build\map\cache\<offset>.tmc` (79,781 files).
- Ingest: `tools\airport-map --map-ingest D:\POOH6 C:\Users\themi\Tools\sixng-extractor\sixng.exe <work> build\map <absent_ids.txt>`. Earlier runs aborted (EXIT=-1): run it in the background with a hard timeout and a log.
## Rules
Local commits only, never push. Kill only TURF processes you started; hard timeout on every exe run. Logs/screenshots go to `AIScratch\turf-editor`. Backups only via `Tools\housekeeping\backup.ps1`. Don't touch repo `map3d\island`. No full bake until step 5. Never list the tree recursively without a filter. Prefer tokensave. Asset work: POOHS_ASSET_STANDARDS.md. Questions to Po: multiple choice, one at a time.
## Peer log
- 2026-12-10 Opus (local_140f…/this): steps 0-1 + shadow fix done; step 2 handed to Sonnet `map-step2` (stopped); separate AI handoff `HANDOFF-MAP-STEP2.md` written.
