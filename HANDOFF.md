# HANDOFF - turf-editor map3d island CLEAN REBUILD - 2026-12-10
## Task / goal
Clean rebuild of the 3D island map, steps 1-6: 1 stream gate, 2 repull absent resources + props P2/P7, 3 look (grey clay, glass, ground P1, P3/P4 walls, P6 roads), 4 rip-out list, 5 full bake + gate, 6 deliver (exe path, what to zoom/click, screenshots incl. P1-P7 re-shots in `deliver\map3d-island`, honest flaw list). Never declare done before Po has looked.
## State
- DONE step 0: exe probe hook. `TURF.exe -- --turf-probe <abs.gd> [args] [--turf-probe-timeout s]`; the probe's `run(main,args)` returns the exit code; the watchdog exits 124.
- DONE step 1 (local commits dcb2383, 3751511, d473cb0): quadtree stream with prefetch, 0.5 s dither cross-fade, double-sided skirts, loading screen preloads 40M tris; shadows fade in from zoom 1 to 2 and are off in the overview (Po: "much better").
- Step 2 NOT DONE: Sonnet session `map-step2` was stopped. Its ingest (`AIScratch\turf-editor\ingest2.ps1`) died at batch 34/193 (4,440 reduced). 3 orphan sixng.exe (PIDs 15780, 16396, 22144) were left for Po to close. Full cold-start spec for another AI: `HANDOFF-MAP-STEP2.md`.
- PENDING steps 3-6.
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
