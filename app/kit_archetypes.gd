## Building Archetype Kit (`ext_arch_t`): curtain wall, row house rustication/stoop,
## apartment AC sleeve & downpipe, warehouse clerestory/roll-door/dock, civic entablature/stairs.
class_name BuildKitArchetypes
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
			return {"ok": false, "models": written, "err": "Archetype kit name too long: %s" % name_s}
		var e := RoomCreator.write_glb(dir.path_join(name_s + ".glb"), spec[0], spec[1], name_s, float(spec[2]), alpha)
		if e != OK:
			return {"ok": false, "models": written, "err": "Could not write %s.glb (%s)" % [name_s, error_string(e)]}
		written.append(name_s)
	return {"ok": true, "models": written, "err": ""}


static func _mat_reg(mat: String) -> Array:
	match mat:
		"drk":
			return BuildKitExtTex.detail_region("trm_drk")
		"wht":
			return BuildKitExtTex.detail_region("trm_wht")
		"mtl":
			return BuildKitExtTex.detail_region("mtl_stl")
		_:
			return BuildKitExtTex.detail_region("trm_stn")


static func _pier_reg(style: String) -> Array:
	if style in ["drk", "stn", "wht"]:
		return BuildKitExtTex.detail_region("trm_" + style)
	if style == "mtl":
		return BuildKitExtTex.detail_region("mtl_stl")
	if BuildKitExtTex.is_wall_a(style):
		return BuildKitExtTex.wall_a_region(style)
	if BuildKitExtTex.is_wall_c(style):
		return BuildKitExtTex.wall_c_region(style)
	return BuildKitExtTex.wall_b_region(style)


static func _pier_png(style: String, atlases: Dictionary) -> PackedByteArray:
	if style in ["drk", "stn", "wht", "mtl"]:
		return atlases["detail"]
	if BuildKitExtTex.is_wall_a(style):
		return atlases["wall_a"]
	if BuildKitExtTex.is_wall_c(style):
		return atlases["wall_c"]
	return atlases["wall_b"]


