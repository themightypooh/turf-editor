## The editor's state and edit operations (the core of the browser editor's app.js): slots as nodes in
## interior space, selection, undo/redo, the edits, spare slots, autosave. The views and panels call in here
## and listen to the signals.
class_name Editor
extends Node

signal selection_changed
signal slots_changed(list: Array)      # slots whose model / place / visibility changed
signal lists_changed                   # props list and rooms need a redraw
signal status_changed(text: String, dirty: bool)
signal toast(text: String, kind: String, ms: int, undo: bool)
signal room_changed                    # the room filter changed
signal view_changed
signal recent_models_changed

const BuildingShape := preload("res://app/shape.gd")
const FLOOR_FURNITURE := "chair|stool|sofa|couch|bench|table|desk|counter|workbench|cabinet|locker|crate|wardrobe"
const SNAP := 0.25
const SNAP_DEG := 15.0

var doc: RoomDoc
var models: ModelCache
var root: Node3D                   # interior space (Z up), child of the 3D view's world
var objs: Array[Node3D] = []       # one per slot; transform = the slot's place in interior space
var sel: Array[int] = []           # selection; last = primary
var dragging := {}                 # slots being dragged (drawn live)
var placing_now := false
var keep_placing := false          # Asset Browser "Keep placing": a placed prop leaves the ghost armed for the next
var edge_snap := true              # pieces snap flush to / line up with a neighbour's edge (Alt or Shift: off)
const EDGE_SNAP_M := 0.15          # how close (m) an edge must come before it snaps
var room_sel := -1
var snap := true
var snap_step := SNAP
var snap_deg := SNAP_DEG
var show_walls := true
var show_roof := true              # Furnish hides it so you can see in (header Roof toggle)
var active_floor := 0
var show_all_floors := false
var _upper_walkable := {}
var _upper_poly: Array[Vector2] = []   # freeform buildings: the upper storey covers the outline...
var _upper_hole := Rect2()             # ...except the stairwell
var ghost_below := true                # on the upper floor, show the floor below see-through (not pickable)
var plan_rooms := []
var cutaway := {}                  # building panels hidden because they stand between the camera and the inside
var cut := 3.2                     # ceiling cut height (m, interior z); >= 8 = off
var mode := "3d"                   # "3d" or "plan"
var gizmo_mode := "translate"
var ghosts: Array = []             # generator preview [{model, x, y, z, yaw, ok}]
var view_hidden := {}              # editor-only hide (H / the eye): never saved, never reaches the game
var isolated := false              # "/" isolate: everything but the selection is view-hidden
var turn_mode := "group"           # "group": turn around the selection's centre; "each": every prop in place
var dup_offset := Vector3(0.5, 0.5, 0.0)   # Ctrl+D repeats the last offset you gave a duplicate
var clip_xf := {}                  # copied transform {position, rotation, scale}
var _dup_src := {}                 # duplicate slot -> source slot (to learn the offset when you move them)
var _undo_labels: Array[String] = []
var _redo_labels: Array[String] = []

var _undo: Array[String] = []
var _redo: Array[String] = []
var _edit_gen := 0
var _saved_gen := 0
var _save_err := ""
var _save_timer: Timer


func setup(d: RoomDoc, world_root: Node3D) -> void:
	doc = d
	if doc.kind == "building":
		plan_rooms = BuildingShape.room_regions(BuildingShape.cells_from_doc(doc), BuildingShape.partitions_from_doc(doc))
	for cell in doc.source.get("upper_cells", []):
		_upper_walkable[Vector2i(int(cell[0]), int(cell[1]))] = true
	for opening in doc.source.get("upper_openings", []):
		_upper_walkable.erase(Vector2i(int(opening[0]), int(opening[1])))
	if str(doc.source.get("shape_mode", "")) == "polygon" and doc.upper_floor_z() > 0.0:
		_upper_poly = BuildingShape.polygon_from_doc(doc)
		_upper_hole = BuildingShape.stair_rect(doc.source.get("stair", {}))
	root = world_root
	models = ModelCache.new()
	models.name = "Models"
	models.doc = doc
	add_child(models)
	models.model_ready.connect(_on_model_ready)
	var fetch := AreaFetch.for_room(doc.work)
	if fetch:
		fetch.arrived.connect(_on_area_models)
		fetch.finished.connect(_on_area_fetch_finished)
		## Models that landed before this editor existed: its folder scan may have caught them mid-write.
		if not fetch.delivered.is_empty():
			_on_area_models.call_deferred(doc.work, fetch.delivered.duplicate())
	_save_timer = Timer.new()
	_save_timer.one_shot = true
	_save_timer.timeout.connect(func(): save(false))
	add_child(_save_timer)
	for i in doc.n:
		var g := Node3D.new()
		g.name = "slot_%d" % i
		g.set_meta("slot", i)
		root.add_child(g)
		objs.append(g)
	for i in doc.n:
		refresh(i)
	set_status()


# ---------------------------------------------------------------- slots
func state(i: int) -> Dictionary:
	return doc.state(i)


func floor_allows_anchor(x: float, y: float) -> bool:
	if active_floor != 1:
		return true
	if not _upper_poly.is_empty():
		return BuildingShape.point_in_poly(_upper_poly, Vector2(x, y)) and not _upper_hole.has_point(Vector2(x, y))
	return _upper_walkable.has(Vector2i(roundi(x / 4.0), floori(y / 4.0)))


## Seen through from the floor above: drawn faint, never picked.
func is_ghost(i: int) -> bool:
	if not ghost_below or show_all_floors or active_floor != 1:
		return false
	var uz := doc.upper_floor_z()
	if uz <= 0.0:
		return false
	var st := doc.state(i)
	return float(st.position[2]) < uz - 0.01 and not is_roof(str(st.model))


func set_ghost_below(on: bool) -> void:
	ghost_below = on
	for i in doc.n:
		_vis(i)
	view_changed.emit()


## Show / hide one object and fade it when it's a ghost of the floor below.
func _vis(i: int) -> void:
	var g := objs[i]
	g.visible = is_shown(i)
	_apply_ghost(i)


func _apply_ghost(i: int) -> void:
	var g := objs[i]
	var want := 0.82 if g.visible and is_ghost(i) else 0.0
	if float(g.get_meta("ghost", 0.0)) == want:
		return
	g.set_meta("ghost", want)
	for n in g.find_children("*", "GeometryInstance3D", true, false):
		(n as GeometryInstance3D).transparency = want


func on_active_floor(i: int) -> bool:
	var upper_z := doc.upper_floor_z()
	if upper_z <= 0:
		return true
	return (float(doc.state(i).position[2]) >= upper_z - 0.01) == (active_floor == 1)


func floor_height(fallback: float) -> float:
	return doc.upper_floor_z() if active_floor == 1 else fallback


func set_building_floor(index: int, show_all := false) -> void:
	active_floor = 1 if index == 1 and doc.upper_floor_z() > 0.0 else 0
	show_all_floors = show_all
	for i in doc.n:
		_vis(i)
	select(sel.filter(on_active_floor))
	set_cut(cut)
	view_changed.emit()


func is_shown(i: int) -> bool:
	var st := doc.state(i)
	return not st.hidden and (show_all_floors or on_active_floor(i) or is_ghost(i)) and (show_walls or not st.locked) and not cutaway.has(i) 			and not view_hidden.has(i) and (show_roof or not st.locked or not is_roof(str(st.model)))


static func is_roof(model: String) -> bool:
	return model.begins_with("bld_roof") or model.contains("_roof_") or model.begins_with("kit_bld_rf_") or model.begins_with("kit_bld_rd_") or _is_roof_piece(model)


func set_show_roof(on: bool) -> void:
	if on == show_roof:
		return
	show_roof = on
	for i in doc.n:
		if doc.state(i).locked and is_roof(str(doc.state(i).model)):
			_vis(i)
	view_changed.emit()


## Friendly name for lists and the tree: the catalog label or a cleaned-up model name. Slot number and raw
## id go in tooltip_of().
func display_name(i: int) -> String:
	var custom := str(doc.editor_settings.get("prop_names", {}).get(str(i), ""))
	if custom != "":
		return custom
	var m: String = doc.state(i).model
	var nm := doc.label_of(m)
	if (m.begins_with("bld_") or m.begins_with("kit_bld_")) and not _is_roof_piece(m):
		nm = _structure_name(m)
	return nm


func tooltip_of(i: int) -> String:
	var st := doc.state(i)
	var t := "%s
Slot %d · %s · %s" % [display_name(i), i, st.model, doc.room_name(int(doc.slots[i].room))]
	if st.locked:
		t += "
Part of the building: can't be moved or hidden"
	elif st.get("user_locked", false):
		t += "
Locked: can't be picked or moved"
	elif view_hidden.has(i):
		t += "
Hidden in the editor only (Alt+H shows all)"
	elif st.hidden:
		t += "
Free slot: deleted, reusable for new props"
	return t


static func _is_roof_piece(m: String) -> bool:
	if m.begins_with("kit_bld_q") and not m.begins_with("kit_bld_qn_"):
		return true
	for p in ["kit_bld_rs_", "kit_bld_rr_", "kit_bld_re_", "kit_bld_rc_", "kit_bld_rg_", "kit_bld_rw_", "kit_bld_rh_"]:
		if m.begins_with(p):
			return true
	return false


