## Sign Letter Kit: procedural 3D typography & sign backboards for building exteriors.
## Generates 1,760 letter GLBs (2 fonts x 20 style/size/colour combos x 44 chars)
## plus 24 backboard GLBs (6 lengths x 4 colours) = 1,784 models total.
##
## Pivot convention (game Z-up space, matching BuildKit):
##   - Origin (0, 0, 0) is at horizontal centre (x = 0), baseline (z = 0), wall plane (y = 0).
##   - Letters extrude forward along -Y (exterior side), with back flush at y = 0.
##   - Height extends upward along +Z.
class_name BuildKitLetters
extends RefCounted

const ATLAS := 1024
const INSET := 4

const FONT_PX := 64

const FONTS := {
	"d": {"path": "res://assets/fonts/Limelight-Regular.ttf", "weight": 400, "label": "Deco"},
	"b": {"path": "res://assets/fonts/InterVariable.ttf", "weight": 700, "label": "Bold"},
}

const SYMBOL_CODES := {
	"&": "amp",
	"'": "apo",
	"-": "dsh",
	".": "dot",
	"!": "exc",
	"?": "qst",
	"$": "dlr",
	"#": "hsh",
}

const STYLE_SPECS := [
	{"style": "neo", "s_code": "n", "sizes": [["6", 0.6]], "colors": ["p", "c", "y", "g", "o", "w"], "depth": 0.03, "rough": 0.25},
	{"style": "chn", "s_code": "c", "sizes": [["6", 0.6], ["1", 1.0]], "colors": ["r", "w", "b"], "depth": 0.10, "rough": 0.45},
	{"style": "pnt", "s_code": "p", "sizes": [["4", 0.4], ["1", 1.0]], "colors": ["k", "w", "r", "g"], "depth": 0.01, "rough": 0.55},
]

const BACKBOARD_LENGTHS := [1, 2, 3, 4, 5, 6]
const BACKBOARD_COLORS := ["blk", "wht", "red", "blu"]

const SIGN_KEY_MAP := {
	"neo_p": "neo_pnk",
	"neo_c": "neo_cyn",
	"neo_y": "neo_yel",
	"neo_g": "neo_grn",
	"neo_o": "neo_org",
	"neo_w": "neo_wht",
	"chn_r": "chn_red",
	"chn_w": "chn_wht",
	"chn_b": "chn_blu",
	"chn_ret": "chn_ret",
	"pnt_k": "pnt_blk",
	"pnt_w": "pnt_wht",
	"pnt_r": "pnt_red",
	"pnt_g": "pnt_gld",
	"sb_blk": "bkb_blk",
	"sb_wht": "bkb_wht",
	"sb_red": "bkb_red",
	"sb_blu": "bkb_blu",
}

const SIGN_COLORS := {
	"neo_p": Color(1.0, 0.22, 0.68),
	"neo_c": Color(0.14, 0.94, 1.0),
	"neo_y": Color(1.0, 0.94, 0.14),
	"neo_g": Color(0.20, 1.0, 0.42),
	"neo_o": Color(1.0, 0.48, 0.14),
	"neo_w": Color(1.0, 0.97, 0.92),
	"chn_r": Color(0.80, 0.13, 0.13),
	"chn_w": Color(0.94, 0.94, 0.93),
	"chn_b": Color(0.14, 0.34, 0.80),
	"chn_ret": Color(0.13, 0.14, 0.16),
	"pnt_k": Color(0.09, 0.09, 0.10),
	"pnt_w": Color(0.91, 0.91, 0.90),
	"pnt_r": Color(0.72, 0.14, 0.14),
	"pnt_g": Color(0.83, 0.66, 0.22),
	"sb_blk": Color(0.10, 0.11, 0.13),
	"sb_wht": Color(0.89, 0.88, 0.86),
	"sb_red": Color(0.55, 0.12, 0.13),
	"sb_blu": Color(0.12, 0.22, 0.41),
}

static var _font_cache: Dictionary = {}


static func charset() -> Array[String]:
	var out: Array[String] = []
	for i in range(26):
		out.append(char(65 + i))
	for i in range(10):
		out.append(char(48 + i))
	for sym in ["&", "'", "-", ".", "!", "?", "$", "#"]:
		out.append(sym)
	return out


