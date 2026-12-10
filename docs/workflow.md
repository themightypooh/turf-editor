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

## Open UI/UX questions

- Editor layout: which panels are on screen and where
- Tools: how you pick select / move / rotate / place
- Selection: what you see when something is selected
- Text size and contrast
- Home and Open area screens: what changes visually