static func _structure_name(m: String) -> String:
	var base := m.trim_prefix("kit_") if m.begins_with("kit_bld_") else m
	var map := {"bld_wall_door2": "Front wall with door", "bld_wall_door": "Front wall with door", "bld_wall_diag": "Diagonal wall", "bld_wall": "Wall",
			"bld_w2": "Wall 2 m", "bld_w1": "Wall 1 m", "bld_w05": "Wall 0.5 m", "bld_w025": "Wall 0.25 m",
			"bld_corner": "Corner post", "bld_joint": "Corner joint",
			"bld_roof_tri": "Diagonal roof", "bld_roof": "Roof", "bld_rf_": "Roof",
			"bld_floor_tri": "Diagonal floor", "bld_floor": "Floor", "bld_fl_": "Floor", "bld_ceiling": "Ceiling", "bld_trim": "Trim"}
	for k in map:
		if base.begins_with(k):
			var rest := base.substr(k.length()).trim_prefix("_").replace("_", " ")
			return map[k] + (" " + rest if rest != "" else "")
	if m.begins_with("kit_"):
		return BuildKit.label_of(m)
	return base.trim_prefix("bld_").replace("_", " ").capitalize()


## Put the slot's node where its state says; load its model if that changed.
func refresh(i: int) -> void:
	var g := objs[i]
	var st := doc.state(i)
	_place(i, st)
	var want: String = st.model
	if g.get_meta("model", "") != want:
		g.set_meta("model", want)
		g.set_meta("loaded", false)
		for c in g.get_children():
			c.queue_free()
		if models.has(want):
			_attach(i)
		elif not st.hidden:
			models.request(want)
	elif not g.get_meta("loaded", false) and not st.hidden:
		models.request(want)
	_vis(i)


func _place(i: int, st: Dictionary) -> void:
	var g := objs[i]
	var p: Array = st.position
	var s: Array = st.scale
	g.transform = Transform3D(Basis(RoomDoc.to_world_q(st.rotation)).scaled(Vector3(s[0], s[0], s[1])), Vector3(p[0], p[1], p[2]))


func _attach(i: int) -> void:
	var g := objs[i]
	var m: String = g.get_meta("model")
	for c in g.get_children():
		c.queue_free()
	var t = models.templates.get(m)
	if t != null:
		g.add_child(t.duplicate())
	elif not doc.state(i).locked:
		g.add_child(_placeholder())
	g.set_meta("loaded", true)
	g.set_meta("ghost", 0.0)
	_apply_ghost(i)


static var _ph_mesh: Mesh
static var _ph_mat: Material


func _placeholder() -> MeshInstance3D:
	if _ph_mesh == null:
		var b := BoxMesh.new()
		b.size = Vector3(0.4, 0.4, 0.4)
		_ph_mesh = b
		var m := StandardMaterial3D.new()
		m.albedo_color = Color("8a93a6")
		m.roughness = 0.7
		_ph_mat = m
	var mi := MeshInstance3D.new()
	mi.mesh = _ph_mesh
	mi.material_override = _ph_mat
	mi.position.z = 0.2
	return mi


## An open area's meshes arriving from the game (AreaFetch): index them, and load them in place of the
## placeholder boxes their slots show.
func _on_area_models(room: String, names: Array) -> void:
	if room.simplify_path() != doc.work.simplify_path():
		return
	doc._scan_root(ModelLoad.game_mesh_root())
	var fresh := {}
	for m in names:
		fresh[str(m)] = true
		models.forget(str(m))
	for i in doc.n:
		if fresh.has(str(objs[i].get_meta("model", ""))):
			objs[i].set_meta("loaded", false)
	for m in fresh:
		models.request(m)


## The fetch is done: any object still without a mesh gets one more try, now that every file is complete.
func _on_area_fetch_finished(room: String, _result: Dictionary) -> void:
	var still := {}
	for i in doc.n:
		var m := str(objs[i].get_meta("model", ""))
		if m != "" and models.templates.has(m) and models.templates[m] == null:   # tried and failed, not still loading
			still[m] = true
	if not still.is_empty():
		_on_area_models(room, still.keys())


func _on_model_ready(model: String) -> void:
	var changed := []
	for i in doc.n:
		if objs[i].get_meta("model", "") == model and not objs[i].get_meta("loaded", false):
			_attach(i)
			changed.append(i)
	if not changed.is_empty():
		slots_changed.emit(changed)


## The slot's bounds in interior space (its model's box, moved and turned with it).
func box_of(i: int) -> AABB:
	return objs[i].transform * models.box(doc.state(i).model)


## Footprint on the floor: the 4 corners of the model's box (interior XY), its height range and size.
func footprint(i: int) -> Dictionary:
	var g := objs[i]
	var b := models.box(doc.state(i).model)
	var xf := g.transform
	var pts := []
	for c in [Vector2(b.position.x, b.position.y), Vector2(b.end.x, b.position.y), Vector2(b.end.x, b.end.y), Vector2(b.position.x, b.end.y)]:
		var v: Vector3 = xf * Vector3(c.x, c.y, b.position.z)
		pts.append(Vector2(v.x, v.y))
	var z0: float = (xf * Vector3(0, 0, b.position.z)).z
	var z1: float = (xf * Vector3(0, 0, b.end.z)).z
	return {"pts": pts, "z0": minf(z0, z1), "z1": maxf(z0, z1), "w": b.size.x * g.scale.x, "d": b.size.y * g.scale.y}


func yaw_of(i: int) -> float:
	return objs[i].transform.basis.get_rotation_quaternion().get_euler(EULER_ORDER_ZYX).z


# ---------------------------------------------------------------- selection
func primary() -> int:
	return sel[-1] if not sel.is_empty() else -1


func is_sel(i: int) -> bool:
	return sel.has(i)


## how: "set", "add", "toggle", "remove"
func select(list: Array, how := "set", focus := false) -> void:
	if how == "set":
		sel.clear()
	for i in list:
		if i < 0:
			continue
		if how == "remove" or (how == "toggle" and sel.has(i)):
			sel.erase(i)
		else:
			sel.erase(i)
			sel.append(i)
	selection_changed.emit()
	if focus and primary() >= 0:
		focus_requested.emit(sel.duplicate())


signal focus_requested(list: Array)


func group_of(i: int) -> String:
	return str(doc.edits.get(i, {}).get("group", ""))


func group_slots(gid: String) -> Array:
	if gid == "":
		return []
	var out := []
	for i in doc.n:
		if group_of(i) == gid and doc.movable(i) and is_shown(i) and not is_ghost(i):
			out.append(i)
	return out


func select_slot_or_group(i: int, how := "set", ungroup := false) -> void:
	if i < 0:
		select([], how)
		return
	var gid := "" if ungroup else group_of(i)
	if gid != "":
		var grp := group_slots(gid)
		if not grp.is_empty():
			select(grp, how)
			return
	select([i], how)


func ungroup_sel() -> void:
	var list := movable_sel().filter(func(i): return group_of(i) != "")
	if list.is_empty():
		return
	begin("Ungroup")
	for i in list:
		doc.set_edit(i, {"group": ""})
	after_edit(list)
	toast.emit("Ungrouped %d prop%s." % [list.size(), "" if list.size() == 1 else "s"], "", 2600, false)


## Ctrl+G: put the selected props in one group. Clicking any of them later selects them all
## (select_slot_or_group); Ctrl+Shift+G ungroups.
func group_sel() -> void:
	var list := movable_sel().filter(func(i): return not doc.state(i).hidden)
	if list.size() < 2:
		toast.emit("Select two or more props to group.", "warn", 2600, false)
		return
	var gid := "g%d_%d" % [list[0], Time.get_ticks_usec()]
	begin("Group")
	for i in list:
		doc.set_edit(i, {"group": gid})
	after_edit(list)
	toast.emit("Grouped %d props. Click one to select them together; Ctrl+Shift+G ungroups." % list.size(), "", 3400, false)


func is_user_locked(i: int) -> bool:
	if i < 0 or i >= doc.n:
		return false
	return bool(doc.state(i).get("user_locked", false))


## Lock the selection so it can't be picked or moved in 3D or Plan until unlocked.
func lock_sel() -> void:
	var list := sel.filter(func(i): return doc.movable(i) and not is_user_locked(int(i)) and not doc.state(int(i)).hidden)
	if list.is_empty():
		return
	begin("Lock")
	for i in list:
		doc.set_edit(i, {"locked": true})
	after_edit(list)
	toast.emit("Locked %d prop%s. Click the lock in the props list to unlock." % [list.size(), "" if list.size() == 1 else "s"], "", 3200, false)


func unlock_sel() -> void:
	unlock_slots(sel)


func unlock_slots(list: Array) -> void:
	var todo := list.filter(func(i): return is_user_locked(int(i)))
	if todo.is_empty():
		return
	begin("Unlock")
	for i in todo:
		doc.set_edit(i, {"locked": false})
	after_edit(todo)
	toast.emit("Unlocked %d prop%s." % [todo.size(), "" if todo.size() == 1 else "s"], "", 2400, false)


func movable_sel() -> Array:
	return sel.filter(func(i): return doc.movable(i) and not is_user_locked(int(i)) and not is_map_protected(int(i)))


