## Procedural 3D Architectural Kit ("ext_arch" family) for TURF.
## Provides drag-and-drop exterior & interior building features:
##   - Walkways & catwalks (kit_x_wk_*)
##   - Overhangs, porticos, marquees & pergolas (kit_x_ov_*, kit_x_pt_*, kit_x_pg_*)
##   - Arches & arch surrounds (kit_x_ar_*, kit_x_at_*)
##   - Draggable fire escapes (kit_x_fe_*)
##   - Stairs & standalone railings (kit_x_st_*, kit_x_rl_*)
##   - Bay windows, Juliet balconies, columns, corbels, buttresses, beams, planters, wall AC/ducts/pipes
##
## Pivot convention (game Z-up):
##   - Wall-mounted pieces (ov, pt_*_drk, fe, at, bw, jb, cb, ac_w, ex_d, pp):
##     back sits flush at y = 0.0 and geometry projects outward along -Y.
##   - Floor-standing / modular pieces (wk, st, rl, ar, pt_*_stn, pg, cl, bt, bm, pl):
##     z = 0.0 is the bottom surface, centered on x = 0 ([-L/2, +L/2]).
class_name BuildKitArch
extends RefCounted

const BuildKitArchMore := preload("res://app/kit_arch_more.gd")


static func _reg(key: String) -> Array:
	return BuildKitExtTex.detail_region(key)


static func _box(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, reg: Array) -> Dictionary:
	return BuildKitExtTex.ext_box_all(x0, x1, y0, y1, z0, z1, reg)


static func _beam(p0: Vector3, p1: Vector3, hw: float, hh: float, reg: Array) -> Dictionary:
	return BuildKitExt._beam_between(p0, p1, hw, hh, reg)


static func _cyl(cx: float, cy: float, z0: float, z1: float, rb: float, rt: float, sides: int, reg: Array) -> Dictionary:
	return BuildKitExt._cyl_z(cx, cy, z0, z1, rb, rt, sides, reg)


static func _ext_yz(x0: float, x1: float, pts: Array, reg: Array) -> Dictionary:
	return BuildKitExt._extrude_yz_x(x0, x1, pts, reg)


static func _ext_xz(y0: float, y1: float, pts: Array, reg: Array) -> Dictionary:
	return BuildKitExt._extrude_xz_y(y0, y1, pts, reg)


static func _railing_x(x0: float, x1: float, y: float, z0: float, style: String) -> Dictionary:
	var irn := _reg("mtl_irn")
	var gls := _reg("glass")
	var wod := _reg("dec_wod")
	var stn := _reg("trm_stn")
	var reg := irn if style in ["irn", "gls"] else (wod if style == "wod" else stn)
	var parts: Array = [
		_box(x0, x1, y - 0.03, y + 0.03, z0 + 0.86, z0 + 0.94, reg),
		_box(x0, x1, y - 0.02, y + 0.02, z0 + 0.04, z0 + 0.09, reg),
	]
	if style == "gls":
		parts.append(_box(x0 + 0.04, x1 - 0.04, y - 0.015, y + 0.015, z0 + 0.09, z0 + 0.86, gls))
		parts.append(_box(x0, x0 + 0.04, y - 0.03, y + 0.03, z0, z0 + 0.94, irn))
		parts.append(_box(x1 - 0.04, x1, y - 0.03, y + 0.03, z0, z0 + 0.94, irn))
	else:
		var span := absf(x1 - x0)
		var n := maxi(2, int(roundf(span / 0.20)))
		for i in n:
			var px := lerpf(x0 + 0.04, x1 - 0.04, float(i) / float(n - 1))
			var pw := 0.03 if style == "wod" else 0.02
			parts.append(_box(px - pw, px + pw, y - pw, y + pw, z0 + 0.09, z0 + 0.86, reg))
		for px in [x0 + 0.04, x1 - 0.04]:
			parts.append(_box(px - 0.04, px + 0.04, y - 0.04, y + 0.04, z0, z0 + 0.95, reg))
	return RoomCreator.merge_meshes(parts)


static func _railing_y(x: float, y0: float, y1: float, z0: float, style: String) -> Dictionary:
	var irn := _reg("mtl_irn")
	var gls := _reg("glass")
	var wod := _reg("dec_wod")
	var stn := _reg("trm_stn")
	var reg := irn if style in ["irn", "gls"] else (wod if style == "wod" else stn)
	var parts: Array = [
		_box(x - 0.03, x + 0.03, y0, y1, z0 + 0.86, z0 + 0.94, reg),
		_box(x - 0.02, x + 0.02, y0, y1, z0 + 0.04, z0 + 0.09, reg),
	]
	if style == "gls":
		parts.append(_box(x - 0.015, x + 0.015, y0 + 0.04, y1 - 0.04, z0 + 0.09, z0 + 0.86, gls))
		parts.append(_box(x - 0.03, x + 0.03, y0, y0 + 0.04, z0, z0 + 0.94, irn))
		parts.append(_box(x - 0.03, x + 0.03, y1 - 0.04, y1, z0, z0 + 0.94, irn))
	else:
		var span := absf(y1 - y0)
		var n := maxi(2, int(roundf(span / 0.20)))
		for i in n:
			var py := lerpf(y0 + 0.04, y1 - 0.04, float(i) / float(n - 1))
			var pw := 0.03 if style == "wod" else 0.02
			parts.append(_box(x - pw, x + pw, py - pw, py + pw, z0 + 0.09, z0 + 0.86, reg))
		for py in [y0 + 0.04, y1 - 0.04]:
			parts.append(_box(x - 0.04, x + 0.04, py - 0.04, py + 0.04, z0, z0 + 0.95, reg))
	return RoomCreator.merge_meshes(parts)


