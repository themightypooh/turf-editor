# TURF whole-island 3D map handoff

## Goal

Finish the standalone real-time 3D Open-area map across the island. Retain the airport visual the user approved and make roads continuous, obvious, and faithful to the source, especially the streets between buildings at Seashell and downtown. Use a small flat ground palette, green lawns with a pale edge, restrained sand, near-white roof silhouettes, plain cool-grey walls, soft shadows, and bright source paint only. The user wants short build times, modest disk usage, and responsive browsing. Deliver the verified whole-island 3D preview and captures. The existing 2D picker, editing integration, selection lift, raycast picking, and the game itself are outside this job. Keep commits local on main.

## Context and evidence

- Checkout: C:\Users\themi\Projects\turf-editor, branch main. Main was 12 commits ahead of origin at handoff. Git HEAD was 997b839, standalone airport view and capture script. f8452e5 added the airport asset builder. 3fecadd is the approved 2D renderer style. Earlier four commits from this chat did poster cleanup, raw 2D export filter, offline picker, and 2D tests. They are history, not changes to stage again.
- Existing dirty Godot imports and untracked UIDs predate the 3D work. Exclude all assets/**/*.import, fonts/**/*.import, icon.png.import, app/map_tiles.gd.uid, app/map_view.gd.uid, tests/area-reindex.gd.uid, and tests/turf-store/*.gd.uid from commits. Do not run git clean or reset. The source changes to hand off are app/map3d.gd, app/map3d_mesh.gd, app/map3d_stream.gd, tests/map3d-preview.gd, and tools/airport-map/src/pyramid/{build,mod,preview3d,world3d,roads3d}.rs. The two airport deliverable images are deliberately outside Git.
- Airport reference: deliver\map3d-airport\comparison.png and camera-views.jpg. The comparison uses the four original map\t\7\{29_41,29_42,30_41,30_42}.tile files and the same -23° heading, 0.68 pitch, and 2 px/m. Airport map3d output was 1,941,841 bytes in 5.72 s, with 131,072 terrain, 126,035 roof, and 97,272 wall triangles. Off-screen Forward+ on the RTX 5060 Ti measured 0.98 ms median and 1.18 ms p95 per frame, GPU 0.71 ms median and 0.73 ms p95 over 144 samples. Those are airport-only static capture measurements. Four airport height-grid seams matched 0.0 m.
- Executables: C:\Users\themi\.cargo\bin\cargo.exe and Godot_v4.7.2-stable_mono_win64.exe on PATH. Cargo must run in tools\airport-map or use the explicit pinned 1.98.1-x86_64-pc-windows-msvc toolchain. Running cargo from the repo root without the explicit toolchain previously selected GNU and failed on dlltool.exe. The MSVC rustfmt component is absent. cargo test --release --offline passed seven existing tests before the island changes. Use a distinct scratch target from the running ingest executable.
- Data: D:\POOH6, SixNG at C:\Users\themi\Tools\sixng-extractor\sixng.exe, warm library\area-cache and coverage index library\work\coverage\76155065056-1795212135. Live mesh cache is build\map\cache. The prior 2D island run was stopped cleanly at batch 50/222. The four 2D airport tiles stayed intact.
- Active owned background job at handoff: builder PID 19220, parent 27108, command line ending --map-3d --island --ingest-only D:\POOH6 C:\Users\themi\Tools\sixng-extractor\sixng.exe 512. Executable lives in AIScratch\turf\rust\release. SixNG is a transient child, so identify it via parent PID and command line rather than hardcoding a PID. Job uses RAYON_NUM_THREADS=16. Read AIScratch\turf\logs\world3d-ingest.log and .err. Last observed batch was 35/117, 17,908 reduced after 911 s. Plan has 2,725 detailed tiles out of 3,996, 75,035 needed resources, 15,464 already cached at startup, 59,571 initially missing. When done, the wrapper writes world3d-ingest-metrics.json with exit_code, seconds, and sampled_peak_bytes. Successful builder writes build\map\map3d-ingest.json. The process and scratch were left live for the handoff.
- CLI: --map-3d --region -2752,-640,-2368,-320 generates map3d airport assets. --map-3d --island --ingest-only GAME SIXNG 512 fills the shared cache. --map-3d --island renders all detailed tiles to map3d\island. --map-3d --island --region WEST,SOUTH,EAST,NORTH produces a scoped diagnostic manifest with the same island overview. The current island manifest is the 12-tile Seashell diagnostic, not a finished island.
- File map: world3d.rs:55 plans and ingests visible resources. world3d.rs:118 bins terrain and structures and writes resumable tiles. Its journal is build\map\map3d-published.jsonl. It separates detailed files from a coarse 64 m island mesh and an 8 m colour atlas. roads3d.rs:83 loads real full-resolution lane paths from source\map-inputs\leonida-map\world-data\paths\levels\regions.json. preview3d.rs:151 builds ground colour and height. app\map3d.gd owns lighting and the eased ortho camera. app\map3d_stream.gd owns workers, a 28-tile cache, four jobs, 160 MiB estimated resident budget, and 80 MiB staging budget. app\map3d_mesh.gd decodes the arrays. tests\map3d-preview.gd captures the airport. It recognizes --island but still uses the airport shot table. AIScratch\turf\visual3d\tests\island-smoke.gd is a diagnostic, not a pass/fail gate for the finished island.

## Ranked diagnosis

1. **The old road mask left city blocks green.** It used an 8 m raster of selected navmesh polygons. Those polygons have gaps, so bilinear interpolation produced disconnected dots between buildings. The prior Seashell 3D capture in AIScratch\turf\captures\seashell-3d.png shows the failure. The replacement already exists in roads3d.rs:83 and uses lane endpoints, recorded lane widths and direction counts, offsets, and median separation. It filters boats, airport taxi/runway routes, and tunnel nodes. The newest scoped render built 145,328 paved strips, 12 tiles in 31.35 s, 15,344,646 bytes, and reported 156 resources still absent at that point and zero unresolved ground members. The 47_38.webp top-down tile was visually inspected and has continuous streets through the blocks. The corresponding **new** Godot perspective and the final island are unverified. The old perspective screenshot predates the fix.
2. **The streamer can withhold a road texture because a building mesh is too large.** In map3d_stream.gd near the 160 MiB budget loop, a tile that exceeds the combined budget is skipped outright. The old 9-tile Seashell diagnostic showed 8 resident after its 8 s limit, with upload p95 of 380.39 ms, and a conspicuous coarse rectangle. It evicted everything after zooming out. The old script could return success with only eight tiles. Separate the terrain residency decision from expensive roof geometry, and make the test require every expected ground tile.
3. **Some coarse/detail boundaries show water-blue hairlines.** Prior off-screen Seashell capture shows blue lines where the masked coarse surface meets higher/lower detailed terrain. The shader drops the entire coarse tile cell when a fine tile is resident. Adjacent airport fine height files already match exactly. The newer source-road run needs a new boundary capture to settle how much of this remains.
4. **The whole build and visual review are unfinished.** A successful partial render and the airport hardware timings only prove those scopes. Ingest is still running, the 12-tile manifest does not cover the island, and low zoom to street-level loads at all five checkpoints and final asset totals remain unverified. Yellow airport marking member ap_road_yellow_mb_01 was re-extracted alone for diagnosis. Its geometry is alpha-mask cutout and the shared mesh reducer intentionally skipped it. No additional airport extraction is warranted.

## Execution plan

### 1. Take ownership without duplicating extraction

From the checkout, capture git status --short --branch, git log -8 --oneline, process command lines and the latest ingest output. Use PowerShell Get-CimInstance Win32_Process filtered to turf-airport-map.exe, sixng.exe, or Godot. A matching live ingest means continue to step 2 while it runs. A successful world3d-ingest-metrics.json with exit_code 0 and a new build\map\map3d-ingest.json means proceed using those results. If no matching process and no successful completion artifacts exist, rebuild with the command below and resume the same cache with --ingest-only. Use exactly one writer to build\map\cache and build\map\sixng. Do not touch the large cache or clear its state.

    Set-Location 'C:\Users\themi\Projects\turf-editor\tools\airport-map'
    $scratch = 'C:\Users\themi\AIScratch\turf'
    & "$env:USERPROFILE\.cargo\bin\cargo.exe" test --release --offline --target-dir "$scratch\rust-render"
    if ($LASTEXITCODE) { throw 'Rust tests failed' }
    & "$env:USERPROFILE\.cargo\bin\cargo.exe" build --release --offline --target-dir "$scratch\rust-render"
    if ($LASTEXITCODE) { throw 'Rust release build failed' }
    Set-Location 'C:\Users\themi\Projects\turf-editor'
    $env:RAYON_NUM_THREADS = '16'
    $builder = "$scratch\rust-render\release\turf-airport-map.exe"
    # Restart only for the absent/incomplete process case described above.
    # $builder --map-3d --island --ingest-only uses the existing 20k+ cache.
    # Launch with Start-Process -WindowStyle Hidden and redirect logs to $scratch\logs.
    # Arguments: --map-3d --island --ingest-only D:\POOH6 C:\Users\themi\Tools\sixng-extractor\sixng.exe 512

Acceptance: exactly one identified owner or a verified success record. Capture new ingest time and peak RSS separately from the old 2D run. Between extraction batches, textures under build\map\sixng\textures are stubs and raw model folders are removed by reduction. At completion count nonempty DDS and raw model files. The expected result is zero for both.

### 2. Make the source roads the visual gate

Build the current sources and capture the 12-tile --map-3d --island --region 1550,130,2250,830 output before full rendering. Reuse the existing 12-tile result only when its manifest and source match the latest completed road source build. Copy app\map3d*.gd and map3d\island to AIScratch\turf\visual3d and run the scratch smoke below with a copy of that app. Use the existing 47_38.webp as an independent top-down check. The newest roads3d implementation should show continuous joined routes through the development instead of the previous detached patches. The original 8 m world-roads.bin alone is a dead end for street-level depiction.

    $stage = "$scratch\visual3d"
    Copy-Item app\map3d.gd,app\map3d_mesh.gd,app\map3d_stream.gd -Destination "$stage\app" -Force
    Copy-Item map3d\island -Destination "$stage\map3d" -Recurse -Force
    $godot = (Get-Command Godot_v4.7.2-stable_mono_win64.exe).Source
    $opts = @('--path',$stage,'--position','-6000,-6000','--resolution','1440x1040','--log-file',"$scratch\logs\seashell-final.log",'--script','res://tests/island-smoke.gd','--',"$scratch\captures")
    $proc = Start-Process -WindowStyle Hidden -FilePath $godot -ArgumentList $opts -WorkingDirectory $stage -PassThru
    $proc.WaitForExit()
    Get-Content "$scratch\logs\seashell-final.log"

If the scratch smoke is unavailable, make a disposable copy of tests\map3d-preview.gd in the stage. Use the island flag, the existing off-screen SubViewport flags, and an array with overview at -23° and 0.043 px/m, Seashell at (-23°, 2 px/m) and (67°, 2 px/m) centered at Vector2(1917.964,455.931). At street level wait until the expected ground jobs finish, then capture. Keep the test timeout at 15 s so a stalled queue is visible. Inspect each resulting PNG; do not accept one from an earlier run just because its filename exists.

Acceptance: identify major continuous streets at Seashell in both headings, with the same muted grey palette as the airport. Verify at least two intersections and one road running between actual buildings with the tile and lane graph. No ghost painted route through water or a roof. Navy blue lines between coarse and fine coverage fail the streaming visual acceptance. Verify the beach separately; its identity should come from terrain material and shoreline evidence, not a blanket strip. Check the archive lane coordinates instead of guessing roads from building gaps.

### 3. Keep continuous ground when roof geometry hits its budget

Edit only the 3D loader in app\map3d_stream.gd for this step. In _prioritize, reserve TERRAIN_BYTES for the ordered neighborhood up to MAX_TILES, and keep every one of those tiles in _wanted. Calculate a separate _wanted_blocks set using RESIDENT_BUDGET minus that terrain reservation and the nearest-first cumulative cost of (roof_triangles + wall_triangles) * 120. Keep separate terrain and block residency maps. Upgrade a resident terrain tile via a blocks-only worker when it enters _wanted_blocks. Remove only the block child when the block budget drops. _decode takes request flags for terrain and blocks. _upload_one applies a result only while the corresponding part remains wanted, sets the coarse mask only when terrain is resident, and may upload at most one completed job per frame. Charge STAGING_BUDGET for requested parts. Keep MAX_JOBS at four, MAX_TILES at 28, idle view gating and zoom-out eviction. This keeps continuous texture and roads even if some distant rooftops must wait.

Make the coarse mask keep a two-metre overlap at the four borders of a fine tile next to an unloaded cell. In OVERVIEW_SHADER, compute cell-local coordinates with fract(UV * vec2(mask_dimensions)). Discard the coarse cell interior. Within 2 / 256 of an edge, retain coarse coverage only when the neighbor cell is not resident. Use nearest mask sampling and check world borders. The goal is to close depth gaps without drawing two full overlapping terrain meshes. Verify tile height edges before attempting any more changes to geometry. Record and stop if the overlap fails the visual gate.

Acceptance: use the new 12-tile Seashell sample. Check all expected ground tiles become resident within 15 s, even under a roof budget that excludes at least one tile's blocks. Check no hole or road interruption at the detailed edge, and zoom out to zero detailed residents. Record separate load p95 and GPU frame p95. The prior eight-out-of-nine diagnostic result is not a pass.

### 4. Finish the whole island

Once the road/streaming sample passes and ingest reports success, run the pinned release builder with --map-3d --island from the root, RAYON_NUM_THREADS=16, in a hidden background process. Capture stdout and stderr to AIScratch\turf\logs. Do not render the 2D island. world3d uses eight concurrent 2×2-tile blocks, shares terrain decode within each block, and checkpoints completed rows. Let it resume through the existing journal when interrupted. A road, palette, or format change requires increasing WORLD_VERSION so stale generated tiles are rebuilt; do not discard the shared mesh cache. Collect archive identity, build seconds, sampled peak working set, size of map3d and build\map, tile counts, and missing member counts. Report failed resources with exact reasons from build\map\map3d-ingest.json and build\map\map3d-render-missing.json. Label legitimately empty filtered cutouts separately from missing terrain.

Acceptance: map3d\island\manifest.json version 2 declares the entire BOUNDS and the expected approximately 2,725 detailed tiles, not the 12-tile region. Check every listed texture and height path exists, every nonempty mesh path exists, and a representative pair of adjacent height grids agrees at the shared edge. Verify no unexplained near-ground holes, and state any actual missing source geometry. Then rerun without changing the cache and confirm its journal finds existing tiles rather than rebuilding the world.

### 5. Capture and review the places the user cares about

Extend only the new tests\map3d-preview.gd island capture branch to use the following locations at 2 px/m and an island overview at -23°, 0.043 px/m. Take a second Seashell view at 67°. Add a downtown or Seashell close-up at 6 px/m. Keep the original airport-only six-shot branch. Run off-screen Forward+, with --position -6000,-6000, hidden window and WINDOW_FLAG_NO_FOCUS. Sample frame intervals, viewport GPU time, and _stream.tile_latency_usec while zooming, panning and waiting for detail. Report median/p95, active tile and triangle counts, and memory. Preserve captures under deliver\map3d-island.

| View | Game X, Y | Visual check |
|---|---|---|
| Downtown | -475.27, -293.47 | Real streets, readable dense white roof silhouettes, quiet grey walls |
| Airport | -2557.449, -558.764 | Keep the approved palette and bright runway paint |
| Seashell Hotel | 1917.964, 455.931 | Continuous roads between buildings, readable beach and shore |
| Mount Kalaga sign | -3347.831, 6783.876 | Hills read from lighting and actual terrain |
| Key Lento | -2086.140, -5681.410 | Roads, coast, water continuity, and hangar shape |
| Whole island | manifest center | Island coverage, coast, and coherent road network |

Target an island overview that starts without detailed tiles, responsive movement throughout the test, and terrain remaining visible during streaming. Use the reference in deliver\map3d-airport. Disclose any trade-off the screenshots expose. The frame p95 comparison must name timing mode and viewport. The airport benchmark in this document is not a claim about full-island performance.

### 6. Commit, retain evidence, and clean scratch

Start with git diff --check and git status --short. Commit only the scoped sources in small local commits for island baking and source roads, then Godot streaming and its scoped capture checks. Keep main local. Rebuild or copy the verified renderer to tools\airport-map\target\release\turf-airport-map.exe only after using C:\Users\themi\Tools\housekeeping\backup.ps1 for the old binary. Keep the final visual deliverables in deliver\map3d-island and retain the airport comparison. Use the compiled binary and manifest to confirm a standalone start with --script res://tests/map3d-preview.gd -- --island. Leave the editing side out of the 3D changes.

Before emptying AIScratch\turf, copy final screenshots to deliver and record exact timings and outcomes. Verify the resolved root equals C:\Users\themi\AIScratch\turf. Inspect reparse points. The earlier preview\build\cache entry is a junction to the live mesh cache. Remove that junction itself with [IO.Directory]::Delete(path, $false) after confirming that it is a junction; preserve its target. Detach any additional scratch junctions the same way. Verify each remaining resolved deletion target is within the scratch root and remove that root's contents with PowerShell -LiteralPath. Keep the scratch root and confirm it is empty. List every top-level scratch folder removed.

## Stop conditions and report-back

Stop the failing step when reality differs outside the documented cases, data are absent, or a visual/technical check fails. Preserve evidence, print the specific command and output, and keep the user's existing work safe. Do not disguise a fallback atlas as a verified island or silently mark geometry as present. Report each step number, the actual command and observed result, discrepancies, build and performance figures, all changed source and generated-file patterns, local commit IDs, retained deliverables, and scratch directories deleted. Mention the state of the game and remote branch in the report.

## Copy-paste executor prompt

```text
Finish TURF's whole-island real-time 3D Open-area map in C:\Users\themi\Projects\turf-editor on local main. If the project is missing, report that and stop. Read HANDOFF-TURF-3D-ISLAND.md completely before changing files or starting a process. Follow its numbered steps and acceptance checks in order. The active extraction is probably still running. Identify it by command line, reuse its cache, and avoid a duplicate run. The decisive visual gate is continuous, correctly placed roads through Seashell and downtown, in the approved 3fecadd airport palette, with the same clean treatment across the island. Use the source lane paths and widths. Verify the finished Godot views at street level and from the island overview, measure time, RAM, disk size, frame time and tile-load p95, and inspect the screenshots. Keep the existing 2D picker and editing flow intact. Keep builds and source in the project, scratch in C:\Users\themi\AIScratch\turf, and captures in the project deliver folder. Make small local commits, keep main local, and leave the game closed. If a check fails or the live state differs from the documented cases, stop that step, report the command and actual output, and preserve the evidence. Return every step's result, every changed file and deleted scratch folder, and an honest assessment of the final visuals.
```