static func catalog(atlases: Dictionary, with_mesh: bool) -> Dictionary:
	var out := {}
	var detail: PackedByteArray = atlases.get("detail", PackedByteArray()) if with_mesh else PackedByteArray()
	var wall_a: PackedByteArray = atlases.get("wall_a", PackedByteArray()) if with_mesh else PackedByteArray()
	var wall_b: PackedByteArray = atlases.get("wall_b", PackedByteArray()) if with_mesh else PackedByteArray()
	var wall_c: PackedByteArray = atlases.get("wall_c", PackedByteArray()) if with_mesh else PackedByteArray()

	# 1. Curtain wall: glass band, spandrel band, mullion grid, edge piers
	for lspec in [["4", 4.0], ["2", 2.0]]:
		var lk := str(lspec[0])
		var L := float(lspec[1])
		for hspec in [["3", 3.0], ["4", 4.0]]:
			var hk := str(hspec[0])
			var H := float(hspec[1])
			for gl in [["b", "cglb", wall_b], ["g", "cglg", wall_b], ["k", "cglk", wall_c]]:
				var gk := str(gl[0])
				var nm := "kit_bld_cw%s_%s_%s" % [lk, hk, gk]
				if with_mesh:
					var reg := BuildKitExtTex.wall_c_region(str(gl[1])) if str(gl[1]) == "cglk" else BuildKitExtTex.wall_b_region(str(gl[1]))
					out[nm] = [BuildKitExt._skin_panel(-L * 0.5, L * 0.5, -0.13, -0.05, 0.72, H - 0.18, reg, true), gl[2], 0.25, false]
				else:
					out[nm] = true
			for mat in ["drk", "stn", "wht", "mtl"]:
				var snm := "kit_bld_cs%s_%s_%s" % [lk, hk, mat]
				if with_mesh:
					out[snm] = [_cw_spandrel(L, H, _mat_reg(mat)), detail, 0.55, false]
				else:
					out[snm] = true
			for sp in ["w", "s", "d"]:
				for fc in ["w", "k"]:
					var mnm := "kit_bld_cm%s_%s_%s_%s" % [lk, hk, sp, fc]
					if with_mesh:
						var freg := BuildKitExtTex.detail_region("frm_wht" if fc == "w" else "frm_blk")
						out[mnm] = [_cw_mullions(L, H, sp, freg), detail, 0.45, false]
					else:
						out[mnm] = true

	for hspec in [["3", 3.0], ["4", 4.0]]:
		var hk := str(hspec[0])
		var H := float(hspec[1])
		for pmat in ["drk", "stn", "wht", "mtl", "conc", "brkr"]:
			var pnm := "kit_bld_cp_%s_%s" % [hk, pmat]
			if with_mesh:
				out[pnm] = [BuildKitExt._skin_panel(-0.09, 0.09, -0.22, -0.08, -RoomCreator.SLAB, H, _pier_reg(pmat), true), _pier_png(pmat, atlases), 0.75, false]
			else:
				out[pnm] = true

	# 2. Row house: rusticated base, entry stoop, classical door surround
	for mat in ["stn", "brkr", "drk"]:
		var reg := BuildKitExtTex.wall_a_region("brkr") if mat == "brkr" else _mat_reg(mat)
		var png := wall_a if mat == "brkr" else detail
		for lspec in [["4", 4.0], ["2", 2.0], ["1", 1.0], ["05", 0.5]]:
			var ls := str(lspec[0])
			var L := float(lspec[1])
			var rnm := "kit_bld_rb%s_%s" % [ls, mat]
			if with_mesh:
				out[rnm] = [_rusticated_base(-L * 0.5, L * 0.5, reg), png, 0.85, false]
			else:
				out[rnm] = true
		var rbd := "kit_bld_rbd_%s" % mat
		if with_mesh:
			var p1 := _rusticated_base(-2.0, -0.68, reg)
			var p2 := _rusticated_base(0.68, 2.0, reg)
			out[rbd] = [RoomCreator.merge_meshes([p1, p2]), png, 0.85, false]
		else:
			out[rbd] = true

	for mat in ["stn", "wht", "brkr"]:
		var stp := "kit_bld_stp_%s" % mat
		if with_mesh:
			var sreg := BuildKitExtTex.wall_a_region("brkr") if mat == "brkr" else _mat_reg(mat)
			out[stp] = [_entry_stoop(sreg), wall_a if mat == "brkr" else detail, 0.82, false]
		else:
			out[stp] = true

	for mat in ["stn", "wht"]:
		var esr := "kit_bld_esr_%s" % mat
		if with_mesh:
			out[esr] = [_door_surround(_mat_reg(mat)), detail, 0.82, false]
		else:
			out[esr] = true

	# 3. Apartment: window AC sleeve, corner rainwater downpipe
	if with_mesh:
		out["kit_bld_acw"] = [_ac_sleeve(), detail, 0.6, false]
	else:
		out["kit_bld_acw"] = true

	for hspec in [["3", 3.0], ["4", 4.0]]:
		var hk := str(hspec[0])
		var H := float(hspec[1])
		var dnm := "kit_bld_dp_%s" % hk
		if with_mesh:
			out[dnm] = [_downpipe(H), detail, 0.5, false]
		else:
			out[dnm] = true

	# 4. Warehouse: clerestory band, roll-up shutter, dock bumpers
	for lspec in [["4", 4.0], ["2", 2.0]]:
		var ls := str(lspec[0])
		var L := float(lspec[1])
		for hspec in [["3", 3.0], ["4", 4.0]]:
			var hk := str(hspec[0])
			var H := float(hspec[1])
			var cnm := "kit_bld_whc_%s_%s" % [ls, hk]
			if with_mesh:
				out[cnm] = [_clerestory(L, H), detail, 0.5, false]
			else:
				out[cnm] = true

	for hspec in [["3", 3.0], ["4", 4.0]]:
		var hk := str(hspec[0])
		for mode in ["c", "o"]:
			var rnm := "kit_bld_whr_%s_%s" % [hk, mode]
			if with_mesh:
				out[rnm] = [_warehouse_roll(mode == "c"), detail, 0.55, false]
			else:
				out[rnm] = true

	if with_mesh:
		out["kit_bld_whd"] = [_dock_bumpers(), detail, 0.7, false]
	else:
		out["kit_bld_whd"] = true

	# 5. Civic: colonnade entablature, monumental stair run
	for lspec in [["4", 4.0], ["2", 2.0]]:
		var ls := str(lspec[0])
		var L := float(lspec[1])
		for mat in ["stn", "wht"]:
			var enm := "kit_bld_ent_%s_%s" % [ls, mat]
			var cnm := "kit_bld_cst_%s_%s" % [ls, mat]
			if with_mesh:
				var reg := _mat_reg(mat)
				out[enm] = [_entablature(L, reg), detail, 0.84, false]
				out[cnm] = [_civic_steps(L, reg), detail, 0.84, false]
			else:
				out[enm] = true
				out[cnm] = true

	return out


