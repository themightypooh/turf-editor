## Procedural Exterior Kit Mesh Builders for Wave B (7 families):
##   ext_walls_a, ext_walls_b, ext_windows, ext_trims, ext_balconies, ext_roofs, ext_decor
class_name BuildKitExt
extends RefCounted

const WALL_LENS := [
	["4", 4.0], ["2", 2.0], ["1", 1.0],
	["05", 0.5], ["025", 0.25], ["dg", 4.0 * 1.41421356237],
]
const PITCH_LENS := [
	["4", 4.0], ["2", 2.0], ["1", 1.0], ["05", 0.5], ["025", 0.25],
]
const HEIGHTS := [["3", 3.0], ["4", 4.0]]
const FRAMES := ["wht", "blk", "wod"]
const SHUTTER_COLS := ["grn", "blu", "wht", "blk"]
const AWNING_COLS := ["red", "grn", "blu", "blk", "wht", "rws", "gws", "bws"]
const TRIM_PROFS := ["cor", "bnd", "pln", "cap", "ldg", "spt"]
const TRIM_FINS := ["stn", "wht", "drk"]
const BALC_FINS := ["cnc", "tle", "wod"]
const RAIL_STYLES := ["irn", "gls", "cnc", "wod", "bal", "cbl"]
const RAIL_LENS := [["4", 4.0], ["2", 2.0], ["1", 1.0], ["05", 0.5], ["15", 1.5], ["10", 1.0]]
const ROOF_MATS := ["ter", "shg", "mtl", "slt", "cop", "thc"]
const ROOF_SPANS := [2, 4, 6, 8, 10, 12, 14, 16]
const GABLE_FINS := ["sidw", "plsw", "stuc", "brkr"]
const DECO_COLS := ["pnk", "cyn", "yel", "mnt", "cor", "wht"]

const WIN_BAY_SPECS := {
	"sgl": [1.0, 0.70, 1.0, 2.2],
	"tal": [1.0, 0.70, 0.5, 2.5],
	"prt": [1.0, 0.70, 1.35, 2.05],
	"par": [2.0, 1.50, 1.0, 2.2],
	"bnd": [2.0, 1.70, 1.1, 2.3],
	"shp": [2.0, 1.70, 0.4, 2.5],
	"gar": [4.0, 3.20, 0.0, 2.5],
}

const FAKE_WIN_TYPES := ["sgl", "tal", "prt", "par", "bnd", "shp"]
const PANE_TYPES := ["sgl", "tal", "prt", "par", "bnd", "shp", "dor"]


# ---------------------------------------------------------------- helpers
static func _wall_reg(style: String) -> Array:
	if BuildKitExtTex.is_wall_a(style):
		return BuildKitExtTex.wall_a_region(style)
	if BuildKitExtTex.is_wall_c(style):
		return BuildKitExtTex.wall_c_region(style)
	return BuildKitExtTex.wall_b_region(style)


static func _skin_panel(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, reg: Array, tiled: bool) -> Dictionary:
	var parts: Array = []
	if tiled:
		parts.append(BuildKitExtTex.tiled_face("-y", x0, x1, y0, y1, z0, z1, reg))
	else:
		parts.append(BuildKitExtTex.ext_box(x0, x1, y0, y1, z0, z1, {"-y": [reg, [Vector3(x0, y0, z0), Vector3(x1, y1, z1)]]}))
	parts.append(BuildKitExtTex.ext_box(x0, x1, y0, y1, z0, z1, {
		"+y": [reg, null], "-x": [reg, null], "+x": [reg, null], "+z": [reg, null], "-z": [reg, null],
	}))
	return RoomCreator.merge_meshes(parts)


static func _skin_with_hole(L: float, z0: float, z1: float, hole_w: float, hole_z0: float, hole_z1: float, reg: Array, tiled: bool, reveal := 0.06) -> Dictionary:
	var hx := L * 0.5
	var hw := minf(hole_w * 0.5, hx - 0.08)
	var y0 := -0.15
	var y1 := -0.10
	var ry0 := -0.10 - reveal
	var parts: Array = []
	# Left & right piers
	parts.append(_skin_panel(-hx, -hw, y0, y1, z0, z1, reg, tiled))
	parts.append(_skin_panel(hw, hx, y0, y1, z0, z1, reg, tiled))
	# Lintel above hole
	if hole_z1 < z1 - 1e-4:
		parts.append(_skin_panel(-hw, hw, y0, y1, hole_z1, z1, reg, tiled))
	# Sill below hole
	if hole_z0 > z0 + 1e-4:
		parts.append(_skin_panel(-hw, hw, y0, y1, z0, hole_z0, reg, tiled))
	# 6cm reveal frame around opening
	parts.append(BuildKitExtTex.ext_box_all(-hw - 0.02, -hw, ry0, y1, hole_z0, hole_z1, reg))
	parts.append(BuildKitExtTex.ext_box_all(hw, hw + 0.02, ry0, y1, hole_z0, hole_z1, reg))
	parts.append(BuildKitExtTex.ext_box_all(-hw - 0.02, hw + 0.02, ry0, y1, hole_z1, hole_z1 + 0.02, reg))
	if hole_z0 > 0.05:
		parts.append(BuildKitExtTex.ext_box_all(-hw - 0.02, hw + 0.02, ry0, y1, hole_z0 - 0.02, hole_z0, reg))
	return RoomCreator.merge_meshes(parts)


# ---------------------------------------------------------------- 1. ext_walls_a / ext_walls_b
static func _build_wall_style(style: String, png: PackedByteArray, out: Dictionary) -> void:
	var reg := _wall_reg(style)
	var is_mural := BuildKitExtTex.is_mural(style)
	var tiled := not is_mural
	if is_mural:
		for hspec in HEIGHTS:
			var hk := str(hspec[0])
			var H := float(hspec[1])
			var hx := 2.0
			out["kit_bld_sk_4_%s_%s" % [hk, style]] = [_skin_panel(-hx, hx, -0.15, -0.10, -RoomCreator.SLAB, H, reg, false), png, 0.85, false]
		return

	for lspec in WALL_LENS:
		var lt := str(lspec[0])
		var L := float(lspec[1])
		var hx := L * 0.5
		for hspec in HEIGHTS:
			var hk := str(hspec[0])
			var H := float(hspec[1])
			out["kit_bld_sk_%s_%s_%s" % [lt, hk, style]] = [_skin_panel(-hx, hx, -0.15, -0.10, -RoomCreator.SLAB, H, reg, tiled), png, 0.85, false]
		out["kit_bld_pe_%s_%s" % [lt, style]] = [_skin_panel(-hx, hx, -0.15, -0.10, 0.0, RoomCreator.PARAPET, reg, tiled), png, 0.85, false]

	for hspec in HEIGHTS:
		var hk := str(hspec[0])
		var H := float(hspec[1])
		var z0 := -RoomCreator.SLAB
		var z1 := H
		out["kit_bld_skd_%s_%s" % [hk, style]] = [_skin_with_hole(4.0, z0, z1, RoomCreator.DOOR_W, 0.0, RoomCreator.DOOR_H, reg, tiled, 0.06), png, 0.85, false]
		out["kit_bld_skd2_%s_%s" % [hk, style]] = [_skin_with_hole(2.0, z0, z1, RoomCreator.DOOR_W, 0.0, RoomCreator.DOOR_H, reg, tiled, 0.06), png, 0.85, false]


static func build_walls_a(wall_a_png: PackedByteArray) -> Dictionary:
	var out := {}
	for st in BuildKitExtTex.WALL_A_STYLES:
		_build_wall_style(st, wall_a_png, out)
	return out


static func build_walls_b(wall_b_png: PackedByteArray) -> Dictionary:
	var out := {}
	for st in BuildKitExtTex.WALL_B_STYLES:
		_build_wall_style(st, wall_b_png, out)
	for m in ["mur1", "mur2"]:
		_build_wall_style(m, wall_b_png, out)
	return out


static func build_walls_c(wall_c_png: PackedByteArray) -> Dictionary:
	var out := {}
	for st in BuildKitExtTex.WALL_C_STYLES:
		_build_wall_style(st, wall_c_png, out)
	return out


# ---------------------------------------------------------------- 2. ext_windows
static func _shell_rect_bay(L: float, H: float, hw: float, hz0: float, hz1: float) -> Dictionary:
	var hx := L * 0.5
	var t := RoomCreator.WALL_T * 0.5
	var R := H + RoomCreator.SLAB
	var top := R + RoomCreator.PARAPET
	var fac := [Vector3(-hx, -t, -RoomCreator.SLAB), Vector3(hx, t, R)]
	var inn := [Vector3(-hx, -t, 0.0), Vector3(hx, t, H)]
	var par := [Vector3(-hx, -t, R), Vector3(hx, t, top)]
	var band := func(xa: float, xb: float, za: float, zb: float, inside: Array, outside: Array, topf: Variant = "parapet", botf: Variant = null) -> Dictionary:
		return RoomCreator.abox(xa, xb, -t, t, za, zb, {
			"-y": outside, "+y": inside, "-x": ["concrete", null], "+x": ["concrete", null],
			"+z": [topf, null] if topf != null else null,
			"-z": [botf, null] if botf != null else null,
		})
	var parts: Array = [
		band.call(-hx, hx, -RoomCreator.SLAB, 0.0, ["concrete", null], ["facade", fac], null, "concrete"),
		band.call(-hx, hx, H, R, ["ceiling", null], ["facade", fac], null),
		band.call(-hx, hx, R, top, ["parapet", par], ["parapet", par]),
		band.call(-hx, -hw, 0.0, H, ["wallin", inn], ["facade", fac], null),
		band.call(hw, hx, 0.0, H, ["wallin", inn], ["facade", fac], null),
	]
	if hz1 < H:
		parts.append(band.call(-hw, hw, hz1, H, ["wallin", inn], ["facade", fac], null, "concrete"))
	if hz0 > 0.0:
		parts.append(band.call(-hw, hw, 0.0, hz0, ["wallin", inn], ["facade", fac], "concrete", null))
	else:
		parts.append(RoomCreator.abox(-hw, hw, -t, t, -0.02, 0.0, {"+z": ["concrete", null]}))
	return RoomCreator.merge_meshes(parts)


