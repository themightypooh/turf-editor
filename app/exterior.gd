## Building exterior generator & live reconciler: wall skins, windows, trims, corners,
## quoins, pilasters, raised parapets, balconies/porches, fire escapes, roof extras, pitched roofs,
## and night lights for spawns.json.
class_name Exterior
extends RefCounted

const BuildKitRoof := preload("res://app/kit_roof.gd")
## Test hook: true renders pitched roofs the old way (for before/after screenshots only).
static var legacy_roofs := false
const WALL_T := 0.2
const SLAB := 0.3
const PARAPET := 0.6
const PITCH_DEG := 30.0

const _WALL_LENGTHS := {
	"wall": 4.0,
	"w2": 2.0,
	"w1": 1.0,
	"w05": 0.5,
	"w025": 0.25,
}
const _SKIN_CHUNKS := [
	["4", 4.0],
	["2", 2.0],
	["1", 1.0],
	["05", 0.5],
	["025", 0.25],
]
const _TRIM_KINDS := ["cor", "bnd", "pln", "cap", "ldg", "spt", "lin"]

const _WIN_WTAG := {
	"sgl": 1, "tal": 1, "prt": 1,
	"par": 2, "bnd": 2, "shp": 2, "bay": 2,
	"gar": 4,
}
const _PANE_TYPES := ["sgl", "tal", "prt", "par", "bnd", "shp", "dor"]
const _FAKE_TYPES := ["sgl", "tal", "prt", "par", "bnd", "shp"]
const _SHUTTER_COLS := ["grn", "blu", "wht", "blk"]
const _FRAMES := ["wht", "blk", "wod"]
const _ROOF_MATS := ["ter", "shg", "mtl", "slt", "cop", "thc"]
const _GABLE_FINS := ["sidw", "plsw", "stuc", "brkr", "shl"]


static func _h_short(height_key: String) -> String:
	return "3" if height_key == "3m" or height_key == "3" else "4"


static func _len_short(len_code: String) -> String:
	if len_code == "diag" or len_code == "dg":
		return "dg"
	return len_code.trim_suffix("m")


static func _rail_len_code(len_code: String) -> String:
	var ls := _len_short(len_code)
	if ls == "dg":
		return "4"
	if ls == "025":
		return "05"
	return ls


static func _frame_col(fc: String) -> String:
	if fc == "wd":
		return "wod"
	return fc if fc in _FRAMES else "wod"


static func _win_type(bkind: String, bw: float) -> String:
	if bkind in ["sf", "storefront"]:
		return "shp"
	if bkind in ["bay", "bow"]:
		return "bay"
	if bkind in _WIN_WTAG:
		return bkind
	return "sgl" if bw < 1.5 else "par"


static func _balc_fin(slab_m: String) -> String:
	match slab_m:
		"conc", "concrete":
			return "cnc"
		"tile":
			return "tle"
		"wood":
			return "wod"
	return slab_m if slab_m in ["cnc", "tle", "wod"] else "cnc"


static func _rail_style(rail_m: String) -> String:
	match rail_m:
		"iron":
			return "irn"
		"glass":
			return "gls"
		"conc", "concrete":
			return "cnc"
		"wood":
			return "wod"
		"baluster":
			return "bal"
		"cable":
			return "cbl"
	return rail_m if rail_m in ["irn", "gls", "cnc", "wod", "bal", "cbl"] else "irn"


static func _roof_mat(mat: String) -> String:
	match mat:
		"slate":
			return "slt"
		"shingle":
			return "shg"
		"terracotta":
			return "ter"
		"metal":
			return "mtl"
		"copper":
			return "cop"
		"shake", "thatch":
			return "thc"
	return mat if mat in _ROOF_MATS else "shg"


## "match" (the default): the gable finish closest to the top floor's walls, so the triangle
## under the roof reads as the same wall. Default walls get their own texture ("shl").
static func match_gable_fin(style: String) -> String:
	if style == "" or style == "plst":
		return "shl"
	if style in ["sidw", "plsw", "stuc", "brkr"]:
		return style
	if style.begins_with("brk") or style == "brtl":
		return "brkr"
	if style in ["plsc", "ochr", "terc", "stnw", "stnb", "stns", "stnc", "trvt"]:
		return "stuc"
	if style in ["wood", "wdhr", "wddk"]:
		return "sidw"
	return "plsw"


static func _gable_fin(fin: String) -> String:
	match fin:
		"wood":
			return "sidw"
		"plaster":
			return "plsw"
		"stucco":
			return "stuc"
		"brick":
			return "brkr"
	return fin if fin in _GABLE_FINS else "sidw"


static func _deck_fin(fin: String) -> String:
	match fin:
		"wood":
			return "wod"
		"tile":
			return "tle"
		"rubber":
			return "rbr"
	return fin if fin in ["wod", "tle", "rbr"] else "wod"


static func segkey_of(floor_idx: int, mx: float, my: float, dir_deg: float) -> String:
	var qdir := int(round(fposmod(dir_deg, 360.0) / 45.0)) * 45 % 360
	return "f%d:%.2f,%.2f:%d" % [floor_idx, snappedf(mx, 0.05), snappedf(my, 0.05), qdir]


static func _parse_wall_model(model: String) -> Dictionary:
	if not (model.begins_with("kit_bld_") or model == "bld_wall_4m" or model == "bld_wall_door_4m"):
		return {}
	if model == "bld_wall_4m":
		return {"length": 4.0, "len_code": "4m", "height_key": "4m", "is_door": false, "is_diag": false}
	if model == "bld_wall_door_4m":
		return {"length": 4.0, "len_code": "4m", "height_key": "4m", "is_door": true, "is_diag": false}
	var h_key := "3m" if model.ends_with("_3m") else ("4m" if model.ends_with("_4m") else "")
	if h_key == "":
		return {}
	if model.begins_with("kit_bld_wall_diag_"):
		return {"length": 4.0 * sqrt(2.0), "len_code": "diag", "height_key": h_key, "is_door": false, "is_diag": true}
	if model.begins_with("kit_bld_wall_door2_"):
		return {"length": 2.0, "len_code": "2m", "height_key": h_key, "is_door": true, "is_diag": false}
	if model.begins_with("kit_bld_wall_door_"):
		return {"length": 4.0, "len_code": "4m", "height_key": h_key, "is_door": true, "is_diag": false}
	var rest := model.trim_prefix("kit_bld_").trim_suffix("_" + h_key)
	if _WALL_LENGTHS.has(rest):
		var l: float = _WALL_LENGTHS[rest]
		var lc := "4m" if rest == "wall" else rest.trim_prefix("w") + "m"
		return {"length": l, "len_code": lc, "height_key": h_key, "is_door": false, "is_diag": false}
	return {}


static func _yaw_deg_of(q: Array) -> float:
	return -rad_to_deg(2.0 * atan2(float(q[2]), float(q[3])))


static func _frame(doc: RoomDoc) -> Dictionary:
	if str(doc.source.get("kind", "")) == "building":
		var a: Dictionary = doc.source.get("anchor", {})
		return {"origin": a.get("origin", [0.0, 0.0, 0.0]), "yaw_deg": float(a.get("yaw_deg", 0.0))}
	var w: Dictionary = doc.source.get("world", {"origin": [-3600.0, -7200.0, 900.0], "yaw_deg": 0.0})
	return {"origin": w.get("origin", [-3600.0, -7200.0, 900.0]), "yaw_deg": float(w.get("yaw_deg", 0.0))}


static func _to_world(fr: Dictionary, p: Array) -> Array:
	var c := cos(deg_to_rad(float(fr.yaw_deg)))
	var s := sin(deg_to_rad(float(fr.yaw_deg)))
	var o: Array = fr.origin
	return [snappedf(float(o[0]) + float(p[0]) * c - float(p[1]) * s, 1e-4), snappedf(float(o[1]) + float(p[0]) * s + float(p[1]) * c, 1e-4), snappedf(float(o[2]) + float(p[2]), 1e-4)]


static func _floor_height(doc: RoomDoc) -> float:
	var sz: Array = doc.source.get("size", [])
	if sz.size() >= 3 and float(sz[2]) > 0.5:
		return float(sz[2])
	return 4.0


static func _floor_index(doc: RoomDoc, z: float) -> int:
	var uz := doc.upper_floor_z()
	if uz > 0.0 and z >= uz - 0.1:
		return maxi(1, int(round(z / uz)))
	return 0


## Reads base shell wall slots from doc.slots (ignoring partition slots, NOT filtered by Exterior hidden flags).
static func segments(doc: RoomDoc) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var door_wall_slot := int(doc.source.get("doorway", {}).get("wall_slot", -1))
	for i in doc.slots.size():
		var s: Dictionary = doc.slots[i]
		if bool(s.get("partition", false)):
			continue
		var model := str(s.get("model", ""))
		var info := _parse_wall_model(model)
		if info.is_empty():
			continue
		var p: Array = s.get("position", [0.0, 0.0, 0.0])
		var rot: Array = s.get("rotation", [0.0, 0.0, 0.0, 1.0])
		var pos := Vector3(float(p[0]), float(p[1]), float(p[2]))
		var yaw := _yaw_deg_of(rot)
		var dir_deg := fposmod(yaw, 360.0)
		var yr := deg_to_rad(yaw)
		var normal := Vector2(sin(yr), -cos(yr)).normalized()
		var tangent := Vector2(cos(yr), sin(yr)).normalized()
		var length: float = info.length
		var p2 := Vector2(pos.x, pos.y)
		var ends: Array[Vector2] = [p2 - tangent * (length * 0.5), p2 + tangent * (length * 0.5)]
		var fl := _floor_index(doc, pos.z)
		var sk := segkey_of(fl, pos.x, pos.y, dir_deg)
		var is_door: bool = info.is_door
		var is_front := is_door and (i == door_wall_slot or (door_wall_slot < 0 and fl == 0))
		out.append({
			"slot": i,
			"segkey": sk,
			"floor": fl,
			"z": pos.z,
			"pos": pos,
			"yaw": yaw,
			"dir_deg": dir_deg,
			"normal": normal,
			"tangent": tangent,
			"length": length,
			"len_code": str(info.len_code),
			"height_key": str(info.height_key),
			"is_door": is_door,
			"is_front_door": is_front,
			"is_diag": bool(info.is_diag),
			"ends": ends,
		})
	return out


## Identifies 90-deg and 45-deg outer corners from adjacent segment endpoints (per floor).
static func outer_corners(_doc: RoomDoc, segs: Array[Dictionary]) -> Array[Dictionary]:
	var by_floor := {}
	for seg in segs:
		var fl: int = seg.floor
		if not by_floor.has(fl):
			by_floor[fl] = []
		by_floor[fl].append(seg)
	var out: Array[Dictionary] = []
	for fl in by_floor:
		var list: Array = by_floor[fl]
		for a in list:
			var a_end: Vector2 = a.ends[1]
			var a_nrm: Vector2 = a.normal
			var a_tan: Vector2 = a.tangent
			for b in list:
				if a.slot == b.slot:
					continue
				var b_start: Vector2 = b.ends[0]
				if a_end.distance_to(b_start) > 0.35:
					continue
				var b_nrm: Vector2 = b.normal
				var turn_deg := rad_to_deg(a_nrm.angle_to(b_nrm))
				if turn_deg <= 20.0 or turn_deg >= 110.0:
					continue
				var angle := 90 if turn_deg > 67.5 else 45
				var b_tan: Vector2 = b.tangent
				var det := a_tan.x * (-b_tan.y) - a_tan.y * (-b_tan.x)
				var corner_xy := (a_end + b_start) * 0.5
				if absf(det) > 1e-4:
					var diff := b_start - a_end
					var t := (diff.x * (-b_tan.y) - diff.y * (-b_tan.x)) / det
					corner_xy = a_end + a_tan * t
				out.append({
					"floor": fl,
					"z": float(a.z),
					"height_key": str(a.height_key),
					"angle": angle,
					"pos": Vector3(snappedf(corner_xy.x, 1e-4), snappedf(corner_xy.y, 1e-4), float(a.z)),
					"yaw": float(a.yaw),
					"seg_a": a,
					"seg_b": b,
				})
	return out


## Checks whether the building footprint is a solid rectangle (grid or polygon mode).
static func rect_from_doc(doc: RoomDoc) -> Dictionary:
	if str(doc.source.get("shape_mode", "")) == "polygon":
		var poly_raw: Array = doc.source.get("polygon", [])
		if poly_raw.size() != 4:
			return {"ok": false, "rect": Rect2(), "err": "Pitched roofs require a 4-corner rectangular footprint."}
		var pts: Array[Vector2] = []
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for v in poly_raw:
			if not (v is Array) or v.size() < 2:
				return {"ok": false, "rect": Rect2(), "err": "Invalid polygon vertex."}
			var pt := Vector2(float(v[0]), float(v[1]))
			pts.append(pt)
			lo.x = minf(lo.x, pt.x)
			lo.y = minf(lo.y, pt.y)
			hi.x = maxf(hi.x, pt.x)
			hi.y = maxf(hi.y, pt.y)
		var r := Rect2(lo, hi - lo)
		var corners := [lo, Vector2(hi.x, lo.y), hi, Vector2(lo.x, hi.y)]
		for pt in pts:
			var matched := false
			for c in corners:
				if pt.distance_to(c) < 0.05:
					matched = true
					break
			if not matched:
				return {"ok": false, "rect": Rect2(), "err": "Pitched roofs require an axis-aligned rectangular footprint."}
		return {"ok": true, "rect": r, "err": ""}

	var shape_scr: GDScript = load("res://app/shape.gd")
	var cells: Dictionary = shape_scr.cells_from_doc(doc)
	if cells.is_empty():
		return {"ok": false, "rect": Rect2(), "err": "No floor cells found."}
	var diags: Dictionary = shape_scr.diagonals_from_doc(doc)
	if not diags.is_empty():
		return {"ok": false, "rect": Rect2(), "err": "Pitched roofs require a rectangular footprint without diagonal corners."}
	var min_x := 1 << 30
	var max_x := -(1 << 30)
	var min_y := 1 << 30
	var max_y := -(1 << 30)
	for c in cells:
		var cv: Vector2i = c
		min_x = mini(min_x, cv.x)
		max_x = maxi(max_x, cv.x)
		min_y = mini(min_y, cv.y)
		max_y = maxi(max_y, cv.y)
	var expected := (max_x - min_x + 1) * (max_y - min_y + 1)
	if cells.size() != expected:
		return {"ok": false, "rect": Rect2(), "err": "Pitched roofs require a solid rectangular footprint."}
	return {"ok": true, "rect": shape_scr.bounds(cells), "err": ""}


static func _decompose_grid_cell_rects(cells: Dictionary, max_span_cells: int) -> Array[Array]:
	var rem := cells.duplicate()
	var out: Array[Array] = []
	while not rem.is_empty():
		var min_x := 1 << 30
		var max_x := -(1 << 30)
		var min_y := 1 << 30
		var max_y := -(1 << 30)
		for c in rem:
			var cv: Vector2i = c
			min_x = mini(min_x, cv.x)
			max_x = maxi(max_x, cv.x)
			min_y = mini(min_y, cv.y)
			max_y = maxi(max_y, cv.y)
		var best_area := 0
		var best := [min_x, min_y, min_x, min_y]
		for y0 in range(min_y, max_y + 1):
			for x0 in range(min_x, max_x + 1):
				if not rem.has(Vector2i(x0, y0)):
					continue
				var lim_x := max_x
				for y1 in range(y0, max_y + 1):
					var row_end := x0 - 1
					for x in range(x0, lim_x + 1):
						if rem.has(Vector2i(x, y1)):
							row_end = x
						else:
							break
					if row_end < x0:
						break
					lim_x = row_end
					var w_cells := lim_x - x0 + 1
					var h_cells := y1 - y0 + 1
					if mini(w_cells, h_cells) > max_span_cells:
						continue
					var area := w_cells * h_cells
					if area > best_area:
						best_area = area
						best = [x0, y0, lim_x, y1]
		if best_area == 0:
			break
		for y in range(int(best[1]), int(best[3]) + 1):
			for x in range(int(best[0]), int(best[2]) + 1):
				rem.erase(Vector2i(x, y))
		out.append(best)
	return out


