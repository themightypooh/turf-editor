# Whole-island 3D map: defect survey (2026-12-10)

Read-only survey of the current bake (`map3d/island`, manifest version 2, world_version 18, 2,709 tiles). Nothing in the repo or in `map3d/island` was changed.

**Captures:** 82 frames at 1280x880, taken off-screen with `C:\Users\themi\AIScratch\turf\survey\probe.gd`. Every view reached the settled state (all wanted ground, block and clay tiles resident, no jobs or uploads pending, held for 30 frames).

- Frames: `C:\Users\themi\AIScratch\turf\survey\frames\<name>.png`. Shot list: `survey\shots.json`. Per-shot residency and triangle log: `frames\log.json`.
- Contact sheets: `survey\sheets\*.jpg`. Zoomed crops: `survey\crops\p1.jpg`, `p2.jpg`, `p3.jpg`, `dt_z2_sw.png`.
- Scratch is wiped after 7 days. Copy anything worth keeping.

**Frame names:** `<place>_z<zoom>_h<heading>`, plus `_night_` (hour 22) and `_plan_` (straight down). Places: downtown, airport, seashell, kalaga, keylento.

**Random land tiles:** `tile<x>_<y>_z2_h0` and `_z5_h120` for tiles 27_10, 19_14, 29_51, 42_22, 12_31, 14_20, 31_8, 13_47, 36_37 and 36_42. The last two are deck tiles.

**Layers:**
- **(a)** mesh cache / extraction
- **(b)** tile bake
- **(c)** Godot loading and rendering only, no rebake

---

## High

### 1. Most nearby tiles have no buildings (loader budget) — (c) — KNOWN, confirmed
- **Looks like:** street views show buildings only on the 4–6 tiles nearest the centre. The rest is bare ground with painted roads.
- **Where:** downtown -475.27,-293.47.
  - `downtown_z2_h0` / `_h120`: residency [28 ground, 4 of 28 with blocks].
  - `downtown_z4_*` and `_z8_*`: 6 tiles with clay. At z4 the other 22 ground tiles have nothing standing on them.
  - The same pattern holds at every place: Seashell z2 has 7 of 28 tiles with blocks.
- **Cause:** `RESIDENT_BUDGET` 160 MiB at 72 B/triangle (`app/map3d_stream.gd:12,17`) and `CLAY_TRIANGLE_BUDGET` 2.6M (`:38`), filled nearest first in `_prioritize` (`:385-406`). Downtown Tier 2 tiles are 0.5–2.4M triangles each.
- **Fix:** the Godot-ready vertex format and the budget sized to the GPU from `HANDOFF-MAP-POPIN.md` steps 1–2. The format change needs a cheap re-pack pass in (b), not a full rebake.

### 2. Freeway decks shredded into tan and grey triangle confetti (z-fighting) — (c)
- **Looks like:** downtown 2-layer freeways look torn apart at clay zoom. Grey Tier 2 deck triangles poke through the tan clay deck.
- **Where:** `tile36_37_z5_h120` (-896,640; crop `p1.jpg` top-left), `downtown_z4_h0` bottom-left, `downtown_night_z4_h120` (crop `p3.jpg`). Affects all 11 deck tiles (36_37 … 42_42).
- **Cause:** decks are drawn twice, coplanar.
  - The `.decks` Tier 2 mesh is attached to the ground node when the ground tile loads (`app/map3d_stream.gd:515-516`) and is never hidden.
  - The clay pass also includes the same deck placements (`world3d.rs:295` passes all of `job.blocks`; `transport_deck` only exempts them from the lane cut).
  - `_show_blocks` hides only the Tier 2 blocks holder (`map3d_stream.gd:541`).
- **Fix (c):** hide the deck child when clay for that tile is resident, the same way as `_show_blocks`. Alternatively, in (b) leave `transport_deck` placements out of the clay pass.

### 3. Bridges and ramps have no road surface: railings float in the air — (b)
- **Looks like:** curved ramps are two parallel tan railings with slats and nothing between them. Hill bridges are railings over an empty gap, with the road painted on the valley floor stopping at the abutments. Truss bridges are trusses over open water.
- **Where:**
  - `downtown_z8_h120` (ramps over the street), `downtown_z4_h0`, `downtown_plan_z6`.
  - `kalaga_z8_h0` (-3347.8,6783.9; crop `p1.jpg` top-right).
  - `tile14_20_z5_h120` (-6528,4992; crop `p1.jpg` bottom-right).
  - `tile27_10_z5_h120`.