## In a map area the game's own placements stay put (no drag, nudge, turn or delete) until the
## editor's "Map objects" lock is turned off. Props you add are always free to edit.
var protect_map := true
func is_map_protected(i: int) -> bool:
	return protect_map and doc.kind == "area" and i >= 0 and i < doc.n and not doc.is_added(i)


# ---------------------------------------------------------------- undo / redo
func _snapshot() -> String:
	if doc.source.has("exterior") or doc.source.has("exterior_slots") or doc.source.has("exterior_hidden_shells"):
		return JSON.stringify({
			"edits": doc.edits_json(),
			"exterior": doc.source.get("exterior", null),
			"exterior_slots": doc.source.get("exterior_slots", null),
			"exterior_hidden_shells": doc.source.get("exterior_hidden_shells", null),
		})
	return JSON.stringify(doc.edits_json())


func begin(label := "Edit") -> void:
	_undo.append(_snapshot())
	_undo_labels.append(label)
	if _undo.size() > 300:
		_undo.pop_front()
		_undo_labels.pop_front()
	_redo.clear()
	_redo_labels.clear()


func drop_undo() -> void:
	if not _undo.is_empty():
		_undo.pop_back()
		_undo_labels.pop_back()


## Visible undo history, oldest first: [{label, done}] (done = can be undone; the rest are redo steps).
func history() -> Array:
	var out := []
	for k in _undo_labels.size():
		out.append({"label": _undo_labels[k], "done": true})
	for k in range(_redo_labels.size() - 1, -1, -1):
		out.append({"label": _redo_labels[k], "done": false})
	return out


## Undo or redo until `count` steps are applied (0 = the opened state).
func jump_history(count: int) -> void:
	while _undo.size() > count and can_undo():
		undo()
	while _undo.size() < count and can_redo():
		redo()


func can_undo() -> bool:
	return not _undo.is_empty()


func can_redo() -> bool:
	return not _redo.is_empty()


func _restore(text: String) -> Array:
	var parsed: Dictionary = JSON.parse_string(text)
	var is_bundled := parsed.has("edits") and typeof(parsed.get("edits")) == TYPE_DICTIONARY
	var nxt: Dictionary = parsed.get("edits", {}) if is_bundled else parsed
	var next := {}
	for k in nxt:
		next[int(k)] = nxt[k]
	var keys := {}
	for k in doc.edits:
		keys[k] = true
	for k in next:
		keys[k] = true
	var changed_map := {}
	for k in keys:
		if JSON.stringify(doc.edits.get(k)) != JSON.stringify(next.get(k)):
			changed_map[int(k)] = true
	doc.edits = next

	var had_ext := doc.source.has("exterior") or doc.source.has("exterior_slots") or doc.source.has("exterior_hidden_shells")
	if is_bundled or had_ext:
		for ext_key in ["exterior", "exterior_slots", "exterior_hidden_shells"]:
			var val: Variant = parsed.get(ext_key, null) if is_bundled else null
			if val != null:
				doc.source[ext_key] = val
			else:
				doc.source.erase(ext_key)
		var ext_res := Exterior.apply(doc, false)
		while objs.size() < doc.slots.size():
			var idx := objs.size()
			var g := Node3D.new()
			g.name = "slot_%d" % idx
			g.set_meta("slot", idx)
			root.add_child(g)
			objs.append(g)
		for idx in ext_res.get("changed_slots", []):
			changed_map[int(idx)] = true
		doc.save_source()
		doc.save_layout()

	var changed := []
	for k in changed_map:
		changed.append(int(k))
	changed.sort()
	for k in changed:
		refresh(k)
	after_edit(changed)
	return changed


func undo() -> void:
	if _undo.is_empty():
		return
	_redo.append(_snapshot())
	_redo_labels.append(_undo_labels.pop_back() if not _undo_labels.is_empty() else "Edit")
	_flash(_restore(_undo.pop_back()))


func redo() -> void:
	if _redo.is_empty():
		return
	_undo.append(_snapshot())
	_undo_labels.append(_redo_labels.pop_back() if not _redo_labels.is_empty() else "Edit")
	_flash(_restore(_redo.pop_back()))


func _flash(changed: Array) -> void:
	if not changed.is_empty() and changed.size() < 40:
		select(changed.filter(func(i): return is_shown(i) and not is_ghost(i)))
	else:
		select(sel.duplicate())


# ---------------------------------------------------------------- edits
## Read the slot nodes' transforms back into the edits (after a drag, the gizmo, the fields).
func commit_nodes(list: Array) -> void:
	for i in list:
		if not doc.movable(i):
			continue
		var g := objs[i]
		var st := doc.state(i)
		var patch := {"position": RoomDoc.round_arr([g.position.x, g.position.y, g.position.z]),
				"rotation": RoomDoc.to_stored_q(g.transform.basis.get_rotation_quaternion())}
		var sc := g.transform.basis.get_scale()
		if absf(sc.x - st.scale[0]) > 1e-5 or absf(sc.z - st.scale[1]) > 1e-5:
			patch["scale"] = [snappedf(sc.x, 1e-4), snappedf(sc.z, 1e-4)]
		doc.set_edit(i, patch)
		refresh(i)
	_learn_dup_offset(list)
	after_edit(list)


func _learn_dup_offset(list: Array) -> void:
	if _dup_src.is_empty() or list.is_empty():
		return
	var i: int = list[0]
	if not _dup_src.has(i):
		return
	var src: int = _dup_src[i]
	var a: Array = doc.state(src).position
	dup_offset = objs[i].position - Vector3(a[0], a[1], a[2])


func after_edit(changed: Array = []) -> void:
	_edit_gen += 1
	set_status()
	_save_timer.start(0.3)
	slots_changed.emit(changed)
	lists_changed.emit()


func set_status() -> void:
	status_changed.emit(status_text(), is_dirty())


## "Saved", "Unsaved changes" or "Not saved, retrying": never raw edit counts.
func status_text() -> String:
	if _save_err != "":
		return "Not saved, retrying"
	return "Unsaved changes" if _saved_gen < _edit_gen else "Saved"


## "ok", "dirty" or "error", for the status dot.
func save_state() -> String:
	if _save_err != "":
		return "error"
	return "dirty" if _saved_gen < _edit_gen else "ok"


## Saves now; true when everything up to the newest edit is on disk.
func save(say: bool) -> bool:
	_save_timer.stop()
	if _saved_gen >= _edit_gen and not say and _save_err == "":
		return true
	var gen := _edit_gen
	var why := doc.save_layout()
	if why == "":
		_saved_gen = maxi(_saved_gen, gen)
		if _save_err != "":
			toast.emit("Saved again.", "ok", 3000, false)
		_save_err = ""
		set_status()
		if say:
			toast.emit("Layout saved.", "ok", 3000, false)
		return true
	var first := _save_err == ""
	_save_err = why
	set_status()
	if first or say:
		toast.emit("[b]Not saved[/b]\n%s\nIt retries every 5 s. Your edits are still here." % why, "err", 0, false)
	_save_timer.start(5.0)
	return false


func is_dirty() -> bool:
	return _saved_gen < _edit_gen or _save_err != ""


# ---------------------------------------------------------------- spare slots
func hidden_in_room() -> Array:
	var out := []
	for i in doc.n:
		if doc.state(i).hidden and (room_sel < 0 or int(doc.slots[i].room) == room_sel):
			out.append(i)
	return out


func show_all_hidden() -> void:
	var list := hidden_in_room()
	if list.is_empty():
		return
	begin("Restore deleted")
	for i in list:
		doc.set_edit(i, {"hidden": false})
		refresh(i)
	after_edit(list)
	toast.emit("%d hidden prop%s shown again." % [list.size(), "" if list.size() == 1 else "s"], "", 3200, false)


## Best spare slot for a place: same room first (the game draws a room's props only when it is visible).
func slot_budget(pending := 0) -> String:
	var free := doc.spares().size()
	var used := prop_count()
	var label := "%d / %d slots" % [used, used + free]
	if pending > 0:
		label += " · +%d" % pending
		if pending > free:
			return label + " · %d short" % (pending - free)
	return label + " · %d free" % free


func require_slots(count: int) -> bool:
	var free := doc.spares().size()
	if count <= free:
		return true
	toast.emit("Needs %d slots. %d free. Delete props or lower the count." % [count, free], "warn", 5200, false)
	return false


func restore_variant(snapshot: Dictionary) -> bool:
	if snapshot.get("structure") != JSON.stringify(doc.slots).sha256_text():
		toast.emit("This variant belongs to an earlier building shape.", "warn", 4400, false)
		return false
	var snapshot_edits: Dictionary = snapshot.get("edits", {})
	if snapshot_edits == doc.edits_json():
		return true
	begin("Restore layout variant")
	_restore(JSON.stringify(snapshot_edits))
	select([])
	return true


func record_placed_models(models_used: Array) -> void:
	var recent: Array = doc.editor_settings.get("recent_models", [])
	for model in models_used:
		recent.erase(model)
		recent.push_front(model)
	recent.resize(mini(recent.size(), 12))
	doc.editor_settings["recent_models"] = recent
	if not doc.work.is_empty() and doc.save_editor_settings() != OK:
		toast.emit("Recent models could not be saved.", "warn", 3000, false)
	recent_models_changed.emit()


