## Building Archetype Kit v2 (`ext_arch_v2`): 10 additional architectural treatments —
## Art Deco, Neon Diner, Mediterranean, Brutalist, Coastal Motel, Industrial Loft,
## Street Cafe, Beaux-Arts, Modern Tropical, and Rooftop Penthouse & Skyline Crown.
class_name BuildKitArchetypesV2
extends RefCounted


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
			return {"ok": false, "models": written, "err": "Archetype v2 kit name too long: %s" % name_s}
		var e := RoomCreator.write_glb(dir.path_join(name_s + ".glb"), spec[0], spec[1], name_s, float(spec[2]), alpha)
		if e != OK:
			return {"ok": false, "models": written, "err": "Could not write %s.glb (%s)" % [name_s, error_string(e)]}
		written.append(name_s)
	return {"ok": true, "models": written, "err": ""}


static func _deco_reg(col: String) -> Array:
	match col:
		"pnk":
			return BuildKitExtTex.wall_a_region("plsp")
		"trq":
			return BuildKitExtTex.wall_a_region("plsm")
		_:
			return BuildKitExtTex.wall_a_region("plsw")


static func _neon_reg(col: String) -> Array:
	match col:
		"cyn":
			return BuildKitExtTex.sign_region("neo_cyn")
		"yel":
			return BuildKitExtTex.sign_region("neo_yel")
		_:
			return BuildKitExtTex.sign_region("neo_pnk")


static func _med_reg(mat: String) -> Array:
	if mat == "terc":
		return BuildKitExtTex.wall_c_region("terc")
	return BuildKitExtTex.wall_a_region(mat)


static func _med_png(mat: String, atlases: Dictionary) -> PackedByteArray:
	return atlases["wall_c"] if mat == "terc" else atlases["wall_a"]