static func _cw_spandrel(L: float, H: float, reg: Array) -> Dictionary:
	var hx := L * 0.5
	return RoomCreator.merge_meshes([
		BuildKitExtTex.ext_box_all(-hx, hx, -0.18, -0.06, -RoomCreator.SLAB, 0.72, reg),
		BuildKitExtTex.ext_box_all(-hx, hx, -0.20, -0.06, 0.68, 0.74, reg),
		BuildKitExtTex.ext_box_all(-hx, hx, -0.18, -0.06, H - 0.18, H, reg),
		BuildKitExtTex.ext_box_all(-hx, hx, -0.20, -0.06, H - 0.20, H - 0.15, reg),
	])


static func _cw_mullions(L: float, H: float, spacing: String, reg: Array) -> Dictionary:
	var hx := L * 0.5
	var z0 := 0.72
	var z1 := H - 0.18
	var step := 1.0 if spacing == "w" else (0.66 if spacing == "s" else 0.5)
	var parts: Array = [
		BuildKitExtTex.ext_box_all(-hx, hx, -0.17, -0.05, z0, z0 + 0.04, reg),
		BuildKitExtTex.ext_box_all(-hx, hx, -0.17, -0.05, z1 - 0.04, z1, reg),
		BuildKitExtTex.ext_box_all(-hx, hx, -0.16, -0.05, (z0 + z1) * 0.5 - 0.02, (z0 + z1) * 0.5 + 0.02, reg),
	]
	var x := -hx + step
	while x < hx - 0.15:
		parts.append(BuildKitExtTex.ext_box_all(x - 0.022, x + 0.022, -0.175, -0.05, z0, z1, reg))
		x += step
	parts.append(BuildKitExtTex.ext_box_all(-hx, -hx + 0.03, -0.175, -0.05, z0, z1, reg))
	parts.append(BuildKitExtTex.ext_box_all(hx - 0.03, hx, -0.175, -0.05, z0, z1, reg))
	return RoomCreator.merge_meshes(parts)


static func _rusticated_base(x0: float, x1: float, reg: Array) -> Dictionary:
	var parts: Array = [
		BuildKitExt._skin_panel(x0, x1, -0.14, -0.09, -RoomCreator.SLAB, 1.05, reg, true),
	]
	var z := -0.22
	while z < 0.96:
		var zt := minf(z + 0.24, 1.00)
		parts.append(BuildKitExt._skin_panel(x0, x1, -0.18, -0.13, z, zt - 0.025, reg, true))
		z = zt
	parts.append(BuildKitExtTex.ext_box_all(x0, x1, -0.20, -0.10, 0.99, 1.06, reg))
	return RoomCreator.merge_meshes(parts)


