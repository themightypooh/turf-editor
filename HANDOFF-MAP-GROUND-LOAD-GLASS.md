# Island map: sharper ground, faster zoom loading, glass models re-pulled (handoff, 2026-12-10)

## 1. Goal

- **Sharper ground:** close-up island ground is baked at 4 px/m instead of 2 px/m.
- **Faster zoom loading:** zooming into downtown shows sharp ground within 1 s and buildings on every nearby tile within about 2 s. fps stays at 45 or above.
- **Glass kept:** glass surfaces are kept as opaque surfaces, so glass towers no longer show checkerboards or bare floor plates. The normal model pull (ingest) does this from now on, and every model reduced without glass gets pulled again.
- **Failed models pulled:** the 27 models that failed with "missing field `drawable`" are pulled too.
- **Bake command:** at the end, give the user one full-bake command. Do not run the full bake yourself.

## 2. Context pack

- **Repository and platform:** `C:\Users\themi\Projects\turf-editor`, on Windows. Use the PowerShell or Git Bash tools.
- **Folder rules:** scratch, logs and captures go in `C:\Users\themi\AIScratch\turf-editor\`. Back up before big rewrites with:
  `powershell -NoProfile -ExecutionPolicy Bypass -File C:\Users\themi\Tools\housekeeping\backup.ps1 -Path "<path>" -Note "<why>"`
- **Rust builder (baker):** source in `tools\airport-map`. Build from `tools\airport-map` with:
  `cargo +1.98.1-x86_64-pc-windows-msvc build --release --offline --target-dir C:/Users/themi/AIScratch/turf-editor/rust-repack`
  - Tests: the same command with `test` in place of `build`. 25 tests pass today.
  - The exe is `C:\Users\themi\AIScratch\turf-editor\rust-repack\release\turf-airport-map.exe`. Always run it from the repository root, because it uses relative paths.
- **Godot:** `C:\Users\themi\Godot\Godot_v4.7.2-stable_mono_win64\Godot_v4.7.2-stable_mono_win64_console.exe`. Run scripts with:
  `--path . --position -6000,-6000 --script <script> -- <args>`
  - Redirect output to a file and grep the file. Piping Godot's output straight to grep loses lines.
- **Game and extractor:** the game is at `D:\POOH6`. SixNG is at `C:\Users\themi\Tools\sixng-extractor\sixng.exe`. Pull models with:
  `turf-airport-map.exe --map-3d --island --ingest-only D:\POOH6 C:\Users\themi\Tools\sixng-extractor\sixng.exe 512`
  - This writes `build\map\cache\<offset>.tmc` (about 80k files, 18 GB) and lists failures in `build\map\map3d-ingest.json` (27 today).
- **Live island:** `map3d\island`, gitignored. Its manifest is currently world version 18 with `mesh_layout: godot-pn8c`, which points at `.gmesh/.gclay/.gdecks` files. The baker is at version 20; the rotation fix is already committed (`6f2973f`).
- **Test bake of a few tiles into scratch:** set `TURF_MAP3D_OUT=C:/Users/themi/AIScratch/turf-editor/<dir>/island`, then run `--map-3d --island --region w,s,e,n`. A 2-tile park region takes about 1 minute.
- **Capture scripts (already exist):**
  - `C:\Users\themi\AIScratch\turf-editor\probe_rot.gd -- <outdir> <tag> [<data root holding island/>]` captures the downtown view (zoom 2, heading 120) as `park_blocks_<tag>.jpg` and `park_clay_<tag>.jpg`.
  - `C:\Users\themi\AIScratch\turf-editor\probe_load.gd -- 2.0` logs load progress every 250 ms from a cold start at downtown zoom 2.
  - `tests/map3d-zoom-seq.gd -- <outdir>` writes frames during a zoom from 0.3 to 8, plus fps.

## 3. Diagnosis (ranked)

1. **Zoom loading takes 5–6 s and nothing shows until it is done.** Confirmed.
   - **Evidence:** in `probe_load.gd` at zoom 2, ground arrived at t=1.6 s, blocks at t=3.4 s and clay at t=5.4 s. Residency showed 0 until t=5367 ms. In the zoom sequence, nothing appeared until t=6080 ms.
   - **Causes:**
     - `app/map3d_stream.gd` `_upload_one` (about line 534) handles only one result or one chunk per frame.
     - `MAX_JOBS := 4` (line 15).
     - The job loops in `update_view` (about lines 273–296) start the ground of all 81 tiles before any blocks.
     - `_commit` hides everything until the whole area is complete, with `REVEAL_WAIT_USEC := 6000000` (line 53).
     - `app/map3d.gd:310` passes the current `_center`/`_zoom`, not the target `_next_center`/`_next_zoom`, so loading never starts early.
2. **Ground is blurry up close.** Confirmed.
   - Ground is 2 px/m: `render.rs:24–30` (`SS=2`, `OUT_MPP=grid::MAX_MPP=0.5`, `OUT_W=608`, `MARGIN_PX=48`), `grid.rs:9,11` (`TILE_PX 512`, `MAX_MPP 0.5`). Max zoom is 8 px/m.
   - These constants are shared with the 2D map pyramid, so **do not change them**.
   - The terrain raster is already 0.25 m/px (`RAS_W = OUT_W*SS`). The island ground downsamples it to 0.5 m in `preview3d.rs` `ground_tile` (lines 174–336).
3. **Glass is thrown away during extraction.** Confirmed.
   - `cache.rs:323–326`: any BLEND material that is not a decal returns `Shade::Skip`.
   - This causes the checkerboard towers (survey defect 7) and the absent glass-only members.
4. **27 models fail to reduce.** Confirmed: `build\map\map3d-ingest.json` holds "missing field `drawable`".
   - **Cause:** `cache.rs:172` `drawable: Drawable` is required. Some model.json files have no drawable.

## 4. Execution plan

Do the steps in order. After each step, run its check.

### Step 0 — Safety

- Run `Get-Process turf-airport-map,sixng -ErrorAction SilentlyContinue`. If anything is running, STOP and report.
- Back up `app\map3d_stream.gd`, `app\map3d.gd`, `tools\airport-map\src\pyramid\cache.rs` and `tools\airport-map\src\pyramid\preview3d.rs` with `backup.ps1`.

### Step 1 — Loader: several uploads per frame

In `app/map3d_stream.gd`, replace the single `_upload_one()` call in `update_view` with:

```gdscript
	var upload_until := Time.get_ticks_usec() + UPLOAD_BUDGET_USEC
	while Time.get_ticks_usec() < upload_until:
		var before := _results.size() + _pending.size()
		_upload_one()
		if _results.size() + _pending.size() == before and _pending.is_empty() and _results.is_empty():
			break