# ---------------------------------------------------------------- 1. Walkways & Catwalks
static func _build_walkways(detail_png: PackedByteArray, out: Dictionary) -> void:
	var irn := _reg("mtl_irn")
	var stl := _reg("mtl_stl")
	var cnc := _reg("dec_cnc")
	var stn := _reg("trm_stn")
	var wod := _reg("dec_wod")

	for sz in [2, 4]:
		var hx := float(sz) * 0.5
		# Industrial iron grate catwalk (1.4m wide)
		var irn_parts: Array = [
			_box(-hx, hx, -0.70, -0.62, -0.18, 0.0, irn),
			_box(-hx, hx, 0.62, 0.70, -0.18, 0.0, irn),
			_box(-hx, -hx + 0.08, -0.62, 0.62, -0.14, 0.0, irn),
			_box(hx - 0.08, hx, -0.62, 0.62, -0.14, 0.0, irn),
		]
		var n_slats := maxi(6, sz * 6)
		for i in n_slats:
			var sx := lerpf(-hx + 0.12, hx - 0.12, float(i) / float(n_slats - 1))
			irn_parts.append(_box(sx - 0.02, sx + 0.02, -0.62, 0.62, -0.05, 0.0, stl))
		irn_parts.append(_railing_x(-hx, hx, -0.66, 0.0, "irn"))
		irn_parts.append(_railing_x(-hx, hx, 0.66, 0.0, "irn"))
		out["kit_x_wk_%d_irn" % sz] = [RoomCreator.merge_meshes(irn_parts), detail_png, 0.55]

		# Concrete skybridge / gallery walkway (1.5m wide)
		var cnc_parts: Array = [
			_box(-hx, hx, -0.75, 0.75, -0.22, 0.0, cnc),
			_box(-hx, hx, -0.78, -0.72, -0.26, 0.04, stn),
			_box(-hx, hx, 0.72, 0.78, -0.26, 0.04, stn),
			_railing_x(-hx, hx, -0.72, 0.04, "irn"),
			_railing_x(-hx, hx, 0.72, 0.04, "irn"),
		]
		out["kit_x_wk_%d_cnc" % sz] = [RoomCreator.merge_meshes(cnc_parts), detail_png, 0.8]

		# Timber boardwalk / mezzanine walkway (1.4m wide)
		var wod_parts: Array = [
			_box(-hx, hx, -0.70, -0.62, -0.18, -0.04, wod),
			_box(-hx, hx, 0.62, 0.70, -0.18, -0.04, wod),
		]
		var n_planks := maxi(6, sz * 5)
		for i in n_planks:
			var px := lerpf(-hx + 0.08, hx - 0.08, float(i) / float(n_planks - 1))
			wod_parts.append(_box(px - 0.08, px + 0.08, -0.70, 0.70, -0.05, 0.0, wod))
		wod_parts.append(_railing_x(-hx, hx, -0.66, 0.0, "wod"))
		wod_parts.append(_railing_x(-hx, hx, 0.66, 0.0, "wod"))
		out["kit_x_wk_%d_wod" % sz] = [RoomCreator.merge_meshes(wod_parts), detail_png, 0.75]

	# Corner / landing walkway platforms (1.5m x 1.5m) with L-shaped railings
	for mat in [["irn", irn], ["cnc", cnc], ["wod", wod]]:
		var mk := str(mat[0])
		var reg: Array = mat[1]
		var cp: Array = [
			_box(-0.75, 0.75, -0.75, 0.75, -0.20, 0.0, reg),
			_railing_x(-0.75, 0.75, -0.70, 0.0, mk if mk != "cnc" else "irn"),
			_railing_y(0.70, -0.75, 0.75, 0.0, mk if mk != "cnc" else "irn"),
		]
		out["kit_x_wk_c_%s" % mk] = [RoomCreator.merge_meshes(cp), detail_png, 0.65]