## Decomposes any building footprint (rectangular, L/T/U, stepped, large >16m, diagonal, or polygon)
## into axis-aligned rectangular roof wings whose shorter span is <= 16m.
static func roof_rects_from_doc(doc: RoomDoc) -> Dictionary:
	var rects: Array[Rect2] = []
	if str(doc.source.get("shape_mode", "")) == "polygon":
		var poly_raw: Array = doc.source.get("polygon", [])
		if poly_raw.size() < 3:
			return {"ok": false, "rects": rects, "err": "No building polygon found."}
		var poly := PackedVector2Array()
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for v in poly_raw:
			if not (v is Array) or v.size() < 2:
				return {"ok": false, "rects": rects, "err": "Invalid polygon vertex."}
			var pt := Vector2(float(v[0]), float(v[1]))
			poly.append(pt)
			lo = lo.min(pt)
			hi = hi.max(pt)
		var ox := floorf(lo.x / 2.0) * 2.0
		var oy := floorf(lo.y / 2.0) * 2.0
		var nx := maxi(1, int(ceilf((hi.x - ox) / 2.0)))
		var ny := maxi(1, int(ceilf((hi.y - oy) / 2.0)))
		var cells := {}
		for iy in ny:
			for ix in nx:
				var center := Vector2(ox + (float(ix) + 0.5) * 2.0, oy + (float(iy) + 0.5) * 2.0)
				if Geometry2D.is_point_in_polygon(center, poly):
					cells[Vector2i(ix, iy)] = true
		for box in _decompose_grid_cell_rects(cells, 8):
			var x0 := int(box[0])
			var y0 := int(box[1])
			var x1 := int(box[2])
			var y1 := int(box[3])
			rects.append(Rect2(Vector2(ox + float(x0) * 2.0, oy + float(y0) * 2.0), Vector2(float(x1 - x0 + 1) * 2.0, float(y1 - y0 + 1) * 2.0)))
		if rects.is_empty():
			var rw := clampf(roundf((hi.x - lo.x) / 2.0) * 2.0, 2.0, 16.0)
			var rd := clampf(roundf((hi.y - lo.y) / 2.0) * 2.0, 2.0, 16.0)
			rects.append(Rect2(Vector2(ox, oy), Vector2(rw, rd)))
		return {"ok": true, "rects": rects, "err": ""}

	var shape_scr: GDScript = load("res://app/shape.gd")
	var all_cells: Dictionary = shape_scr.cells_from_doc(doc)
	if all_cells.is_empty():
		return {"ok": false, "rects": rects, "err": "No floor cells found."}
	var diags: Dictionary = shape_scr.diagonals_from_doc(doc)
	var cells := {}
	for c in all_cells:
		if not diags.has(c):
			cells[c] = true
	if cells.is_empty():
		cells = all_cells.duplicate()
	for box in _decompose_grid_cell_rects(cells, 4):
		var sub := {}
		for y in range(int(box[1]), int(box[3]) + 1):
			for x in range(int(box[0]), int(box[2]) + 1):
				sub[Vector2i(x, y)] = true
		rects.append(shape_scr.bounds(sub))
	return {"ok": true, "rects": rects, "err": ""}


static func _decompose_span(span: int) -> Array[int]:
	var out: Array[int] = []
	var rem := span
	while rem >= 4:
		out.append(4)
		rem -= 4
	while rem >= 2:
		out.append(2)
		rem -= 2
	if rem == 1:
		out.append(1)
	return out


## Lays out gable / hip / shed 30-deg roof panels, ridge caps, eave+fascia, and infill panels
## row-by-row with exact zero-gap coverage. Validates even 2..16m span (run can be any length >= 2m).
static func pitched_pieces(rect_bounds: Rect2, kind: String, mat: String, infill: String, roof_z: float, key_prefix := "") -> Dictionary:
	var k := kind.to_lower()
	if k == "" or k == "flat":
		return {"ok": true, "err": "", "pieces": [], "covered_area": 0.0, "expected_area": 0.0}
	if not (k in ["gable", "hip", "shed"]):
		return {"ok": false, "err": "Unknown pitched roof kind: %s" % kind, "pieces": [], "covered_area": 0.0, "expected_area": 0.0}
	var w := snappedf(rect_bounds.size.x, 0.01)
	var d := snappedf(rect_bounds.size.y, 0.01)
	var wi := int(round(w))
	var di := int(round(d))
	var expected_area := w * d
	var along_x := wi >= di
	var run_i := wi if along_x else di
	var span_i := di if along_x else wi
	if absf(w - float(wi)) > 0.05 or absf(d - float(di)) > 0.05 or span_i < 2 or span_i > 16 or (span_i % 2) != 0 or run_i < 2:
		return {"ok": false, "err": "Pitched roof wing requires an even span (2-16 m).", "pieces": [], "covered_area": 0.0, "expected_area": expected_area}

	var tan_p := tan(deg_to_rad(PITCH_DEG))
	var eave_z := roof_z + PARAPET
	var m_mat := _roof_mat(mat)
	var m_inf := _gable_fin(infill)
	var pieces_out: Array[Dictionary] = []
	var covered := 0.0

	# Ridge runs along the longer axis (X when wi >= di, else Y).
	var hs := span_i / 2
	var origin := rect_bounds.position
	var to_xy := func(u_run: float, v_span: float) -> Vector2:
		if along_x:
			return Vector2(origin.x + u_run, origin.y + v_span)
		return Vector2(origin.x + v_span, origin.y + u_run)
	var yaw_base := 0.0 if along_x else 90.0

	if k == "gable":
		var u_chunks := _decompose_span(run_i)
		for side_idx in 2:
			var yaw := fposmod(yaw_base + (0.0 if side_idx == 0 else 180.0), 360.0)
			for row in hs:
				var u_off := 0.0
				var v_pos := float(row) if side_idx == 0 else (float(span_i) - float(row))
				var pz := eave_z + float(row) * tan_p
				for du in u_chunks:
					var u_center := u_off + float(du) * 0.5
					var xy: Vector2 = to_xy.call(u_center, v_pos)
					pieces_out.append({
						"key": "roof:gable:s%d:r%d:%.2f" % [side_idx, row, u_off],
						"model": "kit_bld_rs_%d_%s" % [du, m_mat],
						"pos": Vector3(snappedf(xy.x, 1e-4), snappedf(xy.y, 1e-4), snappedf(pz, 1e-4)),
						"yaw": yaw,
					})
					covered += float(du)
					u_off += float(du)
		# Ridge caps & eaves along run
		var ridge_z := eave_z + float(hs) * tan_p
		var u_off := 0.0
		for du in u_chunks:
			var u_center := u_off + float(du) * 0.5
			var rxy: Vector2 = to_xy.call(u_center, float(span_i) * 0.5)
			pieces_out.append({
				"key": "roof:rr:%.2f" % u_off,
				"model": "kit_bld_rr_%d_%s" % [du, m_mat],
				"pos": Vector3(snappedf(rxy.x, 1e-4), snappedf(rxy.y, 1e-4), snappedf(ridge_z, 1e-4)),
				"yaw": yaw_base,
			})
			for side_idx in 2:
				var ey := 0.0 if side_idx == 0 else float(span_i)
				var exy: Vector2 = to_xy.call(u_center, ey)
				pieces_out.append({
					"key": "roof:re:s%d:%.2f" % [side_idx, u_off],
					"model": "kit_bld_re_%d_%s" % [du, m_mat],
					"pos": Vector3(snappedf(exy.x, 1e-4), snappedf(exy.y, 1e-4), snappedf(eave_z, 1e-4)),
					"yaw": fposmod(yaw_base + (0.0 if side_idx == 0 else 180.0), 360.0),
				})
			u_off += float(du)
		# Gable infill at both ends
		for end_idx in 2:
			var eu := 0.0 if end_idx == 0 else float(run_i)
			var gxy: Vector2 = to_xy.call(eu, float(span_i) * 0.5)
			pieces_out.append({
				"key": "roof:rg:e%d" % end_idx,
				"model": "kit_bld_rg_%d_%s" % [span_i, m_inf],
				"pos": Vector3(snappedf(gxy.x, 1e-4), snappedf(gxy.y, 1e-4), snappedf(eave_z, 1e-4)),
				"yaw": fposmod(yaw_base + (-90.0 if end_idx == 0 else 90.0), 360.0),
			})

	elif k == "hip":
		# Row-by-row 1m depth strips on all 4 slopes for exact zero-gap area coverage.
		for row in hs:
			var pz := eave_z + float(row) * tan_p
			var main_rect := run_i - 2 * (row + 1)
			var end_rect := span_i - 2 * (row + 1)
			# Two main slopes
			for side_idx in 2:
				var yaw := fposmod(yaw_base + (0.0 if side_idx == 0 else 180.0), 360.0)
				var v_pos := float(row) if side_idx == 0 else (float(span_i) - float(row))
				if main_rect > 0:
					var u_off := float(row + 1)
					for du in _decompose_span(main_rect):
						var u_center := u_off + float(du) * 0.5
						var xy: Vector2 = to_xy.call(u_center, v_pos)
						pieces_out.append({
							"key": "roof:hip:m%d:r%d:%.2f" % [side_idx, row, u_off],
							"model": "kit_bld_rs_%d_%s" % [du, m_mat],
							"pos": Vector3(snappedf(xy.x, 1e-4), snappedf(xy.y, 1e-4), snappedf(pz, 1e-4)),
							"yaw": yaw,
						})
						covered += float(du)
						u_off += float(du)
				# Two hip corner miters per main slope
				for end_idx in 2:
					var mu := (float(row) + 0.5) if end_idx == 0 else (float(run_i) - float(row) - 0.5)
					var mxy: Vector2 = to_xy.call(mu, v_pos)
					pieces_out.append({
						"key": "roof:hip:mc%d:%d:r%d" % [side_idx, end_idx, row],
						"model": "kit_bld_rc_%s" % m_mat,
						"pos": Vector3(snappedf(mxy.x, 1e-4), snappedf(mxy.y, 1e-4), snappedf(pz, 1e-4)),
						"yaw": yaw,
					})
					covered += 0.5
			# Two hip-end slopes
			for end_idx in 2:
				var yaw := fposmod(yaw_base + (-90.0 if end_idx == 0 else 90.0), 360.0)
				var u_pos := float(row) if end_idx == 0 else (float(run_i) - float(row))
				if end_rect > 0:
					var v_off := float(row + 1)
					for dv in _decompose_span(end_rect):
						var v_center := v_off + float(dv) * 0.5
						var xy: Vector2 = to_xy.call(u_pos, v_center)
						pieces_out.append({
							"key": "roof:hip:e%d:r%d:%.2f" % [end_idx, row, v_off],
							"model": "kit_bld_rs_%d_%s" % [dv, m_mat],
							"pos": Vector3(snappedf(xy.x, 1e-4), snappedf(xy.y, 1e-4), snappedf(pz, 1e-4)),
							"yaw": yaw,
						})
						covered += float(dv)
						v_off += float(dv)
				for side_idx in 2:
					var mv := (float(row) + 0.5) if side_idx == 0 else (float(span_i) - float(row) - 0.5)
					var mxy: Vector2 = to_xy.call(u_pos, mv)
					pieces_out.append({
						"key": "roof:hip:ec%d:%d:r%d" % [end_idx, side_idx, row],
						"model": "kit_bld_rc_%s" % m_mat,
						"pos": Vector3(snappedf(mxy.x, 1e-4), snappedf(mxy.y, 1e-4), snappedf(pz, 1e-4)),
						"yaw": yaw,
					})
					covered += 0.5
		# Ridge cap along center if run > span
		var ridge_len := run_i - span_i
		if ridge_len > 0:
			var ridge_z := eave_z + float(hs) * tan_p
			var u_off := float(hs)
			for du in _decompose_span(ridge_len):
				var rxy: Vector2 = to_xy.call(u_off + float(du) * 0.5, float(span_i) * 0.5)
				pieces_out.append({
					"key": "roof:rr:%.2f" % u_off,
					"model": "kit_bld_rr_%d_%s" % [du, m_mat],
					"pos": Vector3(snappedf(rxy.x, 1e-4), snappedf(rxy.y, 1e-4), snappedf(ridge_z, 1e-4)),
					"yaw": yaw_base,
				})
				u_off += float(du)
		# Eaves along all 4 sides
		for side_idx in 2:
			var ey := 0.0 if side_idx == 0 else float(span_i)
			var u_off := 0.0
			for du in _decompose_span(run_i):
				var exy: Vector2 = to_xy.call(u_off + float(du) * 0.5, ey)
				pieces_out.append({
					"key": "roof:re:m%d:%.2f" % [side_idx, u_off],
					"model": "kit_bld_re_%d_%s" % [du, m_mat],
					"pos": Vector3(snappedf(exy.x, 1e-4), snappedf(exy.y, 1e-4), snappedf(eave_z, 1e-4)),
					"yaw": fposmod(yaw_base + (0.0 if side_idx == 0 else 180.0), 360.0),
				})
				u_off += float(du)
		for end_idx in 2:
			var eu := 0.0 if end_idx == 0 else float(run_i)
			var v_off := 0.0
			for dv in _decompose_span(span_i):
				var exy: Vector2 = to_xy.call(eu, v_off + float(dv) * 0.5)
				pieces_out.append({
					"key": "roof:re:e%d:%.2f" % [end_idx, v_off],
					"model": "kit_bld_re_%d_%s" % [dv, m_mat],
					"pos": Vector3(snappedf(exy.x, 1e-4), snappedf(exy.y, 1e-4), snappedf(eave_z, 1e-4)),
					"yaw": fposmod(yaw_base + (-90.0 if end_idx == 0 else 90.0), 360.0),
				})
				v_off += float(dv)

	else: # shed
		var u_chunks := _decompose_span(run_i)
		for row in span_i:
			var u_off := 0.0
			var pz := eave_z + float(row) * tan_p
			for du in u_chunks:
				var xy: Vector2 = to_xy.call(u_off + float(du) * 0.5, float(row))
				pieces_out.append({
					"key": "roof:shed:r%d:%.2f" % [row, u_off],
					"model": "kit_bld_rs_%d_%s" % [du, m_mat],
					"pos": Vector3(snappedf(xy.x, 1e-4), snappedf(xy.y, 1e-4), snappedf(pz, 1e-4)),
					"yaw": yaw_base,
				})
				covered += float(du)
				u_off += float(du)
		# Low and high eave fascia
		var u_off := 0.0
		var high_z := eave_z + float(span_i) * tan_p
		for du in u_chunks:
			var uc := u_off + float(du) * 0.5
			var lxy: Vector2 = to_xy.call(uc, 0.0)
			var hxy: Vector2 = to_xy.call(uc, float(span_i))
			pieces_out.append({
				"key": "roof:re:low:%.2f" % u_off,
				"model": "kit_bld_re_%d_%s" % [du, m_mat],
				"pos": Vector3(snappedf(lxy.x, 1e-4), snappedf(lxy.y, 1e-4), snappedf(eave_z, 1e-4)),
				"yaw": yaw_base,
			})
			pieces_out.append({
				"key": "roof:re:hi:%.2f" % u_off,
				"model": "kit_bld_re_%d_%s" % [du, m_mat],
				"pos": Vector3(snappedf(hxy.x, 1e-4), snappedf(hxy.y, 1e-4), snappedf(high_z, 1e-4)),
				"yaw": fposmod(yaw_base + 180.0, 360.0),
			})
			u_off += float(du)
		# Shed infill panels at both ends
		for end_idx in 2:
			var eu := 0.0 if end_idx == 0 else float(run_i)
			var gxy: Vector2 = to_xy.call(eu, float(span_i) * 0.5)
			pieces_out.append({
				"key": "roof:rw:e%d" % end_idx,
				"model": "kit_bld_rw_%d_%s" % [span_i, m_inf],
				"pos": Vector3(snappedf(gxy.x, 1e-4), snappedf(gxy.y, 1e-4), snappedf(eave_z, 1e-4)),
				"yaw": fposmod(yaw_base + (-90.0 if end_idx == 0 else 90.0), 360.0),
			})

	if key_prefix != "":
		for p in pieces_out:
			p["key"] = key_prefix + str(p.key)

	return {
		"ok": true,
		"err": "",
		"pieces": pieces_out,
		"covered_area": snappedf(covered, 1e-4),
		"expected_area": snappedf(expected_area, 1e-4),
	}


static func pitched_pieces_multi(rects: Array[Rect2], kind: String, mat: String, infill: String, roof_z: float) -> Dictionary:
	var all_pieces: Array[Dictionary] = []
	var covered := 0.0
	var expected := 0.0
	for r_idx in rects.size():
		var pr := pitched_pieces(rects[r_idx], kind, mat, infill, roof_z, "r%d:" % r_idx)
		if not bool(pr.get("ok", false)):
			return pr
		for p in pr.pieces:
			all_pieces.append(p)
		covered += float(pr.get("covered_area", 0.0))
		expected += float(pr.get("expected_area", 0.0))
	return {
		"ok": true,
		"err": "",
		"pieces": all_pieces,
		"covered_area": snappedf(covered, 1e-4),
		"expected_area": snappedf(expected, 1e-4),
	}


static func _emit_skin_interval(out: Array[Dictionary], seg: Dictionary, style: String, t0: float, t1: float, tag: String) -> void:
	var span := t1 - t0
	if span < 0.2:
		return
	var p2 := Vector2(seg.pos.x, seg.pos.y)
	var tan_v: Vector2 = seg.tangent
	var hk := _h_short(str(seg.height_key))
	# Every caller hides the segment's whole shell, so the solid wall beside an
	# opening is rebuilt here first; the facade skin (if any) goes over it.
	var scur := t0
	for ch in [["2", 2.0], ["1", 1.0], ["05", 0.5], ["025", 0.25]]:
		var clen: float = ch[1]
		while scur + clen <= t1 + 0.01:
			var smid: float = scur + clen * 0.5
			var sxy := p2 + tan_v * smid
			out.append({
				"key": "shell:%s:%s:%.2f" % [seg.segkey, tag, smid],
				"model": "kit_bld_w%s_%sm" % [ch[0], hk],
				"pos": Vector3(snappedf(sxy.x, 1e-4), snappedf(sxy.y, 1e-4), float(seg.z)),
				"yaw": float(seg.yaw),
			})
			scur += clen
	if style == "" or style == "plst":
		return
	var cur := t0
	for ch in _SKIN_CHUNKS:
		var lc: String = ch[0]
		var clen: float = ch[1]
		while cur + clen <= t1 + 0.01:
			var mid := cur + clen * 0.5
			var xy := p2 + tan_v * mid
			out.append({
				"key": "skin:%s:%s:%.2f" % [seg.segkey, tag, mid],
				"model": "kit_bld_sk_%s_%s_%s" % [lc, hk, style],
				"pos": Vector3(snappedf(xy.x, 1e-4), snappedf(xy.y, 1e-4), float(seg.z)),
				"yaw": float(seg.yaw),
			})
			cur += clen