func take_spare(pos: Array, used := {}) -> int:
	var room := doc.room_at(pos[0], pos[1], pos[2])
	var list := doc.spares().filter(func(i): return not used.has(i))
	for i in list:
		if int(doc.slots[i].room) == room:
			return i
	return list[0] if not list.is_empty() else -1


func placement_bottom(model: String, model_scale: Vector2) -> float:
	return models.box(model).position.z * model_scale.y


func layout_checks() -> Array:
	var warnings := []
	if doc.kind != "building":
		return warnings
	var doorway = RoomBuild.find_doorway(doc)
	var leaf := int(doc.source.get("doorway", {}).get("door_slot", -1))
	var approach := AABB()
	if doorway != null:
		var threshold := Vector3(doorway.local[0], doorway.local[1], doorway.local[2])
		var inside := Vector3(-doorway.normal[0], -doorway.normal[1], 0.0)
		var end := threshold + inside * 1.05
		var minimum := Vector3(minf(end.x, threshold.x) - 0.35, minf(end.y, threshold.y) - 0.35, threshold.z + 0.08)
		var maximum := Vector3(maxf(end.x, threshold.x) + 0.35, maxf(end.y, threshold.y) + 0.35, threshold.z + 1.85)
		approach = AABB(minimum, maximum - minimum)
	var supports := {}
	for i in doc.n:
		var state := doc.state(i)
		if not state.hidden and models.templates.get(state.model) != null:
			supports[i] = box_of(i)
	var floor_models := RegEx.create_from_string("(?i)" + FLOOR_FURNITURE)
	var ignored: Array = doc.editor_settings.get("ignored_layout_warnings", [])
	for i in supports:
		if not doc.movable(i) or i == leaf:
			continue
		var state := doc.state(i)
		var bounds: AABB = supports[i]
		var visible_name := display_name(i)
		if doorway != null and bounds.intersects(approach):
			warnings.append({"level": "warn", "code": "entrance_clearance", "action": "furnish", "slot": i,
				"text": "%s may block the walk-in area at the front door." % visible_name})
		if not floor_models.search(state.model):
			continue
		var foot := bounds.position.z
		var floor_z := doc.upper_floor_z() if doc.upper_floor_z() > 0.0 and foot >= doc.upper_floor_z() - 0.03 else 0.0
		if foot - floor_z < 0.09:
			continue
		var key := "%s:%s:%s" % [state.model, str(state.position), str(state.scale)]
		if ignored.has(key):
			continue
		var centre := bounds.get_center()
		var grounded := false
		for other in supports:
			if other == i:
				continue
			var b: AABB = supports[other]
			if absf(b.end.z - foot) <= 0.085 and centre.x >= b.position.x and centre.x <= b.end.x and centre.y >= b.position.y and centre.y <= b.end.y:
				grounded = true
				break
		if not grounded:
			warnings.append({"level": "warn", "code": "possible_float", "action": "furnish", "slot": i,
				"ignore": key, "text": "%s appears to float. This check uses model bounds." % visible_name})
	return warnings


func mounting_style(model: String) -> String:
	if RegEx.create_from_string("^kit_x_(clg|co|bm|pi_sp|wr_tr|in_crn|in_chnd|in_trkl|in_neon)(_|$)").search(model):
		return "ceil"
	if RegEx.create_from_string("^kit_x_(aw|cn|lmp|dp|gt|bar|dc|dl|ps|lt|sb|rsb|flg|mbx|num|ov|fe|at|bw|jb|cb|ex|dm|pd|lv|pi_h\\d+|pi_el|pi_vlv|wr_2|wr_4|wr_6|wr_h\\d+|hv_[dr]\\d+|hv_el|hv_vnt|hv_fan|hv_ac|el_box|el_mtr|el_xfm|el_sw|ur_cam|ur_alm|ur_int|ur_fex|ur_sdh|ur_ant|ur_fl_w|ur_em_l|ur_gas|ur_pip|st_atm)(_|$)").search(model):
		return "hang"
	if model == "kit_x_ac_w" or RegEx.create_from_string("^kit_x_pt_\\d+_drk$").search(model):
		return "hang"
	if RegEx.create_from_string("(?i)(atm|poster|painting|picture|wall_sign|wall_clock|wall_frame|wall_lamp|wall_light|wall_shelf|wall_|mirror|\\btv\\b|_tv_|monitor|screen|neon|sign|sconce|extinguisher|keypad|intercom|alarm|panel|cctv|camera|aircon|ac_unit|whiteboard|dartboard|dispenser|handdryer|urinal|vent|window|blinds|curtain|flag|banner|plaque|clock|switch|outlet|speaker)").search(model):
		return "hang"
	if RegEx.create_from_string("(?i)(cabinet|bookcase|bookshelf|wardrobe|locker|^kit_(counter|island|col|post|plat)_|^kit_x_(wk|st|rl|ar|pt|pg|cl|bt|pl|rt|sc|br|ld|vr|rm|mz|sp|fp|gz|fn|bl|sf|bn|rfp|el_gen|ur_fhy|ur_dmp|ur_rad|wp|wp4|fl|tr|in_ar|in_bsb|in_bar|in_shl|in_gls|ur_sh|pp|pi_v|pi_gsp|wr_v|hv_ch|dr_roll|dr_dbl|dr_rev|dr_sec)(_|$))").search(model):
		return "stand"
	return ""


func front_faces_neg_y(model: String) -> bool:
	return model.begins_with("kit_x_")


func capture_furnishing_set() -> Array:
	var selected := movable_sel()
	if selected.is_empty():
		return []
	var anchor: Vector3 = objs[selected.back()].position
	var records := []
	for i in selected:
		var st := doc.state(i)
		var offset := objs[i].position - anchor
		records.append({"model": st.model, "offset": [offset.x, offset.y, offset.z],
			"yaw": yaw_of(i), "scale": st.scale.duplicate()})
	return records


static func furnishing_offset(member: Dictionary, yaw: float) -> Vector3:
	var off: Array = member.offset
	return Vector3(off[0], off[1], off[2]).rotated(Vector3.BACK, yaw)


func stamp_furnishing_set(label: String, members: Array, anchor: Vector3, yaw: float) -> bool:
	if members.is_empty() or not require_slots(members.size()):
		return false
	for member in members:
		var pos := anchor + furnishing_offset(member, yaw)
		if not floor_allows_anchor(pos.x, pos.y):
			toast.emit("Part of the set is over an upper-floor opening or outside its floor.", "warn", 3600, false)
			return false
	begin("Place %s" % label)
	var placed := []
	var ids := []
	for member in members:
		var pos := anchor + furnishing_offset(member, yaw)
		var scale: Array = member.scale
		var slot := place_model(member.model, [pos.x, pos.y, pos.z], float(member.yaw) + yaw,
			{}, Vector2(scale[0], scale[1]))
		placed.append(slot)
		ids.append(member.model)
	after_edit(placed)
	placing_now = true
	select(placed)
	placing_now = false
	record_placed_models(ids)
	toast.emit("Placed %s (%d props)." % [label, members.size()], "ok", 2600, false)
	return true


func place_model(model: String, pos: Array, yaw := 0.0, used := {}, model_scale := Vector2.ONE) -> int:
	var i := take_spare(pos, used)
	if i < 0:
		toast.emit("No free slots left. Delete props you don't need (Del): each one frees a slot for a new prop.", "warn", 6000, false)
		return -1
	doc.set_edit(i, {"model": model, "position": RoomDoc.round_arr(pos), "rotation": RoomDoc.yaw_q(yaw), "hidden": false, "scale": [model_scale.x, model_scale.y]})
	refresh(i)
	return i


func place_at(model: String, p: Vector3) -> void:
	if snap:
		p.x = snappedf(p.x, SNAP)
		p.y = snappedf(p.y, SNAP)
	place_at_yaw(model, p, 0.0)


## Place a model (library drop / click-to-place / the placement ghost). Returns the slot or -1.
func place_at_yaw(model: String, p: Vector3, yaw: float) -> int:
	begin("Place %s" % doc.label_of(model))
	var i := place_model(model, [p.x, p.y, p.z], yaw)
	if i < 0:
		drop_undo()
		return -1
	after_edit([i])
	select([i])
	record_placed_models([model])
	toast.emit("Placed [b]%s[/b]." % doc.label_of(model), "ok", 2400, false)
	return i


# ---------------------------------------------------------------- operations on the selection
## Hiding more than 5 props asks first (the panel shows the dialog, then calls with confirmed = true).
signal confirm_hide(count: int)


func hide_sel(confirmed := false) -> void:
	var list := movable_sel()
	if list.is_empty():
		return
	var hide := list.any(func(i): return not doc.state(i).hidden)
	var to_hide := list.filter(func(i): return not doc.state(i).hidden) if hide else []
	if to_hide.size() > 5 and not confirmed:
		confirm_hide.emit(to_hide.size())
		return
	begin("Delete" if hide else "Restore")
	for i in list:
		doc.set_edit(i, {"hidden": hide})
		refresh(i)
	if hide:
		select([])
	after_edit(list)
	if hide:
		var msg := "%s deleted. Ctrl+Z brings %s back." % ["%d props" % to_hide.size() if to_hide.size() > 1 else "Prop", "them" if to_hide.size() > 1 else "it"]
		toast.emit(msg, "", 9000 if to_hide.size() > 1 else 3200, to_hide.size() > 1)