# ---------------------------------------------------------------- 2. Overhangs, Porticos, Marquees & Pergolas
static func _build_overhangs(detail_png: PackedByteArray, out: Dictionary) -> void:
	var drk := _reg("trm_drk")
	var stn := _reg("trm_stn")
	var wht := _reg("trm_wht")
	var wod := _reg("dec_wod")
	var ter := _reg("rof_ter")
	var irn := _reg("mtl_irn")

	for sz in [2, 4]:
		var hx := float(sz) * 0.5
		# Dark-steel cantilevered overhang with tie-rods
		var drk_parts: Array = [
			_box(-hx, hx, -1.50, 0.0, -0.14, 0.0, drk),
			_box(-hx, hx, -1.54, -1.46, -0.18, 0.04, irn),
		]
		var n_ribs := 3 if sz == 2 else 5
		for i in n_ribs:
			var rx := lerpf(-hx + 0.15, hx - 0.15, float(i) / float(n_ribs - 1))
			drk_parts.append(_box(rx - 0.04, rx + 0.04, -1.46, 0.0, -0.20, -0.12, irn))
		for rx in [-hx + 0.25, hx - 0.25]:
			drk_parts.append(_beam(Vector3(rx, 0.0, 0.75), Vector3(rx, -1.35, 0.02), 0.025, 0.025, irn))
		out["kit_x_ov_%d_drk" % sz] = [RoomCreator.merge_meshes(drk_parts), detail_png, 0.6]

		# Stone/concrete architectural brow overhang with corbel brackets
		var stn_parts: Array = [
			_ext_yz(-hx, hx, [
				Vector2(0.0, 0.0), Vector2(0.0, -0.24),
				Vector2(-1.20, -0.24), Vector2(-1.32, -0.08),
				Vector2(-1.32, 0.0),
			], stn),
		]
		for cx in [-hx + 0.22, hx - 0.22]:
			stn_parts.append(_ext_yz(cx - 0.09, cx + 0.09, [
				Vector2(0.0, -0.24), Vector2(0.0, -0.70),
				Vector2(-0.22, -0.70), Vector2(-0.75, -0.24),
			], stn))
		out["kit_x_ov_%d_stn" % sz] = [RoomCreator.merge_meshes(stn_parts), detail_png, 0.85]

		# Exposed-rafter timber overhang
		var wod_parts: Array = [
			_ext_yz(-hx, hx, [
				Vector2(0.0, 0.0), Vector2(0.0, 0.14),
				Vector2(-1.42, -0.34), Vector2(-1.42, -0.44),
			], wod),
		]
		var n_raf := 4 if sz == 2 else 7
		for i in n_raf:
			var rx := lerpf(-hx + 0.14, hx - 0.14, float(i) / float(n_raf - 1))
			wod_parts.append(_beam(Vector3(rx, 0.0, -0.02), Vector3(rx, -1.45, -0.44), 0.035, 0.06, wod))
		for rx in [-hx + 0.24, hx - 0.24]:
			wod_parts.append(_beam(Vector3(rx, 0.0, -0.68), Vector3(rx, -0.85, -0.24), 0.04, 0.04, wod))
		out["kit_x_ov_%d_wod" % sz] = [RoomCreator.merge_meshes(wod_parts), detail_png, 0.78]

		# Spanish terracotta sloped eave overhang
		var ter_parts: Array = [
			_ext_yz(-hx, hx, [
				Vector2(0.0, 0.0), Vector2(0.0, 0.12),
				Vector2(-1.32, -0.36), Vector2(-1.32, -0.44),
			], ter),
		]
		var n_tiles: int = int(sz) * 4
		for i in n_tiles:
			var tx := lerpf(-hx + 0.12, hx - 0.12, float(i) / float(maxi(1, n_tiles - 1)))
			ter_parts.append(_beam(Vector3(tx, 0.0, 0.14), Vector3(tx, -1.34, -0.32), 0.04, 0.03, ter))
		for rx in [-hx + 0.20, hx - 0.20]:
			ter_parts.append(_beam(Vector3(rx, 0.0, -0.55), Vector3(rx, -0.75, -0.25), 0.045, 0.045, wod))
		out["kit_x_ov_%d_ter" % sz] = [RoomCreator.merge_meshes(ter_parts), detail_png, 0.8]

		# Freestanding stone entry portico (columns + entablature)
		var pt_stn: Array = [
			_box(-hx, hx, -1.60, 0.0, 2.75, 3.15, stn),
			_box(-hx - 0.08, hx + 0.08, -1.68, 0.08, 3.05, 3.22, stn),
		]
		for px in [-hx + 0.24, hx - 0.24]:
			pt_stn.append(_box(px - 0.22, px + 0.22, -1.56, -1.12, 0.0, 0.22, stn))
			pt_stn.append(_cyl(px, -1.34, 0.22, 2.55, 0.16, 0.14, 12, stn))
			pt_stn.append(_box(px - 0.22, px + 0.22, -1.56, -1.12, 2.55, 2.75, stn))
		out["kit_x_pt_%d_stn" % sz] = [RoomCreator.merge_meshes(pt_stn), detail_png, 0.85]

		# Vintage theater/club marquee canopy
		var pt_drk: Array = [
			_box(-hx, hx, -1.80, 0.0, -0.46, 0.0, drk),
			_box(-hx - 0.06, hx + 0.06, -1.86, 0.02, -0.40, -0.06, wht),
			_box(-hx - 0.10, hx + 0.10, -1.90, 0.04, -0.32, -0.14, drk),
		]
		for rx in [-hx + 0.30, hx - 0.30]:
			pt_drk.append(_beam(Vector3(rx, 0.0, 0.85), Vector3(rx, -1.65, 0.0), 0.03, 0.03, irn))
		out["kit_x_pt_%d_drk" % sz] = [RoomCreator.merge_meshes(pt_drk), detail_png, 0.55]

	# Freestanding Pergolas (4m x 2.5m)
	for mat in [["wod", wod], ["drk", drk]]:
		var mk := str(mat[0])
		var reg: Array = mat[1]
		var pg: Array = []
		for px in [-1.85, 1.85]:
			for py in [-1.15, 1.15]:
				pg.append(_box(px - 0.10, px + 0.10, py - 0.10, py + 0.10, 0.0, 2.65, reg))
		for py in [-1.15, 1.15]:
			pg.append(_box(-2.05, 2.05, py - 0.08, py + 0.08, 2.50, 2.72, reg))
		for i in 9:
			var rx := lerpf(-1.90, 1.90, float(i) / 8.0)
			pg.append(_box(rx - 0.04, rx + 0.04, -1.35, 1.35, 2.68, 2.84, reg))
		out["kit_x_pg_4_%s" % mk] = [RoomCreator.merge_meshes(pg), detail_png, 0.78]