- **Cause (likely, member names not checked one by one):** `clay3d.rs:135` drops every clay face whose centre lies in a lane's vehicle envelope (lane surface −0.3 m to +4.8 m, `clay3d.rs` `LaneGrid::contains`).
  - A bridge or ramp deck sits exactly on its own lane, so its driving surface is deleted. The railings at the lane edge survive.
  - Only `transport_deck` placements are exempt (`world3d.rs:32`). That name test only matches the downtown `_road_…_fw_2layer_` / `dn_fw_…_block_` parts: 11 tiles island-wide. Every other bridge, ramp and overpass is cut.
  - 5.8M clay triangles are dropped this way island-wide (sum of `clay_lane_triangles`).
- **Fix:** only cut faces that lie inside the clearance: centre z more than about 0.5 m above the lane surface, or non-upward faces. Never cut an upward face within ±0.5 m of the lane surface. That face is the road. Then give deck tops road colour and paint (see 12).

### 4. Far-view (Tier 2) bridges and overpasses are solid white walls down to the ground — (b)
- **Looks like:** at z0.7–2, bridges and viaducts read as white slabs or dams, filled down to the valley floor or water.
- **Where:** `kalaga_z0.7_h0` (white bars across valleys; crop `p2.jpg` bottom-right), `kalaga_plan_z2`, `tile19_14_z2_h0`, `tile27_10_z2_h0`, `tile29_51_z2_h0` (right edge), `keylento_z0.7_*` (causeway), `tile14_20_z2_h0` (bridge as a dark box).
- **Cause:** the Tier 2 proxy extrudes every roof outline down to the terrain foot (`proxy3d.rs:1056` `foot`, used for all walls in `build`). An elevated deck therefore becomes a curtain wall. Only lane openings at the same level are kept open (`lane_opening`).
- **Fix:** for a member whose roof is far above the terrain or water under it, extrude only a deck-thickness fascia (about 1–2 m). Keep piers from the source mesh.
- **Note:** the same white/grey proxy also gives towers a hollow frame roof (`downtown_z2_h0` crop `dt_z2_sw.png`). See 7.

### 5. Ragged detailed patch inside a pixelated, different-coloured 8 m overview — (c) + (b)
- **Looks like:** at z0.7 the sharp detailed ground forms an irregular cross shape. Around it is the 8 m/px overview: blocky, greener, with roads in a different style and a hard rectangular edge.
- **Where:** `airport_z0.7_h0` (-2557.4,-558.8), `kalaga_z0.7_h0` / `_h120` (crop `p2.jpg`), `downtown_z0.7_*`, `seashell_z0.7_*`.
- **Cause:**
  - `MAX_TILES` 28 (`map3d_stream.gd:10`), cut by distance at `:372`. The camera at z0.7 sees far more than 28 tiles.
  - The overview is a 64 m height mesh with an 8 m colour atlas, using a different palette from the tile bake (`world3d.rs` `write_overview`).
- **Fix:**
  - (c) Allow many more ground-only tiles at low zoom, using small ground mips. Ground is about 2.3 MB per tile; a 520 px webp with mips dropped to 128 px costs about 64 KB of GPU memory.
  - (b) Bake the overview from the same ground tiles (downsampled 2 px/m webps), so palette and road style match.

### 6. Rectangular light and dark patches in the sea at detail/overview borders — (c)
- **Looks like:** square-cornered staircase patches of a different blue in open water.
- **Where:** `seashell_z0.7_h0` (crop `p2.jpg` bottom-left), `seashell_z0.7_h120`, `keylento_z0.7_h120` (crop `p2.jpg` top-left), `keylento_z0.7_h0`.
- **Cause:** water is treated differently in the two layers.
  - Detailed tiles bake water as `render::water_colour(depth, …)` into the webp (`preview3d.rs:209`).
  - The overview shader swaps near-deep colour for `ocean` emission (`map3d_stream.gd:74-77`).
  - The ground shader (`app/map3d_ground.gdshader`) does no such swap, so the same sea has two tones.
- **Fix (c):** apply the same deep-water to ocean replacement in the ground shader, or drop it from the overview. Better still, bake both layers from one water function.
- **Blue hairlines:** the hairlines between tiles that the earlier handoff mentioned were **not** seen in any of these 82 frames.