static func catalog(atlases: Dictionary, with_mesh: bool) -> Dictionary:
	var out := {}
	var detail: PackedByteArray = atlases.get("detail", PackedByteArray()) if with_mesh else PackedByteArray()
	var wall_a: PackedByteArray = atlases.get("wall_a", PackedByteArray()) if with_mesh else PackedByteArray()
	var sign: PackedByteArray = atlases.get("sign", PackedByteArray()) if with_mesh else PackedByteArray()

	# 1. Art Deco Hotel
	for lspec in [["4", 4.0], ["2", 2.0]]:
		var ls := str(lspec[0])
		var L := float(lspec[1])
		for col in ["wht", "pnk", "trq"]:
			var reg := _deco_reg(col)
			var cnm := "kit_bld_dc_cr_%s_%s" % [ls, col]
			var enm := "kit_bld_dc_eb_%s_%s" % [ls, col]
			if with_mesh:
				out[cnm] = [_deco_crown(L, reg), wall_a, 0.85, false]
				out[enm] = [_deco_eyebrow(L, reg), wall_a, 0.85, false]
			else:
				out[cnm] = true
				out[enm] = true
	for hspec in [["3", 3.0], ["4", 4.0]]:
		var hk := str(hspec[0])
		var H := float(hspec[1])
		for ncol in ["pnk", "cyn", "yel"]:
			var fnm := "kit_bld_dc_fn_%s_%s" % [hk, ncol]
			if with_mesh:
				out[fnm] = [_deco_fin(H, _neon_reg(ncol)), sign, 0.35, false]
			else:
				out[fnm] = true

	# 2. Neon Diner / Retro Marquee
	for lspec in [["4", 4.0], ["2", 2.0]]:
		var lk := str(lspec[0])
		var L := float(lspec[1])
		var bnm := "kit_bld_dn_bs_%s" % lk
		if with_mesh:
			out[bnm] = [_diner_bulkhead(L), detail, 0.45, false]
		else:
			out[bnm] = true
		for ncol in ["pnk", "cyn", "yel"]:
			var mq := "kit_bld_dn_mq_%s_%s" % [lk, ncol]
			if with_mesh:
				out[mq] = [_diner_marquee(L, _neon_reg(ncol)), sign, 0.35, false]
			else:
				out[mq] = true
		for hspec in [["3", 3.0], ["4", 4.0]]:
			var hk := str(hspec[0])
			var H := float(hspec[1])
			var wnm := "kit_bld_dn_wn_%s_%s" % [lk, hk]
			if with_mesh:
				out[wnm] = [_diner_window(L, H), detail, 0.4, false]
			else:
				out[wnm] = true

	# 3. Mediterranean / Spanish Revival
	for lspec in [["4", 4.0], ["2", 2.0]]:
		var ls := str(lspec[0])
		var L := float(lspec[1])
		for hspec in [["3", 3.0], ["4", 4.0]]:
			var hk := str(hspec[0])
			var H := float(hspec[1])
			for mat in ["plsc", "plsw", "terc"]:
				var anm := "kit_bld_md_ar_%s_%s_%s" % [ls, hk, mat]
				if with_mesh:
					out[anm] = [_med_arcade(L, H, _med_reg(mat)), _med_png(mat, atlases), 0.85, false]
				else:
					out[anm] = true
		var hnm := "kit_bld_md_hd_%s" % ls
		if with_mesh:
			out[hnm] = [_med_hood(L), detail, 0.8, false]
		else:
			out[hnm] = true
	if with_mesh:
		out["kit_bld_md_gr"] = [_med_grille(), detail, 0.55, false]
	else:
		out["kit_bld_md_gr"] = true

	# 4. Brutalist Concrete Tower
	for lspec in [["4", 4.0], ["2", 2.0]]:
		var lk := str(lspec[0])
		var L := float(lspec[1])
		for hspec in [["3", 3.0], ["4", 4.0]]:
			var hk := str(hspec[0])
			var H := float(hspec[1])
			var wnm := "kit_bld_br_wf_%s_%s" % [lk, hk]
			var fnm := "kit_bld_br_fn_%s_%s" % [lk, hk]
			if with_mesh:
				out[wnm] = [_brut_waffle(L, H), detail, 0.82, false]
				out[fnm] = [_brut_fins(L, H), detail, 0.82, false]
			else:
				out[wnm] = true
				out[fnm] = true

	# 5. Coastal Motel / Breezeway
	for lspec in [["4", 4.0], ["2", 2.0]]:
		var ls := str(lspec[0])
		var L := float(lspec[1])
		var bnm := "kit_bld_mt_bw_%s" % ls
		if with_mesh:
			out[bnm] = [_motel_breezeway(L), detail, 0.78, false]
		else:
			out[bnm] = true
	for hspec in [["3", 3.0], ["4", 4.0]]:
		var hk := str(hspec[0])
		var H := float(hspec[1])
		var rnm := "kit_bld_mt_rm_%s" % hk
		if with_mesh:
			out[rnm] = [_motel_unit(H), detail, 0.65, false]
		else:
			out[rnm] = true

	# 6. Industrial Brick Loft
	for lspec in [["4", 4.0], ["2", 2.0]]:
		var lk := str(lspec[0])
		var L := float(lspec[1])
		for hspec in [["3", 3.0], ["4", 4.0]]:
			var hk := str(hspec[0])
			var H := float(hspec[1])
			var wnm := "kit_bld_lf_wn_%s_%s" % [lk, hk]
			if with_mesh:
				out[wnm] = [_loft_window(L, H), detail, 0.5, false]
			else:
				out[wnm] = true
		var tnm := "kit_bld_lf_tr_%s" % lk
		if with_mesh:
			out[tnm] = [_loft_beam(L), detail, 0.55, false]
		else:
			out[tnm] = true

	# 7. Street Cafe / Bistro
	for lspec in [["4", 4.0], ["2", 2.0]]:
		var lk := str(lspec[0])
		var L := float(lspec[1])
		for acol in ["rws", "gws", "bws", "blk"]:
			var anm := "kit_bld_cf_aw_%s_%s" % [lk, acol]
			if with_mesh:
				out[anm] = [_cafe_awning(L, BuildKitExtTex.detail_region("awn_" + acol)), detail, 0.78, false]
			else:
				out[anm] = true
		var fnm := "kit_bld_cf_fn_%s" % lk
		if with_mesh:
			out[fnm] = [_cafe_terrace_fence(L), detail, 0.72, false]
		else:
			out[fnm] = true
	for hspec in [["3", 3.0], ["4", 4.0]]:
		var hk := str(hspec[0])
		var H := float(hspec[1])
		var dnm := "kit_bld_cf_dr_%s" % hk
		if with_mesh:
			out[dnm] = [_cafe_doors(H), detail, 0.45, false]
		else:
			out[dnm] = true

	# 8. Beaux-Arts / Parisian Stone
	for lspec in [["4", 4.0], ["2", 2.0]]:
		var ls := str(lspec[0])
		var L := float(lspec[1])
		var mnm := "kit_bld_bx_mn_%s" % ls
		if with_mesh:
			out[mnm] = [_beaux_mansard(L), detail, 0.78, false]
		else:
			out[mnm] = true
	for hspec in [["3", 3.0], ["4", 4.0]]:
		var hk := str(hspec[0])
		var H := float(hspec[1])
		var wnm := "kit_bld_bx_wn_%s" % hk
		if with_mesh:
			out[wnm] = [_beaux_window(H), detail, 0.8, false]
		else:
			out[wnm] = true

	# 9. Modern Tropical / Timber Villa
	for lspec in [["4", 4.0], ["2", 2.0]]:
		var lk := str(lspec[0])
		var L := float(lspec[1])
		for hspec in [["3", 3.0], ["4", 4.0]]:
			var hk := str(hspec[0])
			var H := float(hspec[1])
			var lnm := "kit_bld_tr_lv_%s_%s" % [lk, hk]
			if with_mesh:
				out[lnm] = [_trop_louvers(L, H), detail, 0.75, false]
			else:
				out[lnm] = true
		var pnm := "kit_bld_tr_pl_%s" % lk
		if with_mesh:
			out[pnm] = [_trop_planter(L), detail, 0.82, false]
		else:
			out[pnm] = true

	# 10. Rooftop Penthouse & Skyline Crown
	if with_mesh:
		out["kit_bld_cr_pg"] = [_crown_pergola(), detail, 0.75, false]
	else:
		out["kit_bld_cr_pg"] = true
	for lspec in [["4", 4.0], ["2", 2.0]]:
		var ls := str(lspec[0])
		var L := float(lspec[1])
		var snm := "kit_bld_cr_sc_%s" % ls
		if with_mesh:
			out[snm] = [_crown_screen(L), detail, 0.55, false]
		else:
			out[snm] = true
	for ncol in ["pnk", "cyn", "yel"]:
		var bnm := "kit_bld_cr_bb_%s" % ncol
		var spm := "kit_bld_cr_sp_%s" % ncol
		if with_mesh:
			out[bnm] = [_crown_billboard(_neon_reg(ncol)), sign, 0.35, false]
			out[spm] = [_crown_spire(_neon_reg(ncol)), sign, 0.35, false]
		else:
			out[bnm] = true
			out[spm] = true

	return out