# ---------------------------------------------------------------- 3. Arches & Arch Surrounds
static func _arch_mesh(span: float, total_h: float, depth: float, reg: Array, trim_reg: Array) -> Dictionary:
	var hx := span * 0.5
	var hy := depth * 0.5
	var pier_w := 0.36 if span < 3.0 else 0.48
	var r_in := hx - pier_w
	var spring_z := total_h - r_in - 0.28
	var parts: Array = [
		# Left & right piers + plinths + imposts
		_box(-hx, -r_in, -hy, hy, 0.0, spring_z, reg),
		_box(r_in, hx, -hy, hy, 0.0, spring_z, reg),
		_box(-hx - 0.04, -r_in + 0.04, -hy - 0.04, hy + 0.04, 0.0, 0.24, trim_reg),
		_box(r_in - 0.04, hx + 0.04, -hy - 0.04, hy + 0.04, 0.0, 0.24, trim_reg),
		_box(-hx - 0.04, -r_in + 0.04, -hy - 0.04, hy + 0.04, spring_z - 0.14, spring_z, trim_reg),
		_box(r_in - 0.04, hx + 0.04, -hy - 0.04, hy + 0.04, spring_z - 0.14, spring_z, trim_reg),
	]
	# Segmented arch spandrel & voussoir ring
	var segs := 10
	for i in segs:
		var a0 := PI * float(i) / float(segs)
		var a1 := PI * float(i + 1) / float(segs)
		var ix0 := cos(a0) * r_in
		var iz0 := spring_z + sin(a0) * r_in
		var ix1 := cos(a1) * r_in
		var iz1 := spring_z + sin(a1) * r_in
		var ox0 := clampf(cos(a0) * (r_in + pier_w * 1.25), -hx, hx)
		var oz0 := minf(total_h, spring_z + sin(a0) * (r_in + pier_w * 1.25))
		var ox1 := clampf(cos(a1) * (r_in + pier_w * 1.25), -hx, hx)
		var oz1 := minf(total_h, spring_z + sin(a1) * (r_in + pier_w * 1.25))
		parts.append(_ext_xz(-hy, hy, [
			Vector2(ix0, iz0), Vector2(ox0, oz0), Vector2(ox1, oz1), Vector2(ix1, iz1),
		], reg))
	# Top cornice & keystone
	parts.append(_box(-hx - 0.04, hx + 0.04, -hy - 0.04, hy + 0.04, total_h - 0.14, total_h, trim_reg))
	parts.append(_box(-0.14, 0.14, -hy - 0.06, hy + 0.06, spring_z + r_in - 0.08, total_h + 0.04, trim_reg))
	return RoomCreator.merge_meshes(parts)


static func _build_arches(detail_png: PackedByteArray, wall_a_png: PackedByteArray, out: Dictionary) -> void:
	var stn := _reg("trm_stn")
	var wht := _reg("trm_wht")
	var drk := _reg("trm_drk")
	var brk := BuildKitExtTex.wall_a_region("brkr")

	for spec in [["stn", stn, stn, detail_png], ["wht", wht, wht, detail_png], ["drk", drk, drk, detail_png], ["brk", brk, stn, wall_a_png]]:
		var mk := str(spec[0])
		var reg: Array = spec[1]
		var treg: Array = spec[2]
		var png: PackedByteArray = spec[3]
		out["kit_x_ar_2_%s" % mk] = [_arch_mesh(2.0, 3.0, 0.36, reg, treg), png, 0.85]
		out["kit_x_ar_4_%s" % mk] = [_arch_mesh(4.0, 3.6, 0.40, reg, treg), png, 0.85]

	# Wall-mounted decorative arch surrounds (hood molding)
	for spec in [["stn", stn], ["wht", wht]]:
		var mk := str(spec[0])
		var reg: Array = spec[1]
		var parts: Array = [
			_box(-1.02, -0.78, -0.18, 0.0, 0.0, 2.0, reg),
			_box(0.78, 1.02, -0.18, 0.0, 0.0, 2.0, reg),
		]
		var segs := 8
		for i in segs:
			var a0 := PI * float(i) / float(segs)
			var a1 := PI * float(i + 1) / float(segs)
			parts.append(_ext_xz(-0.20, 0.0, [
				Vector2(cos(a0) * 0.78, 2.0 + sin(a0) * 0.78),
				Vector2(cos(a0) * 1.02, 2.0 + sin(a0) * 1.02),
				Vector2(cos(a1) * 1.02, 2.0 + sin(a1) * 1.02),
				Vector2(cos(a1) * 0.78, 2.0 + sin(a1) * 0.78),
			], reg))
		parts.append(_box(-0.12, 0.12, -0.24, 0.0, 2.74, 3.08, reg))
		out["kit_x_at_2_%s" % mk] = [RoomCreator.merge_meshes(parts), detail_png, 0.82]


