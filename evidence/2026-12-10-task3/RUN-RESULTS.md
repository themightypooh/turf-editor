# RUN-ON-PC section 3 (task 3 round 1) - STOPPED at 3b, decision needed

Date: 2026-12-10 evening. Branch claude/island-map-tasks at ded0ca2.

## 3a done
- cargo test --release: 40 passed, 0 failed, 1 ignored.
- cargo build --release: exit 0.

## 3b stopped: ingest is a full TMC4 re-pull, not just pool resources
ingest_water.ps1 verified before running: TURF_REFRESH_WATER=1, refresh set
is only resources with pool/fountain/pond water members. But ingest()
(build.rs) also counts every cache file whose magic is not the current
TMC4 as missing. The cache (102,813 .tmc) is mostly pre-TMC4, so:

    island 3D: 2725 detailed tiles, 74952 resources before cache reuse
    island 3D: 6154 resources re-pulled for pool and fountain water
    ingest: 74952 resources needed, 1566 already cached, 73386 to extract
    ingest: 144 batches, 6 parallel workers

73,386 extractions at the measured ~4,197 per 230 s is roughly 67 min,
past the runbook's 60 min hard timeout, which would have killed it
part-way with pool refresh incomplete. peepop stopped the ingest process
tree it started after ~402 s instead of letting it run. Cache files
already rewritten before the stop stay rewritten; nothing else was touched.
Full log: ingest.log / ingest.log.err in this folder.

## Decision for Po / Duet (pick one)
1. Authorize the full TMC4 re-pull (about 67+ min at the measured rate,
   raise TimeoutMin to 120). It is needed before the final bake anyway
   (glass), and then 3c-3e run as written with pool water present.
2. Duet changes ingest so TURF_REFRESH_WATER refreshes only the water
   set and accepts older cache versions for everything else, then rerun
   3b (6,154 resources, roughly 6 min at the measured rate) and 3c-3e.

## Not run
3c patch bake, 3d export/shots, 3e gate: held, because baking before the
pool re-pull would produce shots/manifest without the pool water this
round exists to check, and the results would be superseded either way.