static func char_code(ch: String) -> String:
	if SYMBOL_CODES.has(ch):
		return str(SYMBOL_CODES[ch])
	return ch


static func model_name(font_id: String, s_code: String, sz_code: String, col_code: String, ch: String) -> String:
	return "kit_x_lt_%s%s%s%s_%s" % [font_id, s_code, sz_code, col_code, char_code(ch)]


static func backboard_name(length_m: int, col_code: String) -> String:
	return "kit_x_sb_%d_%s" % [length_m, col_code]


static func all_models() -> PackedStringArray:
	var out := PackedStringArray()
	var chars := charset()
	for font_id in ["d", "b"]:
		for spec in STYLE_SPECS:
			var sc: String = spec["s_code"]
			for sz in spec["sizes"]:
				var sz_code: String = sz[0]
				for col in spec["colors"]:
					for ch in chars:
						out.append(model_name(font_id, sc, sz_code, col, ch))
	for length_m in BACKBOARD_LENGTHS:
		for col in BACKBOARD_COLORS:
			out.append(backboard_name(length_m, col))
	out.sort()
	return out


static func _sign_region(region: String) -> Array:
	var key: String = SIGN_KEY_MAP.get(region, region)
	return BuildKitExtTex.sign_region(key)


static func write_sign_atlas(path: String = "") -> PackedByteArray:
	if path != "":
		return BuildKitExtTex.write_sign_atlas(path)
	var im := Image.create(ATLAS, ATLAS, false, Image.FORMAT_RGB8)
	for reg_name in SIGN_KEY_MAP:
		var r := _sign_region(reg_name)
		var col: Color = SIGN_COLORS[reg_name]
		im.fill_rect(Rect2i(int(r[0]), int(r[1]), int(r[2]) - int(r[0]), int(r[3]) - int(r[1])), col)
	return im.save_png_to_buffer()


static func _get_font(font_id: String) -> FontFile:
	if _font_cache.has(font_id):
		return _font_cache[font_id]
	var spec: Dictionary = FONTS[font_id]
	var ff := ResourceLoader.load(spec["path"]) as FontFile
	if ff == null:
		ff = FontFile.new()
		ff.data = FileAccess.get_file_as_bytes(spec["path"])
	_font_cache[font_id] = ff
	return ff


static func _get_font_rid(font_id: String) -> RID:
	var ff := _get_font(font_id)
	var spec: Dictionary = FONTS[font_id]
	var coords := {}
	if int(spec["weight"]) != 400:
		coords["wght"] = float(spec["weight"])
	return ff.find_variation(coords)


static func _region_uv_center(region: String) -> Vector2:
	var reg := _sign_region(region)
	var cx := (float(reg[0]) + float(reg[2])) * 0.5 / float(ATLAS)
	var cy := (float(reg[1]) + float(reg[3])) * 0.5 / float(ATLAS)
	return Vector2(cx, cy)


static func _region_uv_rect(region: String, u: float, v: float) -> Vector2:
	var reg := _sign_region(region)
	var rx0 := float(int(reg[0]) + INSET)
	var ry0 := float(int(reg[1]) + INSET)
	var rx1 := float(int(reg[2]) - INSET)
	var ry1 := float(int(reg[3]) - INSET)
	return Vector2((rx0 + u * (rx1 - rx0)) / float(ATLAS), (ry0 + v * (ry1 - ry0)) / float(ATLAS))


