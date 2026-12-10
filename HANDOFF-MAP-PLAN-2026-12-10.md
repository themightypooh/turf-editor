# HANDOFF: map3d island, Po's decisions + plan (2026-12-10)
Written by Claude (cloud planner) after grilling Po. Read with HANDOFF.md, HANDOFF-MAP-STEP2.md and MAP-DEFECTS.md. Po's decisions below override earlier docs where they differ.

## Po's decisions (binding)
1. Buildings: ALL GREY CLAY. No vertex colour, no tints, no sampled texture colour. Depth comes from lighting + shadows only. (Fixes P3/P4 blotchy walls/roofs.)
2. Building detail: keep EVERYTHING (AC units, railings, antennas, ladders). Do not drop thin parts to clean up.
3. Ground: stays coloured (grass/dirt/sidewalk/road), but MUCH higher resolution. Blurry ground (P1) is the top look complaint after the outskirts.
4. Props: add a good selection of props big enough to read, to fill blank space (canopies, pumps, columns, planters, benches, bus shelters, etc.). Not tiny clutter.
6. Glass is an accent exception to all-grey (also fixes MAP-DEFECTS #7, glass members missing). Po wants to SEE options: render the same downtown glass tower with 3 variants side by side (darker glossy grey; pale blue see-through tint; near-black) and let Po pick. Same approach for any other accent Po approves.
5. Full island bake: hard cap 3 hours wall-clock on Po's PC. Overnight not needed.

## Biggest finding: outskirts
Po: "besides the city, damn near none of it got made correctly" (shredded floating triangles, open lattices, stays shredded at full zoom).
Hypothesis (unconfirmed): the step-1 region bake covers only `-1243,-1061,293,475` and `-2900,-900,-2200,-100`. Everything else streams from the OLD bake (`map3d\island`, world_version 18), which predates the fixes. So the outskirts are not a new bug, they just were never rebuilt.
FIRST CHECK (read-only, ~5 min): take Po's outskirts view, find which quadtree node/tile serves it, and report its manifest/world_version and source folder. If it's v18 old data -> hypothesis confirmed, outskirts get fixed by the step-5 full bake. If it's v20 region data -> STOP and report; then it's a real extraction/bake bug and needs its own investigation (dump member vert/tri counts and degenerate % for one shredded building's .tmc).

## Plan (order)
Step 2 (resume, spec in HANDOFF-MAP-STEP2.md, unchanged except):
- Before rerunning, confirm `cmd_ingest` skips ids that already have a TMC3 cache file (build.rs:317 `ingest`). If it doesn't, filter absent_ids.txt to the still-missing ids first, so the run resumes after batch 34 instead of redoing 4,440.
- Prop filter: keep the threshold change (>=1.5 m footprint side OR >=2.5 m tall). Po's decision 4 widens P2 scope: report a candidate list of readable prop families present in the region (name, count, size) for Po to pick from. Don't invent props.
Step 3 (look):
- Clay buildings: one grey material, drop vertex colour entirely (clay3d.rs colours, blocks shader). Keep all members (decision 2).
- Ground: raise street-level raster (P1 plan: 8 px/m L3 ground) and fix P6 lower lane under decks. Report VRAM/disk cost per km^2 so step 5 fits.
- Also from MAP-DEFECTS high list if cheap: #2 freeway deck z-fighting, #3 bridges without road surface.
Step 4: rip-out list as planned.
Step 5 (full bake): before running, time the region bake and extrapolate to the whole island. Must be <= 3 h total. If over, report the estimate and the knobs (ground px/m, coarse-level budgets) instead of running. Never start the full bake without Po's explicit go.
Step 6: deliver as planned. Include before/after of an outskirts spot from Po's screenshot area.

## Rules (unchanged)
Local commits only, never push. Hard timeouts on every exe/bake/ingest. Kill only processes you started (ask Po about orphan sixng PIDs). Don't touch repo map3d\island. Don't judge the look yourself; Po decides. Questions to Po: multiple choice, one at a time.

## Audit of what already exists (map3d look, as of e5ee7cb)
- Buildings: one ShaderMaterial (map3d_blocks.gdshader) on ALL three payload submeshes [opaque, glass, road] (map3d.gd ~line 104). Colour = baked per-vertex palette (CUSTOM0). Orientation sky-fill so shaded walls read. => grey clay = replace `paint.rgb` with one grey (or bake grey); keep the fill/side shading.
- Glass: already a separate submesh in every .t3 payload, but drawn with the same building material. => the glass variants are a material swap on submesh 1, no rebake needed for the look test. Missing glass members (#7) is separate (extraction).
- Night: procedural lit windows on walls > 8 m (#21) + real game light/sign positions with a 132-light pool and neon (map3d_night.gd) + lamp shader on streetlight props. Time slider exists.
- Vegetation: real plant models from the user's game as clay (flat wood + species green), 3 LODs, road-trimmed (map3d_foliage.gd).
- Water: sea/shallows/ripples/night sheen live in the ground shader off the ground palette; water.rs has authoritative water quads. Pools/fountains missing (#18).
- Roads: procedural markings (centre/lane/curb lines, US dash pattern) from the lane graph, only at <= 1 m/px ground step (roads3d.rs).
- Props: 15 procedural stand-ins in map3d_scenery.gd: bench, streetlight, pylon, sign, stop sign, bollard, parasol, cabinet, container, lifeguard tower, planter, traffic signal (+ palm/broadleaf/conifer). Real game props pass the bake only if prop_ reach >= 1.5 m (placements.rs ~line 139).
Genuinely missing accents: distinct glass, pools/fountains. Everything else in the accent list already exists and should just be tuned to sit right against grey clay.

## Execution 2026-12-10 (steps 2-3, region only; full bake NOT run)
- Outskirts check: exe serves format-4 region bake (AIScratch exe/map3d/island),
  not repo v18. Outside regions only coarse L0 nodes exist (24 m error, no
  children; e.g. Kalaga 543 tris vs 55,994 clay tris in v18) — shredded at
  full zoom because no finer node was ever baked there. Hypothesis confirmed
  in effect; full bake is the fix.
- Step 2 ingest done: 23,055 listed, 16,310 already cached, 6,745 extracted,
  6,957 reduced, 112 failed (all file-not-found), 1,761 s. Found after:
  23,036/23,055, 19 missing. Cache 102,813 .tmc.
- Prop filter: reach >= 0.75 m (footprint >= 1.5 m; covers >= 2.5 m tall),
  was reach >= 1.5 m (3 m footprint). Tests pass.
- Region rebake: 333 s, 466 nodes, 716 MB (was 521 MB), L2 47.3M tris,
  absent resources in bake 2,224, over_budget 0. VRAM in probe 5,119 MB
  (was 4,683 MB). Screenshots AIScratch step2\ before_/after_ (downtown,
  planter, plaza planter, airport canopy).
- Step 3 grey clay #C8C4B8, vertex colour dropped for opaque, roads keep
  paint, night windows kept. Glass 3 variants side by side in AIScratch
  step3\glass_variants_side_by_side.png — Po to pick, default variant 0 is
  a placeholder. Downtown glass submesh is mostly bands/pyramids; tower
  facades are opaque submesh, missing glass members (#7) still extraction.
- Ground 8 px/m NOT landed: source raster is 4 px/m (SS=2), scale=4 breaks
  sampling (ss=0) and derived VRAM +2.8-3.5 GB over the 8 GB card. Needs
  SS=4 + loader resize + budget cut, test-bake + measure first. P6 lower
  lane cause confirmed (single-layer RoadPixel), fix needs Rust + rebake.
- Full-island bake estimate (derived): region bake 333 s for 2 regions;
  island detail everywhere is not a linear scale-up of that (region roots
  10/266 with detail). Do not start without Po go + a timed extrapolation
  from a larger test region. 3 h cap unverified.

## Final bake spec (Po grill, 2026-12-10 evening) — ONE final bake, binding
Po wants one final good bake. Everything baked must be right before it runs.
Baked fixes (all in):
1. Ground 8 px/m at street level, but NOT VRAM-needy: GPU-compressed ground textures (BC1/BC7 via Godot VRAM compression or baked compressed), so it costs <= today's RGBA8 4 px/m. Test-bake + measure VRAM first.
2. Road under overpasses (P6): 2-layer RoadPixel, ground picks at-ground layer.
3. Bridge/ramp road surfaces (#3): stop cutting upward deck faces at lane level.
4. Missing tower glass (#7): extraction fix (cache.rs BLEND -> Shade::Skip), re-pull glass members BEFORE bake.
5. Pools and fountains (#18) as water in the ground.
6. Outskirts: Po says nearly everything outside the city is broken/in pieces. Confirmed in check shots (Seashell/Kalaga/Key Lento): outside the 2 region bakes only coarse L0 exists. Full bake gives every area full levels. PROVE on a test patch at an outskirts spot (Seashell + Po's screenshot area) before the full run.
Far levels: keep as now (small buildings appear on zoom). No bake change.
Runtime only, no bake: smoother building swap transition; closer max zoom-out (overview island is ~15% of frame now).
Colour: clay grey + glass variant are runtime; pick any time.
Bake cap 3 h; time the test patch and extrapolate first.
7. VEGETATION + scenery props (Po caught 2026-12-10): the step-1 quadtree stream (`app/map3d_quadtree.gd`) never draws `.scenery` — only old `map3d_stream.gd` did (Scenery/Foliage, lines ~34-643). Trees (real-plant proxies, `map3d_foliage.gd`, 3 LODs, road-trimmed) and procedural props (bench, streetlight, ...) are MISSING from the current map. Region bake writes 155 `.scenery` files but `exe\map3d\island` has no `foliage.bin` (only repo `map3d\island\foliage.bin`, 4.8 MB, built by `tools/map3d-foliage.gd`). Fix: wire scenery per quadtree node into the new stream (fade with node), ensure the full bake writes `.scenery` for every detail node and `foliage.bin` lands beside the data. Prove with downtown park + Seashell before/after shots. Rules: [[feedback-map-vegetation]] — stylized proxies from real plants, not procedural, never ship extracted models.
Po answers on audit (session map-content-audit, report in AIScratch\turf-editor\audit-20261210):
- Fix 7 is the biggest filler (89,695 trees + 107,830 props already in .scenery; foliage.bin exists in repo map3d\island, 21 shapes; just unwired + not shipped beside exe data).
- 8. Add potted plants (veg_pot_*, 16,363) AND beach debris (dead royal palms 1,280, driftwood 1,145) AND "more": any other readable vegetation families >= 0.75 m reach (bushes, hedges, tall grass) as stylized stand-ins in the same style, close zoom only. Fountains (as water) + hydrants too.
- Ground: 8 px/m L2, BC7 pre-compressed AT BAKE (exe can't compress at load: Image.compress err 2), zstd container on disk (~8-13 GB island OK). L1/roots also BC7. Road markings as runtime vector lines. Runway lights painted in ground.
- Parked cars/aircraft: Po picked "something else", unanswered — ask him before adding; default none.

## Po grill #2 (2026-12-10 night) — look + assets, binding
- Base style stays airport-preview clean (flat clean ground, faithful, no photo textures/clutter).
- BUILDINGS up close: FULL real geometry, the detail level of Po's approved pic (83,359-tri building: railings, open rooftop frame, balconies, ledges, window panels). Colour: NOT one flat grey any more -> shades for depth; render colour variants for Po to pick (incl. two-tone slate walls / light roofs like the pic, grey-shade schemes).
- GROUND: render variants (flat palette vs shaded grass/pavement). Road markings crisp at every zoom (runtime vector lines). Sharp ground BC7 pre-compressed at bake, ~8-13 GB OK.
- TREES/PLANTS: greens (shaded). Existing stylized real-plant proxies + pots + beach debris + bushes/hedges/tall grass >=0.75 m.
- PROPS: muted real colours (containers, parasols, etc.).
- CARS/PLANES: static stylized parked cars in lots + planes at gates, always there (no moving traffic).
- GLASS: old 3 variants rejected (were shown with glass missing). New options from scratch on real glass after fix 4.
- WATER: render options; wants subtle waves on beaches.
- LIGHT: bright midday default.
- OUTSKIRTS: same detail as city, whole island.
- ZOOM OUT: island + some sea margin.
- TRANSITIONS: invisible (slow smooth fade; detail may arrive a bit later).
- COST: Po refuses heavy cost. Research cheap ways to keep full-detail look in 3D: e.g. octahedral impostors / baked atlases for mid-far, HLOD merged meshes + baked normal/AO maps, meshlet/virtual geometry, aggressive simplify+detail textures. Pick what looks like the approved pic up close at low disk/VRAM; prove with numbers before the bake.
- ORDER: research cost -> render variant sheets (building colour, ground, glass on real glass, water+waves) -> Po picks -> spec fixes 1-7 + these -> test patch -> Po go -> one full bake.

## Po grill #3 (2026-12-10 late) — bake contents, binding
- Selecting buildings: NOT in scope (drop).
- Simplify as LITTLE as possible; NOTHING may sacrifice mesh accuracy (rules out lossy formats; any compact format must be proven lossless at visible scale).
- Far levels: KEEP every building (simplified) in the coarse levels (overrides "Far levels: keep as now" above).
- Parked cars/planes + props in muted real colours: IN.
- New shape bugs from Po, must be fixed before the full bake: (a) buildings floating in the air in the city; (b) thin scaffold/crane/tower poles come out too thin or vanish (grid weld + min face area drop thin members, same mechanism that made glass jagged).
- Glass: exact on detail rungs (payload.rs, BAKER_VERSION payload-3). On tile 2_39_43, glass went 104k -> 473k tris, but the per-tile budget then pushed that tile's weld from 0.56 to 0.84 (opaque 943k -> 515k). That breaks "no accuracy loss". Next: fix the budget or the simplifier so buildings keep their detail with the exact glass.
- Absent resources (2,224, 263k placements island-wide): 1,826 + ~380 are props (litter, barriers, traffic drums, loungers, crates, AC units, signs, office furniture). Only 19 are not props: 16 `*_hd` ground/terrain tiles (n04_w10_041_hd ... s17_w05_019_hd; suspected link to floating buildings), `nb_01c_geo-coco33`, `ss_rail_metroa_track10`, `tw10_06_fleashed03_bld`, `tw5_07_build_02`. Re-pull them before the bake and find out why they're absent.