# ---------------------------------------------------------------- 4. Draggable Fire Escapes
static func _fire_escape_landing(w: float, irn: Array) -> Array:
	var hx := w * 0.5
	var parts: Array = [
		_box(-hx, hx, -1.20, -1.12, -0.08, 0.0, irn),
		_box(-hx, hx, -0.08, 0.0, -0.08, 0.0, irn),
		_box(-hx, -hx + 0.08, -1.12, -0.08, -0.08, 0.0, irn),
		_box(hx - 0.08, hx, -1.12, -0.08, -0.08, 0.0, irn),
	]
	var n_slats := maxi(5, int(roundf(w / 0.14)))
	for i in n_slats:
		var sx := lerpf(-hx + 0.12, hx - 0.12, float(i) / float(n_slats - 1))
		parts.append(_box(sx - 0.015, sx + 0.015, -1.12, -0.08, -0.05, -0.01, irn))
	parts.append(_railing_x(-hx + 0.04, hx - 0.04, -1.16, 0.0, "irn"))
	parts.append(_railing_y(-hx + 0.04, -1.16, 0.0, 0.0, "irn"))
	parts.append(_railing_y(hx - 0.04, -1.16, 0.0, 0.0, "irn"))
	# Wall support brackets under landing
	for bx in [-hx + 0.25, hx - 0.25]:
		parts.append(_beam(Vector3(bx, 0.0, -0.75), Vector3(bx, -1.10, -0.06), 0.03, 0.03, irn))
	return parts


static func _fire_escape_stair_parts(h: float, offset_x: float, offset_y: float, irn: Array) -> Array:
	var parts: Array = []
	var n := int(h / 0.25)
	for i in n:
		var t := float(i) / float(n)
		var y := offset_y - t * 2.0
		var z := float(i) * 0.25
		parts.append(_box(offset_x - 0.38, offset_x + 0.38, y - 0.24, y, z, z + 0.04, irn))
	for sx in [offset_x - 0.40, offset_x + 0.40]:
		parts.append(_beam(Vector3(sx, offset_y, 0.0), Vector3(sx, offset_y - 2.0, h), 0.025, 0.055, irn))
		parts.append(_beam(Vector3(sx, offset_y, 0.90), Vector3(sx, offset_y - 2.0, h + 0.90), 0.02, 0.02, irn))
		parts.append(_box(sx - 0.02, sx + 0.02, offset_y - 0.02, offset_y + 0.02, 0.0, 0.90, irn))
		parts.append(_box(sx - 0.02, sx + 0.02, offset_y - 2.02, offset_y - 1.98, h, h + 0.90, irn))
	return parts


static func _build_fire_escapes(detail_png: PackedByteArray, out: Dictionary) -> void:
	var irn := _reg("mtl_irn")
	for w in [2, 4]:
		out["kit_x_fe_l%d" % w] = [RoomCreator.merge_meshes(_fire_escape_landing(float(w), irn)), detail_png, 0.5]
	for hspec in [[3, 3.0], [4, 4.0]]:
		var hk := int(hspec[0])
		var H := float(hspec[1])
		out["kit_x_fe_s%d" % hk] = [RoomCreator.merge_meshes(_fire_escape_stair_parts(H, 0.0, 0.0, irn)), detail_png, 0.5]
		var full_parts := _fire_escape_landing(4.0, irn)
		full_parts.append_array(_fire_escape_stair_parts(H, 0.95, -1.20, irn))
		out["kit_x_fe_full%d" % hk] = [RoomCreator.merge_meshes(full_parts), detail_png, 0.5]

	# Counterweighted drop ladder (3m)
	var drop_parts: Array = [
		_box(-0.24, -0.20, -0.14, -0.10, 0.0, 3.0, irn),
		_box(0.20, 0.24, -0.14, -0.10, 0.0, 3.0, irn),
	]
	for z in [0.4, 1.5, 2.6]:
		drop_parts.append(_box(-0.24, -0.20, -0.12, 0.0, z - 0.02, z + 0.02, irn))
		drop_parts.append(_box(0.20, 0.24, -0.12, 0.0, z - 0.02, z + 0.02, irn))
	for i in 10:
		var rz := 0.15 + float(i) * 0.30
		drop_parts.append(_box(-0.20, 0.20, -0.13, -0.11, rz - 0.015, rz + 0.015, irn))
	out["kit_x_fe_drop"] = [RoomCreator.merge_meshes(drop_parts), detail_png, 0.5]