# ------------------------------------------------------------------ 1. Art Deco
static func _deco_crown(L: float, reg: Array) -> Dictionary:
	var hx := L * 0.5
	var mw := minf(0.45, hx * 0.35)
	return RoomCreator.merge_meshes([
		BuildKitExt._skin_panel(-hx, hx, -0.20, -0.06, 0.0, 0.35, reg, true),
		BuildKitExt._skin_panel(-hx * 0.68, hx * 0.68, -0.22, -0.06, 0.35, 0.68, reg, true),
		BuildKitExt._skin_panel(-mw, mw, -0.26, -0.06, 0.68, 1.05, reg, true),
		BuildKitExtTex.ext_box_all(-0.08, 0.08, -0.32, -0.18, 0.05, 1.18, reg),
	])


static func _deco_eyebrow(L: float, reg: Array) -> Dictionary:
	var hx := L * 0.5 - 0.08
	return RoomCreator.merge_meshes([
		BuildKitExtTex.ext_box_all(-hx, hx, -0.68, -0.10, 0.0, 0.14, reg),
		BuildKitExtTex.ext_box_all(-hx + 0.06, hx - 0.06, -0.74, -0.62, 0.04, 0.12, reg),
	])


static func _deco_fin(H: float, nreg: Array) -> Dictionary:
	var wht := BuildKitExtTex.sign_region("bkb_wht")
	var blk := BuildKitExtTex.sign_region("bkb_blk")
	return RoomCreator.merge_meshes([
		BuildKitExtTex.ext_box_all(-0.11, 0.11, -0.44, -0.08, -RoomCreator.SLAB, H + 0.45, wht),
		BuildKitExtTex.ext_box_all(-0.07, 0.07, -0.48, -0.42, 0.10, H + 0.35, blk),
		BuildKitExtTex.ext_box_all(-0.035, 0.035, -0.51, -0.46, 0.15, H + 0.30, nreg),
	])


# ------------------------------------------------------------------ 2. Neon Diner
static func _diner_bulkhead(L: float) -> Dictionary:
	var hx := L * 0.5
	var stl := BuildKitExtTex.detail_region("mtl_stl")
	var rib := BuildKitExtTex.detail_region("mtl_rib")
	var ter := BuildKitExtTex.detail_region("trm_ter")
	return RoomCreator.merge_meshes([
		BuildKitExtTex.ext_box_all(-hx, hx, -0.17, -0.08, -RoomCreator.SLAB, 0.72, rib),
		BuildKitExtTex.ext_box_all(-hx, hx, -0.20, -0.08, 0.72, 0.86, stl),
		BuildKitExtTex.ext_box_all(-hx, hx, -0.21, -0.14, 0.86, 0.95, ter),
	])