static func _entry_stoop(reg: Array) -> Dictionary:
	var irn := BuildKitExtTex.detail_region("mtl_irn")
	var parts: Array = [
		# Landing + 3 steps (z = 0..0.30, y = -1.25..-0.10)
		BuildKitExtTex.ext_box_all(-0.78, 0.78, -0.65, -0.10, 0.0, 0.30, reg),
		BuildKitExtTex.ext_box_all(-0.78, 0.78, -0.95, -0.65, 0.0, 0.20, reg),
		BuildKitExtTex.ext_box_all(-0.78, 0.78, -1.25, -0.95, 0.0, 0.10, reg),
		# Side cheek walls
		BuildKitExtTex.ext_box_all(-0.90, -0.78, -1.25, -0.10, 0.0, 0.44, reg),
		BuildKitExtTex.ext_box_all(0.78, 0.90, -1.25, -0.10, 0.0, 0.44, reg),
		# Handrails
		BuildKitExtTex.ext_box_all(-0.86, -0.82, -1.22, -1.18, 0.44, 0.96, irn),
		BuildKitExtTex.ext_box_all(-0.86, -0.82, -0.18, -0.14, 0.44, 1.08, irn),
		BuildKitExtTex.ext_box_all(-0.86, -0.82, -1.22, -0.14, 0.96, 1.08, irn),
		BuildKitExtTex.ext_box_all(0.82, 0.86, -1.22, -1.18, 0.44, 0.96, irn),
		BuildKitExtTex.ext_box_all(0.82, 0.86, -0.18, -0.14, 0.44, 1.08, irn),
		BuildKitExtTex.ext_box_all(0.82, 0.86, -1.22, -0.14, 0.96, 1.08, irn),
	]
	return RoomCreator.merge_meshes(parts)


static func _door_surround(reg: Array) -> Dictionary:
	var hw := RoomCreator.DOOR_W * 0.5
	var dh := RoomCreator.DOOR_H
	return RoomCreator.merge_meshes([
		BuildKitExtTex.ext_box_all(-hw - 0.16, -hw, -0.21, -0.10, 0.0, dh + 0.10, reg),
		BuildKitExtTex.ext_box_all(hw, hw + 0.16, -0.21, -0.10, 0.0, dh + 0.10, reg),
		BuildKitExtTex.ext_box_all(-hw - 0.22, hw + 0.22, -0.24, -0.10, dh + 0.06, dh + 0.22, reg),
		BuildKitExtTex.ext_box_all(-hw - 0.28, hw + 0.28, -0.29, -0.10, dh + 0.22, dh + 0.34, reg),
	])


static func _ac_sleeve() -> Dictionary:
	var wht := BuildKitExtTex.detail_region("trm_wht")
	var rib := BuildKitExtTex.detail_region("mtl_rib")
	var irn := BuildKitExtTex.detail_region("mtl_irn")
	return RoomCreator.merge_meshes([
		BuildKitExtTex.ext_box_all(-0.34, 0.34, -0.26, -0.06, 0.0, 0.36, wht),
		BuildKitExtTex.ext_box_all(-0.29, 0.29, -0.28, -0.255, 0.05, 0.31, rib),
		BuildKitExtTex.ext_box_all(-0.30, -0.25, -0.24, -0.04, -0.14, 0.0, irn),
		BuildKitExtTex.ext_box_all(0.25, 0.30, -0.24, -0.04, -0.14, 0.0, irn),
	])


static func _downpipe(H: float) -> Dictionary:
	var stl := BuildKitExtTex.detail_region("mtl_stl")
	var irn := BuildKitExtTex.detail_region("mtl_irn")
	var parts: Array = [
		BuildKitArch._cyl(0.0, -0.07, 0.14, H - 0.12, 0.042, 0.042, 10, stl),
		BuildKitExtTex.ext_box_all(-0.08, 0.08, -0.14, -0.01, H - 0.18, H, stl),
		BuildKitExtTex.ext_box_all(-0.045, 0.045, -0.14, -0.03, 0.02, 0.16, stl),
	]
	for z in [0.55, H * 0.5, H - 0.45]:
		parts.append(BuildKitExtTex.ext_box_all(-0.065, 0.065, -0.12, -0.01, z - 0.02, z + 0.02, irn))
	return RoomCreator.merge_meshes(parts)