# ---------------------------------------------------------------- glyph contour extraction & flattening
static func _extract_contours_2d(font_id: String, ch: String, height_m: float) -> Dictionary:
	var ts := TextServerManager.get_primary_interface()
	var font_rid := _get_font_rid(font_id)
	var glyph_idx := ts.font_get_glyph_index(font_rid, FONT_PX, ch.unicode_at(0), 0)
	var advance_px := ts.font_get_glyph_advance(font_rid, FONT_PX, glyph_idx).x
	var ascent_px := ts.font_get_ascent(font_rid, FONT_PX)
	# Scale based on cap height ('H' height or ~72% of ascent if H unavailable).
	var h_glyph := ts.font_get_glyph_index(font_rid, FONT_PX, "H".unicode_at(0), 0)
	var h_size := ts.font_get_glyph_size(font_rid, Vector2i(FONT_PX, 0), h_glyph)
	var cap_px := h_size.y if h_size.y > 1.0 else ascent_px * 0.72
	var scale := height_m / cap_px

	var raw := ts.font_get_glyph_contours(font_rid, FONT_PX, glyph_idx)
	var pts: PackedVector3Array = raw.get("points", PackedVector3Array())
	var ends: PackedInt32Array = raw.get("contours", PackedInt32Array())
	if pts.is_empty() or ends.is_empty():
		return {"contours": [], "advance": advance_px * scale, "width": 0.0}

	var raw_polys: Array[PackedVector2Array] = []
	var start := 0
	var x_min := INF
	var x_max := -INF

	for end_idx in ends:
		var poly := _flatten_contour(pts, start, end_idx, scale)
		start = end_idx + 1
		if poly.size() >= 3:
			raw_polys.append(poly)
			for p in poly:
				x_min = minf(x_min, p.x)
				x_max = maxf(x_max, p.x)

	if raw_polys.is_empty():
		return {"contours": [], "advance": advance_px * scale, "width": 0.0}

	var cx := (x_min + x_max) * 0.5
	var centred: Array[PackedVector2Array] = []
	for poly in raw_polys:
		var cp := PackedVector2Array()
		for p in poly:
			cp.append(Vector2(p.x - cx, p.y))
		centred.append(cp)

	return {"contours": centred, "advance": advance_px * scale, "width": x_max - x_min}


static func _flatten_contour(pts: PackedVector3Array, start: int, end_idx: int, scale: float) -> PackedVector2Array:
	var n := end_idx - start + 1
	if n < 2:
		return PackedVector2Array()

	# Convert TextServer coords (x right, y down) to glyph 2D coords (x right, z up).
	var to_v2 := func(v: Vector3) -> Vector2:
		return Vector2(v.x * scale, -v.y * scale)

	# Build explicit segment list starting from an ON-curve point.
	var first_on := -1
	for i in range(n):
		if int(pts[start + i].z) == TextServer.CONTOUR_CURVE_TAG_ON:
			first_on = i
			break

	var out := PackedVector2Array()
	var seg_pts: Array[Vector2] = []
	var seg_tags: Array[int] = []
	if first_on == -1:
		# All off-curve conic: start at midpoint of last and first.
		var p_last: Vector2 = to_v2.call(pts[start + n - 1])
		var p_first: Vector2 = to_v2.call(pts[start])
		seg_pts.append((p_last + p_first) * 0.5)
		seg_tags.append(TextServer.CONTOUR_CURVE_TAG_ON)
		for i in range(n):
			seg_pts.append(to_v2.call(pts[start + i]))
			seg_tags.append(int(pts[start + i].z))
	else:
		for i in range(n):
			var idx := start + ((first_on + i) % n)
			seg_pts.append(to_v2.call(pts[idx]))
			seg_tags.append(int(pts[idx].z))

	var m := seg_pts.size()
	var cur := seg_pts[0]
	_push_unique(out, cur)
	var i := 1
	while i <= m:
		var p1 := seg_pts[i % m]
		var t1 := seg_tags[i % m]
		if t1 == TextServer.CONTOUR_CURVE_TAG_ON:
			_push_unique(out, p1)
			cur = p1
			i += 1
		elif t1 == TextServer.CONTOUR_CURVE_TAG_OFF_CONIC:
			var next_idx := (i + 1) % m
			var p2 := seg_pts[next_idx]
			var t2 := seg_tags[next_idx]
			var end_pt: Vector2
			if t2 == TextServer.CONTOUR_CURVE_TAG_ON:
				end_pt = p2
				i += 2
			else:
				end_pt = (p1 + p2) * 0.5
				i += 1
			for s in range(1, 7):
				var t := float(s) / 6.0
				var u := 1.0 - t
				_push_unique(out, u * u * cur + 2.0 * u * t * p1 + t * t * end_pt)
			cur = end_pt
		else:
			# Cubic bezier
			var p2 := seg_pts[(i + 1) % m]
			var p3 := seg_pts[(i + 2) % m]
			for s in range(1, 9):
				var t := float(s) / 8.0
				var u := 1.0 - t
				_push_unique(out, u * u * u * cur + 3.0 * u * u * t * p1 + 3.0 * u * t * t * p2 + t * t * t * p3)
			cur = p3
			i += 3

	if out.size() >= 2 and out[0].distance_to(out[out.size() - 1]) < 1e-5:
		out.remove_at(out.size() - 1)
	return out