static func _diner_marquee(L: float, nreg: Array) -> Dictionary:
	var hx := L * 0.5 - 0.04
	var blk := BuildKitExtTex.sign_region("bkb_blk")
	var yel := BuildKitExtTex.sign_region("neo_yel")
	var parts: Array = [
		BuildKitExtTex.ext_box_all(-hx, hx, -1.62, -0.10, 2.48, 2.98, blk),
		BuildKitExtTex.ext_box_all(-hx, hx, -1.66, -1.58, 2.86, 2.94, nreg),
		BuildKitExtTex.ext_box_all(-hx, hx, -1.66, -1.58, 2.52, 2.60, nreg),
		BuildKitExtTex.ext_box_all(-hx - 0.02, -hx + 0.04, -1.64, -0.10, 2.86, 2.94, nreg),
		BuildKitExtTex.ext_box_all(hx - 0.04, hx + 0.02, -1.64, -0.10, 2.86, 2.94, nreg),
	]
	var x := -hx + 0.35
	while x < hx - 0.2:
		parts.append(BuildKitExtTex.ext_box_all(x - 0.05, x + 0.05, -1.35, -0.45, 2.45, 2.48, yel))
		x += 0.65
	return RoomCreator.merge_meshes(parts)


static func _diner_window(L: float, H: float) -> Dictionary:
	var hx := L * 0.5
	var stl := BuildKitExtTex.detail_region("mtl_stl")
	var gls := BuildKitExtTex.detail_region("glass")
	var z0 := 0.95
	var z1 := minf(2.48, H - 0.15)
	var parts: Array = [
		BuildKitExtTex.ext_box_all(-hx, hx, -0.16, -0.06, z0, z0 + 0.06, stl),
		BuildKitExtTex.ext_box_all(-hx, hx, -0.16, -0.06, z1 - 0.06, z1, stl),
		BuildKitExtTex.ext_box_all(-hx, -hx + 0.06, -0.16, -0.06, z0, z1, stl),
		BuildKitExtTex.ext_box_all(hx - 0.06, hx, -0.16, -0.06, z0, z1, stl),
		BuildKitExtTex.ext_box_all(-hx + 0.06, hx - 0.06, -0.155, -0.135, z0 + 0.06, z1 - 0.06, gls),
		BuildKitExtTex.ext_box_all(-hx, hx, -0.17, -0.06, z1 - 0.42, z1 - 0.37, stl),
	]
	if L >= 3.0:
		parts.append(BuildKitExtTex.ext_box_all(-0.03, 0.03, -0.17, -0.06, z0, z1, stl))
	return RoomCreator.merge_meshes(parts)


# ------------------------------------------------------------------ 3. Mediterranean
static func _med_arcade(L: float, H: float, reg: Array) -> Dictionary:
	var arch := BuildKitArch._arch_mesh(L, H, 0.42, reg, reg)
	var hx := L * 0.5
	var cap := BuildKitExtTex.ext_box_all(-hx, hx, -0.44, -0.08, H - 0.18, H, reg)
	return RoomCreator.merge_meshes([arch, cap])


static func _med_hood(L: float) -> Dictionary:
	var hx := L * 0.5
	var ter := BuildKitExtTex.detail_region("rof_ter")
	var wod := BuildKitExtTex.detail_region("dec_wod")
	var parts: Array = [
		BuildKitArch._ext_yz(-hx, hx, [Vector2(-0.68, 0.0), Vector2(-0.10, 0.36), Vector2(-0.10, 0.44), Vector2(-0.68, 0.08)], ter),
		BuildKitExtTex.ext_box_all(-hx + 0.12, -hx + 0.24, -0.58, -0.10, -0.18, 0.04, wod),
		BuildKitExtTex.ext_box_all(hx - 0.24, hx - 0.12, -0.58, -0.10, -0.18, 0.04, wod),
	]
	return RoomCreator.merge_meshes(parts)


static func _med_grille() -> Dictionary:
	var irn := BuildKitExtTex.detail_region("mtl_irn")
	var ter := BuildKitExtTex.detail_region("trm_ter")
	var parts: Array = [
		BuildKitExtTex.ext_box_all(-0.62, 0.62, -0.20, -0.08, -0.08, 0.0, ter),
		BuildKitExtTex.ext_box_all(-0.56, 0.56, -0.18, -0.14, 0.0, 0.04, irn),
		BuildKitExtTex.ext_box_all(-0.56, 0.56, -0.18, -0.14, 1.32, 1.36, irn),
	]
	for i in 6:
		var x := lerpf(-0.50, 0.50, float(i) / 5.0)
		parts.append(BuildKitExtTex.ext_box_all(x - 0.014, x + 0.014, -0.175, -0.145, 0.0, 1.36, irn))
	parts.append(BuildKitExtTex.ext_box_all(-0.56, 0.56, -0.18, -0.14, 0.66, 0.70, irn))
	return RoomCreator.merge_meshes(parts)