static func _clerestory(L: float, H: float) -> Dictionary:
	var hx := L * 0.5
	var z0 := H - 0.85
	var z1 := H - 0.14
	var irn := BuildKitExtTex.detail_region("mtl_irn")
	var gls := BuildKitExtTex.detail_region("glass")
	var parts: Array = [
		BuildKitExtTex.ext_box_all(-hx, hx, -0.17, -0.09, z0, z0 + 0.05, irn),
		BuildKitExtTex.ext_box_all(-hx, hx, -0.17, -0.09, z1 - 0.05, z1, irn),
		BuildKitExtTex.ext_box_all(-hx, -hx + 0.05, -0.17, -0.09, z0, z1, irn),
		BuildKitExtTex.ext_box_all(hx - 0.05, hx, -0.17, -0.09, z0, z1, irn),
		BuildKitExtTex.ext_box_all(-hx + 0.05, hx - 0.05, -0.14, -0.11, z0 + 0.05, z1 - 0.05, gls),
	]
	var x := -hx + 0.66
	while x < hx - 0.15:
		parts.append(BuildKitExtTex.ext_box_all(x - 0.02, x + 0.02, -0.165, -0.095, z0 + 0.05, z1 - 0.05, irn))
		x += 0.66
	return RoomCreator.merge_meshes(parts)


static func _warehouse_roll(closed: bool) -> Dictionary:
	var hw := 1.50
	var z_top := 2.48
	var z_box := 2.24
	var z_bot := 0.04 if closed else 1.32
	var irn := BuildKitExtTex.detail_region("mtl_irn")
	var rib := BuildKitExtTex.detail_region("mtl_rib")
	var parts: Array = [
		BuildKitExtTex.ext_box_all(-hw, hw, -0.18, -0.02, z_box, z_top, irn),
		BuildKitExtTex.ext_box_all(-hw, -hw + 0.05, -0.12, -0.04, 0.0, z_box, irn),
		BuildKitExtTex.ext_box_all(hw - 0.05, hw, -0.12, -0.04, 0.0, z_box, irn),
	]
	var z := z_bot
	while z < z_box - 0.02:
		var zt := minf(z + 0.11, z_box)
		parts.append(BuildKitExtTex.ext_box_all(-hw + 0.05, hw - 0.05, -0.10, -0.06, z, zt - 0.008, rib))
		z = zt
	parts.append(BuildKitExtTex.ext_box_all(-hw + 0.04, hw - 0.04, -0.11, -0.05, z_bot - 0.04, z_bot, irn))
	return RoomCreator.merge_meshes(parts)


static func _dock_bumpers() -> Dictionary:
	var drk := BuildKitExtTex.detail_region("trm_drk")
	var ter := BuildKitExtTex.detail_region("trm_ter")
	return RoomCreator.merge_meshes([
		BuildKitExtTex.ext_box_all(-1.65, -1.42, -0.12, 0.02, 0.55, 1.02, drk),
		BuildKitExtTex.ext_box_all(1.42, 1.65, -0.12, 0.02, 0.55, 1.02, drk),
		BuildKitArch._cyl(-1.82, -1.16, 0.0, 0.95, 0.07, 0.07, 10, ter),
		BuildKitArch._cyl(1.82, -1.16, 0.0, 0.95, 0.07, 0.07, 10, ter),
	])


static func _entablature(L: float, reg: Array) -> Dictionary:
	var hx := L * 0.5
	return RoomCreator.merge_meshes([
		BuildKitExtTex.ext_box_all(-hx, hx, -1.72, -0.10, -0.52, -0.16, reg),
		BuildKitExtTex.ext_box_all(-hx, hx, -1.84, -0.10, -0.16, 0.0, reg),
	])


static func _civic_steps(L: float, reg: Array) -> Dictionary:
	var hx := L * 0.5
	return RoomCreator.merge_meshes([
		BuildKitExtTex.ext_box_all(-hx, hx, -1.95, -0.10, 0.0, 0.30, reg),
		BuildKitExtTex.ext_box_all(-hx, hx, -2.25, -1.95, 0.0, 0.20, reg),
		BuildKitExtTex.ext_box_all(-hx, hx, -2.55, -2.25, 0.0, 0.10, reg),
	])
