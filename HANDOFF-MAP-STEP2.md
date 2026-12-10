# HANDOFF — Map step 2: repull absent resources + props P2/P7 (for any AI, cold start)
Written 2026-12-10 by the Opus lead. Read this whole file before acting. Opus checks your proof, and Po (the user) decides by eye.

## Goal
Get the 23,055 game resources that are missing from the extraction cache into the cache. Then fix props P2 and P7 on the 3D island map so key infrastructure (gas-station canopies, pumps, columns, planters) shows and reads.

## Project facts
- Repo: `C:\Users\themi\Projects\turf-editor` (Godot 4.7 app "TURF", branch `main`). The 3D island map streams a quadtree of baked levels built by the Rust tool `tools\airport-map`.
- Steps 0–1 (the stream, preload and shadows) are done and committed locally (latest `d473cb0`). Don't change `app\map3d_quadtree.gd` or the shaders.
- Defects list: `MAP-DEFECTS.md`, section "Po's look-around" (P1–P7):
  - P2: the gas station has no canopy columns or pumps. Likely cause: small props are filtered out, or they're among the absent ids.
  - P7: planters and benches look crude (coarse LOD props plus vertex colour).
  - Po's scope: tighten what's there and fill empty space with props big enough to read (canopies, pumps, columns, planters). Don't recreate every small prop.
- Prop-size filter: `tools\airport-map\src\pyramid\placements.rs` (category `PropSmallExcluded`, around line 189/220).
- Ingest code: `cmd_ingest` in `tools\airport-map\src\pyramid\build.rs:317`. It writes `build\map\ingest-failures.json` and prints `INGEST: N listed, R reduced, F failed`.
- Absent id list: `C:\Users\themi\AIScratch\turf-editor\absent_ids.txt` (23,055 lines of `levels.rpf@<offset>`). Cache files: `build\map\cache\<offset>.tmc`, header `TMC3` (79,781 files before this step).

## Current state (important)
- A previous ingest run (`AIScratch\turf-editor\ingest2.ps1`, log `ingest2.log`) stopped at batch 34/193 (4,440 reduced) when its session was stopped. The `turf-airport-map.exe` process is gone.
- Three orphan `sixng.exe` processes (PIDs 15780, 16396, 22144, started 11:53) may still exist. Don't kill them yourself; ask Po first.

## Steps (in order, no improvising)
1. Count how many ids already have a `TMC3` cache file: `AIScratch\turf-editor\count_absent.py` (write it if it's missing; it prints `found/23055`).
2. Rerun the ingest in the background with `AIScratch\turf-editor\ingest2.ps1` as it is: binary `AIScratch\turf-editor\rust-repack\release\turf-airport-map.exe`, 6 h hard timeout, log `ingest2.log`. Wait for `exit=`. Then run step 1's count again, and summarize `build\map\ingest-failures.json` as counts per reason.
3. P2: find the gas station(s) in the region bake. Report each prop the filter drops there: name/id, bounding size and reason. Then change the filter so props with a footprint of at least 1.5 m on any side, or 2.5 m tall, are kept. Change only that threshold and don't add new props. Rebuild the tool (`cargo build --release` in `tools\airport-map`).
4. P7: no code change. Report the planter/bench resource ids, and whether a finer LOD exists in the cache.
5. Re-bake ONLY the region. Never bake the full island. Run this exact PowerShell from the repo root, with a 2 h hard timeout:
   `$env:TURF_MAP3D_OUT='C:\Users\themi\AIScratch\turf-editor\exe\map3d\island'; & tools\airport-map\target\release\turf-airport-map.exe --map-3d --island --tree --region "-1243,-1061,293,475" --region "-2900,-900,-2200,-100" *> C:\Users\themi\AIScratch\turf-editor\bake-step2.log`
   Back up the old output folder first with `backup.ps1`. Export the exe: `AIScratch\turf-editor\gate\export.ps1`.
6. Screenshots: before (from the existing exe, taken before step 5) and after, of the gas station and one planter area, from the same camera. Use the probe hook `TURF.exe -- --turf-probe <abs.gd> <outdir> --turf-probe-timeout 120`, modelled on `AIScratch\turf-editor\gate\step1_probe.gd`. Save the PNGs to `AIScratch\turf-editor\step2\`.
7. Commit locally only the files you changed (`git add <paths>`; never `-A`). Never push.

## Acceptance (return these as proof)
- The ingest `exit=` line, `found/23055` before and after, and the failure counts by reason.
- P2: the list of dropped props and the before/after PNG paths. P7: the ids and the LOD finding.
- `git show --stat <hash>`.

## Stop and report (do not work around) if
- The ingest aborts twice, or fewer than 50% of the ids end up found.
- P2 needs a design choice beyond the threshold above (new props, sizes, density).
- A change is needed outside `tools\airport-map` or the scratch folder.
- An exe or bake run hangs past its timeout.

## Rules
- Hard timeout on every exe, bake and ingest run. Kill only the processes you started.
- Logs and screenshots go to `C:\Users\themi\AIScratch\turf-editor`. Backups only via `C:\Users\themi\Tools\housekeeping\backup.ps1`. No `.bak`/`_v2` copies.
- Don't touch the repo's `map3d\island`. The tree has 700k+ files, so never list it recursively without a filter.
- Don't judge the look yourself; return the paths. Questions to Po: multiple choice, one at a time.
- When done, add one line to the Peer log in `HANDOFF.md`, then stop.