static func _trim_z(tk: String, base_z: float, h_m: float) -> float:
	match tk:
		"pln":
			return base_z
		"bnd", "cor":
			return base_z + h_m
		"cap":
			return base_z + h_m + PARAPET
		"ldg":
			return base_z + h_m
		"spt":
			return base_z + h_m - 0.4
		"lin":
			return base_z + 2.4
	return base_z


static func _facade_style(code: String, fallback: String) -> String:
	if code in ["mur1", "mur2"]:
		return fallback
	if BuildKitExtTex.all_wall_styles().has(code):
		return code
	return fallback


static func _emit_curtain_wall(out: Array[Dictionary], seg: Dictionary, bay: Dictionary) -> void:
	var H := 4.0 if str(seg.height_key).begins_with("4") else 3.0
	var L := float(seg.length)
	var lk := "4" if L >= 3.0 else "2"
	var hk := "4" if H >= 3.8 else "3"
	var gl := str(bay.get("glass", "b"))
	if gl not in ["b", "g", "k"]:
		gl = "b"
	var sp := str(bay.get("mullions", "s"))
	if sp not in ["w", "s", "d"]:
		sp = "s"
	var fc := "k" if str(bay.get("frame", "blk")) == "blk" else "w"
	var pmat := str(bay.get("pier", "drk"))
	if pmat not in ["drk", "stn", "wht", "mtl", "conc", "brkr"]:
		pmat = "drk"
	var smat := pmat if pmat in ["drk", "stn", "wht", "mtl"] else "drk"
	var sk := str(seg.segkey)
	var yaw := float(seg.yaw)
	var tan: Vector2 = seg.tangent
	var put := func(key: String, model: String, x: float) -> void:
		var p2 := Vector2(seg.pos.x, seg.pos.y) + tan * x
		out.append({
			"key": "ctw:%s:%s" % [sk, key],
			"model": model,
			"pos": Vector3(snappedf(p2.x, 1e-4), snappedf(p2.y, 1e-4), snappedf(float(seg.z), 1e-4)),
			"yaw": yaw,
		})
	put.call("glass", "kit_bld_cw%s_%s_%s" % [lk, hk, gl], 0.0)
	put.call("spandrel", "kit_bld_cs%s_%s_%s" % [lk, hk, smat], 0.0)
	put.call("mullions", "kit_bld_cm%s_%s_%s_%s" % [lk, hk, sp, fc], 0.0)
	put.call("pierL", "kit_bld_cp_%s_%s" % [hk, pmat], -L * 0.5 + 0.09)
	put.call("pierR", "kit_bld_cp_%s_%s" % [hk, pmat], L * 0.5 - 0.09)


static func _emit_warehouse(out: Array[Dictionary], seg: Dictionary, bay: Dictionary, style := "") -> void:
	var H := 4.0 if str(seg.height_key).begins_with("4") else 3.0
	var hk := "4" if H >= 3.8 else "3"
	var sk := str(seg.segkey)
	var yaw := float(seg.yaw)
	var nrm: Vector2 = seg.normal
	var p2 := Vector2(seg.pos.x, seg.pos.y)
	out.append({"key": "whs:%s:wb" % sk, "model": "kit_bld_wb4_gar_%s" % hk, "pos": seg.pos, "yaw": yaw})
	if style != "" and style != "plst" and not BuildKitExtTex.is_mural(style):
		out.append({"key": "whs:%s:kb" % sk, "model": "kit_bld_kb4_gar_%s_%s" % [hk, style], "pos": seg.pos, "yaw": yaw})
	var roll := str(bay.get("roll", "half"))
	if roll in ["closed", "half"]:
		out.append({"key": "whs:%s:roll" % sk, "model": "kit_bld_whr_%s_%s" % [hk, "c" if roll == "closed" else "o"], "pos": seg.pos, "yaw": yaw})
	if bool(bay.get("clerestory", true)):
		out.append({"key": "whs:%s:clere" % sk, "model": "kit_bld_whc_4_%s" % hk, "pos": seg.pos, "yaw": yaw})
	if bool(bay.get("dock", true)):
		var dp := p2 + nrm * 1.22
		out.append({"key": "whs:%s:dock" % sk, "model": "kit_x_ld_4_cnc", "pos": Vector3(snappedf(dp.x, 1e-4), snappedf(dp.y, 1e-4), float(seg.z)), "yaw": yaw})
		out.append({"key": "whs:%s:bump" % sk, "model": "kit_bld_whd", "pos": seg.pos, "yaw": yaw})


static func _emit_diner(out: Array[Dictionary], seg: Dictionary, bay: Dictionary) -> void:
	var H := 4.0 if str(seg.height_key).begins_with("4") else 3.0
	var L := float(seg.length)
	var lk := "4" if L >= 3.0 else "2"
	var hk := "4" if H >= 3.8 else "3"
	var ncol := str(bay.get("neon", "pnk"))
	if ncol not in ["pnk", "cyn", "yel"]:
		ncol = "pnk"
	var sk := str(seg.segkey)
	var yaw := float(seg.yaw)
	out.append({"key": "din:%s:bs" % sk, "model": "kit_bld_dn_bs_%s" % lk, "pos": seg.pos, "yaw": yaw})
	out.append({"key": "din:%s:wn" % sk, "model": "kit_bld_dn_wn_%s_%s" % [lk, hk], "pos": seg.pos, "yaw": yaw})
	if bool(bay.get("marquee", true)):
		out.append({"key": "din:%s:mq" % sk, "model": "kit_bld_dn_mq_%s_%s" % [lk, ncol], "pos": seg.pos, "yaw": yaw})


static func _emit_brutalist(out: Array[Dictionary], seg: Dictionary, bay: Dictionary) -> void:
	var H := 4.0 if str(seg.height_key).begins_with("4") else 3.0
	var L := float(seg.length)
	var lk := "4" if L >= 3.0 else "2"
	var hk := "4" if H >= 3.8 else "3"
	var mode := "fn" if str(bay.get("style", "waffle")) == "fins" else "wf"
	out.append({"key": "brut:%s:main" % seg.segkey, "model": "kit_bld_br_%s_%s_%s" % [mode, lk, hk], "pos": seg.pos, "yaw": float(seg.yaw)})


static func _emit_loft(out: Array[Dictionary], seg: Dictionary, bay: Dictionary) -> void:
	var H := 4.0 if str(seg.height_key).begins_with("4") else 3.0
	var L := float(seg.length)
	var lk := "4" if L >= 3.0 else "2"
	var hk := "4" if H >= 3.8 else "3"
	var sk := str(seg.segkey)
	var yaw := float(seg.yaw)
	out.append({"key": "loft:%s:wn" % sk, "model": "kit_bld_lf_wn_%s_%s" % [lk, hk], "pos": seg.pos, "yaw": yaw})
	if bool(bay.get("beam", true)):
		out.append({"key": "loft:%s:tr" % sk, "model": "kit_bld_lf_tr_%s" % lk, "pos": Vector3(seg.pos.x, seg.pos.y, snappedf(float(seg.z) + H, 1e-4)), "yaw": yaw})


static func _emit_cafe(out: Array[Dictionary], seg: Dictionary, bay: Dictionary) -> void:
	var H := 4.0 if str(seg.height_key).begins_with("4") else 3.0
	var L := float(seg.length)
	var lk := "4" if L >= 3.0 else "2"
	var hk := "4" if H >= 3.8 else "3"
	var acol := str(bay.get("awning", "rws"))
	if acol not in ["rws", "gws", "bws", "blk"]:
		acol = "rws"
	var sk := str(seg.segkey)
	var yaw := float(seg.yaw)
	out.append({"key": "cafe:%s:aw" % sk, "model": "kit_bld_cf_aw_%s_%s" % [lk, acol], "pos": seg.pos, "yaw": yaw})
	if bool(bay.get("terrace", true)):
		out.append({"key": "cafe:%s:fn" % sk, "model": "kit_bld_cf_fn_%s" % lk, "pos": seg.pos, "yaw": yaw})
	if bool(bay.get("doors", true)) and L >= 3.0:
		out.append({"key": "cafe:%s:dr" % sk, "model": "kit_bld_cf_dr_%s" % hk, "pos": seg.pos, "yaw": yaw})


static func _emit_tropical(out: Array[Dictionary], seg: Dictionary, bay: Dictionary) -> void:
	var H := 4.0 if str(seg.height_key).begins_with("4") else 3.0
	var L := float(seg.length)
	var lk := "4" if L >= 3.0 else "2"
	var hk := "4" if H >= 3.8 else "3"
	var sk := str(seg.segkey)
	var yaw := float(seg.yaw)
	out.append({"key": "trop:%s:lv" % sk, "model": "kit_bld_tr_lv_%s_%s" % [lk, hk], "pos": seg.pos, "yaw": yaw})
	if bool(bay.get("planter", true)):
		out.append({"key": "trop:%s:pl" % sk, "model": "kit_bld_tr_pl_%s" % lk, "pos": seg.pos, "yaw": yaw})


static func _clean_shop_text(raw: String, allow_all_sub := false) -> String:
	var text := ""
	var up := raw.to_upper()
	for i in mini(up.length(), 28):
		var ch := up.substr(i, 1)
		if ch == " " or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or (ch in ["&", "'", "-", "."]) or (not allow_all_sub and ch in ["!", "?", "$", "#"]):
			text += ch
		if text.length() >= (24 if allow_all_sub else 18):
			break
	return text.strip_edges()


static func _emit_shop_name(out: Array[Dictionary], seg: Dictionary, raw: String, sub_raw: String, head: float, fascia: float, open_hw: float) -> void:
	var text := _clean_shop_text(raw, false)
	var sub_text := _clean_shop_text(sub_raw, true)
	var tan: Vector2 = seg.tangent
	var nrm: Vector2 = seg.normal
	var yaw := float(seg.yaw)
	var sk := str(seg.segkey)
	if text != "":
		var n := text.length()
		var advance := 0.26
		var width := maxf(open_hw * 2.0 - 0.24, 0.4)
		if n > 1 and float(n - 1) * advance > width:
			advance = width / float(n - 1)
		var x0 := -float(n - 1) * advance * 0.5
		var baseline := (head + 0.13) if sub_text != "" else (head + maxf(0.06, (fascia - head - 0.40) * 0.5))
		for i in n:
			var ch := text.substr(i, 1)
			if ch == " ":
				continue
			var x := x0 + float(i) * advance
			var p2 := Vector2(seg.pos.x, seg.pos.y) + tan * x + nrm * 0.21
			out.append({
				"key": "shop:%s:lt%d" % [sk, i],
				"model": BuildKitLetters.model_name("b", "p", "4", "g", ch),
				"pos": Vector3(snappedf(p2.x, 1e-4), snappedf(p2.y, 1e-4), snappedf(float(seg.z) + baseline, 1e-4)),
				"yaw": yaw,
			})
	if sub_text != "":
		var sn := sub_text.length()
		var s_adv := 0.11
		var s_w := maxf(open_hw * 2.0 - 0.28, 0.4)
		if sn > 1 and float(sn - 1) * s_adv > s_w:
			s_adv = s_w / float(sn - 1)
		var sx0 := -float(sn - 1) * s_adv * 0.5
		var s_base := head + 0.005
		for i in sn:
			var ch := sub_text.substr(i, 1)
			if ch == " ":
				continue
			var x := sx0 + float(i) * s_adv
			var p2 := Vector2(seg.pos.x, seg.pos.y) + tan * x + nrm * 0.21
			out.append({
				"key": "shop:%s:sl%d" % [sk, i],
				"model": "kit_bld_sl_%s" % BuildKitLetters.char_code(ch),
				"pos": Vector3(snappedf(p2.x, 1e-4), snappedf(p2.y, 1e-4), snappedf(float(seg.z) + s_base, 1e-4)),
				"yaw": yaw,
			})


static func _emit_shopfront(out: Array[Dictionary], seg: Dictionary, bay: Dictionary) -> void:
	var H := 4.0 if str(seg.height_key).begins_with("4") else 3.0
	var L := float(seg.length)
	var lk := "4" if L >= 3.0 else "2"
	var hk := "4" if H >= 3.8 else "3"
	var met := BuildKitShop.shop_metrics(L, H)
	var pier := _facade_style(str(bay.get("pier", "chev")), "chev")
	var upper := _facade_style(str(bay.get("upper", "wave")), "wave")
	var fascia := str(bay.get("fascia", "wht"))
	if fascia not in ["wht", "blk", "gld", "crm"]:
		fascia = "wht"
	var mull_c: String = {"std": "s", "dense": "d", "open": "o"}.get(str(bay.get("mullions", "std")), "s")
	var frame_c: String = {"wht": "w", "blk": "k", "wod": "n"}.get(_frame_col(str(bay.get("frame", "wht"))), "w")
	var door := str(bay.get("door", "dbl"))
	if door not in ["none", "sgl", "dbl"]:
		door = "dbl"
	var yaw := float(seg.yaw)
	var sk := str(seg.segkey)
	var put := func(key: String, model: String, x: float, yaw_add := 0.0) -> void:
		var tan: Vector2 = seg.tangent
		var p2 := Vector2(seg.pos.x, seg.pos.y) + tan * x
		out.append({
			"key": "shop:%s:%s" % [sk, key],
			"model": model,
			"pos": Vector3(snappedf(p2.x, 1e-4), snappedf(p2.y, 1e-4), snappedf(float(seg.z), 1e-4)),
			"yaw": fposmod(yaw + yaw_add, 360.0),
		})
	put.call("shell", "kit_bld_wb%s_shop_door_%s" % [lk, hk], 0.0)
	var pier_x := L * 0.5 - float(met.pier) * 0.5
	put.call("pierL", "kit_bld_pr%s_%s_%s" % [lk, hk, pier], -pier_x)
	put.call("pierR", "kit_bld_pr%s_%s_%s" % [lk, hk, pier], pier_x)
	if H - float(met.fascia) > 0.08:
		put.call("upper", "kit_bld_uc%s_%s_%s" % [lk, hk, upper], 0.0)
	put.call("fascia", "kit_bld_fs%s_%s_%s" % [lk, hk, fascia], 0.0)
	put.call("frame", "kit_bld_mf%s%s%s_%s" % [lk, hk, mull_c, frame_c], 0.0)
	if door == "none":
		put.call("glass", "kit_bld_gl_s%s%s" % [lk, hk], 0.0)
	else:
		var side := "d" if door == "dbl" else "n"
		put.call("glassL", "kit_bld_gl_%s%s%s" % [side, lk, hk], 0.0)
		put.call("glassR", "kit_bld_gl_%s%s%s" % [side, lk, hk], 0.0, 180.0)
		put.call("transom", "kit_bld_gl_t%s%s" % [lk, hk], 0.0)
	if door == "dbl":
		put.call("doorR", "kit_bld_sdl_%s" % hk, 0.012)
		put.call("doorL", "kit_bld_sdl_%s" % hk, -0.012, 180.0)
	elif door == "sgl":
		put.call("door", "kit_bld_sds_%s" % hk, -0.51)
	if bool(bay.get("soffit", true)):
		put.call("soffit", "kit_bld_sf%s_%s" % [lk, hk], 0.0)
	var shutter := str(bay.get("shutter", "none"))
	if shutter in ["half", "closed"]:
		put.call("shutter", "kit_bld_rs%s_%s_%s" % [lk, hk, "c" if shutter == "closed" else "h"], 0.0)
	var riser := str(bay.get("riser", ""))
	if riser in BuildKitShop.RISER_STYLES:
		var dm := "n" if door == "none" else ("s" if door == "sgl" else "d")
		put.call("riser", "kit_bld_sr%s_%s_%s" % [lk, dm, riser], 0.0)
	if bool(bay.get("fake_int", false)):
		put.call("fakeint", "kit_bld_fi%s_%s" % [lk, hk], 0.0)
	_emit_shop_name(out, seg, str(bay.get("name", "")), str(bay.get("subname", "")), float(met.head), float(met.fascia), float(met.open_hw))


# ---------------------------------------------------------------- building styles (archetype kits v3-v5)
static var _sizes := {}


## A kit model's size from its GLB bounds: x along the wall, y out of the wall (or depth on a roof), z height.
## Read once from the file's accessor min/max (no mesh is loaded). Vector3.ZERO when the model is missing.
static func kit_model_size(model: String) -> Vector3:
	if _sizes.has(model):
		return _sizes[model]
	var out := Vector3.ZERO
	var f := FileAccess.open(BuildKit.kit_dir().path_join(model + ".glb"), FileAccess.READ)
	if f != null and f.get_length() > 20:
		f.seek(12)
		var n := f.get_32()
		f.get_32()
		var j = JSON.parse_string(f.get_buffer(n).get_string_from_utf8())
		if j is Dictionary:
			var mn := Vector3(INF, INF, INF)
			var mx := -mn
			for m in j.get("meshes", []):
				for pr in m.get("primitives", []):
					var acc: Dictionary = j.accessors[int(pr.attributes.POSITION)]
					var a: Array = acc.get("min", [0, 0, 0])
					var b: Array = acc.get("max", [0, 0, 0])
					mn = mn.min(Vector3(a[0], a[1], a[2]))
					mx = mx.max(Vector3(b[0], b[1], b[2]))
			if mn.x <= mx.x:
				out = Vector3(mx.x - mn.x, mx.z - mn.z, mx.y - mn.y)   # glTF is Y-up
	_sizes[model] = out
	return out