# ------------------------------------------------------------------ 4. Brutalist
static func _brut_waffle(L: float, H: float) -> Dictionary:
	var hx := L * 0.5
	var cnc := BuildKitExtTex.detail_region("dec_cnc")
	var gls := BuildKitExtTex.detail_region("glass")
	var parts: Array = [
		BuildKitExtTex.ext_box_all(-hx, hx, -0.14, -0.06, 0.0, H, gls),
		BuildKitExtTex.ext_box_all(-hx, hx, -0.52, -0.06, -RoomCreator.SLAB, 0.24, cnc),
		BuildKitExtTex.ext_box_all(-hx, hx, -0.52, -0.06, H - 0.28, H, cnc),
		BuildKitExtTex.ext_box_all(-hx, hx, -0.48, -0.06, H * 0.5 - 0.10, H * 0.5 + 0.10, cnc),
	]
	var step := 1.0
	var x := -hx
	while x <= hx + 0.01:
		var x0 := maxf(-hx, x - 0.09)
		var x1 := minf(hx, x + 0.09)
		parts.append(BuildKitExtTex.ext_box_all(x0, x1, -0.52, -0.06, -RoomCreator.SLAB, H, cnc))
		x += step
	return RoomCreator.merge_meshes(parts)


static func _brut_fins(L: float, H: float) -> Dictionary:
	var hx := L * 0.5
	var cnc := BuildKitExtTex.detail_region("dec_cnc")
	var gls := BuildKitExtTex.detail_region("glass")
	var parts: Array = [
		BuildKitExtTex.ext_box_all(-hx, hx, -0.14, -0.06, 0.0, H, gls),
		BuildKitExtTex.ext_box_all(-hx, hx, -0.36, -0.06, -RoomCreator.SLAB, 0.35, cnc),
		BuildKitExtTex.ext_box_all(-hx, hx, -0.36, -0.06, H - 0.32, H, cnc),
	]
	var x := -hx + 0.25
	while x < hx - 0.1:
		parts.append(BuildKitExtTex.ext_box_all(x - 0.045, x + 0.045, -0.48, -0.06, 0.35, H - 0.32, cnc))
		x += 0.50
	return RoomCreator.merge_meshes(parts)


# ------------------------------------------------------------------ 5. Coastal Motel
static func _motel_breezeway(L: float) -> Dictionary:
	var hx := L * 0.5
	var cnc := BuildKitExtTex.detail_region("dec_cnc")
	var wht := BuildKitExtTex.detail_region("trm_wht")
	var stl := BuildKitExtTex.detail_region("mtl_stl")
	var parts: Array = [
		BuildKitExtTex.ext_box_all(-hx, hx, -1.55, -0.08, -0.18, 0.0, cnc),
		BuildKitExtTex.ext_box_all(-hx, hx, -1.55, -1.43, 0.94, 1.02, wht),
		BuildKitExtTex.ext_box_all(-hx, hx, -1.53, -1.45, 0.0, 0.08, wht),
		BuildKitArch._cyl(-hx + 0.12, -1.49, 0.0, 1.02, 0.03, 0.03, 8, stl),
		BuildKitArch._cyl(hx - 0.12, -1.49, 0.0, 1.02, 0.03, 0.03, 8, stl),
	]
	# Mid-century breeze-block grid (pierced squares)
	var x := -hx + 0.18
	while x < hx - 0.22:
		var xb := minf(x + 0.36, hx - 0.14)
		parts.append(BuildKitExtTex.ext_box_all(x, x + 0.06, -1.53, -1.45, 0.08, 0.94, wht))
		parts.append(BuildKitExtTex.ext_box_all(xb - 0.06, xb, -1.53, -1.45, 0.08, 0.94, wht))
		parts.append(BuildKitExtTex.ext_box_all(x, xb, -1.53, -1.45, 0.48, 0.54, wht))
		x += 0.42
	return RoomCreator.merge_meshes(parts)


static func _motel_unit(H: float) -> Dictionary:
	var wod := BuildKitExtTex.detail_region("dec_wod")
	var wht := BuildKitExtTex.detail_region("frm_wht")
	var rib := BuildKitExtTex.detail_region("mtl_rib")
	var gls := BuildKitExtTex.detail_region("glass")
	var dh := minf(2.15, H - 0.25)
	return RoomCreator.merge_meshes([
		BuildKitExtTex.ext_box_all(-1.35, -0.45, -0.15, -0.06, 0.0, dh, wht),
		BuildKitExtTex.ext_box_all(-1.30, -0.50, -0.16, -0.09, 0.04, dh - 0.05, wod),
		BuildKitExtTex.ext_box_all(0.10, 1.45, -0.16, -0.06, 0.85, 2.05, wht),
		BuildKitExtTex.ext_box_all(0.16, 1.39, -0.13, -0.08, 0.91, 1.99, gls),
		BuildKitExtTex.ext_box_all(0.16, 1.39, -0.145, -0.12, 1.25, 1.65, rib),
	])