static func _ring_rect_band(hx: float, cz: float, rad: float, sides: int, y_val: float, n_y: float, uv_fn: Callable) -> Dictionary:
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	var n := Vector3(0.0, n_y, 0.0)
	var add_tri := func(a: Vector2, b: Vector2, c: Vector2) -> void:
		var va := Vector3(a.x, y_val, a.y)
		var vb := Vector3(b.x, y_val, b.y)
		var vc := Vector3(c.x, y_val, c.y)
		if (vb - va).cross(vc - va).dot(n) < 0.0:
			var tmp := vb
			vb = vc
			vc = tmp
			var ta := b
			b = c
			c = ta
		var base := pos.size()
		pos.append_array([va, vb, vc])
		nrm.append_array([n, n, n])
		uv.append_array([uv_fn.call(a.x, a.y), uv_fn.call(b.x, b.y), uv_fn.call(c.x, c.y)])
		idx.append_array([base, base + 1, base + 2])
	var proj := func(ca: float, sa: float) -> Vector2:
		var sc := minf(hx / maxf(absf(ca), 1e-6), rad / maxf(absf(sa), 1e-6))
		return Vector2(ca * sc, cz + sa * sc)
	for k in sides:
		var a0 := TAU * float(k) / float(sides)
		var a1 := TAU * float(k + 1) / float(sides)
		var i0 := Vector2(cos(a0) * rad, cz + sin(a0) * rad)
		var i1 := Vector2(cos(a1) * rad, cz + sin(a1) * rad)
		var o0: Vector2 = proj.call(cos(a0), sin(a0))
		var o1: Vector2 = proj.call(cos(a1), sin(a1))
		if absf(absf(o0.x) - hx) < 1e-4 and absf(absf(o1.y - cz) - rad) < 1e-4:
			var cp := Vector2(o0.x, o1.y)
			add_tri.call(i0, o0, cp)
			add_tri.call(i0, cp, o1)
			add_tri.call(i0, o1, i1)
		elif absf(absf(o1.x) - hx) < 1e-4 and absf(absf(o0.y - cz) - rad) < 1e-4:
			var cp := Vector2(o1.x, o0.y)
			add_tri.call(i0, o0, cp)
			add_tri.call(i0, cp, o1)
			add_tri.call(i0, o1, i1)
		else:
			add_tri.call(i0, o0, o1)
			add_tri.call(i0, o1, i1)
	return {"pos": pos, "nrm": nrm, "uv": uv, "idx": idx}


static func _porthole_reveal(cz: float, rad: float, sides: int, y0: float, y1: float, uv_pt: Vector2) -> Dictionary:
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	for k in sides:
		var a0 := TAU * float(k) / float(sides)
		var a1 := TAU * float(k + 1) / float(sides)
		var p0 := Vector2(cos(a0) * rad, cz + sin(a0) * rad)
		var p1 := Vector2(cos(a1) * rad, cz + sin(a1) * rad)
		var n := Vector3(-cos((a0 + a1) * 0.5), 0.0, -sin((a0 + a1) * 0.5)).normalized()
		var b := pos.size()
		pos.append_array([Vector3(p0.x, y0, p0.y), Vector3(p1.x, y0, p1.y), Vector3(p1.x, y1, p1.y), Vector3(p0.x, y1, p0.y)])
		nrm.append_array([n, n, n, n])
		uv.append_array([uv_pt, uv_pt, uv_pt, uv_pt])
		idx.append_array([b, b + 1, b + 2, b, b + 2, b + 3])
	return {"pos": pos, "nrm": nrm, "uv": uv, "idx": idx}


static func _shell_porthole_bay(H: float) -> Dictionary:
	var hx := 0.5
	var t := RoomCreator.WALL_T * 0.5
	var R := H + RoomCreator.SLAB
	var top := R + RoomCreator.PARAPET
	var cz := 1.7
	var rad := 0.35
	var sides := 16
	var fac := [Vector3(-hx, -t, -RoomCreator.SLAB), Vector3(hx, t, R)]
	var inn := [Vector3(-hx, 0.0, 0.0), Vector3(hx, 0.0, H)]
	var par := [Vector3(-hx, -t, R), Vector3(hx, t, top)]
	var band := func(xa: float, xb: float, za: float, zb: float, inside: Array, outside: Array, topf: Variant = "parapet", botf: Variant = null) -> Dictionary:
		return RoomCreator.abox(xa, xb, -t, t, za, zb, {
			"-y": outside, "+y": inside, "-x": ["concrete", null], "+x": ["concrete", null],
			"+z": [topf, null] if topf != null else null,
			"-z": [botf, null] if botf != null else null,
		})
	var shell_uv := func(reg_name: String, frame: Array) -> Callable:
		var reg: Array = RoomCreator.REGIONS[reg_name]
		var rx0 := float(reg[0] + RoomCreator.INSET)
		var ry0 := float(reg[1] + RoomCreator.INSET)
		var rx1 := float(reg[2] - RoomCreator.INSET)
		var ry1 := float(reg[3] - RoomCreator.INSET)
		var lo: Vector3 = frame[0]
		var hi: Vector3 = frame[1]
		return func(x: float, z: float) -> Vector2:
			var u := clampf((x - lo.x) / maxf(hi.x - lo.x, 1e-6), 0.0, 1.0)
			var v := clampf(1.0 - (z - lo.z) / maxf(hi.z - lo.z, 1e-6), 0.0, 1.0)
			return Vector2((rx0 + u * (rx1 - rx0)) / float(RoomCreator.ATLAS), (ry0 + v * (ry1 - ry0)) / float(RoomCreator.ATLAS))
	var parts: Array = [
		band.call(-hx, hx, -RoomCreator.SLAB, 0.0, ["concrete", null], ["facade", fac], null, "concrete"),
		band.call(-hx, hx, H, R, ["ceiling", null], ["facade", fac], null),
		band.call(-hx, hx, R, top, ["parapet", par], ["parapet", par]),
		band.call(-hx, hx, 0.0, cz - rad, ["wallin", inn], ["facade", fac], null),
		band.call(-hx, hx, cz + rad, H, ["wallin", inn], ["facade", fac], null),
		RoomCreator.abox(-hx, hx, -t, t, cz - rad, cz + rad, {"-x": ["concrete", null], "+x": ["concrete", null]}),
		_ring_rect_band(hx, cz, rad, sides, -t, -1.0, shell_uv.call("facade", fac)),
		_ring_rect_band(hx, cz, rad, sides, t, 1.0, shell_uv.call("wallin", inn)),
	]
	var reg_c := Vector2(float(RoomCreator.REGIONS["concrete"][0] + 4) / 1024.0, float(RoomCreator.REGIONS["concrete"][1] + 4) / 1024.0)
	parts.append(_porthole_reveal(cz, rad, sides, -t, t, reg_c))
	return RoomCreator.merge_meshes(parts)


static func _skin_porthole_panel(z0: float, z1: float, reg: Array, tiled: bool) -> Dictionary:
	var hx := 0.5
	var y0 := -0.15
	var y1 := -0.10
	var ry0 := -0.16
	var cz := 1.7
	var rad := 0.35
	var sides := 16
	var rx0 := float(int(reg[0]) + BuildKitExtTex.INSET)
	var ry_0 := float(int(reg[1]) + BuildKitExtTex.INSET)
	var rx1 := float(int(reg[2]) - BuildKitExtTex.INSET)
	var ry_1 := float(int(reg[3]) - BuildKitExtTex.INSET)
	var uv_fn := func(x: float, z: float) -> Vector2:
		var u := clampf((x + hx) / (2.0 * hx), 0.0, 1.0)
		var v := 0.0
		if tiled:
			var tz := 0.7 if z <= cz + 1e-5 else 1.7
			v = clampf(1.0 - (z - tz), 0.0, 1.0)
		else:
			v = clampf(1.0 - (z - z0) / maxf(z1 - z0, 1e-6), 0.0, 1.0)
		return Vector2((rx0 + u * (rx1 - rx0)) / float(BuildKitExtTex.ATLAS), (ry_0 + v * (ry_1 - ry_0)) / float(BuildKitExtTex.ATLAS))
	var uv_mid := Vector2((rx0 + rx1) * 0.5 / float(BuildKitExtTex.ATLAS), (ry_0 + ry_1) * 0.5 / float(BuildKitExtTex.ATLAS))
	var parts: Array = [
		_skin_panel(-hx, hx, y0, y1, z0, cz - rad, reg, tiled),
		_skin_panel(-hx, hx, y0, y1, cz + rad, z1, reg, tiled),
		BuildKitExtTex.ext_box(-hx, hx, y0, y1, cz - rad, cz + rad, {"-x": [reg, null], "+x": [reg, null]}),
		_ring_rect_band(hx, cz, rad, sides, y0, -1.0, uv_fn),
		_ring_rect_band(hx, cz, rad, sides, y1, 1.0, uv_fn),
		_porthole_reveal(cz, rad, sides, ry0, y1, uv_mid),
	]
	return RoomCreator.merge_meshes(parts)


static func _window_frame_mesh(wtype: String, frame_col: String) -> Dictionary:
	var f_reg := BuildKitExtTex.detail_region("frm_" + frame_col)
	var mt := 0.055
	if wtype == "prt":
		var cz := 1.7
		var r_out := 0.35
		var r_in := r_out - mt
		var sides := 16
		var m := _mk_mesh()
		for k in sides:
			var a0 := TAU * float(k) / float(sides)
			var a1 := TAU * float(k + 1) / float(sides)
			var i0 := Vector2(cos(a0) * r_in, cz + sin(a0) * r_in)
			var i1 := Vector2(cos(a1) * r_in, cz + sin(a1) * r_in)
			var o0 := Vector2(cos(a0) * r_out, cz + sin(a0) * r_out)
			var o1 := Vector2(cos(a1) * r_out, cz + sin(a1) * r_out)
			_add_quad(m, Vector3(o0.x, -0.18, o0.y), Vector3(o1.x, -0.18, o1.y), Vector3(i1.x, -0.18, i1.y), Vector3(i0.x, -0.18, i0.y), f_reg)
			_add_quad(m, Vector3(i0.x, 0.12, i0.y), Vector3(i1.x, 0.12, i1.y), Vector3(o1.x, 0.12, o1.y), Vector3(o0.x, 0.12, o0.y), f_reg)
			_add_quad(m, Vector3(o0.x, 0.12, o0.y), Vector3(o1.x, 0.12, o1.y), Vector3(o1.x, -0.18, o1.y), Vector3(o0.x, -0.18, o0.y), f_reg)
			_add_quad(m, Vector3(i0.x, -0.18, i0.y), Vector3(i1.x, -0.18, i1.y), Vector3(i1.x, 0.12, i1.y), Vector3(i0.x, 0.12, i0.y), f_reg)
		return m
	var spec: Array = WIN_BAY_SPECS[wtype]
	var hw := float(spec[1]) * 0.5
	var z0 := float(spec[2])
	var z1 := float(spec[3])
	var parts: Array = [
		# 8cm proud exterior frame + interior trim
		BuildKitExtTex.ext_box_all(-hw, -hw + mt, -0.18, 0.12, z0, z1, f_reg),
		BuildKitExtTex.ext_box_all(hw - mt, hw, -0.18, 0.12, z0, z1, f_reg),
		BuildKitExtTex.ext_box_all(-hw, hw, -0.18, 0.12, z1 - mt, z1, f_reg),
		BuildKitExtTex.ext_box_all(-hw, hw, -0.18, 0.12, z0, z0 + mt, f_reg),
		# Exterior sill
		BuildKitExtTex.ext_box_all(-hw - 0.04, hw + 0.04, -0.22, -0.10, z0 - 0.04, z0 + 0.01, f_reg),
	]
	if wtype == "par" or wtype == "bnd":
		parts.append(BuildKitExtTex.ext_box_all(-0.025, 0.025, -0.16, 0.08, z0 + mt, z1 - mt, f_reg))
	if wtype == "shp":
		parts.append(BuildKitExtTex.ext_box_all(-hw + mt, hw - mt, -0.16, -0.06, z0 + mt, z0 + 0.45, f_reg))
		parts.append(BuildKitExtTex.ext_box_all(-hw + mt, hw - mt, -0.16, 0.08, z1 - 0.45, z1 - mt, f_reg))
	if wtype == "gar":
		var rib_reg := BuildKitExtTex.detail_region("mtl_rib")
		parts.append(BuildKitExtTex.ext_box_all(-hw + mt, hw - mt, -0.14, -0.04, z0, z1 - 0.25, rib_reg))
		parts.append(BuildKitExtTex.ext_box_all(-hw, hw, -0.19, 0.10, z1 - 0.25, z1, f_reg))
	return RoomCreator.merge_meshes(parts)