## A style field stored either as one id (older rooms) or as a list of ids: always a list.
static func style_list(v: Variant) -> Array:
	if v is Array:
		return (v as Array).filter(func(x): return str(x) != "").map(func(x): return str(x))
	if v == null or str(v) == "":
		return []
	return [str(v)]


## True when a wall-style model fits a wall piece of this length (they are built for 4 m pieces).
static func style_fits(model: String, seg_len: float) -> bool:
	var w := kit_model_size(model).x
	return w <= 0.0 or w <= seg_len + 0.15


## Lay rooftop pieces side by side inside the roof rectangles: rows across the roof, 0.8 m in from the
## edges and 0.6 m apart. [{model, pos: Vector2 centre}] for those that fit; models that don't fit are skipped.
static func pack_roof(rects: Array, models: Array) -> Dictionary:
	var placed := []
	var skipped := []
	var free := []   # per rect: [cursor_x, row_y, row_depth]
	for r in rects:
		free.append([(r as Rect2).position.x + 0.8, (r as Rect2).position.y + 0.8, 0.0])
	for m in models:
		var sz := kit_model_size(str(m))
		var w := maxf(sz.x, 0.5)
		var d := maxf(sz.y, 0.5)
		var done := false
		for i in rects.size():
			var r: Rect2 = rects[i]
			var cur: Array = free[i]
			var x0 := r.position.x + 0.8
			var x1 := r.end.x - 0.8
			var y1 := r.end.y - 0.8
			if float(cur[0]) + w > x1 and float(cur[0]) > x0 + 0.01:   # next row
				cur[1] = float(cur[1]) + float(cur[2]) + 0.6
				cur[0] = x0
				cur[2] = 0.0
			if float(cur[0]) + w <= x1 + 0.001 and float(cur[1]) + d <= y1 + 0.001:
				placed.append({"model": str(m), "pos": Vector2(float(cur[0]) + w / 2.0, float(cur[1]) + d / 2.0)})
				cur[0] = float(cur[0]) + w + 0.6
				cur[2] = maxf(float(cur[2]), d)
				done = true
				break
		if not done:
			skipped.append(str(m))
	return {"placed": placed, "skipped": skipped}


