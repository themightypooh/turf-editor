## Shopfront kit. The pieces a ground-floor wall needs to read as a real store:
## sculpted wave cladding, chevron piers, a flat sign band, mullions, see-through glass
## and a single or double door. Also the full-wall Wave and Chevron finishes.
class_name BuildKitShop
extends RefCounted

const LENGTHS := [["4", 4.0], ["2", 2.0]]
const FASCIA_COLORS := ["wht", "blk", "gld", "crm"]
const FRAME_KEYS := {"w": "frm_wht", "k": "frm_blk", "n": "frm_wod"}
const MULLIONS := ["s", "d", "o"]
const GLASS_MODES := ["s", "d", "n", "t"]
const SHUTTER_MODES := ["h", "c"]
const RISER_STYLES := ["stns", "brkr", "tile", "conc", "plsw", "metl"]
const SUB_CHARS := [
	"A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L", "M",
	"N", "O", "P", "Q", "R", "S", "T", "U", "V", "W", "X", "Y", "Z",
	"0", "1", "2", "3", "4", "5", "6", "7", "8", "9",
	"&", "'", "-", ".",
]


static func shop_metrics(length: float, height: float) -> Dictionary:
	var pier := 0.42 if length >= 3.0 else 0.32
	var head := 2.50 if height >= 3.8 else 2.16
	var fascia := 2.96 if height >= 3.8 else 2.58
	if fascia > height - 0.04:
		fascia = height - 0.04
	return {
		"pier": pier,
		"open_hw": length * 0.5 - pier,
		"sill": 0.08,
		"head": head,
		"fascia": fascia,
		"top": height,
	}


static func all_models() -> PackedStringArray:
	var cat := catalog({}, false)
	var out := PackedStringArray()
	for k in cat.keys():
		out.append(str(k))
	out.sort()
	return out


static func generate_family(dir: String, atlases: Dictionary) -> Dictionary:
	var meshes := catalog(atlases, true)
	var written := PackedStringArray()
	var keys := meshes.keys()
	keys.sort()
	for nm in keys:
		var name_s := str(nm)
		var spec: Array = meshes[nm]
		var alpha := bool(spec[3]) if spec.size() > 3 else false
		if name_s.length() > 25 or (alpha and name_s.length() > 18):
			return {"ok": false, "models": written, "err": "Shop kit name too long: %s" % name_s}
		var e := RoomCreator.write_glb(dir.path_join(name_s + ".glb"), spec[0], spec[1], name_s, float(spec[2]), alpha)
		if e != OK:
			return {"ok": false, "models": written, "err": "Could not write %s.glb (%s)" % [name_s, error_string(e)]}
		written.append(name_s)
	return {"ok": true, "models": written, "err": ""}