static func _fake_window_mesh(wtype: String, frame_col: String) -> Dictionary:
	var spec: Array = WIN_BAY_SPECS[wtype]
	var hw := float(spec[1]) * 0.5
	var z0 := float(spec[2])
	var z1 := float(spec[3])
	var f_reg := BuildKitExtTex.detail_region("frm_" + frame_col)
	var g_reg := BuildKitExtTex.detail_region("glass")
	var mt := 0.055
	var parts: Array = [
		BuildKitExtTex.ext_box_all(-hw, -hw + mt, -0.18, -0.10, z0, z1, f_reg),
		BuildKitExtTex.ext_box_all(hw - mt, hw, -0.18, -0.10, z0, z1, f_reg),
		BuildKitExtTex.ext_box_all(-hw, hw, -0.18, -0.10, z1 - mt, z1, f_reg),
		BuildKitExtTex.ext_box_all(-hw, hw, -0.18, -0.10, z0, z0 + mt, f_reg),
		BuildKitExtTex.ext_box_all(-hw - 0.04, hw + 0.04, -0.22, -0.10, z0 - 0.04, z0 + 0.01, f_reg),
		# Recessed dark glass-swatch pane 4cm behind frame face
		BuildKitExtTex.ext_box_all(-hw + mt, hw - mt, -0.145, -0.135, z0 + mt, z1 - mt, g_reg),
	]
	if wtype == "par" or wtype == "bnd":
		parts.append(BuildKitExtTex.ext_box_all(-0.025, 0.025, -0.18, -0.12, z0 + mt, z1 - mt, f_reg))
	if wtype == "shp":
		parts.append(BuildKitExtTex.ext_box_all(-hw + mt, hw - mt, -0.17, -0.12, z0 + mt, z0 + 0.45, f_reg))
	return RoomCreator.merge_meshes(parts)


static func _pane_mesh(wtype: String, reg: Array) -> Dictionary:
	var hw := 0.32
	var z0 := 1.02
	var z1 := 2.18
	if wtype == "dor":
		hw = RoomCreator.DOOR_W * 0.48
		z0 = 0.05
		z1 = RoomCreator.DOOR_H - 0.05
	else:
		var spec: Array = WIN_BAY_SPECS[wtype]
		hw = float(spec[1]) * 0.48
		z0 = float(spec[2]) + 0.04
		z1 = float(spec[3]) - 0.04
	return BuildKitExtTex.ext_box_all(-hw, hw, -0.02, 0.02, z0, z1, reg)


static func build_windows(shell_png: PackedByteArray, wall_a_png: PackedByteArray, wall_b_png: PackedByteArray, wall_c_png: PackedByteArray, detail_png: PackedByteArray, alpha_png: PackedByteArray) -> Dictionary:
	var out := {}
	# 1. Real shell bays
	for hspec in HEIGHTS:
		var hk := str(hspec[0])
		var H := float(hspec[1])
		for wt in WIN_BAY_SPECS:
			var spec: Array = WIN_BAY_SPECS[wt]
			var wtag := int(spec[0])
			var nm := "kit_bld_wb%d_%s_%s" % [wtag, wt, hk]
			var m := _shell_porthole_bay(H) if wt == "prt" else _shell_rect_bay(float(spec[0]), H, float(spec[1]) * 0.5, float(spec[2]), float(spec[3]))
			out[nm] = [m, shell_png, 0.9, false]
		out["kit_bld_wb2_door_%s" % hk] = [_shell_rect_bay(2.0, H, RoomCreator.DOOR_W * 0.5, 0.0, RoomCreator.DOOR_H), shell_png, 0.9, false]

	# 2. Skin bays (7 hole types x 2 heights x 24 styles)
	var all_styles: Array = []
	for s in BuildKitExtTex.WALL_A_STYLES:
		all_styles.append([s, wall_a_png, true])
	for s in BuildKitExtTex.WALL_B_STYLES:
		all_styles.append([s, wall_b_png, true])
	for s in BuildKitExtTex.WALL_C_STYLES:
		all_styles.append([s, wall_c_png, true])
	for s in ["mur1", "mur2"]:
		all_styles.append([s, wall_b_png, false])

	for st_info in all_styles:
		var st := str(st_info[0])
		var png: PackedByteArray = st_info[1]
		var tiled := bool(st_info[2])
		var reg := _wall_reg(st)
		for hspec in HEIGHTS:
			var hk := str(hspec[0])
			var H := float(hspec[1])
			var z0 := -RoomCreator.SLAB
			var z1 := H
			for wt in WIN_BAY_SPECS:
				var spec: Array = WIN_BAY_SPECS[wt]
				var wtag := int(spec[0])
				var nm := "kit_bld_kb%d_%s_%s_%s" % [wtag, wt, hk, st]
				var sk_mesh := _skin_porthole_panel(z0, z1, reg, tiled) if wt == "prt" else _skin_with_hole(float(spec[0]), z0, z1, float(spec[1]), float(spec[2]), float(spec[3]), reg, tiled)
				out[nm] = [sk_mesh, png, 0.85, false]
			out["kit_bld_kb2_dor_%s_%s" % [hk, st]] = [_skin_with_hole(2.0, z0, z1, RoomCreator.DOOR_W, 0.0, RoomCreator.DOOR_H, reg, tiled), png, 0.85, false]

	# 3. Frames
	for wt in WIN_BAY_SPECS:
		for fc in FRAMES:
			out["kit_bld_wf_%s_%s" % [wt, fc]] = [_window_frame_mesh(wt, fc), detail_png, 0.45, false]

	# 4. Privacy & cutout decorative panes
	var g_reg := BuildKitExtTex.detail_region("glass")
	for pt in PANE_TYPES:
		out["kit_bld_gp_%s" % pt] = [_pane_mesh(pt, g_reg), detail_png, 0.15, false]
		out["kit_bld_gl_%s" % pt] = [_pane_mesh(pt, BuildKitExtTex.alpha_region("pan_" + pt)), alpha_png, 0.4, true]

	# 5. Fake windows (18)
	for wt in FAKE_WIN_TYPES:
		for fc in FRAMES:
			out["kit_bld_wn_%s_%s" % [wt, fc]] = [_fake_window_mesh(wt, fc), detail_png, 0.35, false]

	# 6. Shutters (8), Window boxes (2), Security bars (2)
	for wt in ["sgl", "tal"]:
		var spec: Array = WIN_BAY_SPECS[wt]
		var hw := float(spec[1]) * 0.5
		var z0 := float(spec[2])
		var z1 := float(spec[3])
		for col in SHUTTER_COLS:
			var sreg := BuildKitExtTex.detail_region("sht_" + col)
			var m := RoomCreator.merge_meshes([
				BuildKitExtTex.ext_box_all(-hw - 0.30, -hw - 0.02, -0.17, -0.11, z0, z1, sreg),
				BuildKitExtTex.ext_box_all(hw + 0.02, hw + 0.30, -0.17, -0.11, z0, z1, sreg),
			])
			out["kit_bld_sh_%s_%s" % [wt, col]] = [m, detail_png, 0.7, false]

	for wt in ["sgl", "par"]:
		var spec: Array = WIN_BAY_SPECS[wt]
		var hw := float(spec[1]) * 0.5
		var z0 := float(spec[2])
		var wx := RoomCreator.merge_meshes([
			BuildKitExtTex.ext_box_all(-hw, hw, -0.34, -0.12, z0 - 0.22, z0 - 0.04, BuildKitExtTex.detail_region("frm_wod")),
			BuildKitExtTex.ext_box_all(-hw + 0.03, hw - 0.03, -0.31, -0.14, z0 - 0.06, z0 - 0.02, BuildKitExtTex.detail_region("plt_sol")),
			BuildKitExtTex.ext_box_all(-hw + 0.04, hw - 0.04, -0.32, -0.14, z0 - 0.02, z0 + 0.14, BuildKitExtTex.detail_region("plt_fol")),
		])
		out["kit_bld_wx_%s" % wt] = [wx, detail_png, 0.85, false]

		var z1 := float(spec[3])
		var bars: Array = [
			BuildKitExtTex.ext_box_all(-hw, hw, -0.20, -0.17, z0 + 0.06, z0 + 0.08, BuildKitExtTex.detail_region("mtl_irn")),
			BuildKitExtTex.ext_box_all(-hw, hw, -0.20, -0.17, z1 - 0.08, z1 - 0.06, BuildKitExtTex.detail_region("mtl_irn")),
		]
		var n_bars := maxi(3, int(roundf(float(spec[1]) / 0.18)))
		for i in n_bars:
			var bx := lerpf(-hw + 0.06, hw - 0.06, float(i) / float(n_bars - 1))
			bars.append(BuildKitExtTex.ext_box_all(bx - 0.012, bx + 0.012, -0.20, -0.17, z0, z1, BuildKitExtTex.detail_region("mtl_irn")))
		out["kit_x_bar_%s" % wt] = [RoomCreator.merge_meshes(bars), detail_png, 0.5, false]

	return out


# ---------------------------------------------------------------- geometry helpers
static func _mk_mesh() -> Dictionary:
	return {"pos": PackedVector3Array(), "nrm": PackedVector3Array(), "uv": PackedVector2Array(), "idx": PackedInt32Array()}


static func _add_tri(m: Dictionary, a: Vector3, b: Vector3, c: Vector3, reg: Array, uva := Vector2(0.0, 1.0), uvb := Vector2(1.0, 1.0), uvc := Vector2(0.5, 0.0)) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-12:
		return
	n = n.normalized()
	var pos: PackedVector3Array = m["pos"]
	var nrm: PackedVector3Array = m["nrm"]
	var uv: PackedVector2Array = m["uv"]
	var idx: PackedInt32Array = m["idx"]
	var base := pos.size()
	pos.append_array([a, b, c])
	nrm.append_array([n, n, n])
	uv.append_array([
		BuildKitExtTex._uv_in_region(uva.x, uva.y, reg),
		BuildKitExtTex._uv_in_region(uvb.x, uvb.y, reg),
		BuildKitExtTex._uv_in_region(uvc.x, uvc.y, reg),
	])
	idx.append_array([base, base + 1, base + 2])


static func _add_quad(m: Dictionary, a: Vector3, b: Vector3, c: Vector3, d: Vector3, reg: Array, u0 := 0.0, v0 := 0.0, u1 := 1.0, v1 := 1.0) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-12:
		return
	n = n.normalized()
	var pos: PackedVector3Array = m["pos"]
	var nrm: PackedVector3Array = m["nrm"]
	var uv: PackedVector2Array = m["uv"]
	var idx: PackedInt32Array = m["idx"]
	var base := pos.size()
	pos.append_array([a, b, c, d])
	nrm.append_array([n, n, n, n])
	uv.append_array([
		BuildKitExtTex._uv_in_region(u0, v1, reg),
		BuildKitExtTex._uv_in_region(u1, v1, reg),
		BuildKitExtTex._uv_in_region(u1, v0, reg),
		BuildKitExtTex._uv_in_region(u0, v0, reg),
	])
	idx.append_array([base, base + 1, base + 2, base, base + 2, base + 3])