```

- Add `const UPLOAD_BUDGET_USEC := 5000` near the other constants.
- `_results` is read without a lock here. That is fine because `_upload_one` itself locks when it pops.
- **Check:** run `probe_load.gd`. Every view still loads complete, and `worst_ms` stays at 30 or less in every line after the first.

### Step 2 — Loader: more workers, nearest tiles get buildings first

- Set `MAX_JOBS` to `clampi(OS.get_processor_count() - 4, 4, 12)`. Make it a `var` set in `setup()`, because a `const` cannot call a function.
- Replace the three job loops (ground, blocks, clay) with one loop over `_ordered`. For each tile, in order:
  - start the ground if missing;
  - else start the blocks if wanted and missing;
  - else start the clay if wanted and missing.
  - Stop the loop when `_jobs.size() >= MAX_JOBS` or `_start` returns false.
- **Check:** in `probe_load.gd`, the `blocks=` count starts rising before `ground` reaches its total.

### Step 3 — Loader: reveal within 1 s, not 6 s

- Set `REVEAL_WAIT_USEC := 1000000`. Nothing else in `_commit` changes; whole tiles still appear together.
- **Check:** in `tests/map3d-zoom-seq.gd`, the `res=` shown ground count is above 0 by t≈1300.

### Step 4 — Loader: load ahead

- In `app/map3d.gd:310`, call `_stream.update_view(_next_center, _next_zoom, view_size)`.
- Leave `_night_lights` on `_center`/`_zoom`.
- `update_view` also sets the clay on/off state from its zoom argument. Add a second method `set_draw_zoom(zoom)` to the stream that does only the clay on/off part (the `clay_on` block at lines about 257–262), and call it from `map3d.gd` with `_zoom`, so the clay swap still follows the visible zoom. In `update_view`, delete that block.
- **Check:** the zoom sequence frames show buildings on the nearby tiles by the frame where zoom is 2.

### Step 5 — Ground at 4 px/m (Rust)

1. In `preview3d.rs`, give `ground_tile` a new last parameter `scale: usize` and add `pub(super) const ISLAND_GROUND_SCALE: usize = 2;`.
2. At the top of `ground_tile`, compute these locals:
   - `out_mpp = grid::MAX_MPP / scale as f64`
   - `out_w = OUT_W * scale`
   - `ss = SS / scale`; with `scale` 2 this gives `ss` 1, so the raster is read 1:1.
   - `margin_px = MARGIN_PX * scale`
   - `tile_px = TILE_PX * scale`
   - `feather = FEATHER_PX * scale as u32`
   - `gutter = if island { GROUND_GUTTER * scale } else { 0 }`
3. In the colour part only (everything above the line `let mut bytes = Vec::with_capacity(HEIGHT_SIDE ...`), replace every `OUT_W`, `SS`, `MARGIN_PX`, `TILE_PX`, `grid::MAX_MPP` and `FEATHER_PX` with those locals. That includes the `roads.tile(..., out_w, out_mpp)` call. Also change `majority(&grassy, out_w, 2)` to `majority(&grassy, out_w, 2 * scale)`.
4. Leave the height-grid section at the end of `ground_tile` exactly as it is. It indexes the raster, which did not change.
5. Make the call sites match:
   - `world3d.rs:337` passes `ISLAND_GROUND_SCALE`.
   - The airport call in `preview3d.rs` (around line 135) passes `1`. Its output must be identical to today.
   - `world3d.rs:341` writes the webp with size `TILE_PX * ISLAND_GROUND_SCALE + 2 * GROUND_GUTTER * ISLAND_GROUND_SCALE`.
   - The manifest's `"ground_gutter"` (world3d.rs:415) becomes `GROUND_GUTTER * ISLAND_GROUND_SCALE`. Godot's `pad = gutter / width` then stays correct.
   - `refine_overview` (world3d.rs:521–545) uses `side = TILE_PX*ISLAND_GROUND_SCALE + 2*GROUND_GUTTER*ISLAND_GROUND_SCALE` and `mpp = grid::MAX_MPP / ISLAND_GROUND_SCALE as f64`. Replace `GROUND_GUTTER` by the scaled gutter in its `px`/`py` lines.
6. Bump `WORLD_VERSION` to 21.
7. In `app/map3d_stream.gd`, raise `TERRAIN_BYTES` to `9200000` (4×) so the staging budget stays honest.

**Check:**
- `cargo test` passes.
- Test-bake region `-440,-340,-300,-200` into `rot3`. Its ground `.webp` files are 1040×1040.
- `probe_rot.gd ... g4 C:/Users/themi/AIScratch/turf-editor/rot3` shows sharper roads and paint than `park_clay_fixed.jpg`, with no seams at tile edges and no shift between the ground and the buildings.

### Step 6 — Glass layer (Rust, `cache.rs`)

1. Find a glass sample first, because material keys are UNVERIFIED.
   - From the live manifest, list members in `skipped_without_surfaces` whose name contains `glass`. Map one to its resource with `library/area-cache/model_ids.json` (text before `#`).
   - Write that one id to a file, then run sixng on it alone, into `C:\Users\themi\AIScratch\turf-editor\glass-sample`. Use the arguments from `build.rs:130–135`: `--game D:\POOH6 extract --work library\work\coverage\76155065056-1795212135 --kind rageobj --id-file <file> --lod 0 --tex dds --quiet -o <dir> levels.rpf`.
   - Open its `model.glb` JSON chunk, or `model.json`, and record which material fields name the shader or material (for example `name`, or `extras.shader`).
2. Add `pub const LAYER_GLASS: u8 = 2;`. In `glbx::Material`, add `#[serde(default)] pub name: String`.
3. At `cache.rs:323–326`, for a BLEND material that is not a decal, decide as follows:
   - If the lowercased material name or shader (the field found in 6.1) contains `water`, `glow`, `emissive`, `light`, `neon` or `fire`, keep `Shade::Skip`.
   - Otherwise return `Shade::Flat { rgb, a: 255, layer: LAYER_GLASS }`. Here `rgb` is the average of `tint(avg texture)` and `[118,138,150]`, or exactly `[118,138,150]` when there is no texture.
4. In `ReduceStats`, count kept glass triangles and print the count with the other ingest stats.
5. No downstream change is needed. Proxy and clay treat every non-decal layer as solid, and clay stays one grey (the user wants that).
6. Make `Description.drawable` `#[serde(default)]` and derive `Default` on `Drawable`.
7. Versioning: writes use `MAGIC = b"TMC3"`, and reads accept `TMC2` or `TMC3`. In `build.rs` `ingest` (lines 121–124), a resource counts as missing when its `.tmc` is absent **or its first 4 bytes are not `TMC3`**. That makes the normal ingest, the "initial pull", re-pull every old model.

**Check:**
- `cargo test` passes.
- Ingest only the sample (temporarily rename its `.tmc` to `.tmc.old` first). The printed glass triangle count is above 0, and the sample `.tmc` starts with `TMC3`.

### Step 7 — Re-pull everything (long)

- Back up `build\map\map3d-ingest.json`.
- Run the ingest command from section 2 in the background, logging to `C:\Users\themi\AIScratch\turf-editor\ingest.log`.
- It can resume: running it again skips models already at TMC3.
- Duration is UNVERIFIED. Time the first 10 batches and report an estimate.
- **Check:** at the end, `map3d-ingest.json` lists fewer than 27 failures, and none of them say "missing field `drawable`".

### Step 8 — Verify on the test region, commit, hand over the bake

- Test-bake the park region again into `rot4` and capture with `probe_rot.gd`. In the zoom-4 view the tower near downtown has a solid skin with no checker.
- Run `tests/island-window-check.gd`. It must pass.
- Commit only `app/map3d.gd`, `app/map3d_stream.gd` and `tools/airport-map/src/pyramid/*.rs`. Never commit `.uid` or `.import` files, `deliver/`, or `HANDOFF-TURF-3D-ISLAND.md`. Push to main with `git pull --rebase` first.
- Give the user this bake command:

```powershell
cd C:\Users\themi\Projects\turf-editor; Remove-Item Env:TURF_MAP3D_OUT -ErrorAction SilentlyContinue; & C:\Users\themi\AIScratch\turf-editor\rust-repack\release\turf-airport-map.exe --map-3d --island *>&1 | Tee-Object C:\Users\themi\AIScratch\turf-editor\rebake.log; if ($LASTEXITCODE -eq 0) { Remove-Item map3d\island\*.gmesh, map3d\island\*.gclay, map3d\island\*.gdecks }
```

## 5. Do not touch / dead ends

- **Shared constants:** do not change `grid::TILE_PX`, `grid::MAX_MPP`, `render::SS`, `OUT_W` or `RAS_W`. They size the 2D map pyramid and the tile grid.
- **Height grid:** do not change `HEIGHT_SIDE`, `HEIGHT_STEP` or manifest `height_side` (129).
- **Rejected approaches, never retry:** vertex-clustering LODs, an island-wide far layer loaded at startup, screen-dither cross-fades.
- **Clay colour:** do not colour clay glass. Clay stays one grey.
- **Rotation fix:** `world_rotation` in `placements.rs` is verified. Do not change it.
- **The live island** `map3d\island` stays untouched until the user runs the bake. Test bakes go only to scratch through `TURF_MAP3D_OUT`.

## 6. Stop conditions

If any of these happens, STOP, change nothing further, and report what you saw:
- a check fails;
- the code does not match a line or excerpt in this doc;
- the sample model has no usable material name or shader field;
- a step needs a decision this doc does not cover.

## 7. Report-back format

For each step, report:
- the step number;
- the files and functions you changed;
- the check command and its actual output (the key lines);
- every deviation from this doc.

At the end, report the ingest time estimate and the final bake command.

## Executor prompt

```
Read HANDOFF-MAP-GROUND-LOAD-GLASS.md in C:\Users\themi\Projects\turf-editor completely before touching anything. You are the executor, not the planner: follow the steps in order, exactly as written. Do not redesign, substitute, or skip steps. Run each step's acceptance check and record the actual output. If a check fails or the code does not match the doc, STOP, change nothing further, and report what you found using the report-back format in the doc. Do not start or message other sessions. Keep logs and screenshots in C:\Users\themi\AIScratch\turf-editor. Work through all steps, then give a final report: every step, its check result, and every deviation.
```
