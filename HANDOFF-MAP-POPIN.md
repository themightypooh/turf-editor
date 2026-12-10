# Island map: kill the zoom pop-in (handoff, 2026-12-10)

User ask: zooming the 3D island map pops in badly. Fix it without losing performance or fidelity; street level (max zoom) must look its best, ground included. Show the user nothing until it is verified off-screen. Earlier attempt was rejected hard ("looked like poop"): do not repeat it.

## Measured causes (downtown, zoom 0.3 -> 8, `tests/map3d-zoom-seq.gd`)

1. **Buildings missing on most tiles.** Tier 2 "proxy" blocks are 300k-2.4M triangles per downtown tile (island total 219M). `RESIDENT_BUDGET` 160 MiB at 72 B/tri fits about 4 tiles, so 20 of 25 nearby tiles show no buildings until you are on top of them. `app/map3d_stream.gd` `_prioritize`.
2. **Slow arrival.** `MeshData.blocks` (`app/map3d_mesh.gd`) decodes every vertex in a GDScript loop, and uploads go one 32k-triangle chunk per frame. This, not the GPU, is why buildings arrive late.
3. **Hard swaps.** The 8 m overview snaps to 0.5 m ground in one frame (resident mask); white Tier 2 blocks snap to tan clay in one frame (`CLAY_PPM` 2.6).
4. **Soft ground up close.** Ground webp is 520 px per 256 m (2 px/m, `preview3d.rs` uses `grid::MAX_MPP` 0.5). Max zoom is 8 px/m, so ground is 4x magnified.

## Rejected (do not retry)

- Vertex-clustering LODs (2.5 m / 10 m grid) baked from the blocks: shredded buildings into shards. Source kept in Backups only (`2026-12-10_054421_failed-vertex-clustering-LOD-baker-retired`).
- Loading an island-wide far layer at startup: 83 region decodes flooded the worker pool; ground arrived 3 s late and fps fell to 13.
- Screen-dither cross-fades everywhere: noisy, and not the real problem.

## Plan (do in order, verify each with frames before the next)

1. **Fast decode, same visuals.** One Rust pass (like the 11 s pass the rejected baker proved possible) rewrites blocks/clay/decks into a Godot-ready layout: a float32 position block already in Godot axis order, then RGBA8 colours. In Godot: `to_float32_array` / `to_vector3_array` (check it exists in 4.7.2) for positions, colours as `ARRAY_CUSTOM0` with `ARRAY_CUSTOM_RGBA8_UNORM` (read as CUSTOM0 in `map3d_blocks.gdshader`), no normal array: flat normal in the fragment shader from `cross(dFdx(VERTEX), dFdy(VERTEX))`. No per-vertex GDScript. Bump the manifest so old and new formats never mix. Upload bigger chunks once decode is cheap.
2. **Budget sized to the GPU.** RTX 5060 Ti 16 GB. Raise `RESIDENT_BUDGET` until every tile in a downtown street view has its buildings; per-chunk frustum culling already limits draw cost. Measure fps p95 at zoom 2, 4 and 8 downtown; keep 60 fps.
3. **Load ahead.** Pass the camera's easing target (`_next_center`, `_next_zoom` in `app/map3d.gd`) to `update_view` and prioritise for the target, so tiles start loading before the camera arrives.
4. **Only then** consider: softening the overview->ground swap, and close-up ground (rebake near tiles at 4-8 px/m: roughly +160-650 MB disk, a multi-hour bake, so ask the user first).

## Verify

- `Godot_v4.7.2-stable_mono_win64_console.exe --path . --position -6000,-6000 --script res://tests/map3d-zoom-seq.gd -- <scratch dir>` writes a JPG every 300 ms plus residency and fps. Make a contact sheet and look at it. Pass = buildings on every nearby tile by the time zoom reaches 2, no shards, ground sharp within 1 s, fps never under 45.
- After any new `class_name`, run `--headless --import` once or scripts fail to resolve (EditorOps hit this).
- `tests/island-window-check.gd` must still pass.

## Paths

Godot: `C:\Users\themi\Godot\Godot_v4.7.2-stable_mono_win64\`. Rust builder: build in `tools\airport-map` with `cargo +1.98.1-x86_64-pc-windows-msvc build --release --offline --target-dir C:\Users\themi\AIScratch\turf\rust-render`. Island data: `map3d\island` (gitignored, 4.2 GB; back up `manifest.json` before any pass). Background: `HANDOFF-TURF-3D-ISLAND.md`.