static func _ensure_ccw_2d(pts: Array) -> PackedVector2Array:
	var area := 0.0
	var n := pts.size()
	for i in n:
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[(i + 1) % n]
		area += a.x * b.y - b.x * a.y
	var out := PackedVector2Array()
	if area >= 0.0:
		for p in pts:
			out.append(p)
	else:
		for i in range(n - 1, -1, -1):
			out.append(pts[i])
	return out


static func _extrude_yz_x(x0: float, x1: float, pts_in: Array, reg: Array) -> Dictionary:
	var m := _mk_mesh()
	var pts := _ensure_ccw_2d(pts_in)
	var n := pts.size()
	for i in n:
		var p0: Vector2 = pts[i]
		var p1: Vector2 = pts[(i + 1) % n]
		_add_quad(m, Vector3(x0, p0.x, p0.y), Vector3(x0, p1.x, p1.y), Vector3(x1, p1.x, p1.y), Vector3(x1, p0.x, p0.y), reg)
	var tris := Geometry2D.triangulate_polygon(pts)
	for t in range(0, tris.size(), 3):
		var p0: Vector2 = pts[tris[t]]
		var p1: Vector2 = pts[tris[t + 1]]
		var p2: Vector2 = pts[tris[t + 2]]
		_add_tri(m, Vector3(x1, p0.x, p0.y), Vector3(x1, p1.x, p1.y), Vector3(x1, p2.x, p2.y), reg)
		_add_tri(m, Vector3(x0, p0.x, p0.y), Vector3(x0, p2.x, p2.y), Vector3(x0, p1.x, p1.y), reg)
	return m


static func _extrude_xz_y(y0: float, y1: float, pts_in: Array, reg: Array) -> Dictionary:
	var m := _mk_mesh()
	var pts := _ensure_ccw_2d(pts_in)
	var n := pts.size()
	for i in n:
		var p0: Vector2 = pts[i]
		var p1: Vector2 = pts[(i + 1) % n]
		_add_quad(m, Vector3(p0.x, y0, p0.y), Vector3(p1.x, y0, p1.y), Vector3(p1.x, y1, p1.y), Vector3(p0.x, y1, p0.y), reg)
	var tris := Geometry2D.triangulate_polygon(pts)
	for t in range(0, tris.size(), 3):
		var p0: Vector2 = pts[tris[t]]
		var p1: Vector2 = pts[tris[t + 1]]
		var p2: Vector2 = pts[tris[t + 2]]
		_add_tri(m, Vector3(p0.x, y0, p0.y), Vector3(p1.x, y0, p1.y), Vector3(p2.x, y0, p2.y), reg)
		_add_tri(m, Vector3(p0.x, y1, p0.y), Vector3(p2.x, y1, p2.y), Vector3(p1.x, y1, p1.y), reg)
	return m


static func _mitre_corner_yz(pts_in: Array, angle_deg: float, arm_len: float, reg: Array) -> Dictionary:
	var m := _mk_mesh()
	var pts := _ensure_ccw_2d(pts_in)
	var n := pts.size()
	var half_rad := deg_to_rad(angle_deg * 0.5)
	var t_half := tan(half_rad)
	var u_bis := Vector2(sin(half_rad), cos(half_rad))
	var mitre_a := PackedVector3Array()
	var far_a := PackedVector3Array()
	var far_b := PackedVector3Array()
	for i in n:
		var p: Vector2 = pts[i]
		mitre_a.append(Vector3(p.x * t_half, p.x, p.y))
		far_a.append(Vector3(arm_len, p.x, p.y))
		var v := Vector2(arm_len, p.x)
		var r := 2.0 * v.dot(u_bis) * u_bis - v
		far_b.append(Vector3(r.x, r.y, p.y))
	for i in n:
		var j := (i + 1) % n
		_add_quad(m, mitre_a[i], mitre_a[j], far_a[j], far_a[i], reg)
		_add_quad(m, mitre_a[j], mitre_a[i], far_b[i], far_b[j], reg)
	var tris := Geometry2D.triangulate_polygon(pts)
	for t in range(0, tris.size(), 3):
		var i0 := tris[t]
		var i1 := tris[t + 1]
		var i2 := tris[t + 2]
		_add_tri(m, far_a[i0], far_a[i1], far_a[i2], reg)
		_add_tri(m, far_b[i0], far_b[i2], far_b[i1], reg)
	return m


static func _cyl_z(cx: float, cy: float, z0: float, z1: float, r_bot: float, r_top: float, sides: int, reg: Array) -> Dictionary:
	var m := _mk_mesh()
	for i in sides:
		var a0 := TAU * float(i) / float(sides)
		var a1 := TAU * float(i + 1) / float(sides)
		var c0 := cos(a0)
		var s0 := sin(a0)
		var c1 := cos(a1)
		var s1 := sin(a1)
		var b0 := Vector3(cx + r_bot * c0, cy + r_bot * s0, z0)
		var b1 := Vector3(cx + r_bot * c1, cy + r_bot * s1, z0)
		var t1 := Vector3(cx + r_top * c1, cy + r_top * s1, z1)
		var t0 := Vector3(cx + r_top * c0, cy + r_top * s0, z1)
		if r_top > 1e-4:
			_add_quad(m, b0, b1, t1, t0, reg)
		else:
			_add_tri(m, b0, b1, Vector3(cx, cy, z1), reg)
		if r_bot > 1e-4:
			_add_tri(m, Vector3(cx, cy, z0), b1, b0, reg)
		if r_top > 1e-4:
			_add_tri(m, Vector3(cx, cy, z1), t0, t1, reg)
	return m


static func _beam_between(p0: Vector3, p1: Vector3, half_w: float, half_h: float, reg: Array) -> Dictionary:
	var d := p1 - p0
	if d.length_squared() < 1e-10:
		return _mk_mesh()
	var fwd := d.normalized()
	var up_ref := Vector3(0.0, 0.0, 1.0)
	if absf(fwd.dot(up_ref)) > 0.99:
		up_ref = Vector3(1.0, 0.0, 0.0)
	var side := fwd.cross(up_ref).normalized() * half_w
	var up := side.normalized().cross(fwd).normalized() * half_h
	var a0 := p0 - side - up
	var a1 := p0 + side - up
	var a2 := p0 + side + up
	var a3 := p0 - side + up
	var b0 := p1 - side - up
	var b1 := p1 + side - up
	var b2 := p1 + side + up
	var b3 := p1 - side + up
	var m := _mk_mesh()
	_add_quad(m, a0, b0, b1, a1, reg)
	_add_quad(m, a1, b1, b2, a2, reg)
	_add_quad(m, a2, b2, b3, a3, reg)
	_add_quad(m, a3, b3, b0, a0, reg)
	_add_quad(m, a0, a1, a2, a3, reg)
	_add_quad(m, b1, b0, b3, b2, reg)
	return m


# ---------------------------------------------------------------- 3. ext_trims
static func _trim_profile_pts(prof: String) -> Array:
	match prof:
		"cor":
			return [
				Vector2(-0.15, -0.12), Vector2(-0.15, 0.12), Vector2(-0.33, 0.12),
				Vector2(-0.33, 0.02), Vector2(-0.27, 0.02), Vector2(-0.27, -0.04),
				Vector2(-0.21, -0.04), Vector2(-0.21, -0.12),
			]
		"bnd":
			return [Vector2(-0.15, -0.10), Vector2(-0.15, 0.10), Vector2(-0.21, 0.10), Vector2(-0.21, -0.10)]
		"pln":
			return [
				Vector2(-0.15, 0.0), Vector2(-0.15, 0.45), Vector2(-0.175, 0.45),
				Vector2(-0.20, 0.39), Vector2(-0.20, 0.0),
			]
		"lin":
			return [Vector2(-0.15, 0.0), Vector2(-0.15, 0.12), Vector2(-0.20, 0.12), Vector2(-0.20, 0.0)]
		"cap":
			return [
				Vector2(-0.15, 0.0), Vector2(0.15, 0.0), Vector2(0.15, 0.055),
				Vector2(0.0, 0.07), Vector2(-0.15, 0.055),
			]
		"ldg":
			return [
				Vector2(-0.15, -0.15), Vector2(-0.15, 0.0), Vector2(-0.69, 0.0),
				Vector2(-0.69, 0.15), Vector2(-0.75, 0.15), Vector2(-0.75, -0.15),
			]
		"spt":
			return [
				Vector2(-0.15, -0.04), Vector2(-0.15, 0.06),
				Vector2(-0.50, -0.02), Vector2(-0.50, -0.06),
			]
	return [Vector2(-0.15, -0.08), Vector2(-0.15, 0.08), Vector2(-0.21, 0.08), Vector2(-0.21, -0.08)]


static func _barrel_tile_mesh(cx: float, r: float, y0: float, z0: float, y1: float, z1: float, reg: Array) -> Dictionary:
	var m := _mk_mesh()
	var segs := 8
	var inner_r := r * 0.78
	for i in segs:
		var a0 := PI * float(i) / float(segs)
		var a1 := PI * float(i + 1) / float(segs)
		var c0 := cos(a0)
		var s0 := sin(a0)
		var c1 := cos(a1)
		var s1 := sin(a1)
		var o_b0 := Vector3(cx + r * c0, y0, z0 + r * s0)
		var o_b1 := Vector3(cx + r * c1, y0, z0 + r * s1)
		var o_f1 := Vector3(cx + r * c1, y1, z1 + r * s1)
		var o_f0 := Vector3(cx + r * c0, y1, z1 + r * s0)
		var i_b0 := Vector3(cx + inner_r * c0, y0, z0 + inner_r * s0)
		var i_b1 := Vector3(cx + inner_r * c1, y0, z0 + inner_r * s1)
		var i_f1 := Vector3(cx + inner_r * c1, y1, z1 + inner_r * s1)
		var i_f0 := Vector3(cx + inner_r * c0, y1, z1 + inner_r * s0)
		_add_quad(m, o_b0, o_b1, o_f1, o_f0, reg)
		_add_quad(m, i_f0, i_f1, i_b1, i_b0, reg)
		_add_quad(m, o_f0, o_f1, i_f1, i_f0, reg)
		_add_quad(m, i_b0, i_b1, o_b1, o_b0, reg)
	return m


static func _trim_profile_mesh(prof: String, L: float, fin: String) -> Dictionary:
	var hx := L * 0.5
	var reg := BuildKitExtTex.detail_region("trm_" + fin)
	if prof == "spt":
		var parts: Array = [
			_extrude_yz_x(-hx, hx, [Vector2(-0.15, -0.04), Vector2(-0.15, 0.05), Vector2(-0.20, 0.05), Vector2(-0.20, -0.04)], reg),
		]
		var n := maxi(1, int(roundf(L / 0.22)))
		var dx := L / float(n)
		var r := dx * 0.46
		for i in n:
			var cx := -hx + (float(i) + 0.5) * dx
			parts.append(_barrel_tile_mesh(cx, r, -0.15, 0.03, -0.50, -0.04, reg))
		return RoomCreator.merge_meshes(parts)
	return _extrude_yz_x(-hx, hx, _trim_profile_pts(prof), reg)


