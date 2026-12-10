# TURF workflow

Decisions from the workflow grilling on branch `turf-workflow` (started 2026-12-10).
Base: the bare editor from `ui-strip-bare` (editing UI parked in `app/parked_ui/`).

## 1. What TURF is

TURF is an editor. The island map is a feature for editing the world that is already there:
it shows the island without using any game assets (nothing from the game ships in the package).
Once you pick an area on the map, TURF loads the real game assets for that area so you can edit them.

## 2. The flow stays the same as before the strip

Home, game folder, Open area map, pick an area, the game assets load, then edit. Nothing about
that order changes. The strip exists to redo the **UI/UX**, not the workflow, so the rest of
this doc covers screens, layout and feel.

## UI/UX decisions

### Asset Browser: the old bottom drawer (done)

The yellow top-left button is gone. The Asset Browser is back to how it worked before the strip:
a bar always along the bottom of the editor ("Browse assets >", with search and tile size on the
right). Click it and the grid slides up to about 40% of the window. Drag the strip above it to
resize (240 to 520 px), and the height is remembered (`user://turf_ui.cfg`, `[drawer] height`,
the same key the old editor used). The bar's text is 20 px instead of the old 12 px.
Built in `app/editor_ui.gd`; checked by `tests/ui-strip-bare-check.gd --phase bare`.

### Editor layout: rethought from scratch

None of the old pieces (top bar, Outliner, tool pill, Inspector card) come back as they were.
The parked code is reference only. Every on-screen piece gets redesigned from what the user
actually does in an area.

### Home screen: two big centred buttons

The first screen shows two big buttons in the middle: **New room** and **Open map** (the map
area picker). The grid of saved-scene tiles goes. Saved work is reached through an **Open**
button instead of being laid out as tiles.

- **Open...** is a third, smaller button under the two big ones. It pops up a big-text list of
  saved rooms and areas (name, last edited), newest first. Double-click or Open loads one.
- **New room** asks for a name in a big box (pre-filled "Room 1"). Enter opens a plain empty
  room in 3D with the Asset Browser ready. Shape and size are changed later, inside the editor.
  (Before, it silently made `building-N` and dropped you into the footprint drawing tool.)

### Home screen look: variant C (picked 2026-12-10)

From the mockups (claude.ai/artifact/9u6x17C1NrQapYaNTrCsgb, board "Home C"): logo and TURF on top,
New room and Open map as two equal 360 x 280 tiles side by side (big pink icon, 36 px label, one
20 px line under it), a smaller Open... button under them, and the game folder as one quiet 18 px
line at the bottom with a Change link. **Open... slides a 560 px list in from the right** (name,
Room/Area and last edited, newest first, big Open button at the bottom); the big buttons stay in
view beside it. New room opens a centred "Name your room" popup. Values: `docs/ui-system.md`.

### Asset Browser: stays as built

The bottom drawer (see above) is kept as it is. No redesign.

### Mockups stop here (2026-12-10)

The user stopped the mockup rounds after Home C. The map picker and editor boards stay on the
canvas as reference only, not decisions (the user leaned toward the compact Map C step card).
The map decisions below (square pick, no search step, size costs shown) still stand.

### Map pick: a square, and the loader loads that square

The map showed a circle, but the loader keeps whole objects that poke into it, so what loads is a
ragged blob. The pick becomes a **square** on the map, and the loader loads the same square:
everything whose middle is inside it, with buildings that cross the edge loaded whole (the map says
so under the size choice). Sizes are named in words with the square's side:
Small 40 x 40 m, Medium 80 x 80 m, Large 160 x 160 m, Huge 300 x 300 m, each with its thing count.
(Loader change in `app/area.gd` `load_near` / `count_near` and the outline in `app/area_open.gd`
`_Map._draw`: not built yet.)

No "Find a spot" step and no search box on the map picker: you click the map to put the square
there. No coordinate readout either. What is left to choose is the size, then Open area.

Every size option shows its cost up front, laid out with room to breathe: on the left its name
(22 px bold) over what it covers and the square ("A row of storefronts · 80 x 80 m"), on the right
the open time (20 px) over the disk size. Above Open area: "1,240 things in the square" and
"Buildings on the edge load whole." Mockup figures: Small ~45 MB / ~5 s, Medium ~180 MB / ~15 s,
Large ~650 MB / ~45 s, Huge ~1.8 GB / ~2 min.
The real numbers come from the index for that spot (`AreaIndex.count_near`, plus per-model sizes
and a measured load rate), not fixed per size.

## Open UI/UX questions

- Editor layout: which panels are on screen and where
- Tools: how you pick select / move / rotate / place
- Selection: what you see when something is selected
- Text size and contrast
- Home and Open area screens: what changes visually