## Del: delete the selection from the game layout. That frees each slot for a new prop. Asks above 5
## (confirm_hide; the UI calls delete_sel(true) or hide_sel(true) when confirmed). Undo brings them back.
func delete_sel(confirmed := false) -> void:
	var list := movable_sel().filter(func(i): return not doc.state(i).hidden)
	if list.is_empty():
		_locked_feedback()
		return
	if list.size() > 5 and not confirmed:
		confirm_hide.emit(list.size())
		return
	begin("Delete %d" % list.size() if list.size() > 1 else "Delete %s" % display_name(list[0]))
	for i in list:
		doc.set_edit(i, {"hidden": true})
		view_hidden.erase(i)
		refresh(i)
	select([])
	after_edit(list)
	toast.emit("%s deleted. Ctrl+Z brings %s back." % ["%d props" % list.size() if list.size() > 1 else display_name(list[0]),
			"them" if list.size() > 1 else "it"], "", 5000, true)


func _locked_feedback() -> void:
	if sel.any(func(i): return not doc.movable(i)):
		toast.emit("Walls, floor and roof are part of the building and can't be moved, hidden or deleted.", "warn", 3600, false)


## H / the eye: hide in the editor only (to see behind things). Never saved and never reaches the game.
func view_hide_sel() -> void:
	var list := movable_sel()
	if list.is_empty():
		_locked_feedback()
		return
	toggle_view_hidden(list)


## Toggle the editor-only hide of these slots (all hidden if any is shown).
func toggle_view_hidden(list: Array) -> void:
	list = list.filter(func(i): return doc.movable(i))
	if list.is_empty():
		toast.emit("Walls, floor and roof are part of the building and can't be hidden. Use View ▸ Walls to hide them all.", "warn", 3600, false)
		return
	var hide := list.any(func(i): return not view_hidden.has(i))
	for i in list:
		if hide:
			view_hidden[i] = true
		else:
			view_hidden.erase(i)
		_vis(i)
		if not objs[i].get_meta("loaded", false) and not hide:
			refresh(i)
	if hide:
		select(sel.filter(func(i): return not view_hidden.has(i)))
		toast.emit("Hidden in the editor only (the game still has %s). Alt+H shows all." % ("them" if list.size() > 1 else "it"), "", 2600, false)
	if not hide and isolated and view_hidden.is_empty():
		isolated = false
	slots_changed.emit(list)
	lists_changed.emit()
	view_changed.emit()


func is_view_hidden(i: int) -> bool:
	return view_hidden.has(i)


## Alt+H: show everything hidden in the editor (and leave isolate).
func show_all_view_hidden() -> void:
	if view_hidden.is_empty():
		return
	var list := view_hidden.keys()
	view_hidden.clear()
	isolated = false
	for i in list:
		refresh(i)
	slots_changed.emit(list)
	lists_changed.emit()
	view_changed.emit()


## "/": show only the selection (editor only); again to show everything.
func isolate_sel() -> void:
	if isolated:
		show_all_view_hidden()
		return
	if sel.is_empty():
		return
	var keep := {}
	for i in sel:
		keep[i] = true
	var list := []
	for i in doc.n:
		if not keep.has(i) and doc.movable(i) and not doc.state(i).hidden and not view_hidden.has(i):
			view_hidden[i] = true
			objs[i].visible = false
			list.append(i)
	isolated = true
	slots_changed.emit(list)
	lists_changed.emit()
	view_changed.emit()
	toast.emit("Isolated %d prop%s. Press / again to show everything." % [sel.size(), "" if sel.size() == 1 else "s"], "", 2600, false)


func reset_sel() -> void:
	var list := sel.filter(func(i): return doc.edits.has(i))
	if list.is_empty():
		return
	begin("Reset")
	for i in list:
		doc.edits.erase(i)
		refresh(i)
	after_edit(list)
	toast.emit("%s reset to the original." % ("%d slots" % list.size() if list.size() > 1 else "Slot"), "", 3200, false)


func swap_model(model: String) -> void:
	var list := movable_sel()
	if list.is_empty() or model == "":
		return
	begin("Replace with %s" % doc.label_of(model))
	for i in list:
		doc.set_edit(i, {"model": model})
		refresh(i)
	after_edit(list)
	toast.emit("Replaced %s with [b]%s[/b]." % ["%d props" % list.size() if list.size() > 1 else "the selected prop", doc.label_of(model)], "", 3200, true)


func centre(list: Array) -> Vector3:
	var c := Vector3.ZERO
	for i in list:
		c += objs[i].position
	return c / maxf(1, list.size())


## Turn the selection by `a` radians. `how`: "group" (around the selection's centre), "each" (every prop in
## place) or "" (the current turn_mode).
func rotate_sel(a: float, how := "") -> void:
	var list := movable_sel()
	if list.is_empty():
		return
	if how == "":
		how = turn_mode
	begin("Turn")
	var c := centre(list)
	var q := Basis(Vector3(0, 0, 1), a)
	for i in list:
		var g := objs[i]
		if list.size() > 1 and how == "group":
			g.position = c + q * (g.position - c)
		g.transform.basis = q * g.transform.basis
	commit_nodes(list)


func rotate_each(a: float) -> void:
	rotate_sel(a, "each")


func rotate_group(a: float) -> void:
	rotate_sel(a, "group")


## Copy the primary prop's transform; paste applies turn and scale to every selected prop, and the position
## too when one prop is selected.
func copy_transform() -> void:
	var i := primary()
	if i < 0:
		return
	var st := doc.state(i)
	clip_xf = {"position": st.position.duplicate(), "rotation": st.rotation.duplicate(), "scale": st.scale.duplicate()}
	toast.emit("Transform copied. Ctrl+Shift+V pastes it.", "", 2200, false)


func paste_transform() -> void:
	var list := movable_sel()
	if list.is_empty() or clip_xf.is_empty():
		return
	begin("Paste transform")
	for i in list:
		var patch := {"rotation": clip_xf.rotation, "scale": clip_xf.scale}
		if list.size() == 1:
			patch["position"] = clip_xf.position
		doc.set_edit(i, patch)
		refresh(i)
	after_edit(list)
	toast.emit("Pasted %s." % ("position, turn and scale" if list.size() == 1 else "turn and scale onto %d props" % list.size()), "", 2200, false)


func nudge(d: Vector3) -> void:
	var list := movable_sel()
	if list.is_empty():
		return
	begin("Nudge")
	for i in list:
		objs[i].position += d
	commit_nodes(list)


func duplicate_sel() -> void:
	var list := movable_sel()
	if list.is_empty():
		return
	if not require_slots(list.size()):
		return
	begin("Duplicate")
	var used := {}
	var out := []
	var src := {}
	var off := dup_offset
	for i in list:
		var g := objs[i]
		var p := [g.position.x + off.x, g.position.y + off.y, g.position.z + off.z]
		var j := take_spare(p, used)
		if j < 0:
			break
		used[j] = true
		var sc := g.transform.basis.get_scale()
		doc.set_edit(j, {"model": doc.state(i).model, "position": RoomDoc.round_arr(p),
				"rotation": RoomDoc.to_stored_q(g.transform.basis.get_rotation_quaternion()), "scale": [sc.x, sc.z], "hidden": false})
		refresh(j)
		out.append(j)
		src[j] = i
	if out.is_empty():
		drop_undo()
		toast.emit("No free slots left. Delete props you don't need (Del) to free slots.", "warn", 6000, false)
		return
	after_edit(out)
	_dup_src = src
	select(out)
	toast.emit("Duplicated %d prop%s.%s Move the copy: Ctrl+D then repeats that offset." % [out.size(), "s" if out.size() > 1 else "",
			" Ran out of free slots." if out.size() < list.size() else ""], "", 3200, false)


## Mirror the selection in place. `axis` is "x" (left-right) or "y" (front-back): every position
## flips across the selection's centre and every turn becomes M·B·M, so the prop faces the
## mirrored way without a negative scale. M is diag(-1,1,1) or diag(1,-1,1).
func mirror_sel(axis: String) -> void:
	var list := movable_sel()
	if list.is_empty():
		return
	var c := centre(list)
	var flip_x := axis == "x"
	var m := Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)) if flip_x else Basis(Vector3(1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, 1))
	begin("Mirror left-right" if flip_x else "Mirror front-back")
	for i in list:
		var g := objs[i]
		var p := g.position
		if flip_x:
			p.x = 2.0 * c.x - p.x
		else:
			p.y = 2.0 * c.y - p.y
		var b := m * g.transform.basis.orthonormalized() * m
		doc.set_edit(i, {"position": RoomDoc.round_arr([p.x, p.y, p.z]), "rotation": RoomDoc.to_stored_q(b.get_rotation_quaternion())})
		refresh(i)
	after_edit(list)
	toast.emit("Mirrored %d prop%s %s." % [list.size(), "" if list.size() == 1 else "s", "left-right" if flip_x else "front-back"], "", 2600, false)


# ---------------------------------------------------------------- prop clipboard
## A prop clipboard that survives a restart: the copied props are written as JSON under the
## library folder, so Copy in one room and Paste in another (or after relaunching) works.
const CLIP_FILE := "prop-clipboard.json"
var _clip_cache: Array = []