## with_mesh false returns {name: true} and builds nothing. The two paths share one loop.
static func catalog(atlases: Dictionary, with_mesh: bool) -> Dictionary:
	var out := {}
	var styles := BuildKitExtTex.all_wall_styles()
	for style in ["wave", "chev"]:
		var reg: Array = _reg(style)
		var png := _png(style, atlases) if with_mesh else PackedByteArray()
		for lspec in BuildKitExt.WALL_LENS:
			var lt := str(lspec[0])
			var L := float(lspec[1])
			var hx := L * 0.5
			for hspec in BuildKitExt.HEIGHTS:
				var hk := str(hspec[0])
				var H := float(hspec[1])
				var nm := "kit_bld_sk_%s_%s_%s" % [lt, hk, style]
				if with_mesh:
					out[nm] = [_panel(style, -hx, hx, -RoomCreator.SLAB, H, reg), png, 0.85, false]
				else:
					out[nm] = true
			var pe := "kit_bld_pe_%s_%s" % [lt, style]
			if with_mesh:
				out[pe] = [_panel(style, -hx, hx, 0.0, RoomCreator.PARAPET, reg), png, 0.85, false]
			else:
				out[pe] = true
		for hspec in BuildKitExt.HEIGHTS:
			var hk := str(hspec[0])
			var H := float(hspec[1])
			var z0 := -RoomCreator.SLAB
			var d4 := "kit_bld_skd_%s_%s" % [hk, style]
			var d2 := "kit_bld_skd2_%s_%s" % [hk, style]
			if with_mesh:
				out[d4] = [_styled_hole(style, 4.0, z0, H, RoomCreator.DOOR_W, 0.0, RoomCreator.DOOR_H, reg), png, 0.85, false]
				out[d2] = [_styled_hole(style, 2.0, z0, H, RoomCreator.DOOR_W, 0.0, RoomCreator.DOOR_H, reg), png, 0.85, false]
			else:
				out[d4] = true
				out[d2] = true
			for wt in BuildKitExt.WIN_BAY_SPECS:
				var spec: Array = BuildKitExt.WIN_BAY_SPECS[wt]
				var wtag := int(spec[0])
				var kb := "kit_bld_kb%d_%s_%s_%s" % [wtag, wt, hk, style]
				if with_mesh:
					var hole: Dictionary
					if wt == "prt":
						hole = BuildKitExt._skin_porthole_panel(z0, H, reg, true)
					else:
						hole = _styled_hole(style, float(spec[0]), z0, H, float(spec[1]), float(spec[2]), float(spec[3]), reg)
					out[kb] = [hole, png, 0.85, false]
				else:
					out[kb] = true
			var dor := "kit_bld_kb2_dor_%s_%s" % [hk, style]
			if with_mesh:
				out[dor] = [_styled_hole(style, 2.0, z0, H, RoomCreator.DOOR_W, 0.0, RoomCreator.DOOR_H, reg), png, 0.85, false]
			else:
				out[dor] = true

	for style in styles:
		var reg_s: Array = _reg(style)
		var png_s := _png(style, atlases) if with_mesh else PackedByteArray()
		for lspec in LENGTHS:
			var lk := str(lspec[0])
			var L := float(lspec[1])
			var met_pier := 0.42 if L >= 3.0 else 0.32
			for hspec in BuildKitExt.HEIGHTS:
				var hk := str(hspec[0])
				var H := float(hspec[1])
				var met := shop_metrics(L, H)
				var pr := "kit_bld_pr%s_%s_%s" % [lk, hk, style]
				var uc := "kit_bld_uc%s_%s_%s" % [lk, hk, style]
				if with_mesh:
					var half_p := met_pier * 0.5
					out[pr] = [_panel(style, -half_p, half_p, -RoomCreator.SLAB, H, reg_s), png_s, 0.85, false]
					out[uc] = [_panel(style, -float(met.open_hw), float(met.open_hw), float(met.fascia), H, reg_s), png_s, 0.85, false]
				else:
					out[pr] = true
					out[uc] = true

	var detail: PackedByteArray = atlases.get("detail", PackedByteArray()) if with_mesh else PackedByteArray()
	var sign: PackedByteArray = atlases.get("sign", PackedByteArray()) if with_mesh else PackedByteArray()
	var wall_a: PackedByteArray = atlases.get("wall_a", PackedByteArray()) if with_mesh else PackedByteArray()
	var shell_png: PackedByteArray = atlases.get("shell", PackedByteArray()) if with_mesh else PackedByteArray()
	var alpha: PackedByteArray = atlases.get("alpha", PackedByteArray()) if with_mesh else PackedByteArray()
	var glass_reg: Array = BuildKitExtTex.alpha_region("pan_shp")

	for lspec in LENGTHS:
		var lk := str(lspec[0])
		var L := float(lspec[1])
		for hspec in BuildKitExt.HEIGHTS:
			var hk := str(hspec[0])
			var H := float(hspec[1])
			for col in FASCIA_COLORS:
				var fs := "kit_bld_fs%s_%s_%s" % [lk, hk, col]
				if with_mesh:
					out[fs] = [_fascia(L, H, _fascia_reg(col)), _fascia_png(col, detail, sign, wall_a), 0.55, false]
				else:
					out[fs] = true
			var sh := "kit_bld_wb%s_shop_door_%s" % [lk, hk]
			if with_mesh:
				out[sh] = [_shell(L, H), shell_png, 0.9, false]
			else:
				out[sh] = true
			for mull in MULLIONS:
				for fc in FRAME_KEYS:
					var fr := "kit_bld_mf%s%s%s_%s" % [lk, hk, mull, fc]
					if with_mesh:
						out[fr] = [_frame(L, H, mull, BuildKitExtTex.detail_region(FRAME_KEYS[fc])), detail, 0.45, false]
					else:
						out[fr] = true
			for mode in GLASS_MODES:
				var gl := "kit_bld_gl_%s%s%s" % [mode, lk, hk]
				if with_mesh:
					out[gl] = [_glass(L, H, mode, glass_reg), alpha, 0.35, true]
				else:
					out[gl] = true
			var leaf := "kit_bld_sdl_%s" % hk
			var single := "kit_bld_sds_%s" % hk
			if with_mesh:
				out[leaf] = [_door_leaf(H, false), detail, 0.4, false]
				out[single] = [_door_leaf(H, true), detail, 0.4, false]
			else:
				out[leaf] = true
				out[single] = true
			var soff := "kit_bld_sf%s_%s" % [lk, hk]
			if with_mesh:
				out[soff] = [_soffit_lights(L, H), sign, 0.35, false]
			else:
				out[soff] = true
			for sm in SHUTTER_MODES:
				var rs := "kit_bld_rs%s_%s_%s" % [lk, hk, sm]
				if with_mesh:
					out[rs] = [_roller_shutter(L, H, sm == "c"), detail, 0.5, false]
				else:
					out[rs] = true
			var fi := "kit_bld_fi%s_%s" % [lk, hk]
			if with_mesh:
				out[fi] = [_fake_interior(L, H), detail, 0.75, false]
			else:
				out[fi] = true
		for dm in ["n", "s", "d"]:
			for rst in RISER_STYLES:
				var sr := "kit_bld_sr%s_%s_%s" % [lk, dm, rst]
				if with_mesh:
					out[sr] = [_stall_riser(L, dm, _reg(rst)), _png(rst, atlases), 0.85, false]
				else:
					out[sr] = true
	for ch in SUB_CHARS:
		var sl := "kit_bld_sl_%s" % BuildKitLetters.char_code(ch)
		if with_mesh:
			out[sl] = [_sub_letter(ch), sign, 0.45, false]
		else:
			out[sl] = true
	return out