### 7. Glass towers are bare floor plates; glass-only members missing — (a) — KNOWN, confirmed
- **Looks like:**
  - Close up: stacked tan slabs with grey mullions and no skin (`downtown_z8_h120`, `downtown_z4_h120`, `tile36_42_z5_h120`).
  - Far: towers with hollow frame roofs and floor grids visible inside (`downtown_z2_h0`, crop `dt_z2_sw.png`).
  - 76 members named `glass`, and others, are absent altogether (listed in `skipped_without_surfaces`).
- **Cause:** `cache.rs:323-325` returns `Shade::Skip` for any BLEND material that is not a decal.
- **Fix:** keep BLEND glass as an opaque surface with a tinted average colour, as a separate layer flag so the bake can colour it (glass grey-blue, night windows). The reducer then needs the raw models again, so this means re-extraction.

## Medium

### 8. Checkerboard holes in clay lattices and façades — (b), with a (c) workaround
- **Looks like:** regular checkerboards of missing triangles on thin panels and lattices. The clay ground shows through (green/tan chessboard).
- **Where:** `kalaga_z8_h0` (lattice structure near the sign; crop `p1.jpg` bottom-left), `downtown_z4_h0` (tower face, tan/grey squares).
- **Cause (likely):** `clay3d.rs:126` deduplicates faces by their sorted welded vertex keys, which ignores winding.
  - On double-sided thin parts, front and back triangles collide. Whichever comes first survives, which can alternate per quad.
  - The building material culls back faces, so about half the panel disappears in a checker pattern.
- **Tier 2 too:** the z2 tower checker (`downtown_z2_h0`) is a Tier 2 proxy. It may be real alternating balconies made unreadable by missing glass (7). Check it against the game.
- **Fix:** deduplicate with an orientation-aware key (sorted keys plus the sign of the normal), or emit both sides. Quick check in (c): set `cull_mode = CULL_DISABLED` on the blocks material and see whether the checker closes.

### 9. Ground is blurry and stair-stepped at street level — (b) — KNOWN, confirmed
- **Looks like:** soft mush, pixel-stepped road and kerb edges, crosswalks as fuzzy blocks.
- **Where:** `downtown_z8_*`, `keylento_z8_*`, `seashell_z8_*`, `airport_z8_*`.
- **Cause:** ground is baked at `grid::MAX_MPP` 0.5 m (2 px/m, `grid.rs:11`) and shown at up to 8 px/m.
- **Fix:** bake near-town tiles at 4–8 px/m (disk cost in `HANDOFF-MAP-POPIN.md` plan step 4). Road and paint could instead be drawn as vector meshes from `roads3d` lanes at runtime, which keeps them sharp at any zoom.

### 10. Rural ground is flat and smeary, with straight-line colour seams — (b)
- **Looks like:**
  - Hills are large soft blobs of tan and green with no detail at z4–8 (`kalaga_z4_*`, `kalaga_z8_*`, `tile19_14_z5_h120`).
  - Straight and diagonal boundaries cut across hillsides where one colour field meets another (`tile19_14_z2_h0`, crop `p2.jpg` top-right; `kalaga_plan_z2` bottom-right).
- **Cause:** where the terrain raster has no sample, `ground_tile` falls back to the 8 m fallback colour (`preview3d.rs:201-204`). Terrain materials are averaged to one colour per layer (`cache.rs` `Shade::Lookup` / `TwoLayer`). Raster coverage edges then show as straight seams.
- **Fix:** blend the fallback in over a few metres instead of a hard switch. Add procedural, world-space low-contrast detail by material class in the ground shader (c), so hills read at close zoom.

### 11. Pale "camouflage" outlines around every grass patch — (b)
- **Looks like:** a pale 1-px rim around every green cluster, giving doodled camouflage over dunes, verges and lawns. At 2 px/m it is also pixel-stepped.
- **Where:** `seashell_z4_*`, `seashell_z8_*`, `seashell_plan_z6` (dune strip), `tile12_31_z5_h120` (crop `p3.jpg`), `keylento_z8_h0`, `airport_z8_*` (green crosses).
- **Cause:** `preview3d.rs:250` paints `GRASS_EDGE` (`render.rs:43`) on any grassy pixel that touches a non-grassy one. On mottled terrain that means everywhere.
- **Fix:** only edge lawns above a minimum area or with a smoothed mask, or drop the edge on island tiles.