## Generates all exterior pieces, hidden shell slots, warnings, and dropped segkeys from doc.source["exterior"].
static func pieces(doc: RoomDoc) -> Dictionary:
	var ext: Variant = doc.source.get("exterior", {})
	if not (ext is Dictionary) or (ext as Dictionary).is_empty():
		return {"pieces": [], "hide_shell_slots": [], "warnings": [], "dropped_segkeys": []}

	var ext_d: Dictionary = ext
	var segs := segments(doc)
	var seg_by_key := {}
	for seg in segs:
		seg_by_key[seg.segkey] = seg

	var seg_cfgs: Dictionary = ext_d.get("segments", {})
	var dropped_segkeys: Array[String] = []
	for sk in seg_cfgs:
		if not seg_by_key.has(sk):
			dropped_segkeys.append(str(sk))

	var def_cfg: Dictionary = ext_d.get("default", {})
	var def_style := str(def_cfg.get("style", ""))
	var def_trim: Dictionary = def_cfg.get("trim", {})
	var h_m := _floor_height(doc)
	var out: Array[Dictionary] = []
	var hide_shells: Array[int] = []
	var warnings: Array[String] = []

	# Pre-index balconies by segkey for door-bay and wraparound checks
	var bal_by_seg := {}
	var balconies: Array = ext_d.get("balconies", [])
	for b in balconies:
		if not (b is Dictionary):
			continue
		for sk in b.get("segkeys", []):
			bal_by_seg[str(sk)] = b

	# 1. Per-segment skins, windows, fakes, trims, pilasters, raised parapets
	var _rk := str((ext_d.get("roof", {}) as Dictionary).get("kind", "flat"))
	var _pitched_top := _rk in ["gable", "hip", "shed"] and not legacy_roofs
	var _top_fl := 1 if doc.upper_floor_z() > 0.0 else 0
	for seg in segs:
		var sk: String = seg.segkey
		var scfg: Dictionary = seg_cfgs.get(sk, {})
		var style := str(scfg.get("style", def_style))
		var p2 := Vector2(seg.pos.x, seg.pos.y)
		var tan_v: Vector2 = seg.tangent
		var nrm_v: Vector2 = seg.normal
		var half_l: float = float(seg.length) * 0.5
		var bal: Variant = bal_by_seg.get(sk, null)
		var has_bal_door: bool = bal is Dictionary and bool((bal as Dictionary).get("door", false)) and seg.floor > 0

		var stoop_mat := str(scfg.get("stoop", ""))
		# A stone step outside every ground-floor door (unless a row-house stoop replaces it).
		if bool(seg.is_door) and int(seg.floor) == 0 and not bool(seg.is_diag):
			if stoop_mat in ["stn", "wht", "brkr"]:
				out.append({"key": "stoop:%s" % sk, "model": "kit_bld_stp_%s" % stoop_mat, "pos": seg.pos, "yaw": float(seg.yaw)})
				var esr_mat := "wht" if stoop_mat == "wht" else "stn"
				out.append({"key": "esr:%s" % sk, "model": "kit_bld_esr_%s" % esr_mat, "pos": seg.pos, "yaw": float(seg.yaw)})
			else:
				var sp := p2 + nrm_v * 0.1
				out.append({"key": "step:%s" % sk, "model": "kit_bld_qst", "pos": Vector3(snappedf(sp.x, 1e-4), snappedf(sp.y, 1e-4), float(seg.z)), "yaw": float(seg.yaw)})

		# Wall skins + real windows
		var raw_bays: Array = scfg.get("bays", [])
		var shop_bay: Dictionary = {}
		var ctw_bay: Dictionary = {}
		var whs_bay: Dictionary = {}
		var arch_bay: Dictionary = {}
		var valid_bays: Array[Dictionary] = []
		if not raw_bays.is_empty():
			if seg.is_diag:
				warnings.append("Window bays are not supported on diagonal wall %s." % sk)
			else:
				for b_item in raw_bays:
					if not (b_item is Dictionary):
						continue
					var bd: Dictionary = b_item
					var bkind := str(bd.get("kind", "std"))
					if bkind == "shop":
						if int(seg.floor) > 0:
							warnings.append("Storefront refused on upper-floor wall %s." % sk)
						elif float(seg.length) < 1.9:
							warnings.append("Storefront needs a 2 m or 4 m wall %s." % sk)
						elif shop_bay.is_empty():
							shop_bay = bd
						continue
					if bkind == "ctw":
						if float(seg.length) < 1.9:
							warnings.append("Curtain wall needs a 2 m or 4 m wall %s." % sk)
						elif ctw_bay.is_empty():
							ctw_bay = bd
						continue
					if bkind == "whs":
						if int(seg.floor) > 0 or float(seg.length) < 3.5:
							warnings.append("Warehouse bay needs a 4 m ground-floor wall %s." % sk)
						elif whs_bay.is_empty():
							whs_bay = bd
						continue
					if bkind in ["diner", "brut", "loft", "cafe", "trop"]:
						if float(seg.length) < 1.9:
							warnings.append("%s needs a 2 m or 4 m wall %s." % [bkind.capitalize(), sk])
						elif arch_bay.is_empty():
							arch_bay = bd
						continue
					if seg.is_front_door:
						warnings.append("Window bays are not supported on front door wall %s." % sk)
						continue
					if seg.floor > 0 and bkind in ["sf", "storefront", "shp"]:
						warnings.append("Storefront bay refused on upper-floor wall %s." % sk)
						continue
					valid_bays.append(bd)

		var hk := _h_short(str(seg.height_key))
		var ls := _len_short(str(seg.len_code))

		if not shop_bay.is_empty():
			hide_shells.append(int(seg.slot))
			_emit_shopfront(out, seg, shop_bay)
		elif not ctw_bay.is_empty():
			_emit_curtain_wall(out, seg, ctw_bay)
		elif not whs_bay.is_empty():
			hide_shells.append(int(seg.slot))
			_emit_warehouse(out, seg, whs_bay, style)
		elif not arch_bay.is_empty():
			var ab_k := str(arch_bay.get("kind", ""))
			if style != "" and style != "plst":
				var sk_lt := "4" if style in ["mur1", "mur2"] else ls
				out.append({"key": "skin:%s:arch" % sk, "model": "kit_bld_sk_%s_%s_%s" % [sk_lt, hk, style], "pos": seg.pos, "yaw": float(seg.yaw)})
			match ab_k:
				"diner":
					_emit_diner(out, seg, arch_bay)
				"brut":
					_emit_brutalist(out, seg, arch_bay)
				"loft":
					_emit_loft(out, seg, arch_bay)
				"cafe":
					_emit_cafe(out, seg, arch_bay)
				"trop":
					_emit_tropical(out, seg, arch_bay)
		elif seg.is_door:
			if style != "" and style != "plst":
				var sk_prefix := "skd2" if float(seg.length) < 3.0 else "skd"
				out.append({
					"key": "skin:%s:door" % sk,
					"model": "kit_bld_%s_%s_%s" % [sk_prefix, hk, style],
					"pos": seg.pos,
					"yaw": float(seg.yaw),
				})
		elif has_bal_door:
			hide_shells.append(int(seg.slot))
			out.append({
				"key": "baldoor:%s" % sk,
				"model": "kit_bld_wb2_door_%s" % hk,
				"pos": seg.pos,
				"yaw": float(seg.yaw),
			})
			if style != "" and style != "plst":
				out.append({
					"key": "baldoorskin:%s" % sk,
					"model": "kit_bld_kb2_dor_%s_%s" % [hk, style],
					"pos": seg.pos,
					"yaw": float(seg.yaw),
				})
			_emit_skin_interval(out, seg, style, -half_l, -1.0, "bdL")
			_emit_skin_interval(out, seg, style, 1.0, half_l, "bdR")
		elif not valid_bays.is_empty():
			hide_shells.append(int(seg.slot))
			valid_bays.sort_custom(func(a: Dictionary, b: Dictionary): return float(a.get("at", 0.0)) < float(b.get("at", 0.0)))
			var cur := -half_l
			for idx in valid_bays.size():
				var bay: Dictionary = valid_bays[idx]
				var bkind := str(bay.get("kind", "std"))
				var wt := _win_type(bkind, clampf(float(bay.get("width", 2.0)), 1.0, float(seg.length)))
				var w_code: int = int(_WIN_WTAG[wt])
				# Cut exactly the width of the window piece that fills the hole; a wider
				# stored width used to leave see-through gaps beside the window.
				var bw := minf(float(w_code), float(seg.length))
				var at := clampf(float(bay.get("at", 0.0)), -half_l + bw * 0.5, half_l - bw * 0.5)
				var b0 := at - bw * 0.5
				var b1 := at + bw * 0.5
				if b0 > cur + 0.1:
					_emit_skin_interval(out, seg, style, cur, b0, "w%d" % idx)
				var bxy := p2 + tan_v * at
				var bpos := Vector3(snappedf(bxy.x, 1e-4), snappedf(bxy.y, 1e-4), float(seg.z))
				if wt == "bay":
					var fc_b := _frame_col(str(bay.get("frame", scfg.get("frame", "wht"))))
					var bay_fc := "blk" if fc_b == "blk" else ("wod" if fc_b == "wod" else "wht")
					_emit_skin_interval(out, seg, style, b0, b1, "bay%d" % idx)
					var bp2 := bxy + nrm_v * (WALL_T * 0.5)
					out.append({
						"key": "bay:%s:%d:bw" % [sk, idx],
						"model": "kit_x_bw_2_%s" % bay_fc,
						"pos": Vector3(snappedf(bp2.x, 1e-4), snappedf(bp2.y, 1e-4), float(seg.z)),
						"yaw": float(seg.yaw),
					})
					cur = maxf(cur, b1)
					continue
				out.append({
					"key": "bay:%s:%d:wb" % [sk, idx],
					"model": "kit_bld_wb%d_%s_%s" % [w_code, wt, hk],
					"pos": bpos,
					"yaw": float(seg.yaw),
				})
				if style != "" and style != "plst":
					out.append({
						"key": "bay:%s:%d:kb" % [sk, idx],
						"model": "kit_bld_kb%d_%s_%s_%s" % [w_code, wt, hk, style],
						"pos": bpos,
						"yaw": float(seg.yaw),
					})
				var frame := str(bay.get("frame", scfg.get("frame", "")))
				if frame != "":
					out.append({
						"key": "bay:%s:%d:wf" % [sk, idx],
						"model": "kit_bld_wf_%s_%s" % [wt, _frame_col(frame)],
						"pos": bpos,
						"yaw": float(seg.yaw),
					})
				var priv := str(bay.get("privacy", scfg.get("privacy", "")))
				if priv != "" and priv != "false":
					var pt := priv if priv in _PANE_TYPES else (wt if wt in _PANE_TYPES else "shp")
					out.append({
						"key": "bay:%s:%d:gp" % [sk, idx],
						"model": "kit_bld_gp_%s" % pt,
						"pos": bpos,
						"yaw": float(seg.yaw),
					})
				var shut := str(bay.get("shutters", scfg.get("shutters", "")))
				if shut != "":
					var sh_wt := wt if wt in ["sgl", "tal"] else "sgl"
					var sh_col := shut if shut in _SHUTTER_COLS else "blk"
					out.append({
						"key": "bay:%s:%d:sh" % [sk, idx],
						"model": "kit_bld_sh_%s_%s" % [sh_wt, sh_col],
						"pos": bpos,
						"yaw": float(seg.yaw),
					})
				var wbox := str(bay.get("wbox", scfg.get("wbox", "")))
				if wbox != "" and wbox != "false":
					var wx_wt := wbox if wbox in ["sgl", "par"] else ("par" if w_code >= 2 else "sgl")
					out.append({
						"key": "bay:%s:%d:wx" % [sk, idx],
						"model": "kit_bld_wx_%s" % wx_wt,
						"pos": bpos,
						"yaw": float(seg.yaw),
					})
				var bars := str(bay.get("bars", scfg.get("bars", "")))
				if bars != "" and bars != "false":
					var bar_wt := bars if bars in ["sgl", "par"] else ("par" if w_code >= 2 else "sgl")
					out.append({
						"key": "bay:%s:%d:bar" % [sk, idx],
						"model": "kit_x_bar_%s" % bar_wt,
						"pos": bpos,
						"yaw": float(seg.yaw),
					})
				var ac_mode := str(scfg.get("ac_sleeves", ""))
				if ac_mode == "all" or (ac_mode == "half" and (sk.hash() + idx) % 2 == 0):
					out.append({
						"key": "bay:%s:%d:ac" % [sk, idx],
						"model": "kit_bld_acw",
						"pos": Vector3(snappedf(bxy.x, 1e-4), snappedf(bxy.y, 1e-4), snappedf(float(seg.z) + 0.56, 1e-4)),
						"yaw": float(seg.yaw),
					})
				cur = maxf(cur, b1)
			if cur < half_l - 0.1:
				_emit_skin_interval(out, seg, style, cur, half_l, "wEnd")
		else:
			if style != "" and style != "plst":
				var sk_lt := "4" if style in ["mur1", "mur2"] else ls
				out.append({
					"key": "skin:%s:full" % sk,
					"model": "kit_bld_sk_%s_%s_%s" % [sk_lt, hk, style],
					"pos": seg.pos,
					"yaw": float(seg.yaw),
				})

		# Fake windows (works on any wall incl. diagonals and 0.5m)
		var fakes: Array = scfg.get("fakes", [])
		for f_idx in fakes.size():
			var fk: Variant = fakes[f_idx]
			if not (fk is Dictionary):
				continue
			var fkd: Dictionary = fk
			var f_at := clampf(float(fkd.get("at", 0.0)), -half_l + 0.2, half_l - 0.2)
			var f_type_raw := str(fkd.get("type", "sgl"))
			var f_type := f_type_raw if f_type_raw in _FAKE_TYPES else "sgl"
			var f_frame := _frame_col(str(fkd.get("frame", scfg.get("frame", "wod"))))
			var fxy := p2 + tan_v * f_at + nrm_v * (WALL_T * 0.5)
			out.append({
				"key": "fake:%s:%d" % [sk, f_idx],
				"model": "kit_bld_wn_%s_%s" % [f_type, f_frame],
				"pos": Vector3(snappedf(fxy.x, 1e-4), snappedf(fxy.y, 1e-4), float(seg.z) + 1.1),
				"yaw": float(seg.yaw),
			})

		# Trims
		var strims: Dictionary = scfg.get("trims", {})
		for tk in _TRIM_KINDS:
			var tmat := str(strims.get(tk, def_trim.get(tk, "")))
			if tmat == "":
				continue
			if tk == "cap" and _pitched_top and int(seg.floor) == _top_fl:
				continue
			var t_model := ""
			if tk == "lin":
				var lwt := str(scfg.get("lintel_type", "sgl"))
				if not (lwt in ["sgl", "par", "bnd"]):
					lwt = "sgl"
				t_model = "kit_bld_tr_lin_%s_%s" % [lwt, tmat]
			else:
				t_model = "kit_bld_tr_%s_%s_%s" % [tk, ls, tmat]
			out.append({
				"key": "trim:%s:%s" % [tk, sk],
				"model": t_model,
				"pos": Vector3(seg.pos.x, seg.pos.y, snappedf(_trim_z(tk, float(seg.z), h_m), 1e-4)),
				"yaw": float(seg.yaw),
			})

		# Pilasters
		var pil := str(scfg.get("pilaster", ""))
		if pil != "":
			for side_i in 2:
				var end_p: Vector2 = seg.ends[side_i]
				out.append({
					"key": "pil:%s:%d" % [sk, side_i],
					"model": "kit_bld_pl_%s_%s" % [hk, pil],
					"pos": Vector3(snappedf(end_p.x, 1e-4), snappedf(end_p.y, 1e-4), float(seg.z)),
					"yaw": float(seg.yaw),
				})

		# Rusticated base (ground floor)
		var base_mat := str(scfg.get("base", ""))
		if base_mat in ["stn", "brkr", "drk"] and int(seg.floor) == 0 and not bool(seg.is_diag) and shop_bay.is_empty() and ctw_bay.is_empty() and whs_bay.is_empty():
			if bool(seg.is_door) and float(seg.length) >= 3.5:
				out.append({"key": "base:%s" % sk, "model": "kit_bld_rbd_%s" % base_mat, "pos": seg.pos, "yaw": float(seg.yaw)})
			elif ls in ["4", "2", "1", "05"]:
				out.append({"key": "base:%s" % sk, "model": "kit_bld_rb%s_%s" % [ls, base_mat], "pos": seg.pos, "yaw": float(seg.yaw)})

		# Civic front (ground floor): colonnade, entablature, pediment, monumental steps
		var civic: Variant = scfg.get("civic", null)
		if civic is Dictionary and not (civic as Dictionary).is_empty() and int(seg.floor) == 0 and not bool(seg.is_diag):
			var cd: Dictionary = civic
			var cmat := "wht" if str(cd.get("mat", "stn")) == "wht" else "stn"
			var cls := "4" if float(seg.length) >= 3.0 else "2"
			var has_col := bool(cd.get("colonnade", false))
			if has_col:
				out.append({"key": "civ:%s:ent" % sk, "model": "kit_bld_ent_%s_%s" % [cls, cmat], "pos": Vector3(seg.pos.x, seg.pos.y, snappedf(float(seg.z) + h_m, 1e-4)), "yaw": float(seg.yaw)})
				for ci in 2:
					var cx_off := (-float(seg.length) * 0.5 + 0.28) if ci == 0 else (float(seg.length) * 0.5 - 0.28)
					var cp := p2 + tan_v * cx_off + nrm_v * 1.45
					out.append({"key": "civ:%s:col%d" % [sk, ci], "model": "kit_x_cl_%s_%s" % [hk, cmat], "pos": Vector3(snappedf(cp.x, 1e-4), snappedf(cp.y, 1e-4), float(seg.z)), "yaw": float(seg.yaw)})
			if bool(cd.get("steps", false)):
				out.append({"key": "civ:%s:stp" % sk, "model": "kit_bld_cst_%s_%s" % [cls, cmat], "pos": seg.pos, "yaw": float(seg.yaw)})
			if bool(cd.get("pediment", false)) and (bool(seg.is_door) or cls == "4"):
				var pd_p := p2 + nrm_v * (1.55 if has_col else 0.12)
				var pd_m := "kit_x_pd_4_stn" if cls == "4" else ("kit_x_pd_2_%s" % cmat)
				out.append({"key": "civ:%s:ped" % sk, "model": pd_m, "pos": Vector3(snappedf(pd_p.x, 1e-4), snappedf(pd_p.y, 1e-4), snappedf(float(seg.z) + h_m, 1e-4)), "yaw": float(seg.yaw)})

		# Art Deco Hotel overlays
		var deco: Variant = scfg.get("deco", null)
		if deco is Dictionary and not (deco as Dictionary).is_empty() and not bool(seg.is_diag) and ls in ["4", "2"]:
			var dd: Dictionary = deco
			var dcol := str(dd.get("col", "wht"))
			if dcol not in ["wht", "pnk", "trq"]:
				dcol = "wht"
			var dneo := str(dd.get("neon", "pnk"))
			if dneo not in ["pnk", "cyn", "yel"]:
				dneo = "pnk"
			if bool(dd.get("crown", false)):
				out.append({"key": "deco:%s:cr" % sk, "model": "kit_bld_dc_cr_%s_%s" % [ls, dcol], "pos": Vector3(seg.pos.x, seg.pos.y, snappedf(float(seg.z) + h_m + SLAB, 1e-4)), "yaw": float(seg.yaw)})
			if bool(dd.get("eyebrow", false)):
				out.append({"key": "deco:%s:eb" % sk, "model": "kit_bld_dc_eb_%s_%s" % [ls, dcol], "pos": Vector3(seg.pos.x, seg.pos.y, snappedf(float(seg.z) + 2.15, 1e-4)), "yaw": float(seg.yaw)})
			if bool(dd.get("fins", false)):
				var fp := p2 - tan_v * (float(seg.length) * 0.5 - 0.14)
				out.append({"key": "deco:%s:fn" % sk, "model": "kit_bld_dc_fn_%s_%s" % [hk, dneo], "pos": Vector3(snappedf(fp.x, 1e-4), snappedf(fp.y, 1e-4), float(seg.z)), "yaw": float(seg.yaw)})

		# Mediterranean / Spanish Revival overlays
		var med: Variant = scfg.get("med", null)
		if med is Dictionary and not (med as Dictionary).is_empty() and not bool(seg.is_diag) and ls in ["4", "2"]:
			var md: Dictionary = med
			var mmat := str(md.get("mat", "plsc"))
			if mmat not in ["plsc", "plsw", "terc"]:
				mmat = "plsc"
			if bool(md.get("arcade", false)):
				var ap := p2 + nrm_v * 0.25
				out.append({"key": "med:%s:ar" % sk, "model": "kit_bld_md_ar_%s_%s_%s" % [ls, hk, mmat], "pos": Vector3(snappedf(ap.x, 1e-4), snappedf(ap.y, 1e-4), float(seg.z)), "yaw": float(seg.yaw)})
			if bool(md.get("hood", false)):
				out.append({"key": "med:%s:hd" % sk, "model": "kit_bld_md_hd_%s" % ls, "pos": Vector3(seg.pos.x, seg.pos.y, snappedf(float(seg.z) + h_m - 0.48, 1e-4)), "yaw": float(seg.yaw)})
			if bool(md.get("grille", false)):
				out.append({"key": "med:%s:gr" % sk, "model": "kit_bld_md_gr", "pos": Vector3(seg.pos.x, seg.pos.y, snappedf(float(seg.z) + 0.90, 1e-4)), "yaw": float(seg.yaw)})

		# Coastal Motel / Breezeway overlays
		var motel: Variant = scfg.get("motel", null)
		if motel is Dictionary and not (motel as Dictionary).is_empty() and not bool(seg.is_diag) and ls in ["4", "2"]:
			var mt: Dictionary = motel
			if bool(mt.get("breezeway", false)):
				out.append({"key": "motel:%s:bw" % sk, "model": "kit_bld_mt_bw_%s" % ls, "pos": seg.pos, "yaw": float(seg.yaw)})
			if bool(mt.get("unit", false)) and float(seg.length) >= 3.5:
				out.append({"key": "motel:%s:rm" % sk, "model": "kit_bld_mt_rm_%s" % hk, "pos": seg.pos, "yaw": float(seg.yaw)})

		# Beaux-Arts overlays
		var beaux: Variant = scfg.get("beaux", null)
		if beaux is Dictionary and not (beaux as Dictionary).is_empty() and not bool(seg.is_diag) and ls in ["4", "2"]:
			var bx: Dictionary = beaux
			if bool(bx.get("mansard", false)):
				out.append({"key": "beaux:%s:mn" % sk, "model": "kit_bld_bx_mn_%s" % ls, "pos": Vector3(seg.pos.x, seg.pos.y, snappedf(float(seg.z) + h_m + SLAB, 1e-4)), "yaw": float(seg.yaw)})
			if bool(bx.get("surround", false)):
				out.append({"key": "beaux:%s:wn" % sk, "model": "kit_bld_bx_wn_%s" % hk, "pos": seg.pos, "yaw": float(seg.yaw)})

		# Tropical slab planter overlay
		if bool(scfg.get("trop_planter", false)) and not bool(seg.is_diag) and ls in ["4", "2"]:
			out.append({"key": "trop:%s:pl_edge" % sk, "model": "kit_bld_tr_pl_%s" % ls, "pos": seg.pos, "yaw": float(seg.yaw)})

		# Building styles: one wall style (v3) plus any number of layered elements (v4) and attachments (v5).
		# Each is built for a 4 m wall piece; one that is wider than its piece is refused, not overhung.
		var arch3 := str(scfg.get("arch3", ""))
		if arch3 != "" and BuildKitArchetypesV3.ARCHETYPES.has(arch3) and not bool(BuildKitArchetypesV3.ARCHETYPES[arch3].get("roof", false)) and not bool(seg.is_diag):
			if style_fits("kit_bld_a3_" + arch3, float(seg.length)):
				out.append({"key": "arch3:%s" % sk, "model": "kit_bld_a3_" + arch3, "pos": seg.pos, "yaw": float(seg.yaw)})
			else:
				warnings.append("%s needs a 4 m wall piece (%s)." % [str(BuildKitArchetypesV3.ARCHETYPES[arch3].label), sk])
		for kit in [["arch4", "kit_bld_a4_", BuildKitArchetypesV4.PARTS], ["arch5", "kit_bld_a5_", BuildKitArchetypesV5.PARTS]]:
			var table: Dictionary = kit[2]
			for pid in style_list(scfg.get(kit[0], null)):
				if not table.has(pid) or bool(table[pid].get("roof", false)) or bool(seg.is_diag):
					continue
				var model: String = str(kit[1]) + pid
				if not style_fits(model, float(seg.length)):
					warnings.append("%s needs a 4 m wall piece (%s)." % [str(table[pid].label), sk])
					continue
				out.append({"key": "%s:%s:%s" % [kit[0], sk, pid], "model": model, "pos": seg.pos, "yaw": float(seg.yaw)})

		# Raised parapet
		var rp := str(scfg.get("raised_parapet", ""))
		if rp != "":
			out.append({
				"key": "parapet:%s" % sk,
				"model": "kit_bld_pe_%s_%s" % [ls, rp],
				"pos": Vector3(seg.pos.x, seg.pos.y, snappedf(float(seg.z) + h_m, 1e-4)),
				"yaw": float(seg.yaw),
			})

	# 2. Outer corners: corner trims, quoins, wraparound balcony corner slabs
	var corners := outer_corners(doc, segs)
	var cor_trim := str(def_trim.get("cor", ""))
	for c_idx in corners.size():
		var c: Dictionary = corners[c_idx]
		var sa: Dictionary = c.seg_a
		var sb: Dictionary = c.seg_b
		var c_hk := _h_short(str(c.height_key))
		var ckey := "f%d:%.2f,%.2f" % [c.floor, c.pos.x, c.pos.y]
		if cor_trim != "":
			out.append({
				"key": "tcor:%s" % ckey,
				"model": "kit_bld_tc_cor_%d_%s" % [c.angle, cor_trim],
				"pos": c.pos,
				"yaw": float(c.yaw),
			})
		var qa := str(seg_cfgs.get(sa.segkey, {}).get("quoin", ""))
		var qb := str(seg_cfgs.get(sb.segkey, {}).get("quoin", ""))
		var qmat := qa if qa != "" else qb
		if qmat != "":
			out.append({
				"key": "quoin:%s" % ckey,
				"model": "kit_bld_qn_%s_%s" % [c_hk, qmat],
				"pos": c.pos,
				"yaw": float(c.yaw),
			})
		var dpa := bool(seg_cfgs.get(sa.segkey, {}).get("downpipe", false))
		var dpb := bool(seg_cfgs.get(sb.segkey, {}).get("downpipe", false))
		if dpa or dpb:
			var dp_nrm := ((sa.normal as Vector2) + (sb.normal as Vector2)).normalized()
			var dp_xy := Vector2(c.pos.x, c.pos.y) + dp_nrm * 0.08
			out.append({
				"key": "downpipe:%s" % ckey,
				"model": "kit_bld_dp_%s" % c_hk,
				"pos": Vector3(snappedf(dp_xy.x, 1e-4), snappedf(dp_xy.y, 1e-4), float(c.z)),
				"yaw": float(c.yaw),
			})
		if bal_by_seg.has(sa.segkey) and bal_by_seg.has(sb.segkey) and int(c.floor) > 0:
			var ba: Dictionary = bal_by_seg[sa.segkey]
			var slab_m := _balc_fin(str(ba.get("slab", "cnc")))
			var rail_m := _rail_style(str(ba.get("rail", "irn")))
			var depth := float(ba.get("depth", 1.5))
			var d_code := "10" if depth < 1.25 else "15"
			var nrm_sum: Vector2 = (sa.normal as Vector2) + (sb.normal as Vector2)
			var bpos_xy: Vector2 = (Vector2(c.pos.x, c.pos.y) + nrm_sum * (depth * 0.5)) if int(c.angle) == 90 else (Vector2(c.pos.x, c.pos.y) + nrm_sum.normalized() * (depth * 0.5))
			out.append({
				"key": "balc:%s" % ckey,
				"model": "kit_bld_bcc_%s_%s" % [d_code, slab_m],
				"pos": Vector3(snappedf(bpos_xy.x, 1e-4), snappedf(bpos_xy.y, 1e-4), float(c.z)),
				"yaw": float(c.yaw),
			})
			var ra_xy: Vector2 = bpos_xy + (sa.normal as Vector2) * (depth * 0.5)
			var rb_xy: Vector2 = bpos_xy + (sb.normal as Vector2) * (depth * 0.5)
			var rp_xy: Vector2 = Vector2(c.pos.x, c.pos.y) + nrm_sum * depth
			out.append({
				"key": "balc:%s:railA" % ckey,
				"model": "kit_bld_rl_%s_%s" % [rail_m, d_code],
				"pos": Vector3(snappedf(ra_xy.x, 1e-4), snappedf(ra_xy.y, 1e-4), float(c.z)),
				"yaw": float(sa.yaw),
			})
			out.append({
				"key": "balc:%s:railB" % ckey,
				"model": "kit_bld_rl_%s_%s" % [rail_m, d_code],
				"pos": Vector3(snappedf(rb_xy.x, 1e-4), snappedf(rb_xy.y, 1e-4), float(c.z)),
				"yaw": float(sb.yaw),
			})
			out.append({
				"key": "balc:%s:post" % ckey,
				"model": "kit_bld_rp_%s" % rail_m,
				"pos": Vector3(snappedf(rp_xy.x, 1e-4), snappedf(rp_xy.y, 1e-4), float(c.z)),
				"yaw": float(sa.yaw),
			})

	# 3. Balconies & ground-floor porches
	for b_idx in balconies.size():
		var b_item: Variant = balconies[b_idx]
		if not (b_item is Dictionary):
			continue
		var b: Dictionary = b_item
		var skeys: Array = b.get("segkeys", [])
		var b_set := {}
		for k in skeys:
			b_set[str(k)] = true
		var depth := clampf(float(b.get("depth", 1.5)), 0.5, 4.0)
		var d_code := "10" if depth < 1.25 else "15"
		var slab_m := _balc_fin(str(b.get("slab", "cnc")))
		var rail_m := _rail_style(str(b.get("rail", "irn")))
		var is_porch := bool(b.get("porch", false))
		for k in skeys:
			var sk := str(k)
			if not seg_by_key.has(sk):
				continue
			var seg: Dictionary = seg_by_key[sk]
			var p2 := Vector2(seg.pos.x, seg.pos.y)
			var nrm: Vector2 = seg.normal
			var tan_v: Vector2 = seg.tangent
			var bxy := p2 + nrm * (depth * 0.5)
			if int(seg.floor) == 0 or is_porch:
				out.append({
					"key": "porch:%s" % sk,
					"model": "kit_plat_2x2_04_concrete",
					"pos": Vector3(snappedf(bxy.x, 1e-4), snappedf(bxy.y, 1e-4), float(seg.z)),
					"yaw": float(seg.yaw),
				})
				var step_xy := p2 + nrm * (depth + 0.5)
				out.append({
					"key": "porchstep:%s" % sk,
					"model": "kit_plat_1x1_02_concrete",
					"pos": Vector3(snappedf(step_xy.x, 1e-4), snappedf(step_xy.y, 1e-4), float(seg.z)),
					"yaw": float(seg.yaw),
				})
			else:
				var seg_w := int(round(float(seg.length)))
				var bc_w := 4 if seg_w >= 4 else (2 if seg_w >= 2 else 1)
				out.append({
					"key": "bal:%s:slab" % sk,
					"model": "kit_bld_bc_%d_%s_%s" % [bc_w, d_code, slab_m],
					"pos": Vector3(snappedf(bxy.x, 1e-4), snappedf(bxy.y, 1e-4), float(seg.z)),
					"yaw": float(seg.yaw),
				})
				var front_xy := p2 + nrm * depth
				out.append({
					"key": "bal:%s:railF" % sk,
					"model": "kit_bld_rl_%s_%s" % [rail_m, _rail_len_code(str(seg.len_code))],
					"pos": Vector3(snappedf(front_xy.x, 1e-4), snappedf(front_xy.y, 1e-4), float(seg.z)),
					"yaw": float(seg.yaw),
				})
				# Cut side railings where contiguous balcony segments meet
				var left_cont := false
				var right_cont := false
				for ok in b_set:
					if ok == sk or not seg_by_key.has(ok):
						continue
					var oseg: Dictionary = seg_by_key[ok]
					if int(oseg.floor) != int(seg.floor):
						continue
					if Vector2(seg.ends[0]).distance_to(oseg.ends[1]) < 0.35:
						left_cont = true
					if Vector2(seg.ends[1]).distance_to(oseg.ends[0]) < 0.35:
						right_cont = true
				if not left_cont:
					var lxy: Vector2 = Vector2(seg.ends[0]) + nrm * (depth * 0.5)
					out.append({
						"key": "bal:%s:railL" % sk,
						"model": "kit_bld_rl_%s_%s" % [rail_m, d_code],
						"pos": Vector3(snappedf(lxy.x, 1e-4), snappedf(lxy.y, 1e-4), float(seg.z)),
						"yaw": fposmod(float(seg.yaw) - 90.0, 360.0),
					})
					out.append({
						"key": "bal:%s:postL" % sk,
						"model": "kit_bld_rp_%s" % rail_m,
						"pos": Vector3(snappedf(Vector2(seg.ends[0]).x + nrm.x * depth, 1e-4), snappedf(Vector2(seg.ends[0]).y + nrm.y * depth, 1e-4), float(seg.z)),
						"yaw": float(seg.yaw),
					})
				if not right_cont:
					var rxy: Vector2 = Vector2(seg.ends[1]) + nrm * (depth * 0.5)
					out.append({
						"key": "bal:%s:railR" % sk,
						"model": "kit_bld_rl_%s_%s" % [rail_m, d_code],
						"pos": Vector3(snappedf(rxy.x, 1e-4), snappedf(rxy.y, 1e-4), float(seg.z)),
						"yaw": fposmod(float(seg.yaw) + 90.0, 360.0),
					})
					out.append({
						"key": "bal:%s:postR" % sk,
						"model": "kit_bld_rp_%s" % rail_m,
						"pos": Vector3(snappedf(Vector2(seg.ends[1]).x + nrm.x * depth, 1e-4), snappedf(Vector2(seg.ends[1]).y + nrm.y * depth, 1e-4), float(seg.z)),
						"yaw": float(seg.yaw),
					})

	# 4. Fire escapes
	for fe_item in ext_d.get("fire_escapes", []):
		if not (fe_item is Dictionary):
			continue
		var fe: Dictionary = fe_item
		var sk := str(fe.get("segkey", ""))
		if not seg_by_key.has(sk):
			continue
		var seg: Dictionary = seg_by_key[sk]
		var w_code := str(fe.get("width", "2m"))
		var fe_w := 4 if int(w_code) >= 4 else 2
		var fe_hk := _h_short(str(seg.height_key))
		var p2 := Vector2(seg.pos.x, seg.pos.y)
		var nrm: Vector2 = seg.normal
		var tan_v: Vector2 = seg.tangent
		var fxy := p2 + nrm * 0.15
		var fpos := Vector3(snappedf(fxy.x, 1e-4), snappedf(fxy.y, 1e-4), float(seg.z))
		out.append({"key": "fe:%s:fel" % sk, "model": "kit_bld_fel_%d" % fe_w, "pos": fpos, "yaw": float(seg.yaw)})
		out.append({"key": "fe:%s:feb" % sk, "model": "kit_bld_feb", "pos": fpos, "yaw": float(seg.yaw)})
		if int(seg.floor) > 0:
			var sxy := p2 + nrm * 0.75 + tan_v * 0.25
			var spos := Vector3(snappedf(sxy.x, 1e-4), snappedf(sxy.y, 1e-4), snappedf(float(seg.z) - h_m, 1e-4))
			out.append({"key": "fe:%s:fes" % sk, "model": "kit_bld_fes_%s" % fe_hk, "pos": spos, "yaw": fposmod(float(seg.yaw) + 90.0, 360.0)})
		if int(seg.floor) == 1:
			out.append({"key": "fe:%s:fed" % sk, "model": "kit_bld_fed", "pos": Vector3(snappedf((fxy + nrm * 1.15).x, 1e-4), snappedf((fxy + nrm * 1.15).y, 1e-4), 0.0), "yaw": float(seg.yaw)})

	# 5. Roof (flat extras or pitched)
	var roof_cfg: Dictionary = ext_d.get("roof", {})
	var roof_kind := str(roof_cfg.get("kind", "flat"))
	var roof_z := (doc.upper_floor_z() + h_m) if doc.upper_floor_z() > 0.0 else h_m
	var top_floor := 1 if doc.upper_floor_z() > 0.0 else 0

	if roof_kind != "" and roof_kind != "flat":
		var rcheck := roof_rects_from_doc(doc)
		if not rcheck.ok:
			warnings.append(str(rcheck.err))
		else:
			var infill := str(roof_cfg.get("infill", "match"))
			if infill == "match":
				# The most common finish on the top floor's walls.
				var tally := {}
				for sg in segs:
					if int(sg.floor) == top_floor and not bool(sg.is_diag):
						var st0 := str((seg_cfgs.get(sg.segkey, {}) as Dictionary).get("style", def_style))
						tally[st0] = int(tally.get(st0, 0)) + 1
				var best := def_style
				for st0 in tally:
					if int(tally[st0]) > int(tally.get(best, 0)):
						best = st0
				infill = match_gable_fin(best)
				if legacy_roofs and infill == "shl":
					infill = "plsw"
			var pr := pitched_pieces_multi(rcheck.rects, roof_kind, str(roof_cfg.get("mat", "slate")), infill, roof_z) if legacy_roofs else pitched_roof(rcheck.rects, roof_kind, str(roof_cfg.get("mat", "slate")), infill, roof_z, str(roof_cfg.get("overhang", "2")))
			if not pr.ok:
				warnings.append(str(pr.err))
			else:
				for p in pr.pieces:
					out.append(p)
			if pr.ok and not legacy_roofs:
				# The roof sits on top of the walls: cover the parapet band so no dark strip shows.
				for seg in segs:
					if int(seg.floor) != top_floor or bool(seg.is_diag):
						continue
					var sk2: String = seg.segkey
					var st2 := str((seg_cfgs.get(sk2, {}) as Dictionary).get("style", def_style))
					var ls2 := _len_short(str(seg.len_code))
					if not (ls2 in ["4", "2", "1", "05", "025"]):
						continue
					var cover := "kit_bld_qp_%s" % ls2
					if st2 != "" and st2 != "plst" and not BuildKitExtTex.is_mural(st2):
						cover = "kit_bld_pe_%s_%s" % [ls2, st2]
					out.append({"key": "roof:pc:%s" % sk2, "model": cover, "pos": Vector3(seg.pos.x, seg.pos.y, snappedf(float(seg.z) + h_m + SLAB, 1e-4)), "yaw": float(seg.yaw)})
				for c in outer_corners(doc, segs):
					if int(c.floor) != top_floor:
						continue
					var cp: Vector3 = c.pos
					out.append({"key": "roof:pcc:%.2f:%.2f" % [cp.x, cp.y], "model": "kit_bld_qpc", "pos": Vector3(cp.x, cp.y, snappedf(float(c.z) + h_m + SLAB, 1e-4)), "yaw": float(c.yaw)})
			if pr.ok:
				for i in doc.slots.size():
					var rm := str(doc.slots[i].get("model", ""))
					if rm.begins_with("kit_bld_roof") or rm.begins_with("kit_bld_rf_") or rm.begins_with("bld_roof"):
						if rm.begins_with("kit_bld_roof_tri"):
							var rp: Array = doc.slots[i].get("position", [0.0, 0.0, 0.0])
							var rpt := Vector2(float(rp[0]), float(rp[1]))
							var inside_wing := false
							for wr in rcheck.rects:
								if (wr as Rect2).grow(0.1).has_point(rpt):
									inside_wing = true
									break
							if not inside_wing:
								continue
						hide_shells.append(i)
	else:
		# Flat roof extras: hatch, deck, rail, bulkhead
		var hatch: Variant = roof_cfg.get("hatch", null)
		if (hatch is Dictionary and not (hatch as Dictionary).is_empty()) or (hatch is bool and hatch):
			var h_pos := Vector2.ZERO
			if hatch is Dictionary and (hatch as Dictionary).has("pos"):
				var hp: Array = (hatch as Dictionary).pos
				h_pos = Vector2(float(hp[0]), float(hp[1]))
			var best_roof := -1
			var best_dist := INF
			for i in doc.slots.size():
				var rm := str(doc.slots[i].get("model", ""))
				if rm.begins_with("kit_bld_roof") or rm.begins_with("bld_roof"):
					var rp: Array = doc.slots[i].get("position", [0.0, 0.0, 0.0])
					var d := Vector2(float(rp[0]), float(rp[1])).distance_to(h_pos)
					if d < best_dist:
						best_dist = d
						best_roof = i
			if best_roof >= 0:
				hide_shells.append(best_roof)
				var rp: Array = doc.slots[best_roof].get("position", [0.0, 0.0, 0.0])
				h_pos = Vector2(float(rp[0]), float(rp[1]))
			var h_key := "3" if is_equal_approx(h_m, 3.0) else "4"
			out.append({
				"key": "roof:hatch",
				"model": "kit_bld_rfh_%s" % h_key,
				"pos": Vector3(snappedf(h_pos.x, 1e-4), snappedf(h_pos.y, 1e-4), snappedf(roof_z - h_m, 1e-4)),
				"yaw": 0.0,
			})
		var deck := str(roof_cfg.get("deck", ""))
		if deck != "":
			var d_fin := _deck_fin(deck)
			for i in doc.slots.size():
				var rm := str(doc.slots[i].get("model", ""))
				if (rm == "kit_bld_roof_3m" or rm == "kit_bld_roof_4m" or rm == "bld_roof_4m" or rm == "kit_bld_rf_2m" or rm == "kit_bld_rf_1m") and not (i in hide_shells):
					var d_sz := 2 if rm == "kit_bld_rf_2m" else (1 if rm == "kit_bld_rf_1m" else 4)
					var rp: Array = doc.slots[i].get("position", [0.0, 0.0, 0.0])
					out.append({
						"key": "roof:deck:%d" % i,
						"model": "kit_bld_rd_%d_%s" % [d_sz, d_fin],
						"pos": Vector3(float(rp[0]), float(rp[1]), snappedf(roof_z + SLAB, 1e-4)),
						"yaw": 0.0,
					})
		var r_rail := str(roof_cfg.get("rail", ""))
		if r_rail != "":
			var r_st := _rail_style(r_rail)
			for seg in segs:
				if int(seg.floor) == top_floor:
					out.append({
						"key": "roof:rail:%s" % seg.segkey,
						"model": "kit_bld_rl_%s_%s" % [r_st, _rail_len_code(str(seg.len_code))],
						"pos": Vector3(seg.pos.x, seg.pos.y, snappedf(roof_z + SLAB, 1e-4)),
						"yaw": float(seg.yaw),
					})
		var bulkhead: Variant = roof_cfg.get("bulkhead", null)
		if (bulkhead is Dictionary and not (bulkhead as Dictionary).is_empty()) or (bulkhead is bool and bulkhead):
			var b_pos := Vector2.ZERO
			var b_yaw := 0.0
			if bulkhead is Dictionary:
				var bd: Dictionary = bulkhead
				if bd.has("pos"):
					var bp: Array = bd.pos
					b_pos = Vector2(float(bp[0]), float(bp[1]))
				b_yaw = float(bd.get("yaw", 0.0))
			out.append({
				"key": "roof:bulkhead",
				"model": "kit_bld_rbk",
				"pos": Vector3(snappedf(b_pos.x, 1e-4), snappedf(b_pos.y, 1e-4), snappedf(roof_z + SLAB, 1e-4)),
				"yaw": b_yaw,
			})
		var rlife: Variant = roof_cfg.get("life", null)
		if rlife is Dictionary and not (rlife as Dictionary).is_empty():
			var rl_d: Dictionary = rlife
			var lmodels: Array[String] = []
			if bool(rl_d.get("ac", false)):
				lmodels.append("prop_am_aircon_m_01a")
			if bool(rl_d.get("vents", false)):
				lmodels.append("prop_am_roof_vent_01b")
			if bool(rl_d.get("antennas", false)):
				lmodels.append("mint_security_antenna_01a")
			if not lmodels.is_empty():
				var rr_res := roof_rects_from_doc(doc)
				if rr_res.ok and not (rr_res.rects as Array).is_empty():
					var rect: Rect2 = (rr_res.rects as Array)[0]
					var dens := str(rl_d.get("density", "std"))
					var step := 4.5 if dens == "sparse" else (2.0 if dens == "dense" else 3.0)
					var lay := str(rl_d.get("layout", "edge"))
					var li := 0
					if lay == "row":
						var cy := rect.get_center().y
						var x := rect.position.x + 1.4
						while x <= rect.end.x - 1.2:
							out.append({"key": "roof:life:%d" % li, "model": lmodels[li % lmodels.size()], "pos": Vector3(snappedf(x, 1e-4), snappedf(cy, 1e-4), snappedf(roof_z + SLAB, 1e-4)), "yaw": 0.0})
							li += 1
							x += step
					else:
						var ir := rect.grow(-0.95)
						if ir.size.x > 0.4 and ir.size.y > 0.4:
							var edges := [
								[Vector2(ir.position.x, ir.position.y), Vector2(ir.end.x, ir.position.y), 0.0],
								[Vector2(ir.end.x, ir.position.y), Vector2(ir.end.x, ir.end.y), 90.0],
								[Vector2(ir.end.x, ir.end.y), Vector2(ir.position.x, ir.end.y), 180.0],
								[Vector2(ir.position.x, ir.end.y), Vector2(ir.position.x, ir.position.y), 270.0],
							]
							for ed_spec in edges:
								var pa: Vector2 = ed_spec[0]
								var pb: Vector2 = ed_spec[1]
								var elen := pa.distance_to(pb)
								var n_pts := maxi(1, int(floor(elen / step)))
								for k in n_pts:
									var pt := pa.lerp(pb, (float(k) + 0.5) / float(n_pts))
									out.append({"key": "roof:life:%d" % li, "model": lmodels[li % lmodels.size()], "pos": Vector3(snappedf(pt.x, 1e-4), snappedf(pt.y, 1e-4), snappedf(roof_z + SLAB, 1e-4)), "yaw": float(ed_spec[2])})
									li += 1

	var chimney := str(roof_cfg.get("chimney", ""))
	if chimney in ["brk", "stn"]:
		var rr_ch := roof_rects_from_doc(doc)
		if rr_ch.ok and not (rr_ch.rects as Array).is_empty():
			var cr: Rect2 = (rr_ch.rects as Array)[0]
			var cx := cr.position.x + minf(1.6, cr.size.x * 0.25)
			var cy := cr.get_center().y
			var cz := (roof_z + SLAB) if (roof_kind == "" or roof_kind == "flat") else (roof_z + 0.85)
			out.append({"key": "roof:chimney", "model": "kit_x_rt_chm_%s" % chimney, "pos": Vector3(snappedf(cx, 1e-4), snappedf(cy, 1e-4), snappedf(cz, 1e-4)), "yaw": 0.0})

	var rcrown: Variant = roof_cfg.get("crown", null)
	if rcrown is Dictionary and not (rcrown as Dictionary).is_empty() and (roof_kind == "" or roof_kind == "flat"):
		var rcd: Dictionary = rcrown
		var rr_cr := roof_rects_from_doc(doc)
		if rr_cr.ok and not (rr_cr.rects as Array).is_empty():
			var cr2: Rect2 = (rr_cr.rects as Array)[0]
			var cc := cr2.get_center()
			var rz := snappedf(roof_z + SLAB, 1e-4)
			if bool(rcd.get("pergola", false)):
				out.append({"key": "roof:crown:pg", "model": "kit_bld_cr_pg", "pos": Vector3(snappedf(cr2.position.x + minf(2.2, cr2.size.x * 0.35), 1e-4), snappedf(cc.y, 1e-4), rz), "yaw": 0.0})
			var bb := str(rcd.get("billboard", ""))
			if bb in ["pnk", "cyn", "yel"]:
				out.append({"key": "roof:crown:bb", "model": "kit_bld_cr_bb_%s" % bb, "pos": Vector3(snappedf(cc.x, 1e-4), snappedf(cr2.position.y + 0.35, 1e-4), rz), "yaw": 0.0})
			var sp := str(rcd.get("spire", ""))
			if sp in ["pnk", "cyn", "yel"]:
				out.append({"key": "roof:crown:sp", "model": "kit_bld_cr_sp_%s" % sp, "pos": Vector3(snappedf(cr2.end.x - minf(1.6, cr2.size.x * 0.25), 1e-4), snappedf(cc.y, 1e-4), rz), "yaw": 0.0})
			if bool(rcd.get("screen", false)):
				var sc_i := 0
				var x_sc := cr2.position.x + 2.0
				while x_sc <= cr2.end.x - 1.5:
					out.append({"key": "roof:crown:sc%d" % sc_i, "model": "kit_bld_cr_sc_4", "pos": Vector3(snappedf(x_sc, 1e-4), snappedf(cr2.end.y - 0.35, 1e-4), rz), "yaw": 0.0})
					sc_i += 1
					x_sc += 4.0

	# Rooftop styles (v3 roof archetypes and v4 roof parts), any number, packed side by side.
	var roof_models := []
	for pid in style_list(roof_cfg.get("arch3", null)):
		if BuildKitArchetypesV3.ARCHETYPES.has(pid) and bool(BuildKitArchetypesV3.ARCHETYPES[pid].get("roof", false)):
			roof_models.append("kit_bld_a3_" + pid)
	for pid in style_list(roof_cfg.get("arch4", null)):
		if BuildKitArchetypesV4.PARTS.has(pid) and bool(BuildKitArchetypesV4.PARTS[pid].get("roof", false)):
			roof_models.append("kit_bld_a4_" + pid)
	if not roof_models.is_empty():
		if roof_kind != "" and roof_kind != "flat":
			warnings.append("Rooftop styles need a flat roof.")
		else:
			var rr_st := roof_rects_from_doc(doc)
			if rr_st.ok and not (rr_st.rects as Array).is_empty():
				var packed := pack_roof(rr_st.rects, roof_models)
				for pl in packed.placed:
					var c: Vector2 = pl.pos
					out.append({"key": "roof:style:%s" % str(pl.model).trim_prefix("kit_bld_"), "model": pl.model,
							"pos": Vector3(snappedf(c.x, 1e-4), snappedf(c.y, 1e-4), snappedf(roof_z + SLAB, 1e-4)), "yaw": 0.0})
				for m in packed.skipped:
					warnings.append("No room left on the roof for %s." % str(m).trim_prefix("kit_bld_"))

	return {
		"pieces": out,
		"hide_shell_slots": hide_shells,
		"warnings": warnings,
		"dropped_segkeys": dropped_segkeys,
	}