static func _trim_corner_mesh(prof: String, angle_deg: float, fin: String) -> Dictionary:
	var reg := BuildKitExtTex.detail_region("trm_" + fin)
	var arm := 0.45
	return _mitre_corner_yz(_trim_profile_pts(prof), angle_deg, arm, reg)


static func build_trims(detail_png: PackedByteArray) -> Dictionary:
	var out := {}
	for prof in TRIM_PROFS:
		var fins: Array = ["ter"] if prof == "spt" else (["stn", "wht", "drk", "ter"] if prof == "cap" else TRIM_FINS)
		for fin in fins:
			for lspec in WALL_LENS:
				var lt := str(lspec[0])
				out["kit_bld_tr_%s_%s_%s" % [prof, lt, fin]] = [_trim_profile_mesh(prof, float(lspec[1]), fin), detail_png, 0.8, false]
			for ang in ["90", "45"]:
				out["kit_bld_tc_%s_%s_%s" % [prof, ang, fin]] = [_trim_corner_mesh(prof, float(ang), fin), detail_png, 0.8, false]

	for wt in ["sgl", "par", "bnd"]:
		var lw := float(WIN_BAY_SPECS[wt][1]) + 0.24
		for fin in TRIM_FINS:
			out["kit_bld_tr_lin_%s_%s" % [wt, fin]] = [_trim_profile_mesh("lin", lw, fin), detail_png, 0.8, false]

	for hspec in HEIGHTS:
		var hk := str(hspec[0])
		var H := float(hspec[1])
		for fin in TRIM_FINS:
			var reg := BuildKitExtTex.detail_region("trm_" + fin)
			var q_parts: Array = []
			var nq := int(H / 0.4)
			for i in nq:
				var z0 := float(i) * 0.4 + 0.02
				var w := 0.36 if (i % 2 == 0) else 0.24
				q_parts.append(BuildKitExtTex.ext_box_all(-0.18, w - 0.18, -0.18, -0.10, z0, z0 + 0.36, reg))
			out["kit_bld_qn_%s_%s" % [hk, fin]] = [RoomCreator.merge_meshes(q_parts), detail_png, 0.8, false]
			var pil := RoomCreator.merge_meshes([
				BuildKitExtTex.ext_box_all(-0.22, 0.22, -0.22, -0.10, 0.0, 0.22, reg),
				BuildKitExtTex.ext_box_all(-0.16, 0.16, -0.18, -0.10, 0.22, H - 0.22, reg),
				BuildKitExtTex.ext_box_all(-0.22, 0.22, -0.22, -0.10, H - 0.22, H, reg),
			])
			out["kit_bld_pl_%s_%s" % [hk, fin]] = [pil, detail_png, 0.8, false]
	return out


# ---------------------------------------------------------------- 4. ext_balconies
static func _railing_mesh(style: String, L: float) -> Dictionary:
	var hx := L * 0.5
	var mreg := BuildKitExtTex.detail_region("mtl_irn" if style == "irn" else ("mtl_cbl" if style == "cbl" else ("dec_wod" if style == "wod" else ("dec_cnc" if style == "cnc" else ("glass" if style == "gls" else "trm_stn")))))
	var parts: Array = [
		BuildKitExtTex.ext_box_all(-hx, hx, -0.03, 0.03, 0.84, 0.92, mreg),
		BuildKitExtTex.ext_box_all(-hx, hx, -0.02, 0.02, 0.02, 0.08, mreg),
	]
	if style == "gls" or style == "cnc":
		parts.append(BuildKitExtTex.ext_box_all(-hx + 0.04, hx - 0.04, -0.015, 0.015, 0.08, 0.84, mreg))
	elif style == "cbl":
		for z in [0.22, 0.42, 0.62]:
			parts.append(BuildKitExtTex.ext_box_all(-hx, hx, -0.008, 0.008, z, z + 0.016, mreg))
	else:
		var n := maxi(2, int(roundf(L / 0.16)))
		for i in n:
			var x := lerpf(-hx + 0.05, hx - 0.05, float(i) / float(n - 1))
			parts.append(BuildKitExtTex.ext_box_all(x - 0.02, x + 0.02, -0.02, 0.02, 0.08, 0.84, mreg))
	return RoomCreator.merge_meshes(parts)


static func _iron_railing_seg(p0: Vector2, p1: Vector2, reg: Array) -> Dictionary:
	var parts: Array = [
		_beam_between(Vector3(p0.x, p0.y, 0.88), Vector3(p1.x, p1.y, 0.88), 0.025, 0.035, reg),
		_beam_between(Vector3(p0.x, p0.y, 0.06), Vector3(p1.x, p1.y, 0.06), 0.02, 0.02, reg),
	]
	var seg_len := p0.distance_to(p1)
	var n := maxi(2, int(roundf(seg_len / 0.16)))
	for i in n:
		var t := float(i) / float(n - 1)
		var pt := p0.lerp(p1, t)
		parts.append(BuildKitExtTex.ext_box_all(pt.x - 0.015, pt.x + 0.015, pt.y - 0.015, pt.y + 0.015, 0.06, 0.88, reg))
	return RoomCreator.merge_meshes(parts)


static func _balcony_slab_mesh(x0: float, x1: float, y0: float, y1: float, reg: Array) -> Dictionary:
	return RoomCreator.merge_meshes([
		BuildKitExtTex.ext_box_all(x0, x1, y0, y1, -0.16, 0.0, reg),
		BuildKitExtTex.ext_box_all(x0, x1, y0, y0 + 0.06, -0.20, -0.16, reg),
		BuildKitExtTex.ext_box_all(x0, x0 + 0.06, y0 + 0.06, y1, -0.20, -0.16, reg),
		BuildKitExtTex.ext_box_all(x1 - 0.06, x1, y0 + 0.06, y1, -0.20, -0.16, reg),
	])


static func build_balconies(detail_png: PackedByteArray) -> Dictionary:
	var out := {}
	for fin in BALC_FINS:
		var reg := BuildKitExtTex.detail_region("dec_" + fin)
		for dspec in [["10", 1.0], ["15", 1.5]]:
			var dt := str(dspec[0])
			var d := float(dspec[1])
			for w in [1, 2, 4]:
				var hx := float(w) * 0.5
				out["kit_bld_bc_%d_%s_%s" % [w, dt, fin]] = [_balcony_slab_mesh(-hx, hx, -d, 0.0, reg), detail_png, 0.85, false]
			out["kit_bld_bcc_%s_%s" % [dt, fin]] = [_balcony_slab_mesh(-d * 0.5, d * 0.5, -d * 0.5, d * 0.5, reg), detail_png, 0.85, false]

	for st in RAIL_STYLES:
		var mreg := BuildKitExtTex.detail_region("mtl_irn" if st == "irn" else ("mtl_cbl" if st == "cbl" else ("dec_wod" if st == "wod" else "trm_stn")))
		for rl in RAIL_LENS:
			out["kit_bld_rl_%s_%s" % [st, rl[0]]] = [_railing_mesh(st, float(rl[1])), detail_png, 0.6, false]
		out["kit_bld_rp_%s" % st] = [BuildKitExtTex.ext_box_all(-0.04, 0.04, -0.04, 0.04, 0.0, 0.94, mreg), detail_png, 0.6, false]

	# Fire escapes
	var irn := BuildKitExtTex.detail_region("mtl_irn")
	for w in [2, 4]:
		var hx := float(w) * 0.5
		var deck_parts: Array = [
			BuildKitExtTex.ext_box_all(-hx, hx, -1.2, -1.12, -0.08, 0.0, irn),
			BuildKitExtTex.ext_box_all(-hx, hx, -0.08, 0.0, -0.08, 0.0, irn),
			BuildKitExtTex.ext_box_all(-hx, -hx + 0.08, -1.12, -0.08, -0.08, 0.0, irn),
			BuildKitExtTex.ext_box_all(hx - 0.08, hx, -1.12, -0.08, -0.08, 0.0, irn),
		]
		var n_slats := maxi(4, int(roundf(float(w) / 0.14)))
		for i in n_slats:
			var sx := lerpf(-hx + 0.12, hx - 0.12, float(i) / float(n_slats - 1))
			deck_parts.append(BuildKitExtTex.ext_box_all(sx - 0.015, sx + 0.015, -1.12, -0.08, -0.05, -0.01, irn))
		deck_parts.append(_iron_railing_seg(Vector2(-hx + 0.03, -1.16), Vector2(hx - 0.03, -1.16), irn))
		deck_parts.append(_iron_railing_seg(Vector2(-hx + 0.03, 0.0), Vector2(-hx + 0.03, -1.16), irn))
		deck_parts.append(_iron_railing_seg(Vector2(hx - 0.03, -1.16), Vector2(hx - 0.03, 0.0), irn))
		out["kit_bld_fel_%d" % w] = [RoomCreator.merge_meshes(deck_parts), detail_png, 0.5, false]
	for hspec in HEIGHTS:
		var hk := str(hspec[0])
		var H := float(hspec[1])
		var steps: Array = []
		var n := int(H / 0.25)
		for i in n:
			var t := float(i) / float(n)
			steps.append(BuildKitExtTex.ext_box_all(-0.4, 0.4, -t * 2.0 - 0.25, -t * 2.0, float(i) * 0.25, float(i) * 0.25 + 0.04, irn))
		for sx in [-0.43, 0.43]:
			steps.append(_beam_between(Vector3(sx, 0.0, 0.0), Vector3(sx, -2.0, H), 0.025, 0.06, irn))
			steps.append(_beam_between(Vector3(sx, 0.0, 0.90), Vector3(sx, -2.0, H + 0.90), 0.02, 0.02, irn))
			steps.append(BuildKitExtTex.ext_box_all(sx - 0.02, sx + 0.02, -0.02, 0.02, 0.0, 0.90, irn))
			steps.append(BuildKitExtTex.ext_box_all(sx - 0.02, sx + 0.02, -2.02, -1.98, H, H + 0.90, irn))
		out["kit_bld_fes_%s" % hk] = [RoomCreator.merge_meshes(steps), detail_png, 0.5, false]
	var fed_parts: Array = [
		BuildKitExtTex.ext_box_all(-0.24, -0.20, -0.02, 0.02, 0.0, 3.0, irn),
		BuildKitExtTex.ext_box_all(0.20, 0.24, -0.02, 0.02, 0.0, 3.0, irn),
	]
	for r_i in 10:
		var rz := 0.15 + float(r_i) * 0.30
		fed_parts.append(BuildKitExtTex.ext_box_all(-0.20, 0.20, -0.015, 0.015, rz - 0.015, rz + 0.015, irn))
	out["kit_bld_fed"] = [RoomCreator.merge_meshes(fed_parts), detail_png, 0.5, false]
	out["kit_bld_feb"] = [RoomCreator.merge_meshes([
		BuildKitExtTex.ext_box_all(-0.06, 0.06, -0.04, 0.0, -0.70, 0.02, irn),
		BuildKitExtTex.ext_box_all(-0.05, 0.05, -1.10, 0.0, -0.06, 0.0, irn),
		_beam_between(Vector3(0.0, -0.04, -0.62), Vector3(0.0, -0.95, -0.04), 0.035, 0.035, irn),
	]), detail_png, 0.5, false]
	return out