func clip_path() -> String:
	return ModelLoad.base_dir().path_join(CLIP_FILE)


func clip_entries() -> Array:
	if not _clip_cache.is_empty():
		return _clip_cache
	var d = RoomDoc.read_json(clip_path(), {})
	if typeof(d) != TYPE_DICTIONARY:
		return []
	var arr = d.get("props", [])
	if typeof(arr) != TYPE_ARRAY:
		return []
	_clip_cache = arr
	return _clip_cache


func clip_has() -> bool:
	return not clip_entries().is_empty()


func clip_count() -> int:
	return clip_entries().size()


## Ctrl+C. `cut` also removes the selected props (one undo step for the cut itself).
func clip_copy(cut := false) -> bool:
	var list := movable_sel().filter(func(i): return not doc.state(i).hidden)
	if list.is_empty():
		toast.emit("Select a prop to copy first.", "warn", 2400, false)
		return false
	var entries := []
	for i in list:
		var st := doc.state(i)
		entries.append({"model": st.model, "position": st.position.duplicate(), "rotation": st.rotation.duplicate(), "scale": st.scale.duplicate()})
	DirAccess.make_dir_recursive_absolute(ModelLoad.base_dir())
	if RoomDoc.write_json(clip_path(), {"format": 1, "props": entries}) != OK:
		toast.emit("Could not save the prop clipboard. Check the library folder is writable.", "warn", 5000, false)
		return false
	_clip_cache = entries
	if cut:
		begin("Cut")
		for i in list:
			doc.set_edit(i, {"hidden": true})
			view_hidden.erase(i)
			refresh(i)
		select([])
		after_edit(list)
		toast.emit("Cut %d prop%s. Ctrl+V pastes %s." % [list.size(), "" if list.size() == 1 else "s", "it" if list.size() == 1 else "them"], "", 3200, false)
	else:
		toast.emit("Copied %d prop%s. Ctrl+V pastes %s%s." % [list.size(), "" if list.size() == 1 else "s", "it" if list.size() == 1 else "them",
				" back here" if list.size() > 0 else ""], "", 2800, false)
	return true


## Ctrl+V. With `at` (a point from view3d.surface_at) the group's bottom-centre lands there;
## otherwise it pastes at the original place plus the learned duplicate offset.
func clip_paste(at: Variant = null) -> int:
	var entries := clip_entries()
	if entries.is_empty():
		toast.emit("The prop clipboard is empty. Copy a prop first (Ctrl+C).", "warn", 3000, false)
		return 0
	if not require_slots(entries.size()):
		return 0
	var off: Vector3 = dup_offset
	if at != null and at is Vector3:
		var lo := Vector3(INF, INF, INF)
		var hi := Vector3(-INF, -INF, -INF)
		for e in entries:
			var p: Array = e.position
			lo = Vector3(minf(lo.x, float(p[0])), minf(lo.y, float(p[1])), minf(lo.z, float(p[2])))
			hi = Vector3(maxf(hi.x, float(p[0])), maxf(hi.y, float(p[1])), maxf(hi.z, float(p[2])))
		var bottom_centre := Vector3((lo.x + hi.x) / 2.0, (lo.y + hi.y) / 2.0, lo.z)
		off = (at as Vector3) - bottom_centre
	begin("Paste")
	var used := {}
	var out := []
	for e in entries:
		var p: Array = e.position
		var pos := [float(p[0]) + off.x, float(p[1]) + off.y, float(p[2]) + off.z]
		var j := take_spare(pos, used)
		if j < 0:
			break
		used[j] = true
		doc.set_edit(j, {"model": str(e.model), "position": RoomDoc.round_arr(pos), "rotation": e.rotation,
				"scale": e.scale, "hidden": false})
		refresh(j)
		out.append(j)
	if out.is_empty():
		drop_undo()
		toast.emit("No free slots left for the clipboard. Delete props you don't need (Del) to free slots.", "warn", 5200, false)
		return 0
	after_edit(out)
	select(out)
	toast.emit("Pasted %d prop%s%s." % [out.size(), "" if out.size() == 1 else "s", " here" if at != null else ""], "", 2800, false)
	return out.size()


## What a Fill a line to here… would produce with `gap` between copies: count, spacing and length.
func fill_line_plan(to: Vector3, gap: float) -> Dictionary:
	var i := primary()
	if i < 0 or not doc.movable(i) or is_user_locked(i):
		return {"count": 0, "spacing": 0.0, "length": 0.0}
	var from: Vector3 = objs[i].position
	var d := Vector2(to.x - from.x, to.y - from.y)
	var length := d.length()
	if length < 1e-3:
		return {"count": 0, "spacing": 0.0, "length": 0.0}
	var dir := d / length
	var f := footprint(i)
	var mn := INF
	var mx := -INF
	for q in f.pts:
		var t: float = (q as Vector2).dot(dir)
		mn = minf(mn, t)
		mx = maxf(mx, t)
	var spacing := maxf(0.05, (mx - mn) + maxf(0.0, gap))
	return {"count": int(floor(length / spacing)), "spacing": spacing, "length": length}


## Fill a line from the primary prop to `to` (interior space). `opts`: gap (m between copies),
## follow (turn each copy along the line), jitter (random turn in degrees either way).
func fill_line(to: Vector3, opts := {}) -> int:
	var i := primary()
	if i < 0 or not doc.movable(i) or is_user_locked(i):
		toast.emit("Select the prop to repeat first.", "warn", 2600, false)
		return 0
	var gap := maxf(0.0, float(opts.get("gap", 0.25)))
	var plan := fill_line_plan(to, gap)
	var count := int(plan.count)
	if count <= 0:
		toast.emit("The line is too short for one more copy. Drag further or lower the gap.", "warn", 3600, false)
		return 0
	if not require_slots(count):
		return 0
	var follow := bool(opts.get("follow", true))
	var jitter := maxf(0.0, float(opts.get("jitter", 0.0)))
	var from: Vector3 = objs[i].position
	var d := Vector2(to.x - from.x, to.y - from.y)
	var dir := d.normalized()
	var follow_yaw := atan2(-dir.x, dir.y)   # the prop's front (-sin yaw, cos yaw) points along the line
	var base_yaw := yaw_of(i)
	var st := doc.state(i)
	var spacing := float(plan.spacing)
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	begin("Fill a line")
	var out := []
	for k in range(1, count + 1):
		var p := from + Vector3(dir.x, dir.y, 0.0) * (spacing * k)
		var yaw := (follow_yaw if follow else base_yaw) + (deg_to_rad(rng.randf_range(-jitter, jitter)) if jitter > 0.0 else 0.0)
		var j := take_spare([p.x, p.y, p.z])
		if j < 0:
			break
		doc.set_edit(j, {"model": st.model, "position": RoomDoc.round_arr([p.x, p.y, p.z]), "rotation": RoomDoc.yaw_q(yaw),
				"scale": st.scale.duplicate(), "hidden": false})
		refresh(j)
		out.append(j)
	if out.is_empty():
		drop_undo()
		toast.emit("No free slots left for the line.", "warn", 4200, false)
		return 0
	after_edit(out)
	select(out)
	toast.emit("Filled a line with %d %s." % [out.size(), doc.label_of(st.model)], "", 3000, false)
	return out.size()


## Scatter copies of the selected props around `at` (interior point). `opts`: count, radius,
## turn (max random turn in degrees). Candidates are rejection-sampled against the footprints
## of everything already there, then each copy lands on the surface below it (ground_info).
func scatter_here(at: Vector3, opts := {}) -> int:
	var src := movable_sel().filter(func(i): return not doc.state(i).hidden)
	if src.is_empty():
		toast.emit("Select the props to scatter first, then Scatter copies here.", "warn", 3200, false)
		return 0
	var count := clampi(int(opts.get("count", 8)), 1, 100)
	var radius := clampf(float(opts.get("radius", 2.0)), 0.1, 50.0)
	var turn := clampf(float(opts.get("turn", 0.0)), 0.0, 180.0)
	if not require_slots(count):
		return 0
	var palette := []
	for i in src:
		var st := doc.state(i)
		palette.append({"model": st.model, "scale": st.scale.duplicate(), "yaw": yaw_of(i)})
	var blockers := []
	for k in doc.n:
		if src.has(k) or doc.state(k).hidden or not is_shown(k):
			continue
		blockers.append(_rect_of_pts(footprint(k).pts))
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	begin("Scatter")
	var placed := []
	var tries := 0
	var max_tries := count * 60
	while placed.size() < count and tries < max_tries:
		tries += 1
		var ang := rng.randf() * TAU
		var rad := sqrt(rng.randf()) * radius
		var p := Vector3(at.x + cos(ang) * rad, at.y + sin(ang) * rad, at.z)
		if not floor_allows_anchor(p.x, p.y):
			continue
		var pal: Dictionary = palette[rng.randi_range(0, palette.size() - 1)]
		var yaw := float(pal.yaw) + (deg_to_rad(rng.randf_range(-turn, turn)) if turn > 0.0 else 0.0)
		var sc: Array = pal.scale
		var xf := Transform3D(Basis(Vector3(0, 0, 1), yaw).scaled(Vector3(float(sc[0]), float(sc[0]), float(sc[1]))), p)
		var bb: AABB = xf * models.box(str(pal.model))
		var cand := Rect2(bb.position.x, bb.position.y, bb.size.x, bb.size.y)
		var bad := false
		for r in blockers:
			if cand.grow(0.03).intersects(r):
				bad = true
				break
		if bad:
			continue
		var j := take_spare([p.x, p.y, p.z])
		if j < 0:
			break
		doc.set_edit(j, {"model": str(pal.model), "position": RoomDoc.round_arr([p.x, p.y, p.z]), "rotation": RoomDoc.yaw_q(yaw),
				"scale": (sc as Array).duplicate(), "hidden": false})
		refresh(j)
		placed.append(j)
		blockers.append(cand)
	if placed.is_empty():
		drop_undo()
		toast.emit("No room to scatter here. Try a bigger radius or fewer copies.", "warn", 4200, false)
		return 0
	# let each copy settle on the surface below it; selecting the batch makes ground_info
	# ignore the other new copies, so they don't stack on each other
	select(placed)
	for j in placed:
		var info := ground_info(j)
		var q: Array = doc.state(j).position
		doc.set_edit(j, {"position": RoomDoc.round_arr([float(q[0]), float(q[1]), float(info.z)])})
		refresh(j)
	after_edit(placed)
	select(placed)
	toast.emit("Scattered %d prop%s around here." % [placed.size(), "" if placed.size() == 1 else "s"], "", 3000, false)
	return placed.size()