# ------------------------------------------------------------------ 6. Industrial Loft
static func _loft_window(L: float, H: float) -> Dictionary:
	var hx := L * 0.5 - 0.16
	var irn := BuildKitExtTex.detail_region("mtl_irn")
	var stn := BuildKitExtTex.detail_region("trm_stn")
	var gls := BuildKitExtTex.detail_region("glass")
	var z0 := 0.52
	var z1 := H - 0.28
	var parts: Array = [
		BuildKitExtTex.ext_box_all(-hx - 0.05, hx + 0.05, -0.22, -0.06, z0 - 0.08, z0, stn),
		BuildKitExtTex.ext_box_all(-hx - 0.04, hx + 0.04, -0.20, -0.06, z1, z1 + 0.09, irn),
		BuildKitExtTex.ext_box_all(-hx, -hx + 0.05, -0.17, -0.06, z0, z1, irn),
		BuildKitExtTex.ext_box_all(hx - 0.05, hx, -0.17, -0.06, z0, z1, irn),
		BuildKitExtTex.ext_box_all(-hx + 0.05, hx - 0.05, -0.175, -0.145, z0, z1, gls),
	]
	var cols := 4 if L >= 3.0 else 2
	for c in range(1, cols):
		var cx := lerpf(-hx, hx, float(c) / float(cols))
		parts.append(BuildKitExtTex.ext_box_all(cx - 0.02, cx + 0.02, -0.205, -0.14, z0, z1, irn))
	for r in range(1, 4):
		var rz := lerpf(z0, z1, float(r) / 4.0)
		parts.append(BuildKitExtTex.ext_box_all(-hx, hx, -0.205, -0.14, rz - 0.02, rz + 0.02, irn))
	return RoomCreator.merge_meshes(parts)


static func _loft_beam(L: float) -> Dictionary:
	var hx := L * 0.5
	var irn := BuildKitExtTex.detail_region("mtl_irn")
	var parts: Array = [
		BuildKitExtTex.ext_box_all(-hx, hx, -0.22, -0.08, -0.26, -0.21, irn),
		BuildKitExtTex.ext_box_all(-hx, hx, -0.22, -0.08, -0.05, 0.0, irn),
		BuildKitExtTex.ext_box_all(-hx, hx, -0.17, -0.08, -0.21, -0.05, irn),
	]
	var x := -hx + 0.5
	while x < hx - 0.2:
		parts.append(BuildKitExtTex.ext_box_all(x - 0.06, x + 0.06, -0.24, -0.21, -0.19, -0.07, irn))
		x += 1.0
	return RoomCreator.merge_meshes(parts)


# ------------------------------------------------------------------ 7. Street Cafe
static func _cafe_awning(L: float, reg: Array) -> Dictionary:
	var hx := L * 0.5 - 0.04
	var irn := BuildKitExtTex.detail_region("mtl_irn")
	return RoomCreator.merge_meshes([
		BuildKitArch._ext_yz(-hx, hx, [Vector2(-1.62, 2.15), Vector2(-0.10, 2.74), Vector2(-0.10, 2.82), Vector2(-1.62, 2.23)], reg),
		BuildKitExtTex.ext_box_all(-hx, hx, -1.64, -1.58, 1.98, 2.18, reg),
		BuildKitExtTex.ext_box_all(-hx + 0.04, -hx + 0.08, -1.55, -0.10, 2.15, 2.20, irn),
		BuildKitExtTex.ext_box_all(hx - 0.08, hx - 0.04, -1.55, -0.10, 2.15, 2.20, irn),
	])


static func _cafe_terrace_fence(L: float) -> Dictionary:
	var hx := L * 0.5
	var wod := BuildKitExtTex.detail_region("dec_wod")
	var fol := BuildKitExtTex.detail_region("plt_fol")
	var rail := BuildKitArch._railing_x(-hx + 0.45, hx - 0.45, -2.05, 0.0, "irn")
	return RoomCreator.merge_meshes([
		rail,
		BuildKitExtTex.ext_box_all(-hx, -hx + 0.46, -2.22, -1.86, 0.0, 0.48, wod),
		BuildKitExtTex.ext_box_all(-hx + 0.04, -hx + 0.42, -2.18, -1.90, 0.48, 0.88, fol),
		BuildKitExtTex.ext_box_all(hx - 0.46, hx, -2.22, -1.86, 0.0, 0.48, wod),
		BuildKitExtTex.ext_box_all(hx - 0.42, hx - 0.04, -2.18, -1.90, 0.48, 0.88, fol),
	])