# ---------------------------------------------------------------- 5. ext_roofs
static func _gable_tri_mesh(span: float, fin: String) -> Dictionary:
	var hs := span * 0.5
	var peak := hs * tan(deg_to_rad(30.0))
	var reg := BuildKitExtTex.wall_a_region(fin)
	return _extrude_xz_y(-0.10, 0.10, [Vector2(-hs, 0.0), Vector2(hs, 0.0), Vector2(0.0, peak)], reg)


static func _shed_tri_mesh(span: float, fin: String) -> Dictionary:
	var hs := span * 0.5
	var peak := span * tan(deg_to_rad(30.0))
	var reg := BuildKitExtTex.wall_a_region(fin)
	return _extrude_xz_y(-0.10, 0.10, [Vector2(-hs, 0.0), Vector2(hs, 0.0), Vector2(hs, peak)], reg)


static func _hip_face_mesh(span: float, reg: Array) -> Dictionary:
	var hs := span * 0.5
	var peak := hs * tan(deg_to_rad(30.0))
	var off := Vector3(0.0, -sin(deg_to_rad(30.0)) * 0.12, cos(deg_to_rad(30.0)) * 0.12)
	var b0 := Vector3(-hs, 0.0, 0.0)
	var b1 := Vector3(hs, 0.0, 0.0)
	var b2 := Vector3(0.0, hs, peak)
	var t0 := b0 + off
	var t1 := b1 + off
	var t2 := b2 + off
	var m := _mk_mesh()
	_add_tri(m, t0, t1, t2, reg)
	_add_tri(m, b0, b2, b1, reg)
	_add_quad(m, b0, b1, t1, t0, reg)
	_add_quad(m, b1, b2, t2, t1, reg)
	_add_quad(m, b2, b0, t0, t2, reg)
	return m


static func _hip_cap_mesh(reg: Array) -> Dictionary:
	var slope_z := tan(deg_to_rad(30.0)) / sqrt(2.0)
	var m := _mk_mesh()
	var w := 0.14
	var h := 0.08
	var p0_l := Vector3(-w, 0.0, -0.04)
	var p0_c := Vector3(0.0, 0.0, h)
	var p0_r := Vector3(w, 0.0, -0.04)
	var p1_l := Vector3(-w, 1.0, slope_z - 0.04)
	var p1_c := Vector3(0.0, 1.0, slope_z + h)
	var p1_r := Vector3(w, 1.0, slope_z - 0.04)
	_add_quad(m, p0_l, p0_c, p1_c, p1_l, reg)
	_add_quad(m, p0_c, p0_r, p1_r, p1_c, reg)
	_add_quad(m, p0_r, p0_l, p1_l, p1_r, reg)
	_add_tri(m, p0_l, p0_r, p0_c, reg)
	_add_tri(m, p1_l, p1_c, p1_r, reg)
	return m


static func build_roofs(detail_png: PackedByteArray, wall_a_png: PackedByteArray) -> Dictionary:
	var out := {}
	var cnc := BuildKitExtTex.detail_region("dec_cnc")
	var irn := BuildKitExtTex.detail_region("mtl_irn")
	var stl := BuildKitExtTex.detail_region("mtl_stl")
	var drk := BuildKitExtTex.detail_region("trm_drk")

	for hspec in HEIGHTS:
		var hk := str(hspec[0])
		var H := float(hspec[1])
		# 2x2m cell with 1x1m curb opening
		var rfh := RoomCreator.merge_meshes([
			BuildKitExtTex.ext_box_all(-1.0, -0.5, -1.0, 1.0, -0.15, 0.15, cnc),
			BuildKitExtTex.ext_box_all(0.5, 1.0, -1.0, 1.0, -0.15, 0.15, cnc),
			BuildKitExtTex.ext_box_all(-0.5, 0.5, -1.0, -0.5, -0.15, 0.15, cnc),
			BuildKitExtTex.ext_box_all(-0.5, 0.5, 0.5, 1.0, -0.15, 0.15, cnc),
		])
		out["kit_bld_rfh_%s" % hk] = [rfh, detail_png, 0.85, false]

		var ldr_parts: Array = [
			BuildKitExtTex.ext_box_all(-0.24, -0.20, -0.03, 0.03, 0.0, H, irn),
			BuildKitExtTex.ext_box_all(0.20, 0.24, -0.03, 0.03, 0.0, H, irn),
		]
		var rz := 0.30
		while rz < H - 0.05:
			ldr_parts.append(BuildKitExtTex.ext_box_all(-0.20, 0.20, -0.02, 0.02, rz - 0.015, rz + 0.015, irn))
			rz += 0.30
		out["kit_x_ldr_%s" % hk] = [RoomCreator.merge_meshes(ldr_parts), detail_png, 0.5, false]

		var stf_parts: Array = []
		var n := int(H / 0.25)
		for i in n:
			var t := float(i) / float(n)
			stf_parts.append(BuildKitExtTex.ext_box_all(-0.5, 0.5, t * 2.4, t * 2.4 + 0.28, float(i) * 0.25, float(i) * 0.25 + 0.05, cnc))
		for sx in [-0.525, 0.525]:
			stf_parts.append(_beam_between(Vector3(sx, 0.0, 0.0), Vector3(sx, 2.4, H), 0.025, 0.08, irn))
			stf_parts.append(_beam_between(Vector3(sx, 0.0, 0.90), Vector3(sx, 2.4, H + 0.90), 0.02, 0.02, irn))
			stf_parts.append(BuildKitExtTex.ext_box_all(sx - 0.02, sx + 0.02, -0.02, 0.02, 0.0, 0.90, irn))
			stf_parts.append(BuildKitExtTex.ext_box_all(sx - 0.02, sx + 0.02, 2.38, 2.42, H, H + 0.90, irn))
		out["kit_x_stf_%s" % hk] = [RoomCreator.merge_meshes(stf_parts), detail_png, 0.8, false]

	for fin in ["wod", "tle", "rbr"]:
		var reg := BuildKitExtTex.detail_region("dec_" + fin)
		for sz in [4, 2, 1]:
			var hs := float(sz) * 0.5
			out["kit_bld_rd_%d_%s" % [sz, fin]] = [BuildKitExtTex.ext_box_all(-hs, hs, -hs, hs, 0.0, 0.04, reg), detail_png, 0.85, false]

	# Stair bulkhead: 2.0x2.0x2.5m with recessed doorway on -Y + overhanging roof cap
	out["kit_bld_rbk"] = [RoomCreator.merge_meshes([
		BuildKitExtTex.ext_box_all(-1.0, 1.0, -0.82, 1.0, 0.0, 2.50, cnc),
		BuildKitExtTex.ext_box_all(-1.0, -0.45, -1.0, -0.82, 0.0, 2.50, cnc),
		BuildKitExtTex.ext_box_all(0.45, 1.0, -1.0, -0.82, 0.0, 2.50, cnc),
		BuildKitExtTex.ext_box_all(-0.45, 0.45, -1.0, -0.82, 2.05, 2.50, cnc),
		BuildKitExtTex.ext_box_all(-0.48, -0.43, -1.02, -0.82, 0.0, 2.08, drk),
		BuildKitExtTex.ext_box_all(0.43, 0.48, -1.02, -0.82, 0.0, 2.08, drk),
		BuildKitExtTex.ext_box_all(-0.48, 0.48, -1.02, -0.82, 2.03, 2.08, drk),
		BuildKitExtTex.ext_box_all(-1.15, 1.15, -1.15, 1.15, 2.50, 2.64, drk),
	]), detail_png, 0.85, false]

	# Water tank: 4 corner steel legs + cross-bracing + 12-sided tank + conical cap
	var wtk_parts: Array = []
	var leg_pts := [Vector2(-0.55, -0.55), Vector2(0.55, -0.55), Vector2(0.55, 0.55), Vector2(-0.55, 0.55)]
	for lp in leg_pts:
		wtk_parts.append(BuildKitExtTex.ext_box_all(lp.x - 0.05, lp.x + 0.05, lp.y - 0.05, lp.y + 0.05, 0.0, 1.25, irn))
	for i in 4:
		var a: Vector2 = leg_pts[i]
		var b: Vector2 = leg_pts[(i + 1) % 4]
		wtk_parts.append(_beam_between(Vector3(a.x, a.y, 0.60), Vector3(b.x, b.y, 0.60), 0.025, 0.025, irn))
		wtk_parts.append(_beam_between(Vector3(a.x, a.y, 0.08), Vector3(b.x, b.y, 1.15), 0.02, 0.02, irn))
		wtk_parts.append(_beam_between(Vector3(b.x, b.y, 0.08), Vector3(a.x, a.y, 1.15), 0.02, 0.02, irn))
	wtk_parts.append(_cyl_z(0.0, 0.0, 1.20, 2.80, 0.85, 0.85, 12, stl))
	wtk_parts.append(_cyl_z(0.0, 0.0, 2.80, 3.40, 0.90, 0.0, 12, drk))
	out["kit_x_wtk"] = [RoomCreator.merge_meshes(wtk_parts), detail_png, 0.6, false]

	for sz in [2, 4, 6]:
		var hx := float(sz) * 0.5
		out["kit_x_rsf_%d" % sz] = [RoomCreator.merge_meshes([
			BuildKitExtTex.ext_box_all(-hx, -hx + 0.08, -0.04, 0.04, 0.0, 1.6, irn),
			BuildKitExtTex.ext_box_all(hx - 0.08, hx, -0.04, 0.04, 0.0, 1.6, irn),
			BuildKitExtTex.ext_box_all(-hx, hx, -0.04, 0.04, 1.52, 1.6, irn),
		]), detail_png, 0.5, false]

	# Pitched roofs (30° real sloped geometry, ALL lengths 4, 2, 1, 05, 025)
	var tan30 := tan(deg_to_rad(30.0))
	var n_up := Vector2(-sin(deg_to_rad(30.0)), cos(deg_to_rad(30.0))) * 0.12
	for mat in ROOF_MATS:
		var rreg := BuildKitExtTex.detail_region("rof_" + mat)
		for lspec in PITCH_LENS:
			var lt := str(lspec[0])
			var hx := float(lspec[1]) * 0.5
			var s0 := Vector2(0.0, 0.0)
			var s1 := Vector2(1.0, tan30)
			out["kit_bld_rs_%s_%s" % [lt, mat]] = [_extrude_yz_x(-hx, hx, [s0, s1, s1 + n_up, s0 + n_up], rreg), detail_png, 0.75, false]
			var rh := 0.22 * tan30
			out["kit_bld_rr_%s_%s" % [lt, mat]] = [_extrude_yz_x(-hx, hx, [
				Vector2(-0.22, -0.04), Vector2(0.0, rh - 0.04), Vector2(0.22, -0.04),
				Vector2(0.22, 0.0), Vector2(0.0, rh), Vector2(-0.22, 0.0),
			], rreg), detail_png, 0.75, false]
			var e0 := Vector2(-0.40, -0.40 * tan30)
			var e1 := Vector2(0.0, 0.0)
			out["kit_bld_re_%s_%s" % [lt, mat]] = [RoomCreator.merge_meshes([
				_extrude_yz_x(-hx, hx, [e0, e1, e1 + n_up, e0 + n_up], rreg),
				BuildKitExtTex.ext_box_all(-hx, hx, -0.42, -0.36, -0.62, -0.10, drk),
			]), detail_png, 0.75, false]
		for sp in ROOF_SPANS:
			out["kit_bld_rh_%d_%s" % [sp, mat]] = [_hip_face_mesh(float(sp), rreg), detail_png, 0.75, false]
		out["kit_bld_rc_%s" % mat] = [_hip_cap_mesh(rreg), detail_png, 0.75, false]

	for sp in ROOF_SPANS:
		for fin in GABLE_FINS:
			out["kit_bld_rg_%d_%s" % [sp, fin]] = [_gable_tri_mesh(float(sp), fin), wall_a_png, 0.85, false]
			out["kit_bld_rw_%d_%s" % [sp, fin]] = [_shed_tri_mesh(float(sp), fin), wall_a_png, 0.85, false]
	return out