static func _push_unique(arr: PackedVector2Array, pt: Vector2) -> void:
	if arr.is_empty() or arr[arr.size() - 1].distance_to(pt) > 1e-5:
		arr.append(pt)


# ---------------------------------------------------------------- outer/hole classification & bridge-cutting
static func _signed_area(poly: PackedVector2Array) -> float:
	var a := 0.0
	var n := poly.size()
	for i in range(n):
		var p0 := poly[i]
		var p1 := poly[(i + 1) % n]
		a += p0.x * p1.y - p1.x * p0.y
	return a * 0.5


static func _ensure_ccw(poly: PackedVector2Array) -> PackedVector2Array:
	if _signed_area(poly) < 0.0:
		var rev := poly.duplicate()
		rev.reverse()
		return rev
	return poly


static func _ensure_cw(poly: PackedVector2Array) -> PackedVector2Array:
	if _signed_area(poly) > 0.0:
		var rev := poly.duplicate()
		rev.reverse()
		return rev
	return poly


static func _classify_contours(contours: Array[PackedVector2Array]) -> Dictionary:
	var n := contours.size()
	var areas: Array[float] = []
	for c in contours:
		areas.append(absf(_signed_area(c)))

	var depths: Array[int] = []
	var parents: Array[int] = []
	for i in range(n):
		var pt := contours[i][0]
		var depth := 0
		var best_parent := -1
		var best_area := INF
		for j in range(n):
			if i == j:
				continue
			if Geometry2D.is_point_in_polygon(pt, contours[j]):
				depth += 1
				if areas[j] < best_area:
					best_area = areas[j]
					best_parent = j
		depths.append(depth)
		parents.append(best_parent)

	var outers: Array[Dictionary] = []
	var outer_map: Dictionary = {}
	for i in range(n):
		if depths[i] % 2 == 0:
			var idx := outers.size()
			outer_map[i] = idx
			outers.append({"outer": _ensure_ccw(contours[i]), "holes": []})

	for i in range(n):
		if depths[i] % 2 == 1:
			var p_idx := parents[i]
			if outer_map.has(p_idx):
				outers[outer_map[p_idx]]["holes"].append(_ensure_cw(contours[i]))

	return {"groups": outers}


