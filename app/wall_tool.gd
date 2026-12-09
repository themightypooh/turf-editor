## Wall Tool (Furnish mode, 3D & Plan): click points to draw multi-segment walls at any angle,
## snapping to 15° (Ctrl = 45°, Shift = free), 0.5 m lengths, and existing wall endpoints.
## Greedily fills each run with 4 / 2 / 1 / 0.5 m kit_wall_* segments and places kit_post_* at joints.
class_name WallTool
extends RefCounted

const LENGTHS := [4.0, 2.0, 1.0, 0.5]
const END_SNAP_M := 0.35

var active := false
var height_key := "half"       # "3m", "4m", "half", "rail"
var finish := "plaster"        # "plaster", "wood", "concrete"
var points: Array[Vector2] = []
var _redo_pts: Array[Vector2] = []
var z := 0.0
var snap_ends: Array[Vector2] = []
var cursor_info := {}          # {point: Vector2, length: float, angle_deg: float, snapped_end: bool}


func begin(ed: Editor, default_h := "") -> void:
	active = true
	points.clear()
	_redo_pts.clear()
	cursor_info = {}
	z = ed.floor_height(0.0) if ed else 0.0
	if default_h != "" and height_key == "":
		height_key = default_h
	snap_ends = existing_wall_ends(ed) if ed else ([] as Array[Vector2])


func cancel() -> void:
	active = false
	points.clear()
	_redo_pts.clear()
	cursor_info = {}


func preview_points() -> Array[Vector2]:
	var out: Array[Vector2] = points.duplicate()
	if cursor_info.has("point"):
		var pt: Vector2 = cursor_info.point
		if out.is_empty() or out[-1].distance_to(pt) >= 0.25:
			out.append(pt)
	return out


func update_hover(raw: Vector2, shift_free: bool, ctrl_45: bool) -> void:
	var cands: Array[Vector2] = snap_ends.duplicate()
	if points.size() >= 2:
		cands.append(points[0])
	if points.is_empty():
		var best := raw.snapped(Vector2(0.5, 0.5)) if not shift_free else raw
		var snapped_end := false
		for e in cands:
			if e.distance_to(raw) <= END_SNAP_M:
				best = e
				snapped_end = true
				break
		cursor_info = {"point": best, "length": 0.0, "angle_deg": 0.0, "snapped_end": snapped_end}
		return
	cursor_info = snap_endpoint(points[-1], raw, cands, shift_free, ctrl_45)


func add_point(pt: Vector2) -> bool:
	if not points.is_empty() and points[-1].distance_to(pt) < 0.25:
		return false
	points.append(pt)
	_redo_pts.clear()
	return true


func can_undo() -> bool:
	return not points.is_empty()


func can_redo() -> bool:
	return not _redo_pts.is_empty()


func pop_point() -> bool:
	return undo_point()


func undo_point() -> bool:
	if points.is_empty():
		return false
	_redo_pts.append(points.pop_back())
	return true


func redo_point() -> bool:
	if _redo_pts.is_empty():
		return false
	points.append(_redo_pts.pop_back())
	return true


func preview_pieces() -> Array[Dictionary]:
	var pts := preview_points()
	if pts.size() < 2:
		return []
	return solve_chain(pts, height_key, finish, z)


# ---------------------------------------------------------------- pure static solver
static func snap_endpoint(p0: Vector2, raw: Vector2, cands: Array[Vector2], shift_free: bool, ctrl_45: bool, end_tol := END_SNAP_M) -> Dictionary:
	for e in cands:
		if e.distance_to(raw) <= end_tol and e.distance_to(p0) >= 0.25:
			var dv := e - p0
			return {
				"point": e,
				"length": dv.length(),
				"angle_deg": fposmod(rad_to_deg(atan2(dv.y, dv.x)), 360.0),
				"snapped_end": true,
			}
	var d := raw - p0
	var raw_len := d.length()
	if raw_len < 0.05:
		return {"point": p0, "length": 0.0, "angle_deg": 0.0, "snapped_end": false}
	var ang := atan2(d.y, d.x)
	if not shift_free:
		var step_deg := 45.0 if ctrl_45 else 15.0
		ang = deg_to_rad(snappedf(rad_to_deg(ang), step_deg))
	var snapped_len := maxf(0.5, snappedf(raw_len, 0.5))
	var pt := p0 + Vector2(cos(ang), sin(ang)) * snapped_len
	return {
		"point": pt,
		"length": snapped_len,
		"angle_deg": fposmod(rad_to_deg(ang), 360.0),
		"snapped_end": false,
	}


static func decompose_length(length: float) -> Array[float]:
	var rem := maxf(0.5, roundf(length * 2.0) * 0.5)
	var out: Array[float] = []
	for seg_len in LENGTHS:
		while rem + 1e-4 >= float(seg_len):
			out.append(float(seg_len))
			rem -= float(seg_len)
	return out