static func _reg(style: String) -> Array:
	if BuildKitExtTex.is_wall_a(style):
		return BuildKitExtTex.wall_a_region(style)
	if BuildKitExtTex.is_wall_c(style):
		return BuildKitExtTex.wall_c_region(style)
	return BuildKitExtTex.wall_b_region(style)


static func _png(style: String, atlases: Dictionary) -> PackedByteArray:
	if BuildKitExtTex.is_wall_a(style):
		return atlases["wall_a"]
	if BuildKitExtTex.is_wall_c(style):
		return atlases["wall_c"]
	return atlases["wall_b"]


static func _fascia_reg(col: String) -> Array:
	match col:
		"blk":
			return BuildKitExtTex.detail_region("frm_blk")
		"gld":
			return BuildKitExtTex.sign_region("pnt_gld")
		"crm":
			return BuildKitExtTex.wall_a_region("plsc")
		_:
			return BuildKitExtTex.detail_region("frm_wht")


static func _fascia_png(col: String, detail: PackedByteArray, sign: PackedByteArray, wall_a: PackedByteArray) -> PackedByteArray:
	if col == "gld":
		return sign
	if col == "crm":
		return wall_a
	return detail


static func _panel(style: String, x0: float, x1: float, z0: float, z1: float, reg: Array) -> Dictionary:
	if z1 <= z0 + 0.01 or x1 <= x0 + 0.01:
		return BuildKitExt._skin_panel(x0, maxf(x1, x0 + 0.02), -0.15, -0.10, z0, maxf(z1, z0 + 0.02), reg, true)
	if style == "wave":
		return _wave_panel(x0, x1, z0, z1, reg)
	if style == "chev":
		return _chev_panel(x0, x1, z0, z1, reg)
	return BuildKitExt._skin_panel(x0, x1, -0.15, -0.10, z0, z1, reg, true)