static func _bridge_holes(outer: PackedVector2Array, holes: Array) -> PackedVector2Array:
	if holes.is_empty():
		return outer

	# Sort holes by rightmost X descending so rightward rays never hit unprocessed holes.
	var hole_entries: Array[Dictionary] = []
	for h in holes:
		var hp: PackedVector2Array = h
		var m_idx := 0
		var max_x := -INF
		for i in range(hp.size()):
			if hp[i].x > max_x:
				max_x = hp[i].x
				m_idx = i
		hole_entries.append({"poly": hp, "m_idx": m_idx, "max_x": max_x})
	hole_entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["max_x"] > b["max_x"])

	var merged := outer.duplicate()
	for entry in hole_entries:
		var hp: PackedVector2Array = entry["poly"]
		var m_idx: int = entry["m_idx"]
		var m_pt := hp[m_idx]

		# Cast horizontal ray from m_pt to (+inf, m_pt.y) against merged edges.
		var best_ix := INF
		var best_edge_a := -1
		var best_edge_b := -1
		var mn := merged.size()
		for i in range(mn):
			var j := (i + 1) % mn
			var a := merged[i]
			var b := merged[j]
			if (a.y <= m_pt.y and b.y > m_pt.y) or (b.y <= m_pt.y and a.y > m_pt.y):
				var t := (m_pt.y - a.y) / (b.y - a.y)
				var ix := a.x + t * (b.x - a.x)
				if ix >= m_pt.x - 1e-6 and ix < best_ix:
					best_ix = ix
					best_edge_a = i
					best_edge_b = j

		var v_idx := -1
		var i_pt := Vector2.ZERO
		if best_edge_a != -1:
			i_pt = Vector2(best_ix, m_pt.y)
			var pa := merged[best_edge_a]
			var pb := merged[best_edge_b]
			var edge_dir := (pb - pa).normalized()
			var eps := minf(1e-4, pa.distance_to(pb) * 0.1)
			var i1 := i_pt - edge_dir * eps
			var i2 := i_pt + edge_dir * eps
			var hn := hp.size()
			var h_next := hp[(m_idx + 1) % hn]
			var h_prev := hp[(m_idx - 1 + hn) % hn]
			var m_below := m_pt + (h_next - m_pt).normalized() * minf(1e-4, m_pt.distance_to(h_next) * 0.1)
			var m_above := m_pt + (h_prev - m_pt).normalized() * minf(1e-4, m_pt.distance_to(h_prev) * 0.1)

			var next_merged := PackedVector2Array()
			for k in range(best_edge_a + 1):
				next_merged.append(merged[k])
			next_merged.append(i1)
			next_merged.append(m_below)
			for k in range(1, hn):
				next_merged.append(hp[(m_idx + k) % hn])
			next_merged.append(m_above)
			next_merged.append(i2)
			if best_edge_b != 0:
				for k in range(best_edge_b, mn):
					next_merged.append(merged[k])
			merged = next_merged
			continue
		else:
			# Fallback: nearest vertex of merged.
			var best_d := INF
			for k in range(mn):
				var d := merged[k].distance_squared_to(m_pt)
				if d < best_d:
					best_d = d
					v_idx = k

		# Fallback splice at v_idx <-> m_idx.
		var next_merged := PackedVector2Array()
		for k in range(v_idx + 1):
			next_merged.append(merged[k])
		var hn := hp.size()
		for k in range(hn + 1):
			next_merged.append(hp[(m_idx + k) % hn])
		for k in range(v_idx, mn):
			next_merged.append(merged[k])
		merged = next_merged

	return merged


static func _bridge_holes_vertex(outer: PackedVector2Array, holes: Array) -> PackedVector2Array:
	var hole_entries: Array[Dictionary] = []
	for h in holes:
		var hp: PackedVector2Array = h
		var m_idx := 0
		var max_x := -INF
		for i in range(hp.size()):
			if hp[i].x > max_x:
				max_x = hp[i].x
				m_idx = i
		hole_entries.append({"poly": hp, "m_idx": m_idx, "max_x": max_x})
	hole_entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["max_x"] > b["max_x"])
	var merged := outer.duplicate()
	for entry in hole_entries:
		var hp: PackedVector2Array = entry["poly"]
		var m_idx: int = entry["m_idx"]
		var m_pt := hp[m_idx]
		var v_idx := 0
		var best_d := INF
		var mn := merged.size()
		for k in range(mn):
			var d := merged[k].distance_squared_to(m_pt)
			if d < best_d:
				best_d = d
				v_idx = k
		var next_merged := PackedVector2Array()
		for k in range(v_idx + 1):
			next_merged.append(merged[k])
		var hn := hp.size()
		for k in range(hn + 1):
			next_merged.append(hp[(m_idx + k) % hn])
		for k in range(v_idx, mn):
			next_merged.append(merged[k])
		merged = next_merged
	return merged


static func _point_in_tri(p: Vector2, a: Vector2, b: Vector2, c: Vector2) -> bool:
	var d1 := (p.x - b.x) * (a.y - b.y) - (a.x - b.x) * (p.y - b.y)
	var d2 := (p.x - c.x) * (b.y - c.y) - (b.x - c.x) * (p.y - c.y)
	var d3 := (p.x - a.x) * (c.y - a.y) - (c.x - a.x) * (p.y - a.y)
	var has_neg := (d1 < 0.0) or (d2 < 0.0) or (d3 < 0.0)
	var has_pos := (d1 > 0.0) or (d2 > 0.0) or (d3 > 0.0)
	return not (has_neg and has_pos)


