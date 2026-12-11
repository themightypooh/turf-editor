# HANDOFF - turf-editor map3d island - 2026-12-11 (paused, Opus session usage cap)
## Goal
Finish the 3D island map in TURF (Godot 4.7.2). Po's eyes are the final verdict. Branch claude/island-map-tasks (pushed to a00f54a). Older detail: HANDOFF-MAP-PLAN-2026-12-10.md, evidence/2026-12-11-retopo/RESULTS.md.
## State (all true now)
- FULL island grid bake DONE: AIScratch\turf-editor\full\map3d\island (5,586 nodes, 6.35 GB, over_budget 0, L2 338M tris). Do NOT rebake without Po's explicit go.
- Committed a00f54a: project.godot global shader buffer 1048576; map3d_quadtree.gd PRELOAD_GROUND_BYTES 2e9 (stopped the VRAM OOM); baker grid fallback when decimation is over budget (TURF_DECIMATE default 0, so no change).
- Gate (step1_probe, exe full\build\TURF.exe): PASS hole 0, pops 0, settled. PERF BAD: p95 up to 129 ms at z3, ~55-60 ms at z0.7/out_z2/overview; ~1,400 nodes resident, 27-65M tris. Po: "running like butt".
- Desktop TURF.lnk -> AIScratch\turf-editor\full\build\TURF.exe (re-exported 06:29 with the UNCOMMITTED tree change below; gate exit=0 on it).
- Zoom-shift via decimating every rung: REJECTED (roots 4.95M > 3M gate, 104 fallbacks, 4.7x bake time). Reverted.
## In progress (UNCOMMITTED, not yet working)
Po's video: trees pop in on zoom. Cause: only L2 nodes have .scenery (L0/L1 none; 1,765 L2 files, 31 MB), so an L1 tile shows no trees, then all arrive with L2.
Change made: `app/map3d_scenery.gd` new `Scenery.merge(parts, offsets)`; `app/map3d_quadtree.gd` `_decode`: for level 1, read the children's .scenery, offset by child.corner - n.corner, merge.
Probe result (AIScratch\turf-editor\trees-pop\after\trees_probe.log, zoom sweep park + Seashell z1-z4): drawn L1 nodes WITH trees still 0 (e.g. park_z1 drawn=[259,16,48] with_trees=[0,0,46]). The fix is NOT taking effect. Foliage also sits at the 3.5M FOLIAGE_TRIANGLE_BUDGET at every zoom, so budget thinning causes pops too.
Suspects to check first: are L1s decoded before the children list is filled; do these drawn L1s' children have scenery_count > 0; does `_upload` attach (only when scenery is non-empty); is the elif reached (it hangs off `if n.scenery_count > 0`).
Also uncommitted: evidence/gate/run_probe.ps1 adds `--position -10000,-10000` so probe windows open off screen (Po complained about windows popping up). Commit it.
## Next steps (in order)
1. Debug the L1 trees (print the parts count in `_decode` for level 1), fix, re-export + gate with AIScratch\turf-editor\full\regate.ps1, then run AIScratch\turf-editor\trees-pop\pop_probe.gd via evidence\gate\run_probe.ps1 -Exe <full\build\TURF.exe> -Out trees-pop\after2. Pass = L1 with_trees > 0 and no foliage-tri jump at the L1->L2 swap. Commit + push.
2. PERF (Po's top complaint): p95 129 ms. Likely main-thread mesh creation/upload and too many resident nodes (~1,400 vs RESIDENT_NODES 360 + pinned). Measure first (where the frame goes), then cap uploads per frame / pin less.
3. Zoom shape shift: ask Po (multiple choice) whether small stuff pops or building outlines jump; cheap options: keep simplified small parts on coarse rungs (rebake, needs go) or lower SSE_PX (runtime only).
## Rules
Never touch map3d\island in the repo. No full bake without Po's go. Never commit bake output, exe, or images over 5 MB; no user name or C:\Users path in commits. Kill only processes you started (Po's own TURF may be running: probes have --turf-probe in the command line). After any code change re-export so TURF.lnk runs it. Commits end with Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>.
## Release plan (Po decided)
Pre-baked map pack as a separate download, encrypted with a key from stable GTA V files ("point TURF at your GTA V folder"). Built in a later release-format pass (compact vertices, meshopt+zstd, baked AO), target ~1-1.5 GB. Memory note: project-release-plan.md.