### 12. White Tier 2 vs tan clay: two palettes, one-frame swap, mixed in one view — (b) + (c) — KNOWN, confirmed
- **Looks like:**
  - Buildings flip from white/grey to tan in one frame at `CLAY_PPM` 2.6.
  - At mid zoom some tiles are white and others tan in the same view (`seashell_z8_*`: 8 tiles with blocks, 7 with clay; `kalaga_z4_*`: 20 vs 16; `tile14_20_z5_h120`).
  - Freeway decks are grey in Tier 2 and tan in clay.
  - Clay roads on decks are tan with no asphalt or paint.
- **Cause:**
  - Palettes: clay `ROOF/WALL/UNDER` at `clay3d.rs:22-26`; proxy `ROOF`/`BASE` and freeway `[105,116,121]` at `proxy3d.rs:1006-1007`.
  - Swap: `map3d_stream.gd:36` and `_show_blocks`.
- **Fix:**
  - (b) One palette for both tiers. This is the user's approved near-white roofs and cool grey walls from the handoff, so clay should be near-white, not tan. Deck tops in road grey with lane paint from `roads3d`.
  - (c) A short cross-fade or dither between tiers.

### 13. Smeared, blurry shadows — (c)
- **Looks like:** tower shadows are large soft grey fog over streets. Close-up shadows have no crisp edges.
- **Where:** `downtown_z2_h0` (crop `dt_z2_sw.png`), `downtown_z8_*`, `airport_z8_*`.
- **Cause:** one orthogonal shadow cascade over 1,250 m with blur 3.2 (`app/map3d.gd` `_add_lighting`: `SHADOW_ORTHOGONAL`, `directional_shadow_max_distance = 1250`, `shadow_blur = 3.2`).
- **Fix:** use PSSM 2/4 splits, scale `directional_shadow_max_distance` with zoom (about 2.5× the visible span), and lower the blur.

### 14. Fine stipple / dot texture over the ground at close zoom — (c)
- **Looks like:** a regular dotted halftone over terrain and lawns.
- **Where:** `kalaga_z8_h0` (crop `p1.jpg` bottom-left), `tile12_31_z5_h120`, `keylento_z8_h0` (crop `p3.jpg`).
- **Cause (likely):** island SSAO at LOW quality, half size (`map3d.gd` `environment_set_ssao_quality(LOW, true, …)`, radius 3.1, intensity 1.65), or shadow acne. Not yet isolated.
- **Fix:** capture once with SSAO off and once with a higher `shadow_normal_bias` to tell which. Then raise SSAO quality / full size, or disable SSAO on the ground material.

### 15. Pale tyre and scuff scribbles painted on the ground — (b)
- **Looks like:** large white-grey swirls over lots and verges.
- **Where:** `keylento_z8_h0` (crop `p3.jpg` bottom-right), `keylento_z4_*`, `keylento_plan_z6`.
- **Cause:** `render.rs:136` `prepare_preview_ground` keeps decals with luma ≥165 unless they are pure white. Tinted skid and mowing masks pass.
- **Fix:** also reject decals that are near-neutral and high-luma outside road lanes, or filter by decal material name (`tyre`, `skid`, `tread`, `mow`).

### 16. Seashell hotel courtyard: dark jagged sawtooth ring — (b), cause unconfirmed
- **Looks like:** the courtyard of the block just south-west of centre is ringed with dark grey zig-zag shards.
- **Where:** `seashell_plan_z6` (crop `p3.jpg` top-right), `seashell_z8_h0`, `seashell_z4_h0` (1917.96,455.93).
- **Cause (guess):** `WELD` 0.14 m (`clay3d.rs`) collapsing stepped terraces or balconies into slivers, or missing glass (7) exposing interior walls. Needs a closer probe of that one member.
- **Fix:** verify on the member first. If it is the weld, use a smaller weld for faces near vertical edges.

## Low

### 17. Floating objects — (b), cause unconfirmed
- **Looks like:** a tilted tan slab on thin legs hovering above the ground, and two long thin lines spanning the scene in mid-air.
- **Where:** `tile12_31_z5_h120` (-7040,2176; crop `p3.jpg` bottom-left).
- **Cause:** possibly cables or rails not caught by `surface_clutter` (`world3d.rs:44`; it filters `cable`/`wiring`/`wires` but not, for example, `wire_` / `zip` / `line`). The slab is possibly a placement with a wrong pivot. Unchecked.
- **Fix:** list the member names in that tile and extend `surface_clutter`.