## Returns any piece model names that do not exist in BuildKit.all_models().
static func validate_models_exist(pieces_list: Array) -> Array[String]:
	var valid := {}
	for m in BuildKit.all_models():
		valid[str(m)] = true
	var missing: Array[String] = []
	for p in pieces_list:
		if not (p is Dictionary):
			continue
		var m := str((p as Dictionary).get("model", ""))
		if m != "" and not valid.has(m) and not (m in missing) and not (m.begins_with("prop_") or m.begins_with("mint_") or m.begins_with("prefab_")):
			missing.append(m)
	return missing


static func _write_slot(s: Dictionary, piece: Dictionary) -> void:
	var p: Vector3 = piece.pos
	s["model"] = str(piece.model)
	s["position"] = [snappedf(p.x, 1e-4), snappedf(p.y, 1e-4), snappedf(p.z, 1e-4)]
	s["rotation"] = RoomDoc.yaw_q(deg_to_rad(float(piece.yaw)))
	s["scale"] = [1.0, 1.0]
	s["room"] = 0
	s["exterior"] = true


## Reconciles Exterior.pieces(doc) into doc.source["exterior_slots"] & doc.slots.
static func apply(doc: RoomDoc, save_files := false) -> Dictionary:
	var res := pieces(doc)
	var pcs: Array = res.pieces
	var hide_shells: Array = res.hide_shell_slots
	var ext_slots_in: Dictionary = doc.source.get("exterior_slots", {})
	var prev_hidden: Array = doc.source.get("exterior_hidden_shells", [])
	var changed := {}

	var wanted_keys := {}
	for p in pcs:
		wanted_keys[str(p.key)] = true

	var new_ext_slots := {}
	var matched := {}
	var used_slots := {}
	for k in ext_slots_in:
		var sk := str(k)
		var idx := int(ext_slots_in[k])
		if wanted_keys.has(sk) and idx >= 0 and idx < doc.slots.size():
			matched[sk] = idx
			used_slots[idx] = true

	# Collect reusable exterior slots (gone keys or hidden exterior slots)
	var reusable: Array[int] = []
	for k in ext_slots_in:
		var idx := int(ext_slots_in[k])
		if not used_slots.has(idx) and idx >= 0 and idx < doc.slots.size() and not (idx in reusable):
			reusable.append(idx)
	for i in doc.slots.size():
		if bool(doc.slots[i].get("exterior", false)) and not used_slots.has(i) and not (i in reusable):
			reusable.append(i)
	reusable.sort()

	var dropped_keys := []
	for k in ext_slots_in:
		if not wanted_keys.has(str(k)):
			dropped_keys.append(str(k))

	var appended := false
	for p in pcs:
		var pk := str(p.key)
		var idx := -1
		if matched.has(pk):
			idx = int(matched[pk])
		elif not reusable.is_empty():
			idx = reusable.pop_front()
		else:
			idx = doc.slots.size()
			doc.slots.append({"slot": idx})
			appended = true
		_write_slot(doc.slots[idx], p)
		if doc.edits.has(idx):
			var e: Dictionary = doc.edits[idx].duplicate()
			e.erase("hidden")
			if e.is_empty():
				doc.edits.erase(idx)
			else:
				doc.edits[idx] = e
		new_ext_slots[pk] = idx
		changed[idx] = true

	# Hide any leftover reusable exterior slots
	for idx in reusable:
		var e: Dictionary = doc.edits.get(idx, {}).duplicate()
		if not bool(e.get("hidden", false)):
			e["hidden"] = true
			doc.edits[idx] = e
		changed[idx] = true

	# Restore previously hidden shell slots that are no longer split/hatched
	for s_raw in prev_hidden:
		var s_idx := int(s_raw)
		if not (s_idx in hide_shells) and s_idx >= 0 and s_idx < doc.slots.size():
			if doc.edits.has(s_idx):
				var e: Dictionary = doc.edits[s_idx].duplicate()
				e.erase("hidden")
				if e.is_empty():
					doc.edits.erase(s_idx)
				else:
					doc.edits[s_idx] = e
				changed[s_idx] = true

	# Hide newly split/hatched shell slots
	for s_raw in hide_shells:
		var s_idx := int(s_raw)
		if s_idx >= 0 and s_idx < doc.slots.size():
			var e: Dictionary = doc.edits.get(s_idx, {}).duplicate()
			if not bool(e.get("hidden", false)):
				e["hidden"] = true
				doc.edits[s_idx] = e
				changed[s_idx] = true

	doc.n = doc.slots.size()
	doc.source["exterior_slots"] = new_ext_slots
	doc.source["exterior_hidden_shells"] = hide_shells

	if save_files or appended:
		var it_path := doc.work.path_join("interior.json")
		var it: Variant = RoomDoc.read_json(it_path, {})
		if it is Dictionary:
			(it as Dictionary)["slots"] = doc.slots
			RoomDoc.write_json(it_path, it)
		doc.save_source()
		if save_files:
			doc.save_layout()

	var changed_list: Array[int] = []
	for idx in changed:
		changed_list.append(int(idx))
	changed_list.sort()

	return {
		"dropped": maxi(dropped_keys.size(), (res.dropped_segkeys as Array).size()),
		"dropped_keys": dropped_keys,
		"dropped_segkeys": res.dropped_segkeys,
		"total_pieces": pcs.size(),
		"changed_slots": changed_list,
	}


