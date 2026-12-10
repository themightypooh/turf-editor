# Parked editor UI (branch `ui-strip-bare`)

Everything in this folder is the editing-side UI that the bare editor took off the screen.
Nothing here was deleted or changed: each file is byte-for-byte what it was on `main` at `e5990f4`,
only moved here. A `.gdignore` beside this README keeps Godot from loading this folder, so the
parked class names (`EditorUI`, `Inspector`, ...) don't clash with the bare editor's.

| Parked file | Came from | What it was |
|---|---|---|
| `editor_ui.gd` (+ `.uid`) | `app/editor_ui.gd` | The full editor shell: header (title/rename, 3D/Plan switch, undo/redo/history, status, Build & Install, panel toggles), Outliner tree, floating tool pill (Select/Move/Rotate/Draw, snap menu, View menu, camera bookmarks), Inspector card + building bar, floors switcher, getting-started guide, empty-building card, loading card, toasts, help modal, Ctrl+K command palette, right-click prop menus, Fill-line / Scatter / Delete / Enter-value dialogs, earlier-versions menu, live-link menu, all keyboard shortcuts, and the exterior/facade wall tools (window/trim/style/sign/stripe placement onto walls). |
| `inspector.gd` (+ `.uid`) | `app/inspector.gd` | Prop property box (position/turn/scale fields, history list). |
| `gen_panel.gd` (+ `.uid`) | `app/gen_panel.gd` | Generate-furnishings panel. |
| `building_panel.gd` (+ `.uid`) | `app/building_panel.gd` | Building location / entrance panel. |
| `shape_editor.gd` (+ `.uid`) | `app/shape_editor.gd` | Shape (footprint) canvas mode. |
| `plan_view.gd` (+ `.uid`) | `app/plan_view.gd` | 2D Plan view (Tab), measure tool. |

Left in place on purpose (not parked, but nothing in the bare editor builds them):

* `app/exterior_panel.gd`: the Asset Browser reads its style tables (`ExteriorPanel.WALL_STYLE_LABELS`, `WIN_TYPES`), so it has to stay loadable.
* `app/num_field.gd`: `exterior_panel.gd` preloads it.
* `app/wall_tool.gd`: `View3D` types against `WallTool`.
* `app/home.gd`, `app/area_open.gd`, `app/map*.gd`, `tools/airport-map/`: map side, untouched.

## Bringing it back

```
git mv app/parked_ui/editor_ui.gd       app/editor_ui.gd          # replaces the bare shell
git mv app/parked_ui/editor_ui.gd.uid   app/editor_ui.gd.uid
git mv app/parked_ui/inspector.gd       app/inspector.gd          # and its .uid
git mv app/parked_ui/gen_panel.gd       app/gen_panel.gd          # and its .uid
git mv app/parked_ui/building_panel.gd  app/building_panel.gd     # and its .uid
git mv app/parked_ui/shape_editor.gd    app/shape_editor.gd       # and its .uid
git mv app/parked_ui/plan_view.gd       app/plan_view.gd          # and its .uid
```

(Move the bare `app/editor_ui.gd` aside first.) The parked `editor_ui.gd` still has its own copies of the
helpers that moved into `app/editor_ops.gd` (`_set_gizmo`, `set_move_mode`, `_apply_snap`, `_screen_axes`,
the nudge step, `_do_undo`/`_do_redo`, Ctrl+S); they behave the same, so it works as-is, and they can be
pointed at `EditorOps` later. `PlanView` calls `View3D.place_with_yaw`, which still exists (it now forwards
to `EditorOps.place_with_yaw`).

Tests that drive the parked UI (`tests/turf-editor-check.gd`, `turf-editor-shots.gd`, `turf-ux-audit-shots.gd`,
`turf-overhaul-shots.gd`, `turf-library-shots.gd`, `turf-styles-*.gd`, `turf-wall-cards.gd`,
`turf-prop-tools-check.gd`, `turf-roof-*.gd`, `turf-assembly-check.gd`, `turf-store-build.gd`,
`tests/turf-store/build_store.gd`, `tests/area-check.gd` (reads `ui.inspector`)) need it back to run. `tests/airport-preview-check.gd` only opens a room
through `EditorUI.open_room()` and still runs on the bare editor, as does `tests/area-shot.gd`.