# ---------------------------------------------------------------- 5. Stairs & Standalone Railings
static func _build_stairs_and_rails(detail_png: PackedByteArray, out: Dictionary) -> void:
	var irn := _reg("mtl_irn")
	var wod := _reg("dec_wod")
	var cnc := _reg("dec_cnc")
	var stn := _reg("trm_stn")

	# Full-flight exterior/interior stairs (1.2m wide, 3m/4m rise)
	for hspec in [[3, 3.0, 3.6], [4, 4.0, 4.4]]:
		var hk := int(hspec[0])
		var H := float(hspec[1])
		var run := float(hspec[2])
		for mat in [["irn", irn], ["wod", wod]]:
			var mk := str(mat[0])
			var reg: Array = mat[1]
			var parts: Array = []
			var n := int(H / 0.25)
			var dy := run / float(n)
			for i in n:
				var y0 := -float(i + 1) * dy
				var y1 := y0 + dy + 0.04
				var z0 := float(i) * 0.25
				parts.append(_box(-0.56, 0.56, y0, y1, z0, z0 + 0.05, reg))
			for sx in [-0.58, 0.58]:
				parts.append(_beam(Vector3(sx, 0.0, 0.0), Vector3(sx, -run, H), 0.035, 0.08, reg))
				parts.append(_beam(Vector3(sx, 0.0, 0.92), Vector3(sx, -run, H + 0.92), 0.025, 0.025, reg))
				for k in 5:
					var t := float(k) / 4.0
					parts.append(_box(sx - 0.02, sx + 0.02, -run * t - 0.02, -run * t + 0.02, H * t, H * t + 0.92, reg))
			out["kit_x_st_%d_%s" % [hk, mk]] = [RoomCreator.merge_meshes(parts), detail_png, 0.7]

	# Entry stoop stairs (2m wide, 4 steps, 0.8m rise)
	for mat in [["cnc", cnc], ["stn", stn]]:
		var mk := str(mat[0])
		var reg: Array = mat[1]
		var stoop: Array = []
		for i in 4:
			var y0 := -1.6 + float(i) * 0.40
			var z1 := float(i + 1) * 0.20
			stoop.append(_box(-0.92, 0.92, y0, 0.0, 0.0, z1, reg))
		# Cheek walls + iron handrails
		for sx in [-0.96, 0.96]:
			stoop.append(_box(sx - 0.08, sx + 0.08, -1.60, 0.0, 0.0, 0.92, reg))
			stoop.append(_beam(Vector3(sx, -1.55, 0.96), Vector3(sx, -0.05, 1.56), 0.025, 0.025, irn))
		out["kit_x_st_s_%s" % mk] = [RoomCreator.merge_meshes(stoop), detail_png, 0.82]

	# Standalone draggable railings (2m & 4m)
	for sz in [2, 4]:
		var hx := float(sz) * 0.5
		for st in ["irn", "gls", "wod"]:
			out["kit_x_rl_%d_%s" % [sz, st]] = [_railing_x(-hx, hx, 0.0, 0.0, st), detail_png, 0.55]


