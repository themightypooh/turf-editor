# HANDOFF — map pipeline skinacat proofs (2026-12-10)

For Claude Code online / Duet working in this repo. Read HANDOFF.md +
HANDOFF-MAP-STEP2.md first. This file is the measured evidence from
2026-12-10 so nobody re-derives it or trusts the earlier theorycraft.

## Locked constraints (Po)
- TURF ships EMPTY. No extracted meshes, baked island, or prebuilt cache
  in the package. Code ships, assets never. Everything generates locally
  from the user's own game.
- TURF cannot read levels.rpf itself. sixng.exe is the translator
  (ingest = sixng batches -> compact .tmc cache). Any design claiming a
  native RPF reader / native SLOD pool is invented; it does not exist.
- Complete/right upfront beats fast/half-done. No lazy 80%, no grey
  proxy boxes as the answer.
- Clay look is ONE grey family on purpose. Selected area switches to
  real models/materials; unselected stays greyed.
- Po's eyes are the final verdict over any check/score. Visual gate
  before stacking work: he must see the map with the new approach and
  call it right or fucked before anything continues.
- Look target = the old downtown captures (warm light-grey buildings,
  soft shadows, dark roads, trees, depth). The Cat 2 bench slice was
  flat mid-grey, no shadows, camera upside down — Po: does not look
  near as good, not even the same shade of grey. New pipeline must
  match the old look, not just hit numbers.

## Proof #1 — sixng profile (measured, same 200 absent IDs, isolated)
- 1x200 workers=1: 20.17s. 10x20: 23.24s. 4 parallel x50: 19.04s.
- sixng-only 1x200: 16.11s, raw out 6,383 files / 536.8 MB to make
  4.3 MB of cache (~125:1 waste). Decode dominates (~80%);
  reduce+write ~4.1s derived; batch overhead ~0.34s/batch derived.
- Existing default batch 120 / 6 workers already near-optimal.
  Do not shrink batches. "6h ingest" was a timeout, not a measurement.
- Caveat: sample IDs were small (avg 21.7 KB cache/file vs 195 KB
  overall), so full-ingest extrapolations are derived, not promises.

## Proof #2 — instancing/dedup gate (measured, read-only cache)
- Cache: 96,087 .tmc, 18.79 GB, 1,726,761,991 tris total.
- Same-colour dedup: only 1.63% of nonempty files collapsible.
- Island legacy-filtered: 98,499 records / 89,001 unique archetypes
  = 1.11x instancing. Unique tris 1,632,911,471 (lower bound).
- Resident instanced pool VRAM derived 16,331 MB at sane 10 B/tri
  vs <500 MB gate: FAIL ~33x. Buildings are mostly NOT copies.
- Verdict: resident HD instanced pool is dead. Any instanced design
  needs drastic per-archetype LOD simplification and/or streaming.

## Cat 1 — cluster-LOD DAG (measured, meshoptimizer v1.0 clusterlod)
500 region archetypes incl. largest, 17.21M input tris:
- DAG build median 19.26 ms/archetype (mean 61.7, p95 289),
  1,792.6 ms per 1M tris, DAG = 1.98x input tris.
- Derived island DAG build: 28.6 min median-scaled / 48.8 min
  tri-weighted, single-thread.
- Derived region streamed working set at 8 B/tri: street 463 MB,
  overview 51 MB, vs current 4,668 MB preload. Whole region DAG
  pack 1,404 MB at 8 B/tri.
- Kill criteria PASS as streamed clusters, FAIL as resident pool.
  Cat 1 lives as: stream clusters, not tiles.

## Cat 2 — quantized clay pack + render (measured)
- Pack PASS: 9.43 B/tri all-in (1.022M tris; meshlets, u16x3 local
  pos, u8 local indices, 32B cluster header, no stored normals —
  flat normal via dFdx/dFdy). Kill line was 12 B/tri.
- Render FAIL: GPU median 7.24 ms at 40 instances / 40.9M tris
  (Godot 4.7.2 CompositorEffect + draw_list_draw_indirect,
  vertex/SSBO-decode bound). Kill line was 4 ms.
- Packing alone is insufficient; drawn-tri count must drop via
  Cat 1 LOD/culling. Cat 1 + Cat 2 together is the live direction.
- Real downtown slice (524 placements, 12.0M tris) rendered
  recognizable but flat/wrong shade/no shadows — see look target.

## State / next
- Step 2 ingest (HANDOFF-MAP-STEP2.md) was stopped by Po at batch
  19/76, 2,448 reduced, nothing committed from that run. Resume only
  on Po's explicit go; recount found/23055 first (cache grew since).
- Nothing from proofs/benches is in the pipeline. Scratch evidence
  lives on Po's PC under AIScratch\turf-editor\proofs\ (not in repo).
- Next honest step: prototype Cat 1 + Cat 2 on a real slice at the
  old look (shade, shadows, upright camera), screenshot for Po's
  eyes, GPU ms measured. No visual pass = no stacking.
