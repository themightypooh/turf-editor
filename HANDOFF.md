# HANDOFF - turf-editor map3d island - 2026-12-11 07:10
## Goal
Finish the 3D island map in TURF (Godot 4.7.2). Po's eyes are the final verdict. Branch claude/island-map-tasks. Older detail: HANDOFF-MAP-PLAN-2026-12-10.md, evidence/2026-12-11-retopo/RESULTS.md.
## State (all true now)
- FULL island bake DONE: AIScratch\turf-editor\full\map3d\island (5,586 nodes; L0 266, L1 1064, L2 4256; .scenery only on 1,765 L2). Do NOT rebake without Po's go.
- 2a0a9e3 (pushed): L1 tiles draw their children's trees (`_decode` level-1 branch + `Scenery.merge`). Proof: pop_probe with_trees == should_have at every view (park_z1 16/16 L1, was 0/16).
- Earlier "fix not working" was a stale exe: regate.ps1 copied over a TURF.exe locked by Po's running TURF and failed silently. regate.ps1 now STOPs on a failed or stale copy. If it STOPs, Po has TURF open: ask Po to close it, never kill it.
- Latest commit (tree thinning): `_update_foliage` no longer halves the farthest tiles one by one (1/.5/.25/.125/0). Over budget, the farthest tiles step to FAR LOD, then all FAR tiles share one density `_far_density`, eased at FOLIAGE_EASE_PER_S 0.5/s toward the budget target, floor FOLIAGE_MIN_DENSITY 0.2. Foliage tris now steady at 3.1-3.4M.
- Desktop TURF.lnk -> AIScratch\turf-editor\full\build\TURF.exe, exported 07:04 with all of the above. Gate exit 0: holes 0, pops 0, settled. p95 ms: z0.7 64.6, z3 56.7, z6 25.9, z8 17.0, street 28.9, out_z2 47.3, overview 67.7 (~1,370-1,430 resident nodes, 27-58M tris).
## Po's verdict (07:08)
Trees "still bad": ALL of sparse/tiny, ugly shape/look, and still popping/fading. Also "performs pretty shit when zooming out... want a good balance between fidelity and performance, surely we can have both."
Probe shot AIScratch\turf-editor\trees-pop\after2\park_z1.5.png: parks show few tiny scattered lollipop dots, no canopy read.
## Next steps (in order)
1. TREES look + density: see Scenery.Foliage in app/map3d_scenery.gd (FAR/MID/CLOSE meshes, triangles per species, `_visible`, canopy_count). Idea: a much cheaper FAR tree (few-tri cluster or impostor card) so the 3.5M FOLIAGE_TRIANGLE_BUDGET buys full density and bigger, fuller crowns with varied tint. Show Po one shot before going further.
2. TREES popping: tie density to distance (per-instance fade/size by camera distance in the foliage shader) rather than per-tile counts, so L1->L2 swaps and budget changes are invisible.
3. PERF: measure where the frame goes first (Godot profiler / RenderingServer frame times / draw calls / resident nodes ~1,400 vs RESIDENT_NODES 360 + pinned). Zoom-out (overview 68 ms, z0.7 65 ms) is Po's worst. Suspects: too many resident/drawn nodes and draw calls, main-thread upload, foliage MultiMesh count. Then cap/merge, keep the look.
4. Zoom shape shift (outlines/small stuff): Po picked trees as the worst; revisit only after 1-3.
## How to test
- Re-export + gate: `AIScratch\turf-editor\full\regate.ps1` (export, copy to full\build, step1 gate; RESULT lines in full\full.log).
- Trees: `evidence\gate\run_probe.ps1 -Exe <full\build\TURF.exe> -Probe AIScratch\turf-editor\trees-pop\pop_probe.gd -Out trees-pop\<name>` -> trees_probe.log FOLIAGE lines (tris, drawn, with_trees, should_have) + PNG shots. The probe is loaded at runtime, so it can be changed without re-exporting.
## Rules
Never touch map3d\island in the repo. No full bake without Po's go. Never commit bake output, exe, or images over 5 MB; no user name or C:\Users path in commits. Kill only processes you started (probes have --turf-probe in the command line). After any code change re-export so TURF.lnk runs it. Commits end with Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>.
## Release plan (Po decided)
Pre-baked map pack as a separate download, encrypted with a key from stable GTA V files. Later release-format pass (compact vertices, meshopt+zstd, baked AO), target ~1-1.5 GB. Memory note: project-release-plan.md.