# ---------------------------------------------------------------- 6. Facade Depth, Structural & Interior Features
static func _build_facade_and_structural(detail_png: PackedByteArray, out: Dictionary) -> void:
	var irn := _reg("mtl_irn")
	var stl := _reg("mtl_stl")
	var wod := _reg("dec_wod")
	var stn := _reg("trm_stn")
	var wht := _reg("trm_wht")
	var drk := _reg("trm_drk")
	var gls := _reg("glass")
	var sol := _reg("plt_sol")
	var fol := _reg("plt_fol")

	# Projecting 3D Bay Windows (2m wide, y in [-0.65, 0])
	for fc in ["wht", "blk", "wod"]:
		var freg := _reg("frm_" + fc)
		var bw: Array = [
			_box(-1.02, 1.02, -0.68, 0.0, 0.65, 0.82, freg),
			_box(-1.04, 1.04, -0.70, 0.0, 2.25, 2.42, freg),
			_box(-0.98, 0.98, -0.62, 0.0, 0.82, 2.25, gls),
			_box(-1.02, -0.94, -0.66, 0.0, 0.82, 2.25, freg),
			_box(0.94, 1.02, -0.66, 0.0, 0.82, 2.25, freg),
			_box(-0.36, -0.28, -0.66, -0.58, 0.82, 2.25, freg),
			_box(0.28, 0.36, -0.66, -0.58, 0.82, 2.25, freg),
		]
		out["kit_x_bw_2_%s" % fc] = [RoomCreator.merge_meshes(bw), detail_png, 0.45]

	# Juliet balconies (2m wide, y in [-0.35, 0])
	for st in ["irn", "gls"]:
		var jb: Array = [
			_box(-1.0, 1.0, -0.35, 0.0, -0.08, 0.0, irn if st == "irn" else stn),
			_railing_x(-0.96, 0.96, -0.32, 0.0, st),
			_railing_y(-0.96, -0.32, 0.0, 0.0, st),
			_railing_y(0.96, -0.32, 0.0, 0.0, st),
		]
		out["kit_x_jb_2_%s" % st] = [RoomCreator.merge_meshes(jb), detail_png, 0.55]

	# Architectural Columns (3m & 4m)
	for hspec in [[3, 3.0], [4, 4.0]]:
		var hk := int(hspec[0])
		var H := float(hspec[1])
		for mat in [["stn", stn], ["wht", wht]]:
			var mk := str(mat[0])
			var reg: Array = mat[1]
			var col: Array = [
				_box(-0.24, 0.24, -0.24, 0.24, 0.0, 0.24, reg),
				_cyl(0.0, 0.0, 0.24, H - 0.24, 0.18, 0.15, 14, reg),
				_box(-0.24, 0.24, -0.24, 0.24, H - 0.24, H, reg),
			]
			out["kit_x_cl_%d_%s" % [hk, mk]] = [RoomCreator.merge_meshes(col), detail_png, 0.82]
		# Steel I-beam column
		var scol: Array = [
			_box(-0.20, 0.20, -0.20, 0.20, 0.0, 0.05, irn),
			_box(-0.14, 0.14, -0.14, -0.09, 0.05, H - 0.05, irn),
			_box(-0.14, 0.14, 0.09, 0.14, 0.05, H - 0.05, irn),
			_box(-0.03, 0.03, -0.09, 0.09, 0.05, H - 0.05, irn),
			_box(-0.20, 0.20, -0.20, 0.20, H - 0.05, H, irn),
		]
		out["kit_x_cl_%d_irn" % hk] = [RoomCreator.merge_meshes(scol), detail_png, 0.55]

	# Wall Corbels / Knee Braces
	for mat in [["stn", stn], ["wod", wod], ["irn", irn]]:
		var mk := str(mat[0])
		var reg: Array = mat[1]
		var cb: Array = [
			_box(-0.10, 0.10, -0.55, 0.0, -0.12, 0.0, reg),
			_box(-0.10, 0.10, -0.12, 0.0, -0.65, -0.12, reg),
			_beam(Vector3(0.0, -0.06, -0.60), Vector3(0.0, -0.50, -0.08), 0.06, 0.06, reg),
		]
		out["kit_x_cb_%s" % mk] = [RoomCreator.merge_meshes(cb), detail_png, 0.78]

	# Stepped Stone Wall Buttresses (3m & 4m)
	for hspec in [[3, 3.0], [4, 4.0]]:
		var hk := int(hspec[0])
		var H := float(hspec[1])
		var bt: Array = [
			_box(-0.24, 0.24, -0.70, 0.0, 0.0, H * 0.38, stn),
			_box(-0.20, 0.20, -0.52, 0.0, H * 0.38, H * 0.72, stn),
			_box(-0.16, 0.16, -0.34, 0.0, H * 0.72, H, stn),
		]
		out["kit_x_bt_%d_stn" % hk] = [RoomCreator.merge_meshes(bt), detail_png, 0.85]

	# Exposed Ceiling Beams / Trusses (4m along X)
	var bm_wod: Array = [
		_box(-2.0, 2.0, -0.12, 0.12, -0.28, 0.0, wod),
		_box(-2.0, -1.72, -0.14, 0.14, -0.52, -0.28, wod),
		_box(1.72, 2.0, -0.14, 0.14, -0.52, -0.28, wod),
	]
	out["kit_x_bm_4_wod"] = [RoomCreator.merge_meshes(bm_wod), detail_png, 0.75]
	var bm_irn: Array = [
		_box(-2.0, 2.0, -0.10, 0.10, -0.06, 0.0, irn),
		_box(-2.0, 2.0, -0.10, 0.10, -0.36, -0.30, irn),
	]
	for i in 8:
		var x0 := lerpf(-1.95, 1.45, float(i) / 7.0)
		var x1 := x0 + 0.50
		bm_irn.append(_beam(Vector3(x0, 0.0, -0.33), Vector3(x1, 0.0, -0.03), 0.025, 0.025, irn))
	out["kit_x_bm_4_irn"] = [RoomCreator.merge_meshes(bm_irn), detail_png, 0.5]

	# Architectural Planter Boxes with Foliage (1m & 2m)
	for spec in [[1, "stn", stn], [2, "stn", stn], [2, "wod", wod]]:
		var w := int(spec[0])
		var mk := str(spec[1])
		var reg: Array = spec[2]
		var hx := float(w) * 0.5
		var pl: Array = [
			_box(-hx, hx, -0.32, 0.32, 0.0, 0.52, reg),
			_box(-hx - 0.04, hx + 0.04, -0.36, 0.36, 0.46, 0.54, reg),
			_box(-hx + 0.05, hx - 0.05, -0.27, 0.27, 0.44, 0.48, sol),
		]
		var n_shrub := w * 2
		for i in n_shrub:
			var fx := lerpf(-hx + 0.26, hx - 0.26, float(i) / float(maxi(1, n_shrub - 1))) if n_shrub > 1 else 0.0
			pl.append(_box(fx - 0.20, fx + 0.20, -0.20, 0.20, 0.48, 0.88, fol))
			pl.append(_box(fx - 0.14, fx + 0.14, -0.14, 0.14, 0.86, 1.06, fol))
		out["kit_x_pl_%d_%s" % [w, mk]] = [RoomCreator.merge_meshes(pl), detail_png, 0.82]

	# Wall-mounted AC condenser, Exhaust Duct, Vertical Pipes
	out["kit_x_ac_w"] = [RoomCreator.merge_meshes([
		_box(-0.42, 0.42, -0.46, -0.10, 0.0, 0.58, wht),
		_box(-0.34, 0.10, -0.49, -0.46, 0.08, 0.50, drk),
		_box(-0.38, -0.32, -0.42, 0.0, -0.18, 0.0, irn),
		_box(0.32, 0.38, -0.42, 0.0, -0.18, 0.0, irn),
	]), detail_png, 0.65]
	out["kit_x_ex_d"] = [RoomCreator.merge_meshes([
		_box(-0.22, 0.22, -0.42, 0.0, 0.0, 0.44, stl),
		_box(-0.20, 0.20, -0.46, -0.42, -0.14, 0.40, stl),
	]), detail_png, 0.5]
	for hspec in [[3, 3.0], [4, 4.0]]:
		var hk := int(hspec[0])
		var H := float(hspec[1])
		var pp: Array = [_cyl(0.0, -0.09, 0.0, H, 0.045, 0.045, 10, stl)]
		for z in [0.4, H * 0.5, H - 0.4]:
			pp.append(_box(-0.08, 0.08, -0.14, 0.0, z - 0.025, z + 0.025, irn))
		out["kit_x_pp_v%d" % hk] = [RoomCreator.merge_meshes(pp), detail_png, 0.5]