# ---------------------------------------------------------------- 6. ext_decor
static func _awning_valance(hx: float, y_front: float, z_top: float, reg: Array) -> Dictionary:
	var m := _mk_mesh()
	var n := maxi(4, int(roundf((hx * 2.0) / 0.16)))
	var dx := (hx * 2.0) / float(n)
	var y0 := y_front
	var y1 := y_front + 0.02
	var z_bot := z_top - 0.14
	for i in n:
		var x0 := -hx + float(i) * dx
		var xm := x0 + dx * 0.5
		var x1 := x0 + dx
		_add_tri(m, Vector3(x0, y0, z_top), Vector3(x1, y0, z_top), Vector3(xm, y0, z_bot), reg)
		_add_tri(m, Vector3(x1, y1, z_top), Vector3(x0, y1, z_top), Vector3(xm, y1, z_bot), reg)
	return m


static func _awning_mesh(shape: String, L: float, reg: Array) -> Dictionary:
	var hx := L * 0.5
	var parts: Array = []
	var z_val := -0.48
	if shape == "slp":
		parts.append(_extrude_yz_x(-hx, hx, [
			Vector2(0.0, 0.0), Vector2(0.0, -0.10), Vector2(-0.95, -0.52), Vector2(-0.95, -0.45),
		], reg))
		z_val = -0.52
	elif shape == "box":
		parts.append(_extrude_yz_x(-hx, hx, [
			Vector2(0.0, 0.0), Vector2(0.0, -0.48), Vector2(-0.95, -0.48), Vector2(-0.95, -0.40), Vector2(-0.35, 0.0),
		], reg))
		z_val = -0.48
	else:
		var pts: Array = [Vector2(0.0, -0.55)]
		var segs := 6
		for i in range(segs + 1):
			var a := (PI * 0.5) * float(i) / float(segs)
			pts.append(Vector2(-0.95 * sin(a), -0.55 + 0.55 * cos(a)))
		parts.append(_extrude_yz_x(-hx, hx, pts, reg))
		z_val = -0.55
	parts.append(_awning_valance(hx, -0.95, z_val, reg))
	return RoomCreator.merge_meshes(parts)


static func _stripe_motif_mesh(motif: String, reg: Array) -> Dictionary:
	var y0 := -0.02
	var y1 := 0.0
	match motif:
		"chv":
			return RoomCreator.merge_meshes([
				_extrude_xz_y(y0, y1, [Vector2(-0.5, -0.25), Vector2(0.0, 0.25), Vector2(0.0, 0.10), Vector2(-0.35, -0.25)], reg),
				_extrude_xz_y(y0, y1, [Vector2(0.0, 0.25), Vector2(0.5, -0.25), Vector2(0.35, -0.25), Vector2(0.0, 0.10)], reg),
			])
		"sun":
			var parts: Array = []
			for i in 5:
				var a := lerpf(0.25, PI - 0.25, float(i) / 4.0)
				var dx := cos(a) * 0.55
				var dz := sin(a) * 0.55
				parts.append(_beam_between(Vector3(0.0, -0.01, -0.25), Vector3(dx, -0.01, -0.25 + dz), 0.035, 0.01, reg))
			return RoomCreator.merge_meshes(parts)
		"wav":
			var parts: Array = []
			var segs := 8
			for i in segs:
				var t0 := float(i) / float(segs)
				var t1 := float(i + 1) / float(segs)
				var x0 := lerpf(-0.6, 0.6, t0)
				var x1 := lerpf(-0.6, 0.6, t1)
				var z0 := sin(t0 * TAU) * 0.14
				var z1 := sin(t1 * TAU) * 0.14
				parts.append(_extrude_xz_y(y0, y1, [
					Vector2(x0, z0 - 0.04), Vector2(x1, z1 - 0.04),
					Vector2(x1, z1 + 0.04), Vector2(x0, z0 + 0.04),
				], reg))
			return RoomCreator.merge_meshes(parts)
		"fan":
			var parts: Array = []
			for i in 7:
				var a := lerpf(0.15, PI - 0.15, float(i) / 6.0)
				parts.append(_beam_between(Vector3(0.0, -0.01, -0.30), Vector3(cos(a) * 0.55, -0.01, -0.30 + sin(a) * 0.55), 0.025, 0.01, reg))
			return RoomCreator.merge_meshes(parts)
		"plm":
			var parts: Array = [_beam_between(Vector3(0.0, -0.01, -0.35), Vector3(0.0, -0.01, 0.15), 0.025, 0.01, reg)]
			for s in [-1.0, 1.0]:
				for row in [0.0, 0.12, 0.24]:
					parts.append(_beam_between(Vector3(0.0, -0.01, row), Vector3(s * 0.42, -0.01, row + 0.18), 0.02, 0.01, reg))
			return RoomCreator.merge_meshes(parts)
	return BuildKitExtTex.ext_box_all(-0.5, 0.5, y0, y1, -0.25, 0.25, reg)


static func build_decor(detail_png: PackedByteArray, sign_png: PackedByteArray, alpha_png: PackedByteArray) -> Dictionary:
	var out := {}
	var irn := BuildKitExtTex.detail_region("mtl_irn")

	# Awnings (72)
	for shape in ["slp", "box", "dom"]:
		for sz in [1, 2, 4]:
			for col in AWNING_COLS:
				var areg := BuildKitExtTex.detail_region("awn_" + col)
				out["kit_x_aw_%s_%d_%s" % [shape, sz, col]] = [_awning_mesh(shape, float(sz), areg), detail_png, 0.8, false]

	# Canopies (4)
	for sz in [2, 4]:
		var hx := float(sz) * 0.5
		for fin in ["drk", "cnc"]:
			var reg := BuildKitExtTex.detail_region("trm_drk" if fin == "drk" else "dec_cnc")
			out["kit_x_cn_%d_%s" % [sz, fin]] = [BuildKitExtTex.ext_box_all(-hx, hx, -1.4, 0.0, -0.14, 0.0, reg), detail_png, 0.7, false]

	# Fixtures
	for v in ["a", "b", "c"]:
		out["kit_x_lmp_" + v] = [RoomCreator.merge_meshes([
			BuildKitExtTex.ext_box_all(-0.08, 0.08, -0.28, 0.0, -0.08, 0.16, irn),
			BuildKitExtTex.ext_box_all(-0.10, 0.10, -0.32, -0.12, -0.24, -0.06, BuildKitExtTex.detail_region("frm_wht")),
		]), detail_png, 0.5, false]
	for hspec in HEIGHTS:
		out["kit_x_dp_%s" % hspec[0]] = [BuildKitExtTex.ext_box_all(-0.05, 0.05, -0.10, 0.0, 0.0, float(hspec[1]), irn), detail_png, 0.5, false]
	for sz in [1, 2, 4]:
		out["kit_x_gt_%d" % sz] = [BuildKitExtTex.ext_box_all(-float(sz) * 0.5, float(sz) * 0.5, -0.14, 0.0, -0.10, 0.0, irn), detail_png, 0.5, false]
	for sz in [1, 2]:
		out["kit_x_rsb_%d" % sz] = [BuildKitExtTex.ext_box_all(-float(sz) * 0.5, float(sz) * 0.5, -0.20, 0.0, -0.05, 0.05, irn), detail_png, 0.5, false]
	out["kit_x_flg"] = [BuildKitExtTex.ext_box_all(-0.03, 0.03, -1.2, 0.0, 0.0, 0.06, irn), detail_png, 0.5, false]
	out["kit_x_mbx"] = [BuildKitExtTex.ext_box_all(-0.18, 0.18, -0.16, 0.0, 0.0, 0.28, irn), detail_png, 0.6, false]
	out["kit_x_num"] = [BuildKitExtTex.ext_box_all(-0.16, 0.16, -0.03, 0.0, -0.12, 0.12, BuildKitExtTex.detail_region("frm_blk")), detail_png, 0.6, false]

	# Opaque decals (sign_png)
	for i in range(1, 9):
		out["kit_x_dc_pst%d" % i] = [BuildKitExtTex.ext_box_all(-0.35, 0.35, -0.02, 0.0, -0.45, 0.45, BuildKitExtTex.sign_region("pst_%d" % i)), sign_png, 0.7, false]
	for i in range(1, 4):
		out["kit_x_dc_plq%d" % i] = [BuildKitExtTex.ext_box_all(-0.25, 0.25, -0.02, 0.0, -0.18, 0.18, BuildKitExtTex.sign_region("plq_%d" % i)), sign_png, 0.6, false]
	for sk in ["opn", "cls", "npk", "arr"]:
		out["kit_x_dc_%s" % sk] = [BuildKitExtTex.ext_box_all(-0.32, 0.32, -0.02, 0.0, -0.22, 0.22, BuildKitExtTex.sign_region("sgn_" + sk)), sign_png, 0.6, false]
	for d in 10:
		out["kit_x_dc_n%d" % d] = [BuildKitExtTex.ext_box_all(-0.10, 0.10, -0.02, 0.0, -0.14, 0.14, BuildKitExtTex.sign_region("num_%d" % d)), sign_png, 0.6, false]

	# Painted stripes & motifs (sign_png)
	var stripe_hs := {"s": 0.06, "m": 0.14, "l": 0.28}
	for szk in stripe_hs:
		var hh := float(stripe_hs[szk])
		for col in DECO_COLS:
			var sreg := BuildKitExtTex.sign_region("str_" + col)
			for lspec in [["4", 4.0], ["2", 2.0], ["1", 1.0], ["05", 0.5]]:
				var hx := float(lspec[1]) * 0.5
				out["kit_x_ps_%s_%s_%s" % [szk, col, lspec[0]]] = [BuildKitExtTex.ext_box_all(-hx, hx, -0.02, 0.0, -hh, hh, sreg), sign_png, 0.75, false]
			out["kit_x_ps_%s_%s_c90" % [szk, col]] = [RoomCreator.merge_meshes([
				BuildKitExtTex.ext_box_all(-0.25, 0.02, -0.02, 0.0, -hh, hh, sreg),
				BuildKitExtTex.ext_box_all(0.0, 0.02, -0.02, 0.25, -hh, hh, sreg),
			]), sign_png, 0.75, false]
	for col in DECO_COLS:
		var sreg := BuildKitExtTex.sign_region("str_" + col)
		for motif in ["chv", "sun", "wav", "fan", "plm"]:
			out["kit_x_ps_%s_%s" % [motif, col]] = [_stripe_motif_mesh(motif, sreg), sign_png, 0.75, false]

	# Alpha cutout decals (alpha_png, <= 18 chars, alpha_cutout = true)
	var alpha_decals := []
	for i in range(1, 13):
		alpha_decals.append("g%02d" % i)
	for i in range(1, 5):
		alpha_decals.append("cr%d" % i)
		alpha_decals.append("lk%d" % i)
		alpha_decals.append("st%d" % i)
	for i in range(1, 4):
		alpha_decals.append("gm%d" % i)
	for dk in alpha_decals:
		var hw := 0.8 if dk.begins_with("gm") else 0.5
		var hh := 0.4 if dk.begins_with("gm") else 0.5
		out["kit_x_dl_%s" % dk] = [BuildKitExtTex.ext_box_all(-hw, hw, -0.015, 0.0, -hh, hh, BuildKitExtTex.alpha_region(dk)), alpha_png, 0.85, true]

	return out