static func _wave_panel(x0: float, x1: float, z0: float, z1: float, reg: Array) -> Dictionary:
	var y_back := -0.10
	var y_mid := -0.17
	var amp := 0.075
	var period := 0.32
	var m := BuildKitExt._mk_mesh()
	var span := maxf(z1 - z0, 0.001)
	var steps := maxi(2, int(ceil(span / 0.05)))
	var x := x0
	while x < x1 - 0.001:
		var xb := minf(x + 1.0, x1)
		var u1 := clampf(xb - x, 0.05, 1.0)
		for i in steps:
			var za := z0 + span * float(i) / float(steps)
			var zb := z0 + span * float(i + 1) / float(steps)
			var ya := y_mid - amp * sin(TAU * za / period)
			var yb := y_mid - amp * sin(TAU * zb / period)
			var v0 := clampf(fposmod(za, 1.0), 0.0, 0.98)
			var v1 := clampf(v0 + (zb - za), v0 + 0.02, 1.0)
			BuildKitExt._add_quad(m, Vector3(xb, ya, za), Vector3(xb, yb, zb), Vector3(x, yb, zb), Vector3(x, ya, za), reg, 0.0, v0, u1, v1)
			BuildKitExt._add_quad(m, Vector3(x, y_back, za), Vector3(x, ya, za), Vector3(x, yb, zb), Vector3(x, y_back, zb), reg, 0.0, 0.0, 0.15, 0.2)
			BuildKitExt._add_quad(m, Vector3(xb, ya, za), Vector3(xb, y_back, za), Vector3(xb, y_back, zb), Vector3(xb, yb, zb), reg, 0.0, 0.0, 0.15, 0.2)
		x = xb
	BuildKitExt._add_quad(m, Vector3(x0, y_back, z0), Vector3(x0, y_back, z1), Vector3(x1, y_back, z1), Vector3(x1, y_back, z0), reg)
	var y_top := y_mid - amp * sin(TAU * z1 / period)
	var y_bot := y_mid - amp * sin(TAU * z0 / period)
	BuildKitExt._add_quad(m, Vector3(x0, y_back, z1), Vector3(x0, y_top, z1), Vector3(x1, y_top, z1), Vector3(x1, y_back, z1), reg)
	BuildKitExt._add_quad(m, Vector3(x1, y_back, z0), Vector3(x1, y_bot, z0), Vector3(x0, y_bot, z0), Vector3(x0, y_back, z0), reg)
	return m


static func _chev_panel(x0: float, x1: float, z0: float, z1: float, reg: Array) -> Dictionary:
	var base := BuildKitExt._skin_panel(x0, x1, -0.13, -0.10, z0, z1, reg, true)
	var m := BuildKitExt._mk_mesh()
	var col_w := 0.46
	var row_h := 0.22
	var x := x0
	while x < x1 - 0.04:
		var x_l := x
		var x_r := minf(x + col_w, x1)
		var mid := (x_l + x_r) * 0.5
		var z := z0
		while z < z1 - 0.04:
			var z_t := minf(z + row_h, z1)
			_board(m, x_l, z, mid, z_t, reg)
			_board(m, x_r, z, mid, z_t, reg)
			z = z_t
		x += col_w
	return RoomCreator.merge_meshes([base, m])


static func _board(m: Dictionary, ax: float, az: float, bx: float, bz: float, reg: Array) -> void:
	var dx := bx - ax
	var dz := bz - az
	var len := sqrt(dx * dx + dz * dz)
	if len < 0.03:
		return
	var half_w := 0.034
	var nx := -dz / len * half_w
	var nz := dx / len * half_w
	var y_out := -0.188
	var y_in := -0.128
	var a0 := Vector3(ax + nx, y_out, az + nz)
	var b0 := Vector3(bx + nx, y_out, bz + nz)
	var b1 := Vector3(bx - nx, y_out, bz - nz)
	var a1 := Vector3(ax - nx, y_out, az - nz)
	var c0 := Vector3(ax + nx, y_in, az + nz)
	var d0 := Vector3(bx + nx, y_in, bz + nz)
	var d1 := Vector3(bx - nx, y_in, bz - nz)
	var c1 := Vector3(ax - nx, y_in, az - nz)
	BuildKitExt._add_quad(m, a0, b0, b1, a1, reg)
	BuildKitExt._add_quad(m, c1, d1, d0, c0, reg)
	BuildKitExt._add_quad(m, a0, a1, c1, c0, reg)
	BuildKitExt._add_quad(m, b1, b0, d0, d1, reg)
	BuildKitExt._add_quad(m, a1, b1, d1, c1, reg)
	BuildKitExt._add_quad(m, b0, a0, c0, d0, reg)


