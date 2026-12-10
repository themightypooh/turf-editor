# RUN-ON-PC sections 1-2 results (2026-12-10 evening, peepop on Po's PC)

## Section 1: shape-fix shots
- Exe exported from origin/main (9742c7f) at 2026-12-10 18:45:01, same exe for before/after bakes.
- shots-before2 and shots-after: 14/14 views settled=true, both logs end SHAPE DONE, exit 0.
- Pushed: shots-after/ (14 PNG + shape_probe.log + stderr.log); 4 new before views
  (shell_downtown_z4, shell_marina_z4, glass_tower_z6, glass_tower_z6_w) + log into shots-before/.
- Visual check (factual, look verdict is Po's): shell_marina_z4 before shows a floating
  brown building top-centre, absent in after. shell_downtown_z4 renders the waterfront
  amphitheatre both sides, no obvious floating box either side. glass_tower_z6 renders
  the curved glass towers.
- Exit stderr: RID/material leak ERRORs at shutdown only (also in stderr.log).

## Section 2: trees and props
- cargo test --release: 35 passed, 0 failed, 1 ignored. cargo build --release: exit 0.
- Seashell patch bake (region 1700,300,2100,620): exit 0, 216.8 s wall (215.7 s bake),
  306 nodes, 163,360,543 bytes. L0 266 / L1 8 / L2 32 (8,728,256 tris, 8,730 scenery),
  over_budget 0, recon 1552583/1552583, absent 2224.
- Sky shells line: placements: sky shells excluded = 182 records, 13 names:
  dn_20_int_hse_14_exterior x1 (lowest z 94), dn_31_jason_exterior x1 (lowest z 250),
  fh_shl_07_cave_lightbox x1 (lowest z 123), int_ufo_exterior_shell x1 (lowest z 150),
  prop_am_alarm_exterior_01a x18 (z 41), 02a x17 (z 43), 03a x4 (z 41), 04a x37 (z 40),
  05a x71 (z 40), 06a x22 (z 40), prop_am_bk04_lightbox_01a x1 (z 163), 01b x4, 01c x4.
- Before-shots exe: scratch exe/build/TURF.exe dated 2026-12-10 18:29:14 (pre-branch).
  7/7 settled, FOLIAGE n/a on every view (no trees code).
- Branch exe exported 2026-12-10 18:50:26, exit 0, no SCRIPT ERROR / Parse Error.
  Desktop TURF.lnk -> AIScratch\turf-editor\exe\build\TURF.exe (that same exe). YES shortcut opens it.
- foliage.bin (4.62 MB) copied from repo map3d/island (copy only) beside exe map data
  and into the Seashell patch.
- After-shots (region data): 7/7 settled. FOLIAGE park_z2_h120 tris=3,416,550 (close 0/mid 8/far 22);
  downtown views tris=3,251,140 (2/1/13); seashell views tris=0 (no detail nodes in region data, expected).
- After-seashell shots (patch data): 7/7 settled. FOLIAGE seashell_z2 tris=3,423,167 (0/6/10);
  seashell_z6 and seashell_z9_street tris=3,495,923 (1/0/7); park/downtown tris=0 (outside patch, expected).
- Visual check: park_z2_h120 after shows trees throughout the park/streets, before shows none.
  seashell_z6 renders the Seashell blocks with palms visible at the edges.
- Step-1 gate, 5 reps (+rep 0): exit 0. STEP1 DONE hole_frames=0 settle_px=0 open_px=0
  unsettled=0 pops=0 fallback_frames=0, cover_ms=5729. Every PATH/COLD view settled=true,
  holeF=0, pops=0. VRAM 4,809 MB at cover lift (baseline 4,668 MB, +141 MB);
  resident tri 52,296,470 by rep 1 (43,245,499 at cover lift, 453 resident).
  p95: reps 0-4 mostly 2-10 ms uncapped (out_overview up to 29.0 ms rep 1, z0.7 29.7 ms rep 0);
  rep 5 p95 16.9-21.2 ms across views. Full numbers in gate/stdout.log + gate/step1_log.json.
  Gate images all under 5 MB, all pushed.