# ---------------------------------------------------------------- family dispatch
static func generate_family(family: String, dir: String, atlases: Dictionary) -> Dictionary:
	var meshes := {}
	match family:
		"ext_walls_a":
			meshes = build_walls_a(atlases["wall_a"])
		"ext_walls_b":
			meshes = build_walls_b(atlases["wall_b"])
		"ext_walls_c":
			meshes = build_walls_c(atlases["wall_c"])
		"ext_windows":
			meshes = build_windows(atlases["shell"], atlases["wall_a"], atlases["wall_b"], atlases["wall_c"], atlases["detail"], atlases["alpha"])
		"ext_trims":
			meshes = build_trims(atlases["detail"])
		"ext_balconies":
			meshes = build_balconies(atlases["detail"])
		"ext_roofs":
			meshes = build_roofs(atlases["detail"], atlases["wall_a"])
		"ext_decor":
			meshes = build_decor(atlases["detail"], atlases["sign"], atlases["alpha"])
		_:
			return {"ok": false, "models": PackedStringArray(), "err": "Unknown family: %s" % family}

	var written := PackedStringArray()
	var keys := meshes.keys()
	keys.sort()
	for nm in keys:
		var name_s := str(nm)
		if name_s.length() > 25:
			return {"ok": false, "models": written, "err": "Kit name exceeds 25 chars: %s" % name_s}
		if (name_s.begins_with("kit_bld_gl_") or name_s.begins_with("kit_x_dl_")) and name_s.length() > 18:
			return {"ok": false, "models": written, "err": "Alpha model name exceeds 18 chars: %s" % name_s}
		var spec: Array = meshes[nm]
		var alpha := bool(spec[3]) if spec.size() > 3 else false
		var e := RoomCreator.write_glb(dir.path_join(name_s + ".glb"), spec[0], spec[1], name_s, float(spec[2]), alpha)
		if e != OK:
			return {"ok": false, "models": written, "err": "Could not write %s.glb (%s)" % [name_s, error_string(e)]}
		written.append(name_s)
	return {"ok": true, "models": written, "err": ""}


static func family_model_names(family: String) -> PackedStringArray:
	var out := PackedStringArray()
	match family:
		"ext_walls_a":
			for st in BuildKitExtTex.WALL_A_STYLES:
				for lspec in WALL_LENS:
					for hspec in HEIGHTS:
						out.append("kit_bld_sk_%s_%s_%s" % [lspec[0], hspec[0], st])
					out.append("kit_bld_pe_%s_%s" % [lspec[0], st])
				for hspec in HEIGHTS:
					out.append("kit_bld_skd_%s_%s" % [hspec[0], st])
					out.append("kit_bld_skd2_%s_%s" % [hspec[0], st])
		"ext_walls_b":
			for st in BuildKitExtTex.WALL_B_STYLES:
				for lspec in WALL_LENS:
					for hspec in HEIGHTS:
						out.append("kit_bld_sk_%s_%s_%s" % [lspec[0], hspec[0], st])
					out.append("kit_bld_pe_%s_%s" % [lspec[0], st])
				for hspec in HEIGHTS:
					out.append("kit_bld_skd_%s_%s" % [hspec[0], st])
					out.append("kit_bld_skd2_%s_%s" % [hspec[0], st])
			for m in ["mur1", "mur2"]:
				for hspec in HEIGHTS:
					out.append("kit_bld_sk_4_%s_%s" % [hspec[0], m])
		"ext_walls_c":
			for st in BuildKitExtTex.WALL_C_STYLES:
				for lspec in WALL_LENS:
					for hspec in HEIGHTS:
						out.append("kit_bld_sk_%s_%s_%s" % [lspec[0], hspec[0], st])
					out.append("kit_bld_pe_%s_%s" % [lspec[0], st])
				for hspec in HEIGHTS:
					out.append("kit_bld_skd_%s_%s" % [hspec[0], st])
					out.append("kit_bld_skd2_%s_%s" % [hspec[0], st])
		"ext_windows":
			for hspec in HEIGHTS:
				for wt in WIN_BAY_SPECS:
					out.append("kit_bld_wb%d_%s_%s" % [int(WIN_BAY_SPECS[wt][0]), wt, hspec[0]])
				out.append("kit_bld_wb2_door_%s" % hspec[0])
			var all_st: Array = []
			for s in BuildKitExtTex.WALL_A_STYLES:
				all_st.append(s)
			for s in BuildKitExtTex.WALL_B_STYLES:
				all_st.append(s)
			for s in BuildKitExtTex.WALL_C_STYLES:
				all_st.append(s)
			all_st.append_array(["mur1", "mur2"])
			for st in all_st:
				for hspec in HEIGHTS:
					for wt in WIN_BAY_SPECS:
						out.append("kit_bld_kb%d_%s_%s_%s" % [int(WIN_BAY_SPECS[wt][0]), wt, hspec[0], st])
					out.append("kit_bld_kb2_dor_%s_%s" % [hspec[0], st])
			for wt in WIN_BAY_SPECS:
				for fc in FRAMES:
					out.append("kit_bld_wf_%s_%s" % [wt, fc])
			for pt in PANE_TYPES:
				out.append("kit_bld_gp_%s" % pt)
				out.append("kit_bld_gl_%s" % pt)
			for wt in FAKE_WIN_TYPES:
				for fc in FRAMES:
					out.append("kit_bld_wn_%s_%s" % [wt, fc])
			for wt in ["sgl", "tal"]:
				for col in SHUTTER_COLS:
					out.append("kit_bld_sh_%s_%s" % [wt, col])
			for wt in ["sgl", "par"]:
				out.append("kit_bld_wx_%s" % wt)
				out.append("kit_x_bar_%s" % wt)
		"ext_trims":
			for prof in TRIM_PROFS:
				var fins: Array = ["ter"] if prof == "spt" else (["stn", "wht", "drk", "ter"] if prof == "cap" else TRIM_FINS)
				for fin in fins:
					for lspec in WALL_LENS:
						out.append("kit_bld_tr_%s_%s_%s" % [prof, lspec[0], fin])
					for ang in ["90", "45"]:
						out.append("kit_bld_tc_%s_%s_%s" % [prof, ang, fin])
			for wt in ["sgl", "par", "bnd"]:
				for fin in TRIM_FINS:
					out.append("kit_bld_tr_lin_%s_%s" % [wt, fin])
			for hspec in HEIGHTS:
				for fin in TRIM_FINS:
					out.append("kit_bld_qn_%s_%s" % [hspec[0], fin])
					out.append("kit_bld_pl_%s_%s" % [hspec[0], fin])
		"ext_balconies":
			for fin in BALC_FINS:
				for dt in ["10", "15"]:
					for w in [1, 2, 4]:
						out.append("kit_bld_bc_%d_%s_%s" % [w, dt, fin])
					out.append("kit_bld_bcc_%s_%s" % [dt, fin])
			for st in RAIL_STYLES:
				for rl in RAIL_LENS:
					out.append("kit_bld_rl_%s_%s" % [st, rl[0]])
				out.append("kit_bld_rp_%s" % st)
			for w in [2, 4]:
				out.append("kit_bld_fel_%d" % w)
			for hspec in HEIGHTS:
				out.append("kit_bld_fes_%s" % hspec[0])
			out.append("kit_bld_fed")
			out.append("kit_bld_feb")
		"ext_roofs":
			for hspec in HEIGHTS:
				out.append("kit_bld_rfh_%s" % hspec[0])
				out.append("kit_x_ldr_%s" % hspec[0])
				out.append("kit_x_stf_%s" % hspec[0])
			for fin in ["wod", "tle", "rbr"]:
				for sz in [4, 2, 1]:
					out.append("kit_bld_rd_%d_%s" % [sz, fin])
			out.append("kit_bld_rbk")
			out.append("kit_x_wtk")
			for sz in [2, 4, 6]:
				out.append("kit_x_rsf_%d" % sz)
			for mat in ROOF_MATS:
				for lspec in PITCH_LENS:
					out.append("kit_bld_rs_%s_%s" % [lspec[0], mat])
					out.append("kit_bld_rr_%s_%s" % [lspec[0], mat])
					out.append("kit_bld_re_%s_%s" % [lspec[0], mat])
				for sp in ROOF_SPANS:
					out.append("kit_bld_rh_%d_%s" % [sp, mat])
				out.append("kit_bld_rc_%s" % mat)
			for sp in ROOF_SPANS:
				for fin in GABLE_FINS:
					out.append("kit_bld_rg_%d_%s" % [sp, fin])
					out.append("kit_bld_rw_%d_%s" % [sp, fin])
		"ext_decor":
			for shape in ["slp", "box", "dom"]:
				for sz in [1, 2, 4]:
					for col in AWNING_COLS:
						out.append("kit_x_aw_%s_%d_%s" % [shape, sz, col])
			for sz in [2, 4]:
				for fin in ["drk", "cnc"]:
					out.append("kit_x_cn_%d_%s" % [sz, fin])
			for v in ["a", "b", "c"]:
				out.append("kit_x_lmp_" + v)
			for hspec in HEIGHTS:
				out.append("kit_x_dp_%s" % hspec[0])
			for sz in [1, 2, 4]:
				out.append("kit_x_gt_%d" % sz)
			for sz in [1, 2]:
				out.append("kit_x_rsb_%d" % sz)
			out.append("kit_x_flg")
			out.append("kit_x_mbx")
			out.append("kit_x_num")
			for i in range(1, 9):
				out.append("kit_x_dc_pst%d" % i)
			for i in range(1, 4):
				out.append("kit_x_dc_plq%d" % i)
			for sk in ["opn", "cls", "npk", "arr"]:
				out.append("kit_x_dc_%s" % sk)
			for d in 10:
				out.append("kit_x_dc_n%d" % d)
			for szk in ["s", "m", "l"]:
				for col in DECO_COLS:
					for lspec in ["4", "2", "1", "05", "c90"]:
						out.append("kit_x_ps_%s_%s_%s" % [szk, col, lspec])
			for col in DECO_COLS:
				for motif in ["chv", "sun", "wav", "fan", "plm"]:
					out.append("kit_x_ps_%s_%s" % [motif, col])
			for i in range(1, 13):
				out.append("kit_x_dl_g%02d" % i)
			for i in range(1, 5):
				out.append("kit_x_dl_cr%d" % i)
				out.append("kit_x_dl_lk%d" % i)
				out.append("kit_x_dl_st%d" % i)
			for i in range(1, 4):
				out.append("kit_x_dl_gm%d" % i)
	return out