static func _styled_hole(style: String, L: float, z0: float, z1: float, hole_w: float, hole_z0: float, hole_z1: float, reg: Array) -> Dictionary:
	var hx := L * 0.5
	var hw := minf(hole_w * 0.5, hx - 0.08)
	var parts: Array = [
		_panel(style, -hx, -hw, z0, z1, reg),
		_panel(style, hw, hx, z0, z1, reg),
	]
	if hole_z1 < z1 - 0.001:
		parts.append(_panel(style, -hw, hw, hole_z1, z1, reg))
	if hole_z0 > z0 + 0.001:
		parts.append(_panel(style, -hw, hw, z0, hole_z0, reg))
	parts.append(BuildKitExtTex.ext_box_all(-hw - 0.02, -hw, -0.16, -0.10, hole_z0, hole_z1, reg))
	parts.append(BuildKitExtTex.ext_box_all(hw, hw + 0.02, -0.16, -0.10, hole_z0, hole_z1, reg))
	parts.append(BuildKitExtTex.ext_box_all(-hw - 0.02, hw + 0.02, -0.16, -0.10, hole_z1, hole_z1 + 0.02, reg))
	if hole_z0 > 0.05:
		parts.append(BuildKitExtTex.ext_box_all(-hw - 0.02, hw + 0.02, -0.16, -0.10, hole_z0 - 0.02, hole_z0, reg))
	return RoomCreator.merge_meshes(parts)


static func _fascia(L: float, H: float, reg: Array) -> Dictionary:
	var met := shop_metrics(L, H)
	var hw := float(met.open_hw)
	return BuildKitExtTex.ext_box_all(-hw, hw, -0.20, -0.12, float(met.head), float(met.fascia), reg)


static func _shell(L: float, H: float) -> Dictionary:
	var met := shop_metrics(L, H)
	return BuildKitExt._shell_rect_bay(L, H, float(met.open_hw), float(met.sill), float(met.head))


static func _frame(L: float, H: float, mullion: String, reg: Array) -> Dictionary:
	var met := shop_metrics(L, H)
	var hw := float(met.open_hw)
	var z0 := float(met.sill)
	var z1 := float(met.head)
	var mt := 0.055
	var y0 := -0.17
	var y1 := 0.04
	var parts: Array = [
		BuildKitExtTex.ext_box_all(-hw, -hw + mt, y0, y1, z0, z1, reg),
		BuildKitExtTex.ext_box_all(hw - mt, hw, y0, y1, z0, z1, reg),
		BuildKitExtTex.ext_box_all(-hw, hw, y0, y1, z1 - mt, z1, reg),
		BuildKitExtTex.ext_box_all(-hw, hw, y0, y1, z0, z0 + mt, reg),
	]
	if L >= 3.0 and mullion != "o":
		var bars: Array = [0.95] if mullion == "s" else [0.78, 1.18]
		for bx in bars:
			var x := float(bx)
			if x + 0.04 < hw - mt:
				parts.append(BuildKitExtTex.ext_box_all(x - 0.02, x + 0.02, y0 + 0.02, y1 - 0.01, z0 + mt, z1 - mt, reg))
				parts.append(BuildKitExtTex.ext_box_all(-x - 0.02, -x + 0.02, y0 + 0.02, y1 - 0.01, z0 + mt, z1 - mt, reg))
	return RoomCreator.merge_meshes(parts)


static func _clear_reg(reg: Array) -> Array:
	## The pane art is a frame on a clear centre. Sample the centre so the sheet is see-through.
	var inset := 40
	return [int(reg[0]) + inset, int(reg[1]) + inset, int(reg[2]) - inset, int(reg[3]) - inset]


static func _glass(L: float, H: float, mode: String, reg: Array) -> Dictionary:
	var met := shop_metrics(L, H)
	var hw := float(met.open_hw) - 0.05
	var z0 := float(met.sill) + 0.05
	var z1 := float(met.head) - 0.05
	var y0 := -0.02
	var y1 := 0.00
	var clear := _clear_reg(reg)
	if mode == "s" or hw < 0.25:
		return BuildKitExtTex.ext_box_all(-hw, hw, y0, y1, z0, z1, clear)
	if mode == "t":
		var door_top := minf(z1 - 0.02, 2.22 if H >= 3.8 else 1.95)
		if door_top >= z1 - 0.02:
			door_top = z1 - 0.08
		return BuildKitExtTex.ext_box_all(-hw, hw, y0, y1, door_top, z1, clear)
	## One side only. The other side is this mesh turned 180°, so neither collision box covers the door.
	var hole := 0.68 if mode == "d" else 0.56
	hole = minf(hole, hw - 0.03)
	return BuildKitExtTex.ext_box_all(-hw, -hole, y0, y1, z0, z1, clear)