static func _cafe_doors(H: float) -> Dictionary:
	var blk := BuildKitExtTex.detail_region("frm_blk")
	var gls := BuildKitExtTex.detail_region("glass")
	var wod := BuildKitExtTex.detail_region("dec_wod")
	var z1 := minf(2.25, H - 0.2)
	return RoomCreator.merge_meshes([
		BuildKitExtTex.ext_box_all(-0.92, -0.84, -0.16, -0.06, 0.0, z1, blk),
		BuildKitExtTex.ext_box_all(0.84, 0.92, -0.16, -0.06, 0.0, z1, blk),
		BuildKitExtTex.ext_box_all(-0.92, 0.92, -0.16, -0.06, z1 - 0.08, z1, blk),
		BuildKitExtTex.ext_box_all(-0.03, 0.03, -0.16, -0.06, 0.0, z1, blk),
		BuildKitExtTex.ext_box_all(-0.84, 0.84, -0.18, -0.14, 0.0, 0.36, wod),
		BuildKitExtTex.ext_box_all(-0.84, -0.03, -0.17, -0.14, 0.36, z1 - 0.08, gls),
		BuildKitExtTex.ext_box_all(0.03, 0.84, -0.17, -0.14, 0.36, z1 - 0.08, gls),
	])


# ------------------------------------------------------------------ 8. Beaux-Arts
static func _beaux_mansard(L: float) -> Dictionary:
	var hx := L * 0.5
	var slt := BuildKitExtTex.detail_region("rof_slt")
	var stn := BuildKitExtTex.detail_region("trm_stn")
	var irn := BuildKitExtTex.detail_region("mtl_irn")
	var gls := BuildKitExtTex.detail_region("glass")
	var parts: Array = [
		BuildKitExtTex.ext_box_all(-hx, hx, -0.26, -0.08, -0.14, 0.04, stn),
		BuildKitArch._ext_yz(-hx, hx, [Vector2(-0.22, 0.04), Vector2(0.08, 1.32), Vector2(0.22, 1.32), Vector2(-0.08, 0.04)], slt),
		BuildKitExtTex.ext_box_all(-hx, hx, 0.04, 0.14, 1.32, 1.48, irn),
		# Dormer surround
		BuildKitExtTex.ext_box_all(-0.56, 0.56, -0.34, 0.06, 0.16, 1.08, stn),
		BuildKitExtTex.ext_box_all(-0.40, 0.40, -0.36, -0.32, 0.28, 0.94, gls),
		BuildKitExtTex.ext_box_all(-0.62, 0.62, -0.40, 0.06, 1.06, 1.22, stn),
	]
	return RoomCreator.merge_meshes(parts)


static func _beaux_window(H: float) -> Dictionary:
	var stn := BuildKitExtTex.detail_region("trm_stn")
	var gls := BuildKitExtTex.detail_region("glass")
	var z0 := 0.72
	var z1 := minf(2.42, H - 0.25)
	return RoomCreator.merge_meshes([
		BuildKitExtTex.ext_box_all(-0.68, 0.68, -0.22, -0.06, z0 - 0.36, z0, stn),
		BuildKitExtTex.ext_box_all(-0.66, -0.48, -0.22, -0.06, z0, z1, stn),
		BuildKitExtTex.ext_box_all(0.48, 0.66, -0.22, -0.06, z0, z1, stn),
		BuildKitExtTex.ext_box_all(-0.72, 0.72, -0.26, -0.06, z1, z1 + 0.16, stn),
		BuildKitExtTex.ext_box_all(-0.12, 0.12, -0.30, -0.06, z1 - 0.04, z1 + 0.24, stn),
		BuildKitExtTex.ext_box_all(-0.48, 0.48, -0.175, -0.145, z0, z1, gls),
	])


# ------------------------------------------------------------------ 9. Modern Tropical
static func _trop_louvers(L: float, H: float) -> Dictionary:
	var hx := L * 0.5 - 0.08
	var wod := BuildKitExtTex.detail_region("dec_wod")
	var irn := BuildKitExtTex.detail_region("mtl_irn")
	var gls := BuildKitExtTex.detail_region("glass")
	var parts: Array = [
		BuildKitExtTex.ext_box_all(-hx, hx, -0.175, -0.145, 0.45, H - 0.18, gls),
		BuildKitExtTex.ext_box_all(-hx, -hx + 0.05, -0.28, -0.12, 0.45, H - 0.18, irn),
		BuildKitExtTex.ext_box_all(hx - 0.05, hx, -0.28, -0.12, 0.45, H - 0.18, irn),
	]
	var z := 0.56
	while z < H - 0.24:
		parts.append(BuildKitExtTex.ext_box_all(-hx + 0.05, hx - 0.05, -0.27, -0.14, z, z + 0.055, wod))
		z += 0.18
	return RoomCreator.merge_meshes(parts)