static func _rect_of_pts(pts: Array) -> Rect2:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in pts:
		lo.x = minf(lo.x, (p as Vector2).x)
		lo.y = minf(lo.y, (p as Vector2).y)
		hi.x = maxf(hi.x, (p as Vector2).x)
		hi.y = maxf(hi.y, (p as Vector2).y)
	return Rect2(lo, hi - lo)


## Radial array: `count` copies of the primary prop (it included) on a circle of `radius` m around `centre_at`
## (default: `radius` in front of it), each turned to face the centre when `face` is true.
func radial_array(count: int, radius: float, face := true, centre_at: Variant = null) -> void:
	var i := primary()
	if i < 0 or not doc.movable(i) or count < 2:
		return
	var g := objs[i]
	var yaw := yaw_of(i)
	var c: Vector3 = centre_at if centre_at != null else g.position + Vector3(-sin(yaw), cos(yaw), 0) * radius
	var start := atan2(g.position.y - c.y, g.position.x - c.x)
	if not require_slots(count - 1):
		return
	begin("Radial array")
	var used := {}
	var out := [i]
	var st := doc.state(i)
	for k in range(1, count):
		var a := start + TAU * k / count
		var p := [c.x + cos(a) * radius, c.y + sin(a) * radius, g.position.z]
		var j := take_spare(p, used)
		if j < 0:
			break
		used[j] = true
		var q := Basis(Vector3(0, 0, 1), a - start) * g.transform.basis.orthonormalized() if face else g.transform.basis.orthonormalized()
		doc.set_edit(j, {"model": st.model, "position": RoomDoc.round_arr(p), "rotation": RoomDoc.to_stored_q(q.get_rotation_quaternion()),
				"scale": st.scale.duplicate(), "hidden": false})
		refresh(j)
		out.append(j)
	if out.size() < 2:
		drop_undo()
		toast.emit("No free slots left for the array.", "warn", 5000, false)
		return
	after_edit(out)
	select(out)
	toast.emit("Radial array: %d × %s." % [out.size(), doc.label_of(st.model)], "", 3000, false)


# ---------------------------------------------------------------- assembly: edge snapping, repeat
## Boxes a moving group can snap to: [[AABB, slot]]. Skips the movers, hidden slots, unloaded models
## and huge pieces (ground, whole shells) that would grab every edge near them.
func snap_targets(moving: Array) -> Array:
	var skip := {}
	for i in moving:
		skip[int(i)] = true
	var out := []
	for k in doc.n:
		if skip.has(k) or not is_shown(k) or not objs[k].get_meta("loaded", false):
			continue
		var b := box_of(k)
		if b.size.x > 30.0 or b.size.y > 30.0 or b.size.z > 30.0 or b.size.x * b.size.y <= 1e-4:
			continue
		out.append([b, k])
	return out


## The combined box of some slots.
func group_box(list: Array) -> AABB:
	var out := AABB()
	var first := true
	for i in list:
		var b := box_of(int(i))
		out = b if first else out.merge(b)
		first = false
	return out


## Edge and corner snapping. `box` is where the moving group would be; on each axis in `axes` it is
## shifted (at most EDGE_SNAP_M) so one of its faces meets a neighbour's face (side by side, stacked)
## or lines up with it (flush fronts, matching tops). Neighbours must be close on the other axes:
## level with it for side snaps, over or beside it for stacking.
## Returns {"shift": Vector3, "hits": [slot per snapped axis], "axes": [axis index...]}.
func edge_snap_shift(box: AABB, targets: Array, axes := Vector3(1, 1, 0)) -> Dictionary:
	var shift := Vector3.ZERO
	var hits := []
	var snapped_axes := []
	for a in 3:
		if axes[a] == 0.0:
			continue
		var best := EDGE_SNAP_M
		var best_d := 0.0
		var best_k := -1
		var lo := box.position[a]
		var hi := box.end[a]
		for t in targets:
			var o: AABB = t[0]
			var near := true
			for b in 3:
				if b == a:
					continue
				var tol := 0.05 if (b == 2 and a != 2) else 1.0
				if o.position[b] > box.end[b] + tol or o.end[b] < box.position[b] - tol:
					near = false
					break
			if not near:
				continue
			for d in [o.end[a] - lo, o.position[a] - hi, o.position[a] - lo, o.end[a] - hi]:
				if absf(d) < best:
					best = absf(d)
					best_d = d
					best_k = int(t[1])
		if best_k >= 0:
			shift[a] = best_d
			hits.append(best_k)
			snapped_axes.append(a)
	return {"shift": shift, "hits": hits, "axes": snapped_axes}


## Repeat the selection as a row of bays or a stack of floors: `count` in all (the original included),
## each copy stepped by the selection's own size plus `gap`. "along" follows the primary prop's facing
## (its local X, so a facade bay repeats along its wall), "back" goes the other way, "up" stacks.
func repeat_sel(direction: String, count: int, gap := 0.0) -> void:
	var list := movable_sel()
	if list.is_empty() or count < 2:
		return
	var prim := primary()
	var yaw := yaw_of(prim if prim >= 0 else int(list[-1]))
	var dir := Vector3(cos(yaw), sin(yaw), 0.0)
	if direction == "back":
		dir = -dir
	elif direction == "across":     # the prop's local Y: for meshes whose facade runs that way
		dir = Vector3(-sin(yaw), cos(yaw), 0.0)
	var step := 0.0
	if direction == "up":
		dir = Vector3(0, 0, 1)
		var z0 := INF
		var z1 := -INF
		for i in list:
			var f := footprint(i)
			z0 = minf(z0, float(f.z0))
			z1 = maxf(z1, float(f.z1))
		step = z1 - z0
	else:
		var lo := INF
		var hi := -INF
		var d2 := Vector2(dir.x, dir.y)
		for i in list:
			for p in footprint(i).pts:
				var t := (p as Vector2).dot(d2)
				lo = minf(lo, t)
				hi = maxf(hi, t)
		step = hi - lo
	step += gap
	if step <= 0.01:
		toast.emit("The selection has no size to repeat by.", "warn", 3000, false)
		return
	if not require_slots(list.size() * (count - 1)):
		return
	begin("Repeat %s" % ("up" if direction == "up" else "along"))
	var used := {}
	var out := list.duplicate()
	var short := false
	for k in range(1, count):
		for i in list:
			var g := objs[i]
			var np := g.position + dir * step * k
			var p := [np.x, np.y, np.z]
			var j := take_spare(p, used)
			if j < 0:
				short = true
				break
			used[j] = true
			var sc := g.transform.basis.get_scale()
			doc.set_edit(j, {"model": doc.state(i).model, "position": RoomDoc.round_arr(p),
					"rotation": RoomDoc.to_stored_q(g.transform.basis.get_rotation_quaternion()), "scale": [sc.x, sc.z], "hidden": false})
			refresh(j)
			out.append(j)
		if short:
			break
	if out.size() == list.size():
		drop_undo()
		toast.emit("No free slots left for copies.", "warn", 5000, false)
		return
	after_edit(out)
	select(out)
	var made := int(float(out.size()) / list.size())
	toast.emit("%s: %d × %.2f m.%s" % ["Stacked" if direction == "up" else "Repeated", made, step,
			" Ran out of free slots." if short else ""], "", 3200, false)


## Height of the highest surface under a prop (its slot z once dropped there).
func ground_at(i: int) -> float:
	return float(ground_info(i).z)


