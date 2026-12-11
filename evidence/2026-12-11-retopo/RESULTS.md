# Retopo round: results

**Stopped at Part 3, bake `dec050`** (the stop rule for a non-zero `exit=`).
The `dec100` bake, Part 4 (export, screenshots, gate) and `sizes.txt` for `dec100` were not run.

## Script runs, in order

| Step | exit | elapsed_s | Notes |
|---|---|---|---|
| Part 1a `cargo test --release` | ok | - | 52 passed, 0 failed, 4 ignored (`test-output.txt`) |
| Part 1b sweep | exit=0 | 1523.6 | `SWEEP DONE: 272 rows` (68 tiles x 4 ratios); pushed earlier as "Retopo comparison: sweep across the island" |
| Part 2 ingest | exit=0 | 5073.9 | `MAP-3D INGEST: 108 extraction failures`; 74,952 resources, 4,424 already cached, 70,528 extracted; 2,725 detailed tiles (whole island) |
| Part 3 bake `grid` | exit=0 | 232.7 | `ISLAND BAKE: 286 nodes, 288577894 bytes`, `over_budget 0` |
| Part 3 bake `dec050` | **exit=1** | 367.9 | `Error: ... "over budget: 2_39_43:6600312"`; `ISLAND GATES ... over_budget 1`; no `ISLAND BAKE` line |

No `HARD TIMEOUT` in any step. Export not run, so there is no `export exit=` line.
`TURF_*` environment variables: none left after the bakes.

## What the failure says

At decimation ratio 0.5, tile `2_39_43` (downtown, the densest) still needs 6,600,312 triangles at the coarsest weld (1.68 m), which is over its budget. Grid snap fits the same tile.

| | grid | dec050 |
|---|---|---|
| L2 triangles | 12,277,995 | 20,989,075 (+71%) |
| L0 / L1 triangles | 1,618,195 / 936,130 | 1,618,195 / 936,130 |
| total bytes (`sizes.txt`) | 288,577,894 | 370,620,422 (incomplete bake) |
| over_budget | 0 | 1 |

The sweep shows the same pattern: decimated rows keep more triangles than grid snap (tile `2_32_62`: grid 87,485, ratio 0.25 199,336, ratio 0.5 154,533, ratio 1.0 126,069). Their lost-surface error is far smaller, though: lost max 0.24-0.30 m against 2.0 m for grid.

## Problems found and fixed during the round

- The sweep hung on its first dense tile. The fidelity check (`strays` in `decimate.rs`) was quadratic. Fixed in commit 893af0a.
- The sweep then crashed (`RefCell already mutably borrowed`): a nested parallel loop inside the sweep's parallel bakes. Fixed in c492e61 with a bounding-box tree, serial per bake; the numbers are identical on tile `2_32_62`, which takes 29 s for 4 ratios.
- The round driver script's ingest check read its own log lines and stopped after a successful ingest. That was fixed, and the round resumed from Part 3. The ingest was not rerun.
- Defender was scanning every new cache file (57% CPU). Po added exclusions for the cache and the ingest folder. After that, the ingest was limited by small-file writes on C:, with CPU at 15%.

## PC

- CPU: AMD Ryzen 7 5800X 8-Core Processor, 8 cores, 16 threads
- Memory: 31.9 GB
- Free space on the scratch drive (`$Scratch` on C:): 83.1 GB

## Files

- `ingest/ingest.log`, `ingest/ingest.log.err`
- `grid/`: bake.log, bake.log.err, manifest.json, reconciliation.json
- `dec050/`: bake.log, bake.log.err (no manifest or reconciliation; the bake failed before writing them)
- `sizes.txt` (grid and dec050)