### 18. Pools, fountains and standing water missing — (a)
- **Looks like:** empty basins. Seen from the manifest, not confirmed visually.
- **Cause:** 562 `pool` and 1,898 `water` members are in `skipped_without_surfaces`: their water planes are BLEND and skipped by `cache.rs:324`.
- **Fix:** handle with 7. Keep BLEND water planes as a water layer, or paint pools into the ground from their footprint.

### 19. 25 resources absent from the bake — (a)
- **Looks like:** individual buildings or props missing.
- **Cause:** `build/map/map3d-render-missing.json`. In `map3d-ingest.json` they fail with "missing field `drawable`" (SixNG output without a drawable) or "cannot find the file".
- **Fix:** re-extract those 25. They may need a SixNG fix for drawable-less model.json.

### 20. Tier 2 walls in shadow read as flat cardboard — (c)
- **Looks like:** every wall facing away from the sun is one flat dark grey. Tall towers become silhouettes with no form (`downtown_z2_h0`, crop `dt_z2_sw.png`).
- **Cause:** constant-colour ambient light at 0.44 (`map3d.gd` `_add_lighting`). The block shader uses no normal-based tint.
- **Fix:** hemisphere or sky ambient, or a small per-orientation tint in `map3d_blocks.gdshader`.

### 21. Night windows are procedural on every wall above 8 m — (c)
- **Looks like:** lit squares appear on bare floor-plate towers and on blank walls alike (`downtown_night_*`, `seashell_night_*`).
- **Cause:** `map3d_blocks.gdshader` grids windows over any vertical face above y 8.
- **Fix:** once glass is kept (7), light only the glass layer.

### 22. Frame rate is lower than expected — (c), observation only
- **What was seen:** after settling, `Engine.get_frames_per_second()` read 35–50 at several z2 views with about 1.5M resident triangles (`downtown_z2_h120` 35, `kalaga_z2_h0` 39), on an RTX 5060 Ti.
- **Caveat:** a 1-second average sampled once, so it may include upload frames. Measure properly with p95 before acting.

## Checked and not seen
- **Blue hairlines between tiles:** none in these frames.
- **Roads painted through buildings or over water:** not observed. Under bridges the road paint correctly stops (`at_ground`).
- **Vegetation:** scale and placement looked plausible; no floating trees seen. Trees under decks are capped by design.
- **Missing ground tiles:** none. Every wanted ground tile loaded in every shot (`log.json`).
- **Overview:** coherent coast and island shape at 0.043. The coast is blotchy at that scale, but acceptable.

## Summary
- **Count:** 22 defects: (a) 3 (7, 18, 19); (b) 10 (3, 4, 8, 9, 10, 11, 12, 15, 16, 17); (c) 9 (1, 2, 5, 6, 13, 14, 20, 21, 22).
- **(a):** glass and water planes (7, 18) are the only reason to re-extract, and that is the slowest step. Bake fixes 3, 4, 8, 11, 12 and 15 work from the existing cache. Godot-only fixes 2, 6, 13 and 14 can land and be checked before any bake.

## Po's look-around, 2026-12-10 (old build). Each must be fixed and re-shot in step 6
| # | Defect | Likely cause | Fix in |
|---|---|---|---|
| P1 | Ground blurry almost everywhere | ground raster 4 px/m at best, and soft game ground fills | step 3: an 8 px/m street level (L3 ground) plus a sharper raster |
| P2 | Gas station has no canopy columns or pumps; other key infrastructure likely the same | small props filtered out or absent (23,055 absent guids) | step 2 repull + prop-size filter audit |
| P3 | Walls are patchy | per-vertex colour sampled from dirty textures | step 3: one grey in clay; real materials only on selection |
| P4 | Roof is blotchy mud | same vertex-colour bleed, plus roof decals baked in | step 3 |
| P5 | Hole in the ground near the waterfront | missing terrain or ground piece | step 1/5 gate: hole scan |
| P6 | No road under bridges (likely island-wide) | ground raster drops lanes under decks | step 3 raster: draw the lower lane, not just the deck |
| P7 | Planters/benches crude | coarse LOD props + vertex colour | step 2/3 |
Also sweep for more cases of each before delivery.
Po's scope for P2/P7: tighten what's there and fill empty space with props big enough to read (canopies, pumps, columns, planters). Don't recreate every small prop.