## The surface a prop would land on if dropped: {"z": slot z, "top": surface height, "label": what it is}.
## Uses the exact upward-facing mesh test that placement uses, so pitched and flat roof pieces,
## roof decks and the tops of other props all hold a prop up; falls back to the room's floor.
func ground_info(i: int) -> Dictionary:
	var b := box_of(i)
	var g := objs[i]
	var c := b.get_center()
	var from_z := b.position.z + 0.05
	var xf := root.global_transform if root and root.is_inside_tree() else Transform3D.IDENTITY
	var inv := xf.affine_inverse()
	var up_w := (xf.basis * Vector3(0, 0, 1)).normalized()
	var o_w := xf * Vector3(c.x, c.y, from_z)
	var best := -INF
	var label := ""
	for k in doc.n:
		if k == i or sel.has(k) or not is_shown(k):
			continue
		var o := box_of(k)
		if c.x < o.position.x or c.x > o.end.x or c.y < o.position.y or c.y > o.end.y or o.position.z > from_z:
			continue
		var z = _mesh_top_below(k, o_w, up_w, inv)
		if z == null:
			# Mesh not loaded yet: the old box-top test for small props only.
			if objs[k].get_meta("loaded", false) or o.end.z > from_z or footprint(k).w * footprint(k).d >= 25.0:
				continue
			z = o.end.z
		if float(z) > best:
			best = float(z)
			label = display_name(k)
	var r := doc.room_at(g.position.x, g.position.y, g.position.z)
	var fz := floor_height(doc.floor_z(r if r >= 0 else int(doc.slots[i].room)))
	var top := fz
	if best > fz + 1e-3:
		top = best
	else:
		label = "the floor"
	return {"z": top - (b.position.z - g.position.z), "top": top, "label": label}


## Highest upward-facing mesh point of slot k straight below a world point, in interior z; null when none.
func _mesh_top_below(k: int, o_w: Vector3, up_w: Vector3, inv: Transform3D) -> Variant:
	var best = null
	for mi in objs[k].find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or not mi.is_visible_in_tree():
			continue
		var tm := models.tri(mi.mesh)
		if tm == null or not tm.has_method("intersect_ray"):
			continue
		var mi_inv: Transform3D = mi.global_transform.affine_inverse()
		var h: Dictionary = tm.intersect_ray(mi_inv * o_w, (mi_inv.basis * -up_w).normalized())
		if h.is_empty():
			continue
		var n: Vector3 = (mi.global_transform.basis.inverse().transposed() * h.normal).normalized()
		if absf(n.dot(up_w)) <= 0.6:   # walls and steep faces don't hold a prop
			continue
		var z: float = (inv * (mi.global_transform * h.position)).z
		if best == null or z > best:
			best = z
	return best


func drop_sel() -> void:
	var list := movable_sel()
	if list.is_empty():
		return
	var landed := {}
	begin("Drop to floor")
	for i in list:
		var info := ground_info(i)
		objs[i].position.z = snappedf(float(info.z), 1e-4)
		landed[info.label] = true
	commit_nodes(list)
	var where: Array = landed.keys()
	if where.size() == 1:
		toast.emit("Dropped onto [b]%s[/b]." % str(where[0]), "", 2600, false)
	else:
		toast.emit("Dropped %d props onto the surfaces below them." % list.size(), "", 2600, false)


func align(how: String) -> void:
	var list := movable_sel()
	if list.size() < 2:
		return
	begin("Align")
	var fp := []
	for i in list:
		var f := footprint(i)
		var xs: Array = f.pts.map(func(p): return p.x)
		var ys: Array = f.pts.map(func(p): return p.y)
		fp.append({"i": i, "x0": xs.min(), "x1": xs.max(), "y0": ys.min(), "y1": ys.max()})
	if how.begins_with("d"):
		var k := how[1]
		var lo := k + "0"
		var hi := k + "1"
		fp.sort_custom(func(a, b): return a[lo] < b[lo])
		var span: float = fp[-1][hi] - fp[0][lo]
		var sizes := 0.0
		for f in fp:
			sizes += f[hi] - f[lo]
		var gap := (span - sizes) / (fp.size() - 1)
		var at: float = fp[0][lo]
		for f in fp:
			var d: float = at - f[lo]
			if k == "x":
				objs[f.i].position.x += d
			else:
				objs[f.i].position.y += d
			at += f[hi] - f[lo] + gap
	else:
		var ax := how[0]
		var kind := how.substr(1)
		var lo := ax + "0"
		var hi := ax + "1"
		var tgt := 0.0
		if kind == "0":
			tgt = fp.map(func(f): return f[lo]).min()
		elif kind == "1":
			tgt = fp.map(func(f): return f[hi]).max()
		else:
			for f in fp:
				tgt += (f[lo] + f[hi]) / 2.0 / fp.size()
		for f in fp:
			var d: float = tgt - f[lo] if kind == "0" else (tgt - f[hi] if kind == "1" else tgt - (f[lo] + f[hi]) / 2.0)
			if ax == "x":
				objs[f.i].position.x += d
			else:
				objs[f.i].position.y += d
	commit_nodes(list)


func match_turn() -> void:
	var list := movable_sel()
	if list.size() < 2:
		return
	begin("Match turn")
	var q := objs[primary()].transform.basis.get_rotation_quaternion()
	for i in list:
		var sc := objs[i].transform.basis.get_scale()
		objs[i].transform.basis = Basis(q).scaled(sc)
	commit_nodes(list)


func set_room(r: int) -> void:
	room_sel = r
	room_changed.emit()
	lists_changed.emit()


func select_all() -> void:
	var out := []
	for i in doc.n:
		if (room_sel < 0 or int(doc.slots[i].room) == room_sel) and doc.movable(i) and is_shown(i) and not is_ghost(i):
			out.append(i)
	select(out)


# ---------------------------------------------------------------- building cutaway (inside view)
const WALLISH := ["bld_wall", "bld_corner"]


## Hide the building's walls and roof between the camera (interior space) and the inside, like a dollhouse.
func update_cutaway(cam: Vector3, outside: bool) -> void:
	if doc.kind != "building":
		return
	var want := {}
	if not outside and not doc.rooms.is_empty():
		var r: Dictionary = doc.rooms[0]
		var c := Vector2((r.bbox[0][0] + r.bbox[1][0]) / 2.0, (r.bbox[0][1] + r.bbox[1][1]) / 2.0)
		for i in doc.n:
			var st := doc.state(i)
			if st.hidden:
				continue
			var m: String = st.model
			if st.locked and is_roof(m):
				want[i] = true
				continue
			var is_post := m.begins_with("bld_corner") or m.begins_with("kit_bld_corner") or m.begins_with("kit_bld_joint")
			var is_wall := m.begins_with("bld_wall") or m.begins_with("kit_bld_wall") or m.begins_with("kit_bld_w")
			if doc.slots[i].get("partition", false) or not (is_wall or is_post):
				continue
			var p: Array = st.position
			if is_post:
				if (cam.x - p[0]) * signf(p[0] - c.x) > 0 or (cam.y - p[1]) * signf(p[1] - c.y) > 0:
					want[i] = true
				continue
			var yaw := yaw_of(i)
			var nrm := Vector2(sin(yaw), -cos(yaw))
			if (cam.x - p[0]) * nrm.x + (cam.y - p[1]) * nrm.y > 0.3:
				want[i] = true
	var changed := []
	for i in want:
		if not cutaway.has(i):
			changed.append(i)
	for i in cutaway:
		if not want.has(i):
			changed.append(i)
	cutaway = want
	for i in changed:
		_vis(i)
	if not changed.is_empty():
		slots_changed.emit(changed)


func set_show_walls(on: bool) -> void:
	show_walls = on
	var changed := []
	for i in doc.n:
		if doc.state(i).locked:
			_vis(i)
			changed.append(i)
	slots_changed.emit(changed)


func set_cut(v: float) -> void:
	cut = v
	# interior z -> world y (the interior root is turned -90° about X)
	RenderingServer.global_shader_parameter_set("cut_y", floor_height(0.0) + v if v < 8.0 else 1e6)
	slots_changed.emit([])


# ---------------------------------------------------------------- workflow (header strip, Build & Install)
## True when a building has a real spot in the world (else it would spawn at 0, 0, 0). Sky rooms and the
## game's interiors are always placed.
func is_placed() -> bool:
	return doc.kind != "building" or bool(RoomBuild.frame(doc).placed)


## Props a player would see (not structure, not deleted).
func prop_count() -> int:
	var c := 0
	for i in doc.n:
		if doc.movable(i) and not doc.state(i).hidden:
			c += 1
	return c


## Step state for the workflow strip ① Shape ② Furnish ③ Place & door ④ Build (⑤ Install is the UI's).
## {shape, furnish, placed, door, built, stale, props, kind}; built = an output exists, stale = edits since.
func workflow() -> Dictionary:
	var w := {"kind": doc.kind, "shape": true, "props": prop_count(), "placed": is_placed(), "door": true, "built": false, "stale": false}
	w["furnish"] = w.props > 0
	if doc.kind == "building":
		var ds = doc.source.get("doorway", {}).get("door_slot")
		w["door"] = ds != null and int(ds) >= 0 and int(ds) < doc.n and not doc.state(int(ds)).hidden and RoomBuild.find_doorway(doc) != null
	var out := RoomBuild.output_path(doc)
	if out != "" and FileAccess.file_exists(out):
		w["built"] = true
		var lay := doc.work.path_join("layout.json")
		var t_out := FileAccess.get_modified_time(out)
		w["stale"] = is_dirty() or (FileAccess.file_exists(lay) and FileAccess.get_modified_time(lay) > t_out) \
				or (FileAccess.file_exists(doc.work.path_join("source.json")) and FileAccess.get_modified_time(doc.work.path_join("source.json")) > t_out)
	return w