static func build_all(detail_png: PackedByteArray, wall_a_png: PackedByteArray) -> Dictionary:
	var out := {}
	_build_walkways(detail_png, out)
	_build_overhangs(detail_png, out)
	_build_arches(detail_png, wall_a_png, out)
	_build_fire_escapes(detail_png, out)
	_build_stairs_and_rails(detail_png, out)
	_build_facade_and_structural(detail_png, out)
	BuildKitArchMore.build_more(detail_png, wall_a_png, out)
	return out


static func all_models() -> PackedStringArray:
	var out := PackedStringArray()
	for sz in [2, 4]:
		for mk in ["irn", "cnc", "wod"]:
			out.append("kit_x_wk_%d_%s" % [sz, mk])
	for mk in ["irn", "cnc", "wod"]:
		out.append("kit_x_wk_c_%s" % mk)
	for sz in [2, 4]:
		for mk in ["drk", "stn", "wod", "ter"]:
			out.append("kit_x_ov_%d_%s" % [sz, mk])
		for mk in ["stn", "drk"]:
			out.append("kit_x_pt_%d_%s" % [sz, mk])
	for mk in ["wod", "drk"]:
		out.append("kit_x_pg_4_%s" % mk)
	for sz in [2, 4]:
		for mk in ["stn", "wht", "drk", "brk"]:
			out.append("kit_x_ar_%d_%s" % [sz, mk])
	for mk in ["stn", "wht"]:
		out.append("kit_x_at_2_%s" % mk)
	for w in [2, 4]:
		out.append("kit_x_fe_l%d" % w)
	for hk in [3, 4]:
		out.append("kit_x_fe_s%d" % hk)
		out.append("kit_x_fe_full%d" % hk)
	out.append("kit_x_fe_drop")
	for hk in [3, 4]:
		for mk in ["irn", "wod"]:
			out.append("kit_x_st_%d_%s" % [hk, mk])
	for mk in ["cnc", "stn"]:
		out.append("kit_x_st_s_%s" % mk)
	for sz in [2, 4]:
		for st in ["irn", "gls", "wod"]:
			out.append("kit_x_rl_%d_%s" % [sz, st])
	for fc in ["wht", "blk", "wod"]:
		out.append("kit_x_bw_2_%s" % fc)
	for st in ["irn", "gls"]:
		out.append("kit_x_jb_2_%s" % st)
	for hk in [3, 4]:
		for mk in ["stn", "wht", "irn"]:
			out.append("kit_x_cl_%d_%s" % [hk, mk])
	for mk in ["stn", "wod", "irn"]:
		out.append("kit_x_cb_%s" % mk)
	for hk in [3, 4]:
		out.append("kit_x_bt_%d_stn" % hk)
	for mk in ["wod", "irn"]:
		out.append("kit_x_bm_4_%s" % mk)
	out.append("kit_x_pl_1_stn")
	out.append("kit_x_pl_2_stn")
	out.append("kit_x_pl_2_wod")
	out.append("kit_x_ac_w")
	out.append("kit_x_ex_d")
	out.append("kit_x_pp_v3")
	out.append("kit_x_pp_v4")
	out.append_array(BuildKitArchMore.more_models())
	return out


static func generate_family(dir: String, atlases: Dictionary) -> Dictionary:
	var meshes := build_all(atlases["detail"], atlases["wall_a"])
	var written := PackedStringArray()
	var keys := meshes.keys()
	keys.sort()
	for nm in keys:
		var name_s := str(nm)
		if name_s.length() > 25:
			return {"ok": false, "models": written, "err": "Kit name exceeds 25 chars: %s" % name_s}
		var spec: Array = meshes[nm]
		var e := RoomCreator.write_glb(dir.path_join(name_s + ".glb"), spec[0], spec[1], name_s, float(spec[2]), false)
		if e != OK:
			return {"ok": false, "models": written, "err": "Could not write %s.glb (%s)" % [name_s, error_string(e)]}
		written.append(name_s)
	return {"ok": true, "models": written, "err": ""}
