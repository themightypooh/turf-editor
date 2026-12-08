## Headless test: verify pitched roofs (gable, hip, shed) on non-rectangular shapes:
## L-shaped, T-shaped, large >16m (24x20m), diagonal corners, and L-shaped polygon.
extends SceneTree

const Shape := preload("res://app/shape.gd")


func _make_grid_doc(cells: Array[Vector2i], diags: Array = []) -> RoomDoc:
	var doc := RoomDoc.new()
	doc.kind = "building"
	doc.source = {
		"kind": "building",
		"size": [12.0, 12.0, 4.0],
		"anchor": {"origin": [0.0, 0.0, 0.0], "yaw_deg": 0.0},
		"exterior": {"roof": {"kind": "gable", "mat": "slt", "infill": "wood"}},
	}
	if not diags.is_empty():
		doc.source["diagonals"] = diags
	var diag_map := {}
	for d in diags:
		diag_map[Vector2i(int(d[0]), int(d[1]))] = true
	for c in cells:
		var m := Shape.cell_centre(c)
		var is_d := diag_map.has(c)
		doc.slots.append({"model": "kit_bld_floor_tri" if is_d else "kit_bld_floor_4m", "position": [m.x, m.y, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0]})
		doc.slots.append({"model": "kit_bld_roof_tri_4m" if is_d else "kit_bld_roof_4m", "position": [m.x, m.y, 4.0], "rotation": [0.0, 0.0, 0.0, 1.0]})
	doc.n = doc.slots.size()
	return doc


func _verify_doc(label: String, doc: RoomDoc, min_rects: int, check_tri_kept := false) -> int:
	var bad := 0
	var rc := Exterior.roof_rects_from_doc(doc)
	if not bool(rc.get("ok", false)) or (rc.get("rects", []) as Array).size() < min_rects:
		print("FAIL %s roof_rects_from_doc: %s" % [label, rc])
		return 1
	for kind in ["gable", "hip", "shed"]:
		doc.source["exterior"]["roof"]["kind"] = kind
		var res := Exterior.pieces(doc)
		var warns: Array = res.get("warnings", [])
		var objs: Array = res.get("pieces", [])
		var roof_objs := 0
		for o in objs:
			if str(o.get("key", "")).contains("roof:"):
				roof_objs += 1
		if not warns.is_empty() or roof_objs == 0:
			print("FAIL %s (%s): warns=%s roof_objs=%d" % [label, kind, warns, roof_objs])
			bad += 1
		if check_tri_kept:
			var hs: Array = res.get("hide_shells", [])
			for idx in hs:
				if str(doc.slots[int(idx)].model) == "kit_bld_roof_tri_4m":
					print("FAIL %s (%s): diagonal roof tri was hidden!" % [label, kind])
					bad += 1
	print("ok %s: %d roof wing(s)" % [label, (rc.rects as Array).size()])
	return bad


func _init() -> void:
	var bad := 0

	# 1. L-shaped building (3x1 + 1x2)
	var l_cells: Array[Vector2i] = [
		Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0),
		Vector2i(0, 1), Vector2i(0, 2),
	]
	bad += _verify_doc("L-shape", _make_grid_doc(l_cells), 2)

	# 2. T-shaped building
	var t_cells: Array[Vector2i] = [
		Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0),
		Vector2i(1, 1), Vector2i(1, 2),
	]
	bad += _verify_doc("T-shape", _make_grid_doc(t_cells), 2)

	# 3. Large 24m x 20m building (6 x 5 cells -> >16m on both axes)
	var big_cells: Array[Vector2i] = []
	for y in 5:
		for x in 6:
			big_cells.append(Vector2i(x, y))
	bad += _verify_doc("Large-24x20m", _make_grid_doc(big_cells), 2)

	# 4. Building with diagonal corner (diagonal roof tri must remain unhidden)
	var diag_cells: Array[Vector2i] = [
		Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0),
		Vector2i(0, 1), Vector2i(1, 1),
	]
	bad += _verify_doc("Diagonal-corner", _make_grid_doc(diag_cells, [[2, 0, "se"]]), 1, true)

	# 5. Non-rectangular L-shaped polygon building
	var pdoc := RoomDoc.new()
	pdoc.kind = "building"
	pdoc.source = {
		"kind": "building",
		"shape_mode": "polygon",
		"polygon": [[0.0, 0.0], [12.0, 0.0], [12.0, 4.0], [4.0, 4.0], [4.0, 10.0], [0.0, 10.0]],
		"size": [12.0, 10.0, 4.0],
		"anchor": {"origin": [0.0, 0.0, 0.0], "yaw_deg": 0.0},
		"exterior": {"roof": {"kind": "gable", "mat": "ter", "infill": "stucco"}},
	}
	bad += _verify_doc("L-polygon", pdoc, 2)

	print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d)" % bad)
	quit(0 if bad == 0 else 1)