# ---------------------------------------------------------------- 3D mesh builders
static func _build_extruded_glyph(contours: Array[PackedVector2Array], depth: float, front_region: String, side_region: String) -> Dictionary:
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()

	var uv_front := _region_uv_center(front_region)
	var uv_side := _region_uv_center(side_region)

	var classified := _classify_contours(contours)
	var groups: Array = classified["groups"]

	for grp in groups:
		var outer: PackedVector2Array = grp["outer"]
		var holes: Array = grp["holes"]
		var poly := _bridge_holes(outer, holes)
		var tris := Geometry2D.triangulate_polygon(poly)
		if tris.is_empty() and not holes.is_empty():
			# Fallback: try direct vertex bridge or outer-only so no glyph ever emits empty mesh.
			poly = _bridge_holes_vertex(outer, holes)
			tris = Geometry2D.triangulate_polygon(poly)
		if tris.is_empty() and not holes.is_empty():
			poly = outer
			tris = Geometry2D.triangulate_polygon(poly)
		if tris.is_empty():
			continue

		# Front face (y = -depth, normal = (0, -1, 0))
		var f_base := pos.size()
		for p in poly:
			pos.append(Vector3(p.x, -depth, p.y))
			nrm.append(Vector3(0.0, -1.0, 0.0))
			uv.append(uv_front)
		for t in range(0, tris.size(), 3):
			var i0 := tris[t]
			var i1 := tris[t + 1]
			var i2 := tris[t + 2]
			var a := poly[i0]
			var b := poly[i1]
			var c := poly[i2]
			var cross := (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
			if cross >= 0.0:
				idx.append_array([f_base + i0, f_base + i1, f_base + i2])
			else:
				idx.append_array([f_base + i0, f_base + i2, f_base + i1])

		# Back face (y = 0, normal = (0, +1, 0))
		var b_base := pos.size()
		for p in poly:
			pos.append(Vector3(p.x, 0.0, p.y))
			nrm.append(Vector3(0.0, 1.0, 0.0))
			uv.append(uv_side)
		for t in range(0, tris.size(), 3):
			var i0 := tris[t]
			var i1 := tris[t + 1]
			var i2 := tris[t + 2]
			var a := poly[i0]
			var b := poly[i1]
			var c := poly[i2]
			var cross := (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
			if cross >= 0.0:
				idx.append_array([b_base + i0, b_base + i2, b_base + i1])
			else:
				idx.append_array([b_base + i0, b_base + i1, b_base + i2])

		# Side returns along outer (CCW) and every hole (CW)
		var loops: Array[PackedVector2Array] = [outer]
		for h in holes:
			loops.append(h)
		for lp in loops:
			var ln := lp.size()
			for i in range(ln):
				var p0 := lp[i]
				var p1 := lp[(i + 1) % ln]
				var edge := p1 - p0
				if edge.length_squared() < 1e-10:
					continue
				var out2 := Vector2(edge.y, -edge.x).normalized()
				var sn := Vector3(out2.x, 0.0, out2.y)
				var s_base := pos.size()
				pos.append_array([
					Vector3(p0.x, -depth, p0.y),
					Vector3(p0.x, 0.0, p0.y),
					Vector3(p1.x, 0.0, p1.y),
					Vector3(p1.x, -depth, p1.y),
				])
				nrm.append_array([sn, sn, sn, sn])
				uv.append_array([uv_side, uv_side, uv_side, uv_side])
				idx.append_array([s_base, s_base + 1, s_base + 2, s_base, s_base + 2, s_base + 3])

	return {"pos": pos, "nrm": nrm, "uv": uv, "idx": idx}


static func _build_neon_glyph(contours: Array[PackedVector2Array], depth: float, region: String) -> Dictionary:
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()

	var uv_c := _region_uv_center(region)
	var r := depth * 0.5  # 1.5 cm radius => 3 cm tube diameter
	var yc := -r
	var sides := 6

	for lp in contours:
		var ln := lp.size()
		if ln < 3:
			continue
		for i in range(ln):
			var p0 := lp[i]
			var p1 := lp[(i + 1) % ln]
			var d := p1 - p0
			var seg_len := d.length()
			if seg_len < 1e-5:
				continue
			var tangent := Vector3(d.x / seg_len, 0.0, d.y / seg_len)
			var perp_xz := Vector3(-tangent.z, 0.0, tangent.x)
			var perp_y := Vector3(0.0, 1.0, 0.0)
			var c0 := Vector3(p0.x, yc, p0.y)
			var c1 := Vector3(p1.x, yc, p1.y)

			for s in range(sides):
				var a0 := TAU * float(s) / float(sides)
				var a1 := TAU * float(s + 1) / float(sides)
				var off0 := (perp_xz * cos(a0) + perp_y * sin(a0)) * r
				var off1 := (perp_xz * cos(a1) + perp_y * sin(a1)) * r
				var fn := ((off0 + off1) * 0.5).normalized()
				var q_base := pos.size()
				pos.append_array([c0 + off0, c1 + off0, c1 + off1, c0 + off1])
				nrm.append_array([fn, fn, fn, fn])
				uv.append_array([uv_c, uv_c, uv_c, uv_c])
				idx.append_array([q_base, q_base + 1, q_base + 2, q_base, q_base + 2, q_base + 3])

	return {"pos": pos, "nrm": nrm, "uv": uv, "idx": idx}


static func _build_backboard(length_m: int, col_code: String) -> Dictionary:
	var hx := float(length_m) * 0.5
	var hy := 0.04
	var hz := 0.65
	var reg := "sb_%s" % col_code
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()

	var x0 := -hx
	var x1 := hx
	var y0 := -hy
	var y1 := 0.0
	var z0 := -0.15
	var z1 := hz

	var faces := [
		["+z", Vector3(0, 0, 1), [Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x0, y1, z1)]],
		["-z", Vector3(0, 0, -1), [Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3(x1, y0, z0), Vector3(x0, y0, z0)]],
		["-y", Vector3(0, -1, 0), [Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x0, y0, z1)]],
		["+y", Vector3(0, 1, 0), [Vector3(x1, y1, z0), Vector3(x0, y1, z0), Vector3(x0, y1, z1), Vector3(x1, y1, z1)]],
		["-x", Vector3(-1, 0, 0), [Vector3(x0, y1, z0), Vector3(x0, y0, z0), Vector3(x0, y0, z1), Vector3(x0, y1, z1)]],
		["+x", Vector3(1, 0, 0), [Vector3(x1, y0, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3(x1, y0, z1)]],
	]
	for f in faces:
		var q_base := pos.size()
		var fn: Vector3 = f[1]
		var verts: Array = f[2]
		for v in verts:
			pos.append(v)
			nrm.append(fn)
		uv.append_array([
			_region_uv_rect(reg, 0.0, 0.0),
			_region_uv_rect(reg, 1.0, 0.0),
			_region_uv_rect(reg, 1.0, 1.0),
			_region_uv_rect(reg, 0.0, 1.0),
		])
		idx.append_array([q_base, q_base + 1, q_base + 2, q_base, q_base + 2, q_base + 3])

	return {"pos": pos, "nrm": nrm, "uv": uv, "idx": idx}


# ---------------------------------------------------------------- sign layout & batch generation
static func layout_sign(text: String, font_id: String, style: String, size_code: String, color_code: String) -> Array:
	var s_code := style.substr(0, 1)
	var height_m := 0.6
	for spec in STYLE_SPECS:
		if spec["style"] == style or spec["s_code"] == s_code:
			s_code = spec["s_code"]
			for sz in spec["sizes"]:
				if sz[0] == size_code:
					height_m = float(sz[1])
			break

	var ts := TextServerManager.get_primary_interface()
	var font_rid := _get_font_rid(font_id)
	var h_glyph := ts.font_get_glyph_index(font_rid, FONT_PX, "H".unicode_at(0), 0)
	var h_size := ts.font_get_glyph_size(font_rid, Vector2i(FONT_PX, 0), h_glyph)
	var ascent_px := ts.font_get_ascent(font_rid, FONT_PX)
	var cap_px := h_size.y if h_size.y > 1.0 else ascent_px * 0.72
	var scale := height_m / cap_px

	var upper := text.to_upper()
	var items: Array = []
	var pen_x := 0.0
	var prev_glyph := 0
	var valid_set := {}
	for ch in charset():
		valid_set[ch] = true

	for i in range(upper.length()):
		var ch := upper[i]
		var g_idx := ts.font_get_glyph_index(font_rid, FONT_PX, ch.unicode_at(0), 0)
		if prev_glyph != 0 and g_idx != 0:
			pen_x += ts.font_get_kerning(font_rid, FONT_PX, Vector2i(prev_glyph, g_idx)).x * scale
		var adv := ts.font_get_glyph_advance(font_rid, FONT_PX, g_idx).x * scale
		if adv <= 0.0:
			adv = height_m * 0.35
		if valid_set.has(ch):
			var g_w := ts.font_get_glyph_size(font_rid, Vector2i(FONT_PX, 0), g_idx).x * scale
			items.append({
				"model": model_name(font_id, s_code, size_code, color_code, ch),
				"local_x": pen_x + adv * 0.5,
				"advance": adv,
				"width": g_w,
			})
		pen_x += adv
		prev_glyph = g_idx

	var half_total := pen_x * 0.5
	for it in items:
		it["local_x"] = float(it["local_x"]) - half_total
	return items


static func generate_family(dir: String, sign_png: PackedByteArray, print_list := false) -> Dictionary:
	var err := DirAccess.make_dir_recursive_absolute(dir)
	if err != OK:
		return {"ok": false, "models": PackedStringArray(), "err": "Cannot create dir %s" % dir}

	var atlas_bytes := sign_png if not sign_png.is_empty() else write_sign_atlas()
	var chars := charset()
	var written := PackedStringArray()

	for font_id in ["d", "b"]:
		for spec in STYLE_SPECS:
			var style: String = spec["style"]
			var sc: String = spec["s_code"]
			var depth: float = float(spec["depth"])
			var rough: float = float(spec["rough"])
			for sz in spec["sizes"]:
				var sz_code: String = sz[0]
				var height_m: float = float(sz[1])
				for ch in chars:
					var cdata := _extract_contours_2d(font_id, ch, height_m)
					var contours: Array[PackedVector2Array] = cdata["contours"]
					for col in spec["colors"]:
						var nm := model_name(font_id, sc, sz_code, col, ch)
						if nm.length() > 25:
							return {"ok": false, "models": written, "err": "Letter name exceeds 25 chars: %s" % nm}
						var front_reg := "%s_%s" % [style, col]
						var side_reg := "chn_ret" if style == "chn" else front_reg
						var mesh: Dictionary
						if style == "neo":
							mesh = _build_neon_glyph(contours, depth, front_reg)
						else:
							mesh = _build_extruded_glyph(contours, depth, front_reg, side_reg)
						var e := RoomCreator.write_glb(dir.path_join(nm + ".glb"), mesh, atlas_bytes, nm, rough)
						if e != OK:
							return {"ok": false, "models": written, "err": "Could not write %s.glb (%s)" % [nm, error_string(e)]}
						written.append(nm)

	for length_m in BACKBOARD_LENGTHS:
		for col in BACKBOARD_COLORS:
			var nm := backboard_name(length_m, col)
			if nm.length() > 25:
				return {"ok": false, "models": written, "err": "Backboard name exceeds 25 chars: %s" % nm}
			var mesh := _build_backboard(length_m, col)
			var e := RoomCreator.write_glb(dir.path_join(nm + ".glb"), mesh, atlas_bytes, nm, 0.75)
			if e != OK:
				return {"ok": false, "models": written, "err": "Could not write %s.glb (%s)" % [nm, error_string(e)]}
			written.append(nm)

	if print_list:
		print("BuildKitLetters: generated %d models in %s" % [written.size(), dir])
	return {"ok": true, "models": written, "err": ""}