static func _trop_planter(L: float) -> Dictionary:
	var hx := L * 0.5 - 0.06
	var wht := BuildKitExtTex.detail_region("trm_wht")
	var fol := BuildKitExtTex.detail_region("plt_fol")
	var parts: Array = [
		BuildKitExtTex.ext_box_all(-hx, hx, -0.68, -0.08, -0.18, 0.22, wht),
	]
	var x := -hx + 0.28
	while x < hx - 0.15:
		parts.append(BuildKitExtTex.ext_box_all(x - 0.22, x + 0.22, -0.60, -0.14, 0.22, 0.64, fol))
		parts.append(BuildKitExtTex.ext_box_all(x - 0.14, x + 0.14, -0.52, -0.20, 0.60, 0.86, fol))
		x += 0.55
	return RoomCreator.merge_meshes(parts)


# ------------------------------------------------------------------ 10. Rooftop Crown
static func _crown_pergola() -> Dictionary:
	var wod := BuildKitExtTex.detail_region("dec_wod")
	var irn := BuildKitExtTex.detail_region("mtl_irn")
	var parts: Array = []
	for cx in [-1.85, 1.85]:
		for cy in [-1.85, 1.85]:
			parts.append(BuildKitExtTex.ext_box_all(cx - 0.08, cx + 0.08, cy - 0.08, cy + 0.08, 0.0, 2.55, irn))
	parts.append(BuildKitExtTex.ext_box_all(-1.95, 1.95, -1.93, -1.77, 2.55, 2.75, wod))
	parts.append(BuildKitExtTex.ext_box_all(-1.95, 1.95, 1.77, 1.93, 2.55, 2.75, wod))
	for i in 7:
		var rx := lerpf(-1.80, 1.80, float(i) / 6.0)
		parts.append(BuildKitExtTex.ext_box_all(rx - 0.04, rx + 0.04, -2.05, 2.05, 2.75, 2.92, wod))
	return RoomCreator.merge_meshes(parts)


static func _crown_billboard(nreg: Array) -> Dictionary:
	var blk := BuildKitExtTex.sign_region("bkb_blk")
	var wht := BuildKitExtTex.sign_region("bkb_wht")
	return RoomCreator.merge_meshes([
		BuildKitExtTex.ext_box_all(-1.80, -1.68, -0.06, 0.06, 0.0, 2.40, blk),
		BuildKitExtTex.ext_box_all(1.68, 1.80, -0.06, 0.06, 0.0, 2.40, blk),
		BuildKitExtTex.ext_box_all(-2.0, 2.0, -0.14, 0.04, 0.85, 2.65, blk),
		BuildKitExtTex.ext_box_all(-1.86, 1.86, -0.16, -0.12, 0.98, 2.52, wht),
		BuildKitExtTex.ext_box_all(-1.96, 1.96, -0.18, -0.12, 2.56, 2.64, nreg),
		BuildKitExtTex.ext_box_all(-1.96, 1.96, -0.18, -0.12, 0.88, 0.96, nreg),
	])


static func _crown_screen(L: float) -> Dictionary:
	var hx := L * 0.5
	var irn := BuildKitExtTex.detail_region("mtl_irn")
	var rib := BuildKitExtTex.detail_region("mtl_rib")
	return RoomCreator.merge_meshes([
		BuildKitExtTex.ext_box_all(-hx, hx, -0.08, 0.08, 0.0, 1.65, rib),
		BuildKitExtTex.ext_box_all(-hx, -hx + 0.07, -0.10, 0.10, 0.0, 1.70, irn),
		BuildKitExtTex.ext_box_all(hx - 0.07, hx, -0.10, 0.10, 0.0, 1.70, irn),
		BuildKitExtTex.ext_box_all(-hx, hx, -0.10, 0.10, 1.62, 1.70, irn),
	])


static func _crown_spire(nreg: Array) -> Dictionary:
	var wht := BuildKitExtTex.sign_region("bkb_wht")
	var blk := BuildKitExtTex.sign_region("bkb_blk")
	return RoomCreator.merge_meshes([
		BuildKitExtTex.ext_box_all(-0.80, 0.80, -0.80, 0.80, 0.0, 1.20, wht),
		BuildKitExtTex.ext_box_all(-0.55, 0.55, -0.55, 0.55, 1.20, 2.40, blk),
		BuildKitExtTex.ext_box_all(-0.30, 0.30, -0.30, 0.30, 2.40, 3.40, wht),
		BuildKitExtTex.ext_box_all(-0.08, 0.08, -0.08, 0.08, 3.40, 4.40, nreg),
		BuildKitExtTex.ext_box_all(-0.05, 0.05, -0.83, 0.83, 0.10, 2.35, nreg),
		BuildKitExtTex.ext_box_all(-0.83, 0.83, -0.05, 0.05, 0.10, 2.35, nreg),
	])
