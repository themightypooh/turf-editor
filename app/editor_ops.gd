## TURF editing operations with no UI: selecting, placing, moving / rotating, undo and saving.
##
## The bare editor shell (app/editor_ui.gd) and the 3D view only CALL these; they don't hold the logic.
## Every body here was moved out of the old EditorUI (now parked in app/parked_ui/editor_ui.gd) or out of
## View3D, unchanged, and drives the same Editor (app/editor.gd) as before. So edits give the same results
## and the room files (interior.json, layout.json, source.json) keep exactly the same format.
##
## Nothing in here creates, reads or touches a Control, panel, toolbar or dialog.
class_name EditorOps
extends RefCounted

## Grid sizes (m) and angle steps (°) the old Snap menu offered (EditorUI.SNAP_SIZES / SNAP_ANGLES).
const SNAP_SIZES := [0.05, 0.1, 0.25, 0.5, 1.0]
const SNAP_ANGLES := [5.0, 15.0, 45.0, 90.0]
const MOVE_MODES := ["grid", "normal", "precision"]

var ed: Editor
## The 3D view, for camera-relative arrow nudges and the click-to-place ghost. May be null (headless use).
var view: View3D
## "grid" (snap), "normal" (free) or "precision" (0.01 m steps). Was EditorUI.move_mode.
var move_mode := "grid"


func _init(editor: Editor, view3d: View3D = null) -> void:
	ed = editor
	view = view3d


# ================================================================ selecting
## how: "set", "add" or "toggle" (Editor.select). focus = fly the camera to it.
func select(list: Array, how := "set", focus := false) -> void:
	ed.select(list, how, focus)


func select_slot_or_group(i: int, how := "set") -> void:
	ed.select_slot_or_group(i, how)


func select_all() -> void:
	ed.select_all()


func deselect() -> void:
	ed.select([])


func selection() -> Array:
	return ed.sel.duplicate()


# ================================================================ placing
## Leave any target-style tool before an asset placement starts. Was EditorUI.prepare_asset_placement();
## its Shape-mode, wall-selection, wall-tool and paint-stripe branches belong to parked tools that can't be
## active in the bare editor, so only the part that can still apply is here.
func prepare_placement() -> bool:
	if view:
		view.clear_ext_outlines()
	return true


## Arm the 3D view's click-to-place ghost for a model (what the Asset Browser's Place does).
func begin_place(model: String) -> bool:
	if model == "" or view == null or not prepare_placement():
		return false
	view.begin_place_ghost(model, 0.0, Vector2.ONE, true)
	return true


## Place a model at an interior point (Editor.place_at: snaps to the grid when snapping is on).
func place_at(model: String, p: Vector3) -> void:
	ed.place_at(model, p)


## Put a library model down at an interior point, turned `yaw` radians (one undo step). Returns the slot or -1.
## Moved verbatim from View3D.place_with_yaw (View3D and the parked Plan view now call this).
static func place_with_yaw(e: Editor, model: String, p: Vector3, yaw: float, model_scale := Vector2.ONE, snap_position := true) -> int:
	var s = e.get("snap_step")
	var st := float(s) if s != null and float(s) > 0.0 else 0.25
	if e.snap and snap_position:
		p.x = snappedf(p.x, st)
		p.y = snappedf(p.y, st)
	var pos := [p.x, p.y, p.z]
	if e.doc.spares().is_empty():
		return e.place_model(model, pos, yaw, {}, model_scale)
	e.begin("Place %s" % e.doc.label_of(model))
	var i := e.place_model(model, pos, yaw, {}, model_scale)
	if i < 0:
		e.drop_undo()
		return -1
	e.after_edit([i])
	e.placing_now = true
	e.select([i])
	e.placing_now = false
	e.record_placed_models([model])
	e.toast.emit("Placed [b]%s[/b]." % e.doc.label_of(model), "ok", 2600, false)
	return i


func place(model: String, p: Vector3, yaw := 0.0, model_scale := Vector2.ONE, snap_position := true) -> int:
	return place_with_yaw(ed, model, p, yaw, model_scale, snap_position)


# ================================================================ moving / rotating
## Was EditorUI.set_move_mode (minus the toolbar buttons and snap menu checkmarks it also updated).
func set_move_mode(m: String) -> void:
	move_mode = m
	ed.snap = (m == "grid")
	if view:
		view.move_mode = m


## Was EditorUI._cycle_move_mode (the C key).
func cycle_move_mode() -> void:
	var idx := MOVE_MODES.find(move_mode)
	set_move_mode(MOVE_MODES[(idx + 1) % MOVE_MODES.size()])