static func _door_leaf(H: float, wide: bool) -> Dictionary:
	var leaf_w := 1.02 if wide else 0.64
	var z0 := 0.04
	var z1 := 2.20 if H >= 3.8 else 1.93
	var stile := 0.085
	var top_r := 0.11
	var kick_h := 0.24
	var mid := z0 + 0.88
	var mid_h := 0.09
	var y0 := -0.05
	var y1 := 0.02
	var frame := BuildKitExtTex.detail_region("frm_wht")
	var steel := BuildKitExtTex.detail_region("mtl_stl")
	var glass := BuildKitExtTex.detail_region("glass")
	var hx := clampf(leaf_w - 0.14, 0.18, leaf_w - 0.12)
	var parts: Array = [
		BuildKitExtTex.ext_box_all(0.0, stile, y0, y1, z0, z1, frame),
		BuildKitExtTex.ext_box_all(leaf_w - stile, leaf_w, y0, y1, z0, z1, frame),
		BuildKitExtTex.ext_box_all(0.0, leaf_w, y0, y1, z1 - top_r, z1, frame),
		BuildKitExtTex.ext_box_all(0.0, leaf_w, y0, y1, z0, z0 + kick_h, steel),
		BuildKitExtTex.ext_box_all(stile, leaf_w - stile, y0, y1, mid, mid + mid_h, frame),
		BuildKitExtTex.ext_box_all(stile, leaf_w - stile, -0.03, -0.01, z0 + kick_h, mid, glass),
		BuildKitExtTex.ext_box_all(stile, leaf_w - stile, -0.03, -0.01, mid + mid_h, z1 - top_r, glass),
		# Exterior & interior push/pull tubular handles so mirrored double leaves match
		BuildKitExtTex.ext_box_all(hx - 0.015, hx + 0.015, -0.10, -0.075, z0 + 0.78, z0 + 1.24, steel),
		BuildKitExtTex.ext_box_all(hx - 0.015, hx + 0.015, -0.08, -0.05, z0 + 0.82, z0 + 0.85, steel),
		BuildKitExtTex.ext_box_all(hx - 0.015, hx + 0.015, -0.08, -0.05, z0 + 1.17, z0 + 1.20, steel),
		BuildKitExtTex.ext_box_all(hx - 0.015, hx + 0.015, 0.045, 0.07, z0 + 0.78, z0 + 1.24, steel),
		BuildKitExtTex.ext_box_all(hx - 0.015, hx + 0.015, 0.02, 0.05, z0 + 0.82, z0 + 0.85, steel),
		BuildKitExtTex.ext_box_all(hx - 0.015, hx + 0.015, 0.02, 0.05, z0 + 1.17, z0 + 1.20, steel),
	]
	return RoomCreator.merge_meshes(parts)


static func _soffit_lights(L: float, H: float) -> Dictionary:
	var met := shop_metrics(L, H)
	var hw := float(met.open_hw)
	var z_h := float(met.head)
	var blk := BuildKitExtTex.sign_region("bkb_blk")
	var lit := BuildKitExtTex.sign_region("neo_yel")
	var parts: Array = [
		BuildKitExtTex.ext_box_all(-hw, hw, -0.21, -0.01, z_h - 0.035, z_h, blk),
	]
	var xs: Array = [-1.05, 0.0, 1.05] if L >= 3.0 else [-0.42, 0.42]
	for lx in xs:
		var x := float(lx)
		if absf(x) < hw - 0.14:
			parts.append(BuildKitExtTex.ext_box_all(x - 0.07, x + 0.07, -0.15, -0.07, z_h - 0.042, z_h - 0.032, lit))
	return RoomCreator.merge_meshes(parts)