## Collects night lights {world, rgb, range, intensity, night_only: true, slot} for spawns.json.
static func lights_for_spawns(doc: RoomDoc) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var fr := _frame(doc)

	# 1. Neon sign letter groups (kit_x_lt_*n* with glows_night != false, ~1 light per 1m of text)
	var neon_groups := {}
	var ungrouped_neons: Array[Dictionary] = []
	for i in doc.n:
		var st := doc.state(i)
		if st.hidden:
			continue
		var m := str(st.model)
		if not (m.begins_with("kit_x_lt_") and m.contains("n")):
			continue
		var e: Dictionary = doc.edits.get(i, {})
		if e.has("glows_night") and not bool(e.get("glows_night")):
			continue
		var p: Array = st.position
		var p3 := Vector3(float(p[0]), float(p[1]), float(p[2]))
		var rgb: Array = e.get("sign_meta", {}).get("rgb", [255, 110, 190]) if e.get("sign_meta") is Dictionary else [255, 110, 190]
		var grp := str(e.get("group", ""))
		if grp != "":
			if not neon_groups.has(grp):
				neon_groups[grp] = []
			neon_groups[grp].append({"slot": i, "pos": p3, "rgb": rgb})
		else:
			ungrouped_neons.append({"slot": i, "pos": p3, "rgb": rgb})

	for grp in neon_groups:
		var items: Array = neon_groups[grp]
		var last_pos := Vector3(INF, INF, INF)
		for item in items:
			var pos: Vector3 = item.pos
			if pos.distance_to(last_pos) >= 0.95:
				out.append({
					"world": _to_world(fr, [pos.x, pos.y, pos.z]),
					"rgb": item.rgb,
					"range": 6.0,
					"intensity": 1.5,
					"night_only": true,
					"slot": int(item.slot),
				})
				last_pos = pos
	var last_ungrouped := Vector3(INF, INF, INF)
	for item in ungrouped_neons:
		var pos: Vector3 = item.pos
		if pos.distance_to(last_ungrouped) >= 0.95:
			out.append({
				"world": _to_world(fr, [pos.x, pos.y, pos.z]),
				"rgb": item.rgb,
				"range": 6.0,
				"intensity": 1.5,
				"night_only": true,
				"slot": int(item.slot),
			})
			last_ungrouped = pos

	# 2. Lit windows from doc.source["exterior"]
	var ext: Variant = doc.source.get("exterior", {})
	if ext is Dictionary and not (ext as Dictionary).is_empty():
		var seg_cfgs: Dictionary = (ext as Dictionary).get("segments", {})
		for seg in segments(doc):
			var scfg: Dictionary = seg_cfgs.get(seg.segkey, {})
			var seg_lit := bool(scfg.get("lit", false))
			var bays: Array = scfg.get("bays", [])
			if not bays.is_empty():
				for b_item in bays:
					if not (b_item is Dictionary):
						continue
					var bd: Dictionary = b_item
					if str(bd.get("kind", "")) == "shop":
						var h_m := 4.0 if str(seg.height_key).begins_with("4") else 3.0
						var met := BuildKitShop.shop_metrics(float(seg.length), h_m)
						if bool(bd.get("soffit", true)):
							var sxy := Vector2(seg.pos.x, seg.pos.y) + Vector2(seg.normal) * 0.25
							out.append({
								"world": _to_world(fr, [sxy.x, sxy.y, float(seg.z) + float(met.head) - 0.05]),
								"rgb": [255, 225, 175],
								"range": 4.5,
								"intensity": 1.0,
								"night_only": true,
								"slot": int(seg.slot),
							})
						if bool(bd.get("fake_int", false)):
							var fxy := Vector2(seg.pos.x, seg.pos.y) - Vector2(seg.normal) * 0.70
							out.append({
								"world": _to_world(fr, [fxy.x, fxy.y, float(seg.z) + 1.6]),
								"rgb": [255, 210, 150],
								"range": 5.0,
								"intensity": 1.3,
								"night_only": true,
								"slot": int(seg.slot),
							})
						continue
					if str(bd.get("kind", "")) == "diner" and bool(bd.get("marquee", true)):
						var dxy := Vector2(seg.pos.x, seg.pos.y) + Vector2(seg.normal) * 0.85
						out.append({"world": _to_world(fr, [dxy.x, dxy.y, float(seg.z) + 2.55]), "rgb": [255, 120, 200], "range": 6.0, "intensity": 1.4, "night_only": true, "slot": int(seg.slot)})
						continue
					if seg_lit or bool(bd.get("lit", false)):
						var at := float(bd.get("at", 0.0))
						var xy := Vector2(seg.pos.x, seg.pos.y) + Vector2(seg.tangent) * at + Vector2(seg.normal) * 0.3
						out.append({
							"world": _to_world(fr, [xy.x, xy.y, float(seg.z) + 1.4]),
							"rgb": [255, 210, 150],
							"range": 5.0,
							"intensity": 1.2,
							"night_only": true,
							"slot": int(seg.slot),
						})
			elif seg_lit:
				var xy := Vector2(seg.pos.x, seg.pos.y) + Vector2(seg.normal) * 0.3
				out.append({
					"world": _to_world(fr, [xy.x, xy.y, float(seg.z) + 1.4]),
					"rgb": [255, 210, 150],
					"range": 5.0,
					"intensity": 1.2,
					"night_only": true,
					"slot": int(seg.slot),
				})

	# 3. Lamp props with glows_night: true in doc.edits[slot]
	for i in doc.n:
		var e: Dictionary = doc.edits.get(i, {})
		if not bool(e.get("glows_night", false)):
			continue
		var st := doc.state(i)
		if st.hidden:
			continue
		var m := str(st.model)
		if m.begins_with("kit_x_lt_") and m.contains("n"):
			continue
		var p: Array = st.position
		out.append({
			"world": _to_world(fr, [p[0], p[1], p[2]]),
			"rgb": [255, 220, 170],
			"range": 7.0,
			"intensity": 1.5,
			"night_only": true,
			"slot": i,
		})

	return out


# ================================================================== pitched roofs, version 2
# Continuous slopes from BuildKitRoof pieces: the eave sits on top of the walls (the parapet is
# covered), slopes run past the walls as an eave and rake overhang with fascia and soffit, hips
# are mitred with triangles, wings sharing an edge are merged, and a narrower wing that butts
# into a wider one runs its roof into it so the slopes meet in proper valleys.

static func _yaw_rise(d: Vector2) -> float:
	return fposmod(rad_to_deg(atan2(-d.x, d.y)), 360.0)


static func _yaw_out(o: Vector2) -> float:
	return fposmod(rad_to_deg(atan2(o.x, -o.y)), 360.0)


static func _chunks(len_m: float) -> Array:
	# Split a length (a multiple of 0.25 m) into 4/2/1/0.5/0.25 m pieces.
	var out := []
	var rem := snappedf(len_m, 0.25)
	for l in BuildKitRoof.LENS:
		var L: float = l[1]
		while rem >= L - 1e-4:
			out.append(l)
			rem = snappedf(rem - L, 0.0001)
	return out


## Merges wings that share a whole edge into one longer wing (span stays <= 16 m).
static func merge_roof_wings(rects: Array[Rect2]) -> Array[Rect2]:
	var list: Array[Rect2] = rects.duplicate()
	var merged := true
	while merged:
		merged = false
		for i in list.size():
			for j in range(i + 1, list.size()):
				var a := list[i]
				var b := list[j]
				var u := a.merge(b)
				if absf(u.get_area() - a.get_area() - b.get_area()) > 0.01:
					continue
				if minf(u.size.x, u.size.y) > 16.01:
					continue
				list[i] = u
				list.remove_at(j)
				merged = true
				break
			if merged:
				break
	return list


static func _touch_cover(rects: Array[Rect2], self_i: int, axis: int, line: float, outward: float, lo: float, hi: float) -> Array:
	# Other wings touching the line `axis = line` on the outward side: [[from, to, index], ...]
	var out := []
	for j in rects.size():
		if j == self_i:
			continue
		var r := rects[j]
		var near := (r.position[axis] if outward > 0 else r.end[axis])
		if absf(near - line) > 0.01:
			continue
		var o := 1 - axis
		var f := maxf(lo, r.position[o])
		var t := minf(hi, r.end[o])
		if t - f > 0.01:
			out.append([f, t, j])
	return out


static func _subtract(lo: float, hi: float, cuts: Array) -> Array:
	var segs := [[lo, hi]]
	for c in cuts:
		var nxt := []
		for s in segs:
			var a: float = s[0]
			var b: float = s[1]
			var c0: float = c[0]
			var c1: float = c[1]
			if c1 <= a or c0 >= b:
				nxt.append(s)
				continue
			if c0 > a:
				nxt.append([a, c0])
			if c1 < b:
				nxt.append([c1, b])
		segs = nxt
	return segs


## True when wing wi, with its ridge along x (or y), has an end fully covered by another wing at
## least as wide as its span: the wing can run into that one.
static func _wing_end_joined(rects: Array[Rect2], wi: int, ridge_x: bool) -> bool:
	var R := rects[wi]
	var ax := 0 if ridge_x else 1
	var bx := 1 - ax
	var span := R.size[bx]
	if int(round(span)) % 2 != 0 or span < 1.99 or span > 16.01:
		return false
	for e in 2:
		var line: float = R.position[ax] if e == 0 else R.end[ax]
		var cov := _touch_cover(rects, wi, ax, line, -1.0 if e == 0 else 1.0, R.position[bx], R.end[bx])
		for c in cov:
			var other := rects[int(c[2])]
			if float(c[0]) <= R.position[bx] + 0.01 and float(c[1]) >= R.end[bx] - 0.01 and minf(other.size.x, other.size.y) >= span - 0.01:
				return true
	return false