## Grid size (m) and angle step (°); -1 keeps the current one. Was EditorUI._apply_snap (minus its menu checkmarks).
func apply_snap(step: float, deg: float) -> void:
	if step > 0 and "snap_step" in ed:
		ed.set("snap_step", step)
	if deg > 0 and "snap_deg" in ed:
		ed.set("snap_deg", deg)


## "translate" or "rotate": the gizmo the 3D view shows on the selection. Was EditorUI._set_gizmo
## (minus closing the parked wall tool and its Move / Rotate toolbar buttons).
func set_gizmo(m: String) -> void:
	ed.gizmo_mode = m
	if view and view.has_method("_redraw_gizmo"):
		view._redraw_gizmo()
	ed.view_changed.emit()


## Size of one keyboard nudge (m). Was the step at the top of EditorUI._handle_key:
## Alt = 5 cm, Shift = 1 m, else the grid step / 1 cm (precision) / 10 cm (free).
func nudge_step(alt := false, shift := false) -> float:
	var base_step := ed.snap_step if move_mode == "grid" else (0.01 if move_mode == "precision" else 0.10)
	return 0.05 if alt else (1.0 if shift else base_step)


## Screen right / forward snapped to the room's X/Y axes, for arrow-key nudges. Was EditorUI._screen_axes.
func screen_axes() -> Array[Vector2]:
	if ed.mode != "3d" or view == null:
		return [Vector2(1, 0), Vector2(0, 1)]
	var f_world := -view.cam.global_transform.basis.z
	var f_int := (view.world_root.transform.basis.inverse() * f_world)
	var flat := Vector2(f_int.x, f_int.y)
	if flat.length() < 1e-4:
		flat = Vector2(0, 1)
	else:
		flat = flat.normalized()
	var fw := Vector2(signf(flat.x), 0.0) if absf(flat.x) > absf(flat.y) else Vector2(0.0, signf(flat.y))
	var rt := Vector2(fw.y, -fw.x)
	return [rt, fw]


## Arrow-key nudge of the selection: "left", "right", "up" (away from the camera) or "down".
## Was the KEY_LEFT/RIGHT/UP/DOWN branch of EditorUI._handle_key. False when nothing is selected.
func nudge_screen(direction: String, alt := false, shift := false) -> bool:
	if ed.sel.is_empty():
		return false
	var step := nudge_step(alt, shift)
	var axes := screen_axes()
	var v := Vector2.ZERO
	match direction:
		"right":
			v = axes[0]
		"left":
			v = -axes[0]
		"up":
			v = axes[1]
		"down":
			v = -axes[1]
	ed.nudge(Vector3(v.x * step, v.y * step, 0.0))
	return true


## Raise (+1) or lower (-1) the selection by one step. Was the Shift+PgUp / PgDn branch of EditorUI._handle_key.
func raise(direction: int, alt := false, shift := false) -> void:
	ed.nudge(Vector3(0, 0, nudge_step(alt, shift) * direction))


## Move the selection by an exact offset in room space (one undo step).
func nudge(d: Vector3) -> void:
	ed.nudge(d)


## Turn the selection a quarter turn: R = +90°, Shift+R = -90° (EditorUI._handle_key KEY_R).
func rotate_quarter(reverse := false) -> void:
	ed.rotate_sel(-PI / 2.0 if reverse else PI / 2.0)


## Turn the selection 15°: [ = +15°, ] = -15° (EditorUI._handle_key KEY_BRACKETLEFT / RIGHT).
func rotate_fine(reverse := false) -> void:
	ed.rotate_sel(-PI / 12.0 if reverse else PI / 12.0)


func rotate(radians: float) -> void:
	ed.rotate_sel(radians)


# ================================================================ undo
## Undo the last step; returns its label ("" when there was nothing). Was the Editor branch of
## EditorUI._do_undo (the Shape and wall-tool branches belong to parked tools; the toast became the return value).
func undo() -> String:
	var label := ""
	for hh in ed.history():
		if hh.done:
			label = str(hh.label)
	ed.undo()
	return label


## Was the Editor branch of EditorUI._do_redo.
func redo() -> void:
	ed.redo()


func can_undo() -> bool:
	return ed.can_undo()


func can_redo() -> bool:
	return ed.can_redo()


# ================================================================ saving
## Save now, even when nothing is pending (Ctrl+S). Was EditorUI._handle_key KEY_S: ed.save(true).
func save_now() -> bool:
	return ed.save(true)


## Write only what is pending (the autosave debounce): what closing the window or quitting does.
func flush() -> bool:
	return ed.save(false)


func is_dirty() -> bool:
	return ed.is_dirty()