static func solve_chain(pts: Array[Vector2], h_key: String, fin: String, floor_z := 0.0) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if pts.size() < 2:
		return out
	var seg_yaws: Array[float] = []
	for k in range(pts.size() - 1):
		var a := pts[k]
		var b := pts[k + 1]
		var dv := b - a
		var dist := dv.length()
		if dist < 0.25:
			seg_yaws.append(0.0)
			continue
		var dir := dv / dist
		var yaw := atan2(dir.y, dir.x)
		seg_yaws.append(yaw)
		var pieces := decompose_length(dist)
		var total := 0.0
		for pl in pieces:
			total += pl
		var cursor := 0.0
		for pl in pieces:
			var centre := a + dir * (cursor + pl * 0.5)
			out.append({
				"model": BuildKit.wall_model(pl, h_key, fin),
				"x": centre.x,
				"y": centre.y,
				"z": floor_z,
				"yaw": yaw,
				"length": pl,
				"is_post": false,
				"seg": k,
			})
			cursor += pl

	# Place a joint post at every non-straight interior corner (and closed loop seam).
	var p_model := BuildKit.post_model(h_key, fin)
	var post_pts: Array[Vector2] = []
	for k in range(1, pts.size() - 1):
		var diff := absf(angle_difference(seg_yaws[k - 1], seg_yaws[k]))
		if diff > deg_to_rad(1.0):
			var pt := pts[k]
			post_pts.append(pt)
			out.append({
				"model": p_model,
				"x": pt.x,
				"y": pt.y,
				"z": floor_z,
				"yaw": seg_yaws[k],
				"length": 0.2,
				"is_post": true,
				"seg": k,
			})
	if pts.size() >= 3 and pts[-1].distance_to(pts[0]) < 0.05:
		var diff := absf(angle_difference(seg_yaws[-1], seg_yaws[0]))
		if diff > deg_to_rad(1.0):
			var pt := pts[0]
			var dup := false
			for q in post_pts:
				if q.distance_to(pt) < 0.05:
					dup = true
					break
			if not dup:
				out.append({
					"model": p_model,
					"x": pt.x,
					"y": pt.y,
					"z": floor_z,
					"yaw": seg_yaws[0],
					"length": 0.2,
					"is_post": true,
					"seg": 0,
				})
	return out


static func existing_wall_ends(ed: Editor) -> Array[Vector2]:
	var out: Array[Vector2] = []
	if ed == null or ed.doc == null:
		return out
	for i in ed.doc.n:
		if not ed.is_shown(i) or not ed.on_active_floor(i):
			continue
		var st := ed.doc.state(i)
		var m: String = st.model
		if not (m.begins_with("kit_wall_") or m.begins_with("kit_post_") or m.begins_with("bld_wall") or m.begins_with("kit_bld_wall")):
			continue
		var p: Array = st.position
		var center := Vector2(float(p[0]), float(p[1]))
		if m.begins_with("kit_post_"):
			out.append(center)
			continue
		var half := 2.0
		if m.begins_with("kit_wall_"):
			var parts := m.split("_")
			if parts.size() >= 3:
				half = 0.25 if parts[2] == "05" else float(parts[2].trim_suffix("m")) * 0.5
		elif m.begins_with("kit_bld_wall_diag_"):
			half = 2.0 * sqrt(2.0)
		var yaw := RoomDoc.yaw_of_q(RoomDoc.to_world_q(st.rotation))
		var axis := Vector2(cos(yaw), sin(yaw))
		out.append(center - axis * half)
		out.append(center + axis * half)
	return out


static func commit(ed: Editor, pts: Array[Vector2], h_key: String, fin: String, floor_z := 0.0) -> Dictionary:
	var pieces := solve_chain(pts, h_key, fin, floor_z)
	if pieces.is_empty():
		return {"ok": false, "err": "Click at least two points to draw a wall.", "slots": []}
	var kres := BuildKit.ensure_generated()
	if not kres.ok:
		return {"ok": false, "err": "Could not generate Build kit (%s)" % str(kres.err), "slots": []}
	var free := ed.doc.spares().size()
	if free < pieces.size():
		ed.require_slots(pieces.size())
		return {"ok": false, "err": "Needs %d free slots, only %d available." % [pieces.size(), free], "slots": [], "needed": pieces.size(), "free": free}

	var gid := "wall_%d_%d" % [Time.get_ticks_msec(), randi() % 1000]
	ed.begin("Draw wall (%d pcs)" % pieces.size())
	var used := {}
	var placed: Array[int] = []
	var models_used := {}
	for pc in pieces:
		var slot := ed.place_model(str(pc.model), [float(pc.x), float(pc.y), float(pc.z)], float(pc.yaw), used, Vector2.ONE)
		if slot < 0:
			break
		used[slot] = true
		ed.doc.set_edit(slot, {"group": gid})
		placed.append(slot)
		models_used[str(pc.model)] = true

	if placed.size() < pieces.size():
		for slot in placed:
			ed.doc.set_edit(slot, {"hidden": true})
			ed.refresh(slot)
		ed.drop_undo()
		ed.toast.emit("Ran out of free slots while placing wall.", "warn", 4500, false)
		return {"ok": false, "err": "Ran out of free slots.", "slots": []}

	ed.after_edit(placed)
	ed.select(placed)
	ed.record_placed_models(models_used.keys())
	ed.toast.emit("Placed wall (%d pieces)." % placed.size(), "ok", 2600, false)
	return {"ok": true, "slots": placed, "group": gid, "pieces": pieces}