## A point on another wing's edge that is not one of its corners (where a valley forms).
static func _is_inner_corner(rects: Array[Rect2], wi: int, p: Vector2) -> bool:
	for j in rects.size():
		if j == wi:
			continue
		var r := rects[j]
		if not r.grow(0.01).has_point(p):
			continue
		for c in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
			if p.distance_to(c) < 0.02:
				return false
		return true
	return false


static func _point_on_other_wing(rects: Array[Rect2], wi: int, p: Vector2) -> bool:
	for j in rects.size():
		if j != wi and rects[j].grow(0.01).has_point(p):
			return true
	return false


static func pitched_roof(rects_in: Array[Rect2], kind: String, mat: String, infill: String, roof_z: float, overhang := "2") -> Dictionary:
	var k := kind.to_lower()
	if not (k in ["gable", "hip", "shed"]):
		return {"ok": false, "err": "Unknown pitched roof kind: %s" % kind, "pieces": []}
	var rects := merge_roof_wings(rects_in)
	var m := _roof_mat(mat)
	var fin := _gable_fin(infill)
	var oc := overhang if BuildKitRoof.OVERHANGS.has(overhang) else "2"
	var dov: float = BuildKitRoof.OVERHANGS[oc]
	var t := BuildKitRoof.tan_p()
	var wall_top := roof_z + SLAB + PARAPET
	var z_e := wall_top + WALL_T * t + 0.06
	var out: Array[Dictionary] = []
	var emit := func(key: String, model: String, p: Vector2, z: float, yaw: float) -> void:
		out.append({"key": "roof:" + key, "model": model, "pos": Vector3(snappedf(p.x, 1e-4), snappedf(p.y, 1e-4), snappedf(z, 1e-4)), "yaw": snappedf(yaw, 0.01)})

	# A shed roof rises the same way on every wing where it can (the main wing's direction).
	var shed_axis := -1
	if k == "shed" and not rects.is_empty():
		var big := 0
		for i in rects.size():
			if rects[i].get_area() > rects[big].get_area():
				big = i
		shed_axis = 1 if rects[big].size.x >= rects[big].size.y else 0

	for wi in rects.size():
		var R := rects[wi]
		var w := snappedf(R.size.x, 0.01)
		var dd := snappedf(R.size.y, 0.01)
		var along_x := w >= dd
		if k != "shed":
			# Turn the ridge so this wing runs INTO a neighbour it meets (a real valley and a
			# continuing ridge) rather than butting a whole hip roof against it.
			var jx := _wing_end_joined(rects, wi, true)
			var jy := _wing_end_joined(rects, wi, false)
			if jx != jy:
				along_x = jx
		if k == "shed" and shed_axis >= 0:
			var span_axis_ok := (R.size.y if shed_axis == 1 else R.size.x) <= 16.01
			if span_axis_ok:
				along_x = shed_axis == 1
		var ax := 0 if along_x else 1        # ridge axis
		var bx := 1 - ax                     # span axis
		var A := Vector2(1, 0) if along_x else Vector2(0, 1)
		var B := Vector2(0, 1) if along_x else Vector2(1, 0)
		var a0: float = R.position[ax]
		var a1: float = R.end[ax]
		var b0: float = R.position[bx]
		var b1: float = R.end[bx]
		var span_i := int(round(b1 - b0))
		if span_i < 2 or span_i > 16 or span_i % 2 != 0:
			return {"ok": false, "err": "Pitched roof wing needs an even width of 2 to 16 m (this one is %d m)." % span_i, "pieces": []}
		var hs := span_i / 2
		var P := func(a: float, b: float) -> Vector2: return A * a + B * b
		var tag := "w%d:" % wi

		# Which ends run into a wider wing (no gable there; the slopes continue into it).
		var ext := [0.0, 0.0]        # extra length at each end
		var joined := [false, false]
		for e in 2:
			var line := a0 if e == 0 else a1
			var outward := -1.0 if e == 0 else 1.0
			var cov := _touch_cover(rects, wi, ax, line, outward, b0, b1)
			var full := false
			for c in cov:
				var other := rects[int(c[2])]
				if float(c[0]) <= b0 + 0.01 and float(c[1]) >= b1 - 0.01 and minf(other.size.x, other.size.y) >= float(span_i) - 0.01:
					full = true
			if full and k != "shed":
				joined[e] = true
				ext[e] = float(hs)
			elif not cov.is_empty() and k == "shed":
				joined[e] = true
		var rake := [0.0 if joined[0] else dov, 0.0 if joined[1] else dov]
		if k == "hip":
			rake = [ext[0], ext[1]]
		else:
			rake = [ext[0] if joined[0] else dov, ext[1] if joined[1] else dov]

		var sides := [0, 1] if k != "shed" else [0]
		var rows := hs if k != "shed" else span_i

		# --- main slopes
		for s in sides:
			var dvec := B if s == 0 else -B
			var yaw := _yaw_rise(dvec)
			var bedge := b0 if s == 0 else b1
			for r in rows:
				var z := z_e + float(r) * t
				var lo := a0 - float(rake[0])
				var hi := a1 + float(rake[1])
				if k == "hip":
					if not joined[0]:
						lo = a0 + float(r) + 1.0
					if not joined[1]:
						hi = a1 - float(r) - 1.0
				var bpos := bedge + (float(r) if s == 0 else -float(r))
				var cur := lo
				for c in _chunks(maxf(0.0, hi - lo)):
					var L: float = c[1]
					emit.call(tag + "s%d:r%d:%.2f" % [s, r, cur], "kit_bld_qs_%s_%s" % [c[0], m], P.call(cur + L * 0.5, bpos), z, yaw)
					cur += L
				if k == "hip":
					# Mitred corners: a triangle at each free end of the row.
					for e in 2:
						if joined[e]:
							continue
						var ea := (a0 + float(r)) if e == 0 else (a1 - float(r))
						var inward_a := 1.0 if e == 0 else -1.0
						var pa: Vector2 = P.call(ea, bpos)
						var pb: Vector2 = P.call(ea + inward_a, bpos)
						var top := pb + dvec
						out.append(_hip_tri(tag + "t%d%d:r%d" % [s, e, r], pa, pb, top, dvec, z, m))
						# One continuous hip cap per hip, from the eave corner to the ridge; none on a
						# corner that sits against another wing (that slope carries on there).
						if r == 0 and not _point_on_other_wing(rects, wi, pa):
							var diag := (A * inward_a + dvec).normalized()
							emit.call(tag + "h%d%d" % [s, e], "kit_bld_qhc%s_%d_%s" % [oc, clampi(hs, 1, 8), m], pa, z, fposmod(rad_to_deg(atan2(diag.y, diag.x)) - 45.0, 360.0))
			# Eave strip and fascia along this side, minus stretches covered by other wings.
			var eb := bedge
			var eout := -1.0 if s == 0 else 1.0
			var cuts := []
			for c in _touch_cover(rects, wi, bx, eb, eout, a0 - dov, a1 + dov):
				cuts.append([float(c[0]) - dov, float(c[1]) + dov])
			var elo := a0 - (0.0 if joined[0] else dov)
			var ehi := a1 + (0.0 if joined[1] else dov)
			# On a hip the tiles stop at the wall corners; a mitred corner piece fills the square
			# beyond, so the two overhangs never overlap. The fascia still runs the full length.
			var tlo := a0 if (k == "hip" and not joined[0]) else elo
			var thi := a1 if (k == "hip" and not joined[1]) else ehi
			for segm in _subtract(elo, ehi, cuts):
				var cur: float = snappedf(segm[0], 0.25)
				for c in _chunks(float(segm[1]) - cur):
					var L: float = c[1]
					emit.call(tag + "f%d:%.2f" % [s, cur], "kit_bld_qf%s_%s" % [oc, c[0]], P.call(cur + L * 0.5, eb), z_e, yaw)
					cur += L
			for segm in _subtract(tlo, thi, cuts):
				var cur: float = snappedf(segm[0], 0.25)
				for c in _chunks(float(segm[1]) - cur):
					var L: float = c[1]
					emit.call(tag + "e%d:%.2f" % [s, cur], "kit_bld_qe%s_%s_%s" % [oc, c[0], m], P.call(cur + L * 0.5, eb), z_e, yaw)
					cur += L
			if k == "hip":
				for e in 2:
					if joined[e]:
						continue
					var cp: Vector2 = P.call(a0 if e == 0 else a1, eb)
					if _point_on_other_wing(rects, wi, cp):
						continue
					var oa: Vector2 = -A if e == 0 else A
					var xd := Vector2(dvec.y, -dvec.x)
					var cs := "l" if oa.dot(xd) < 0.0 else "r"
					emit.call(tag + "ec%d%d" % [s, e], "kit_bld_qec%s%s_%s" % [oc, cs, m], cp, z_e, yaw)
					emit.call(tag + "fc%d%d" % [s, e], "kit_bld_qfc%s%s" % [oc, cs], cp, z_e, yaw)

		# --- hip end slopes
		if k == "hip":
			for e in 2:
				if joined[e]:
					continue
				var dvec := A if e == 0 else -A
				var yaw := _yaw_rise(dvec)
				var aedge := a0 if e == 0 else a1
				for r in hs:
					var z := z_e + float(r) * t
					var apos := aedge + (float(r) if e == 0 else -float(r))
					var lo := b0 + float(r) + 1.0
					var hi := b1 - float(r) - 1.0
					var cur := lo
					for c in _chunks(maxf(0.0, hi - lo)):
						var L: float = c[1]
						emit.call(tag + "x%d:r%d:%.2f" % [e, r, cur], "kit_bld_qs_%s_%s" % [c[0], m], P.call(apos, cur + L * 0.5), z, yaw)
						cur += L
					for s in 2:
						var eb := (b0 + float(r)) if s == 0 else (b1 - float(r))
						var inward_b := 1.0 if s == 0 else -1.0
						var pa: Vector2 = P.call(apos, eb)
						var pb: Vector2 = P.call(apos, eb + inward_b)
						out.append(_hip_tri(tag + "u%d%d:r%d" % [e, s, r], pa, pb, pb + dvec, dvec, z, m))
				var cuts := []
				for c in _touch_cover(rects, wi, ax, aedge, -1.0 if e == 0 else 1.0, b0 - dov, b1 + dov):
					cuts.append([float(c[0]) - dov, float(c[1]) + dov])
				for segm in _subtract(b0 - dov, b1 + dov, cuts):
					var cur: float = snappedf(segm[0], 0.25)
					for c in _chunks(float(segm[1]) - cur):
						var L: float = c[1]
						emit.call(tag + "ef%d:%.2f" % [e, cur], "kit_bld_qf%s_%s" % [oc, c[0]], P.call(aedge, cur + L * 0.5), z_e, yaw)
						cur += L
				# Tiles only between the wall corners (the corner squares come from the side eaves).
				for segm in _subtract(b0, b1, cuts):
					var cur: float = snappedf(segm[0], 0.25)
					for c in _chunks(float(segm[1]) - cur):
						var L: float = c[1]
						emit.call(tag + "ee%d:%.2f" % [e, cur], "kit_bld_qe%s_%s_%s" % [oc, c[0], m], P.call(aedge, cur + L * 0.5), z_e, yaw)
						cur += L

		# --- valleys where this wing runs into a wider one (gable and hip): one continuous board
		# per inner corner, from the eave up to this wing's ridge.
		if k != "shed":
			for e in 2:
				if not joined[e]:
					continue
				var o := A if e == 1 else -A
				var aline := a1 if e == 1 else a0
				for s in 2:
					var dvec := B if s == 0 else -B
					var bedge := b0 if s == 0 else b1
					var vp: Vector2 = P.call(aline, bedge)
					if not _is_inner_corner(rects, wi, vp):
						continue      # flush with the other wing's end: one plane, no valley
					var diag := (dvec + o).normalized()
					emit.call(tag + "v%d%d" % [e, s], "kit_bld_qvl%s_%d_%s" % [oc, clampi(hs, 1, 8), m], P.call(aline, bedge), z_e, fposmod(rad_to_deg(atan2(diag.y, diag.x)) - 45.0, 360.0))

		# --- ridge cap
		if k != "shed":
			var rlo := a0 - float(rake[0])
			var rhi := a1 + float(rake[1])
			if k == "hip":
				rlo = a0 - ext[0] if joined[0] else a0 + float(hs)
				rhi = a1 + ext[1] if joined[1] else a1 - float(hs)
			var cur := rlo
			for c in _chunks(maxf(0.0, rhi - rlo)):
				var L: float = c[1]
				emit.call(tag + "rr:%.2f" % cur, "kit_bld_qr_%s_%s" % [c[0], m], P.call(cur + L * 0.5, b0 + float(hs)), z_e + float(hs) * t, _yaw_rise(B))
				cur += L

		# --- gable ends: wall infill and rake boards
		if k == "gable":
			for e in 2:
				if joined[e]:
					continue
				var o := -A if e == 0 else A
				var aedge := a0 if e == 0 else a1
				emit.call(tag + "g%d" % e, "kit_bld_qg_%d_%s" % [span_i, fin], P.call(aedge, b0 + float(hs)), wall_top, _yaw_out(o))
				# The board's outer face is flush with the tile edge and the fascia ends.
				var arake := aedge + (o.x + o.y) * (dov - 0.03)
				for s in 2:
					var dvec := B if s == 0 else -B
					var bedge := b0 if s == 0 else b1
					for r in hs:
						var bpos := bedge + (float(r) if s == 0 else -float(r))
						emit.call(tag + "b%d%d:r%d" % [e, s, r], "kit_bld_qb", P.call(arake, bpos), z_e + float(r) * t, _yaw_rise(dvec))
					emit.call(tag + "be%d%d" % [e, s], "kit_bld_qb%s" % oc, P.call(arake, bedge), z_e, _yaw_rise(dvec))

		# --- shed: high edge, end walls, rake boards
		if k == "shed":
			var dvec := B
			var z_hi := z_e + float(span_i) * t
			var hi_cov := _touch_cover(rects, wi, bx, b1, 1.0, a0, a1)
			var cuts := []
			for c in hi_cov:
				cuts.append([float(c[0]), float(c[1])])
			for segm in _subtract(a0 - float(rake[0]), a1 + float(rake[1]), cuts):
				var cur: float = snappedf(segm[0], 0.25)
				for c in _chunks(float(segm[1]) - cur):
					var L: float = c[1]
					var pp: Vector2 = P.call(cur + L * 0.5, b1)
					emit.call(tag + "uh:%.2f" % cur, "kit_bld_qu%s_%s_%s" % [oc, c[0], m], pp, z_hi, _yaw_rise(dvec))
					emit.call(tag + "fh:%.2f" % cur, "kit_bld_qf%s_%s" % [oc, c[0]], pp, z_hi + 2.0 * dov * t, _yaw_rise(-dvec))
					cur += L
			# High-side wall from the wall top up to the roof.
			for segm in _subtract(a0, a1, cuts):
				var cur: float = segm[0]
				for c in _chunks(float(segm[1]) - cur):
					var L: float = c[1]
					if L < 1.0:
						cur += L
						continue
					emit.call(tag + "k:%.2f" % cur, "kit_bld_qk_%d_%s_%s" % [span_i, c[0], fin], P.call(cur + L * 0.5, b1), wall_top, _yaw_out(B))
					cur += L
			for e in 2:
				if joined[e]:
					continue
				var o := -A if e == 0 else A
				var aedge := a0 if e == 0 else a1
				var yaw_o := _yaw_out(o)
				var xdir := Vector2(cos(deg_to_rad(yaw_o)), sin(deg_to_rad(yaw_o)))
				var model := "kit_bld_qw_%d_%s" % [span_i, fin] if xdir.dot(B) > 0.5 else "kit_bld_qv_%d_%s" % [span_i, fin]
				emit.call(tag + "g%d" % e, model, P.call(aedge, b0), wall_top, yaw_o)
				# The board's outer face is flush with the tile edge and the fascia ends.
				var arake := aedge + (o.x + o.y) * (dov - 0.03)
				for r in span_i:
					emit.call(tag + "b%d:r%d" % [e, r], "kit_bld_qb", P.call(arake, b0 + float(r)), z_e + float(r) * t, _yaw_rise(dvec))
				emit.call(tag + "be%d" % e, "kit_bld_qb%s" % oc, P.call(arake, b0), z_e, _yaw_rise(dvec))
	return {"ok": true, "err": "", "pieces": out, "wings": rects}


## One mitred hip triangle: corners pa -> pb along the eave, top above pb, rising along d.
static func _hip_tri(key: String, pa: Vector2, pb: Vector2, top: Vector2, d: Vector2, z: float, m: String) -> Dictionary:
	var yaw := _yaw_rise(d)
	var xd := Vector2(d.y, -d.x)
	var along := (pb - pa).normalized()
	var model := "kit_bld_qtl_%s" % m
	var origin := pa
	if along.dot(xd) > 0.5:
		# pa -> pb runs along local +x; the top is above pb (x = 1): "l".
		model = "kit_bld_qtl_%s" % m
		origin = pa
	else:
		# pb is at local x = 0 and pa at x = 1; the top is above pb (x = 0): "r".
		model = "kit_bld_qtr_%s" % m
		origin = pb
	var _unused := top
	return {"key": "roof:" + key, "model": model, "pos": Vector3(snappedf(origin.x, 1e-4), snappedf(origin.y, 1e-4), snappedf(z, 1e-4)), "yaw": snappedf(yaw, 0.01)}