static func _roller_shutter(L: float, H: float, closed: bool) -> Dictionary:
	var met := shop_metrics(L, H)
	var hw := float(met.open_hw) - 0.02
	var z_top := float(met.head)
	var z_box := z_top - 0.18
	var z_bot := float(met.sill) + 0.04 if closed else z_top * 0.52
	var box_reg := BuildKitExtTex.detail_region("mtl_irn")
	var slat_reg := BuildKitExtTex.detail_region("mtl_rib")
	var parts: Array = [
		BuildKitExtTex.ext_box_all(-hw, hw, -0.20, -0.06, z_box, z_top, box_reg),
		BuildKitExtTex.ext_box_all(-hw, -hw + 0.035, -0.12, -0.07, z_bot, z_box, box_reg),
		BuildKitExtTex.ext_box_all(hw - 0.035, hw, -0.12, -0.07, z_bot, z_box, box_reg),
	]
	var z := z_bot
	while z < z_box - 0.02:
		var zt := minf(z + 0.085, z_box)
		parts.append(BuildKitExtTex.ext_box_all(-hw + 0.03, hw - 0.03, -0.11, -0.085, z, zt - 0.006, slat_reg))
		z = zt
	parts.append(BuildKitExtTex.ext_box_all(-hw + 0.02, hw - 0.02, -0.12, -0.08, z_bot - 0.03, z_bot, box_reg))
	return RoomCreator.merge_meshes(parts)


static func _stall_riser(L: float, door_mode: String, reg: Array) -> Dictionary:
	var met := shop_metrics(L, 4.0)
	var hw := float(met.open_hw)
	var z0 := -RoomCreator.SLAB
	var z1 := 0.52
	var spans: Array = []
	if door_mode == "n":
		spans.append([-hw, hw])
	else:
		var hole := 0.68 if door_mode == "d" else 0.56
		hole = minf(hole, hw - 0.08)
		if -hw < -hole - 0.04:
			spans.append([-hw, -hole])
		if hole < hw - 0.04:
			spans.append([hole, hw])
	if spans.is_empty():
		spans.append([-hw, -hw + 0.06])
	var parts: Array = []
	for sp in spans:
		var ax := float(sp[0])
		var bx := float(sp[1])
		parts.append(BuildKitExt._skin_panel(ax, bx, -0.16, -0.02, z0, z1 - 0.04, reg, true))
		parts.append(BuildKitExtTex.ext_box_all(ax, bx, -0.19, -0.01, z1 - 0.04, z1, reg))
	return RoomCreator.merge_meshes(parts)


static func _fake_interior(L: float, H: float) -> Dictionary:
	var met := shop_metrics(L, H)
	var hw := float(met.open_hw) - 0.06
	var z_top := float(met.head) + 0.08
	var wall := BuildKitExtTex.detail_region("trm_wht")
	var floor_r := BuildKitExtTex.detail_region("dec_wod")
	var dark := BuildKitExtTex.detail_region("trm_drk")
	var glow := BuildKitExtTex.detail_region("awn_wht")
	var cw := minf(hw * 0.65, 1.0)
	return RoomCreator.merge_meshes([
		# Floor, ceiling, back wall, side returns
		BuildKitExtTex.ext_box_all(-hw, hw, 0.16, 1.35, 0.0, 0.06, floor_r),
		BuildKitExtTex.ext_box_all(-hw, hw, 0.16, 1.35, z_top - 0.06, z_top, wall),
		BuildKitExtTex.ext_box_all(-hw, hw, 1.30, 1.38, 0.06, z_top - 0.06, wall),
		BuildKitExtTex.ext_box_all(-hw, -hw + 0.06, 0.16, 1.32, 0.06, z_top - 0.06, wall),
		BuildKitExtTex.ext_box_all(hw - 0.06, hw, 0.16, 1.32, 0.06, z_top - 0.06, wall),
		# Retail counter
		BuildKitExtTex.ext_box_all(-cw, cw, 0.72, 1.12, 0.06, 0.86, dark),
		BuildKitExtTex.ext_box_all(-cw - 0.03, cw + 0.03, 0.68, 1.14, 0.86, 0.92, floor_r),
		# Backlit feature display panel
		BuildKitExtTex.ext_box_all(-cw * 0.85, cw * 0.85, 1.27, 1.31, 1.05, minf(z_top - 0.25, 2.05), glow),
	])


static func _sub_letter(ch: String) -> Dictionary:
	var cdata := BuildKitLetters._extract_contours_2d("b", ch, 0.16)
	var contours: Array = cdata.get("contours", [])
	if contours.is_empty():
		return BuildKitExtTex.ext_box_all(0.0, 0.04, -0.01, 0.0, 0.0, 0.16, BuildKitExtTex.sign_region("pnt_gld"))
	return BuildKitLetters._build_extruded_glyph(contours, 0.01, "pnt_g", "pnt_g")
