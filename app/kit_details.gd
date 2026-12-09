## Procedural Pipes, Wires, HVAC, Electrical, Plumbing & Urban/Interior Realism Kit ("ext_details")
## Pivot convention (game Z-up):
##   - Wall-mounted pieces: back sits flush at y = 0.0, projecting outward along -Y.
##   - Floor-standing pieces: bottom sits at z = 0.0, centered in X.
class_name BuildKitDetails
extends RefCounted


static func _reg(key: String) -> Array:
	return BuildKitExtTex.detail_region(key)


static func _box(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, reg: Array) -> Dictionary:
	return BuildKitExtTex.ext_box_all(x0, x1, y0, y1, z0, z1, reg)


static func _beam(p0: Vector3, p1: Vector3, hw: float, hh: float, reg: Array) -> Dictionary:
	return BuildKitExt._beam_between(p0, p1, hw, hh, reg)


static func _cyl(cx: float, cy: float, z0: float, z1: float, rb: float, rt: float, sides: int, reg: Array) -> Dictionary:
	return BuildKitExt._cyl_z(cx, cy, z0, z1, rb, rt, sides, reg)


# ---------------------------------------------------------------- 1. Pipes, Plumbing & Sprinklers (14)
static func _build_pipes(detail_png: PackedByteArray, out: Dictionary) -> void:
	var stl := _reg("mtl_stl")
	var irn := _reg("mtl_irn")
	var cop := _reg("trm_ter")
	var red := _reg("awn_red")

	for sz in [2, 4]:
		var hx: float = float(sz) * 0.5
		for spec in [["stl", stl], ["cop", cop]]:
			var mk := str(spec[0])
			var reg: Array = spec[1]
			var parts: Array = [
				_beam(Vector3(-hx, -0.09, 0.0), Vector3(hx, -0.09, 0.0), 0.045, 0.045, reg),
				_box(-hx, -hx + 0.04, -0.15, -0.03, -0.06, 0.06, irn),
				_box(hx - 0.04, hx, -0.15, -0.03, -0.06, 0.06, irn),
			]
			var n_br: int = sz + 1
			for i in n_br:
				var bx: float = lerpf(-hx + 0.25, hx - 0.25, float(i) / float(n_br - 1))
				parts.append(_box(bx - 0.03, bx + 0.03, -0.12, 0.0, -0.06, 0.06, irn))
			out["kit_x_pi_h%d_%s" % [sz, mk]] = [RoomCreator.merge_meshes(parts), detail_png, 0.5]

		# Twin parallel dark cast-iron pipes
		var twin: Array = [
			_beam(Vector3(-hx, -0.09, -0.08), Vector3(hx, -0.09, -0.08), 0.04, 0.04, irn),
			_beam(Vector3(-hx, -0.09, 0.08), Vector3(hx, -0.09, 0.08), 0.04, 0.04, irn),
		]
		var n_cl: int = sz + 1
		for i in n_cl:
			var bx: float = lerpf(-hx + 0.20, hx - 0.20, float(i) / float(n_cl - 1))
			twin.append(_box(bx - 0.03, bx + 0.03, -0.13, 0.0, -0.14, 0.14, stl))
		out["kit_x_pi_h%d_irn" % sz] = [RoomCreator.merge_meshes(twin), detail_png, 0.55]

	# 90-degree flanged pipe elbows
	for spec in [["stl", stl], ["irn", irn]]:
		var mk := str(spec[0])
		var reg: Array = spec[1]
		out["kit_x_pi_el_%s" % mk] = [RoomCreator.merge_meshes([
			_beam(Vector3(0.0, -0.09, 0.0), Vector3(0.24, -0.09, 0.0), 0.048, 0.048, reg),
			_beam(Vector3(0.0, -0.09, 0.0), Vector3(0.0, -0.09, -0.24), 0.048, 0.048, reg),
			_box(0.20, 0.25, -0.16, -0.02, -0.07, 0.07, irn),
			_box(-0.07, 0.07, -0.16, -0.02, -0.25, -0.20, irn),
		]), detail_png, 0.5]

	# Industrial pipe manifold with red shutoff handwheel
	out["kit_x_pi_vlv"] = [RoomCreator.merge_meshes([
		_beam(Vector3(-0.35, -0.10, 0.0), Vector3(0.35, -0.10, 0.0), 0.055, 0.055, stl),
		_box(-0.10, 0.10, -0.17, -0.03, -0.08, 0.08, irn),
		_box(-0.02, 0.02, -0.26, -0.10, -0.02, 0.02, stl),
		_box(-0.12, 0.12, -0.29, -0.25, -0.12, 0.12, red),
		_box(-0.36, -0.32, -0.14, 0.0, -0.07, 0.07, irn),
		_box(0.32, 0.36, -0.14, 0.0, -0.07, 0.07, irn),
	]), detail_png, 0.5]

	# Twin vertical pipe riser bundles (3m & 4m)
	for hspec in [[3, 3.0], [4, 4.0]]:
		var hk: int = int(hspec[0])
		var H: float = float(hspec[1])
		var dbl: Array = [
			_cyl(-0.08, -0.08, 0.0, H, 0.042, 0.042, 10, stl),
			_cyl(0.08, -0.08, 0.0, H, 0.038, 0.038, 10, irn),
		]
		for z in [0.4, H * 0.5, H - 0.4]:
			dbl.append(_box(-0.14, 0.14, -0.13, 0.0, z - 0.025, z + 0.025, irn))
		out["kit_x_pi_v%d_dbl" % hk] = [RoomCreator.merge_meshes(dbl), detail_png, 0.5]

		# Rainwater downspout with swan-neck & splash elbow
		var gsp: Array = [
			_box(-0.05, 0.05, -0.12, 0.0, 0.18, H - 0.25, stl),
			_beam(Vector3(0.0, -0.06, H - 0.25), Vector3(0.0, -0.22, H), 0.045, 0.045, stl),
			_beam(Vector3(0.0, -0.06, 0.20), Vector3(0.0, -0.28, 0.04), 0.045, 0.045, stl),
		]
		for z in [0.5, H * 0.5, H - 0.5]:
			gsp.append(_box(-0.08, 0.08, -0.14, 0.0, z - 0.02, z + 0.02, irn))
		out["kit_x_pi_gsp_%d" % hk] = [RoomCreator.merge_meshes(gsp), detail_png, 0.5]

	# Overhead interior fire-sprinkler pipe (4m)
	var sp: Array = [_beam(Vector3(-2.0, 0.0, -0.18), Vector3(2.0, 0.0, -0.18), 0.03, 0.03, red)]
	for sx in [-1.5, 0.0, 1.5]:
		sp.append(_box(sx - 0.015, sx + 0.015, -0.015, 0.015, -0.18, 0.0, irn))
		sp.append(_cyl(sx, 0.0, -0.28, -0.18, 0.02, 0.03, 8, stl))
	out["kit_x_pi_sp_4"] = [RoomCreator.merge_meshes(sp), detail_png, 0.5]


# ---------------------------------------------------------------- 2. Wires, Cables & Electrical (13)
static func _build_wires_and_elec(detail_png: PackedByteArray, out: Dictionary) -> void:
	var irn := _reg("mtl_irn")
	var stl := _reg("mtl_stl")
	var drk := _reg("trm_drk")
	var wht := _reg("trm_wht")
	var red := _reg("awn_red")
	var gls := _reg("glass")
	var cnc := _reg("dec_cnc")

	# Sagging catenary power/utility wire spans (2m, 4m, 6m)
	for sz in [2, 4, 6]:
		var hx: float = float(sz) * 0.5
		var sag_depth: float = 0.22 + float(sz) * 0.07
		var parts: Array = [
			_box(-hx - 0.04, -hx + 0.04, -0.16, 0.0, -0.14, 0.14, irn),
			_box(hx - 0.04, hx + 0.04, -0.16, 0.0, -0.14, 0.14, irn),
		]
		var segs: int = 8
		for strand_z in [-0.08, 0.0, 0.08]:
			for i in segs:
				var t0: float = float(i) / float(segs)
				var t1: float = float(i + 1) / float(segs)
				var x0: float = lerpf(-hx, hx, t0)
				var x1: float = lerpf(-hx, hx, t1)
				var z0: float = strand_z - sag_depth * 4.0 * t0 * (1.0 - t0)
				var z1: float = strand_z - sag_depth * 4.0 * t1 * (1.0 - t1)
				parts.append(_beam(Vector3(x0, -0.12, z0), Vector3(x1, -0.12, z1), 0.012, 0.012, drk))
		out["kit_x_wr_%d_sag" % sz] = [RoomCreator.merge_meshes(parts), detail_png, 0.5]

	# Horizontal triple cable bundles (2m & 4m)
	for sz in [2, 4]:
		var hx: float = float(sz) * 0.5
		var hb: Array = []
		for cz in [-0.05, 0.0, 0.05]:
			hb.append(_beam(Vector3(-hx, -0.05, cz), Vector3(hx, -0.05, cz), 0.014, 0.014, drk))
		var n_cl: int = sz * 2 + 1
		for i in n_cl:
			var cx: float = lerpf(-hx + 0.15, hx - 0.15, float(i) / float(n_cl - 1))
			hb.append(_box(cx - 0.02, cx + 0.02, -0.08, 0.0, -0.09, 0.09, stl))
		out["kit_x_wr_h%d" % sz] = [RoomCreator.merge_meshes(hb), detail_png, 0.55]

	# Vertical service mast / weatherhead conduit (3m & 4m)
	for hspec in [[3, 3.0], [4, 4.0]]:
		var hk: int = int(hspec[0])
		var H: float = float(hspec[1])
		var vm: Array = [
			_cyl(0.0, -0.06, 0.0, H, 0.032, 0.032, 10, stl),
			_box(-0.08, 0.08, -0.14, 0.0, H - 0.18, H - 0.12, irn),
			_cyl(-0.05, -0.10, H - 0.12, H - 0.04, 0.025, 0.025, 8, wht),
			_cyl(0.05, -0.10, H - 0.12, H - 0.04, 0.025, 0.025, 8, wht),
			_box(-0.06, 0.06, -0.12, -0.02, H - 0.04, H + 0.04, stl),
		]
		for z in [0.5, H * 0.5, H - 0.6]:
			vm.append(_box(-0.06, 0.06, -0.10, 0.0, z - 0.02, z + 0.02, irn))
		out["kit_x_wr_v%d" % hk] = [RoomCreator.merge_meshes(vm), detail_png, 0.5]

	# Overhead industrial steel ladder cable tray (4m)
	var tr: Array = [
		_box(-2.0, 2.0, -0.26, -0.22, -0.06, 0.04, stl),
		_box(-2.0, 2.0, 0.22, 0.26, -0.06, 0.04, stl),
	]
	for i in 9:
		var rx: float = lerpf(-1.85, 1.85, float(i) / 8.0)
		tr.append(_box(rx - 0.02, rx + 0.02, -0.22, 0.22, -0.06, -0.03, stl))
	for cy in [-0.14, 0.0, 0.14]:
		tr.append(_beam(Vector3(-2.0, cy, -0.01), Vector3(2.0, cy, -0.01), 0.022, 0.022, drk))
	out["kit_x_wr_tr_4"] = [RoomCreator.merge_meshes(tr), detail_png, 0.5]

	# Breaker / Junction boxes (small & large)
	out["kit_x_el_box_s"] = [RoomCreator.merge_meshes([
		_box(-0.18, 0.18, -0.14, 0.0, 0.0, 0.44, stl),
		_box(-0.14, 0.14, -0.16, -0.14, 0.04, 0.40, drk),
		_cyl(0.0, -0.07, 0.44, 0.72, 0.02, 0.02, 8, stl),
	]), detail_png, 0.55]
	out["kit_x_el_box_l"] = [RoomCreator.merge_meshes([
		_box(-0.34, 0.34, -0.22, 0.0, 0.0, 0.88, stl),
		_box(-0.29, 0.29, -0.24, -0.22, 0.05, 0.83, drk),
		_box(0.20, 0.24, -0.27, -0.24, 0.36, 0.52, red),
		_cyl(-0.16, -0.11, 0.88, 1.24, 0.025, 0.025, 8, stl),
		_cyl(0.16, -0.11, 0.88, 1.24, 0.025, 0.025, 8, stl),
	]), detail_png, 0.55]

	# Exterior electric meter bank
	out["kit_x_el_mtr"] = [RoomCreator.merge_meshes([
		_box(-0.36, 0.36, -0.18, 0.0, 0.0, 0.54, stl),
		_cyl(-0.16, -0.22, 0.28, 0.28, 0.09, 0.09, 10, gls),
		_box(-0.25, -0.07, -0.24, -0.18, 0.18, 0.38, gls),
		_box(0.07, 0.25, -0.24, -0.18, 0.18, 0.38, gls),
		_cyl(0.0, -0.09, 0.54, 1.15, 0.028, 0.028, 8, stl),
	]), detail_png, 0.5]

	# Utility transformer
	out["kit_x_el_xfm"] = [RoomCreator.merge_meshes([
		_box(-0.30, 0.30, -0.52, -0.08, 0.0, 0.78, stl),
		_box(-0.22, 0.22, -0.08, 0.0, 0.10, 0.68, irn),
		_cyl(-0.14, -0.30, 0.78, 0.98, 0.04, 0.03, 8, wht),
		_cyl(0.14, -0.30, 0.78, 0.98, 0.04, 0.03, 8, wht),
	]), detail_png, 0.6]

	# Backup generator enclosure (2m)
	out["kit_x_el_gen"] = [RoomCreator.merge_meshes([
		_box(-1.05, 1.05, -0.58, 0.58, 0.0, 0.12, cnc),
		_box(-0.98, 0.98, -0.52, 0.52, 0.12, 1.18, stl),
		_box(-0.85, 0.85, -0.55, -0.52, 0.28, 0.96, drk),
		_cyl(-0.72, 0.26, 1.18, 1.56, 0.05, 0.05, 8, irn),
	]), detail_png, 0.6]

	# Safety knife-switch box
	out["kit_x_el_sw"] = [RoomCreator.merge_meshes([
		_box(-0.16, 0.16, -0.14, 0.0, 0.0, 0.42, stl),
		_box(0.16, 0.21, -0.10, -0.04, 0.16, 0.36, red),
		_cyl(0.0, -0.07, -0.32, 0.0, 0.02, 0.02, 8, stl),
	]), detail_png, 0.55]


# ---------------------------------------------------------------- 3. HVAC Ductwork & Vents (10)
static func _build_hvac(detail_png: PackedByteArray, out: Dictionary) -> void:
	var stl := _reg("mtl_stl")
	var irn := _reg("mtl_irn")
	var drk := _reg("trm_drk")
	var wht := _reg("trm_wht")

	for sz in [2, 4]:
		var hx: float = float(sz) * 0.5
		# Rectangular galvanized HVAC duct
		var rect_d: Array = [_box(-hx, hx, -0.44, 0.0, 0.0, 0.38, stl)]
		var n_fl: int = sz + 1
		for i in n_fl:
			var fx: float = lerpf(-hx + 0.04, hx - 0.04, float(i) / float(n_fl - 1))
			rect_d.append(_box(fx - 0.025, fx + 0.025, -0.47, 0.0, -0.03, 0.41, irn))
		out["kit_x_hv_d%d" % sz] = [RoomCreator.merge_meshes(rect_d), detail_png, 0.5]

		# Round spiral galvanized HVAC duct
		var rnd_d: Array = [_beam(Vector3(-hx, -0.22, 0.0), Vector3(hx, -0.22, 0.0), 0.18, 0.18, stl)]
		for i in n_fl:
			var fx: float = lerpf(-hx + 0.15, hx - 0.15, float(i) / float(n_fl - 1))
			rnd_d.append(_box(fx - 0.02, fx + 0.02, -0.42, 0.0, -0.20, 0.20, irn))
		out["kit_x_hv_r%d" % sz] = [RoomCreator.merge_meshes(rnd_d), detail_png, 0.5]

	# 90-degree rectangular HVAC elbow
	out["kit_x_hv_el"] = [RoomCreator.merge_meshes([
		_box(0.0, 0.56, -0.44, 0.0, 0.0, 0.38, stl),
		_box(0.0, 0.38, -0.44, 0.0, -0.56, 0.0, stl),
	]), detail_png, 0.5]

	# Louvered intake/exhaust vents (small & large)
	for spec in [["s", 0.32, 0.44], ["l", 0.60, 0.64]]:
		var sz_k := str(spec[0])
		var hx: float = float(spec[1])
		var hz: float = float(spec[2])
		var vnt: Array = [
			_box(-hx, hx, -0.08, 0.0, 0.0, hz, stl),
			_box(-hx + 0.04, hx - 0.04, -0.10, -0.08, 0.04, hz - 0.04, drk),
		]
		for i in 4:
			var lz: float = lerpf(0.08, hz - 0.08, float(i) / 3.0)
			vnt.append(_box(-hx + 0.04, hx - 0.04, -0.12, -0.07, lz - 0.015, lz + 0.015, stl))
		out["kit_x_hv_vnt_%s" % sz_k] = [RoomCreator.merge_meshes(vnt), detail_png, 0.5]

	# Industrial wall exhaust fan box
	out["kit_x_hv_fan"] = [RoomCreator.merge_meshes([
		_box(-0.38, 0.38, -0.24, 0.0, 0.0, 0.76, stl),
		_box(-0.30, 0.30, -0.28, -0.24, 0.08, 0.68, drk),
		_box(-0.26, 0.26, -0.29, -0.25, 0.35, 0.41, stl),
		_box(-0.03, 0.03, -0.29, -0.25, 0.12, 0.64, stl),
	]), detail_png, 0.55]

	# Twin stacked commercial wall AC condensers
	out["kit_x_hv_ac_2"] = [RoomCreator.merge_meshes([
		_box(-0.44, 0.44, -0.48, -0.08, 0.0, 0.54, wht),
		_box(-0.44, 0.44, -0.48, -0.08, 0.68, 1.22, wht),
		_box(-0.36, 0.12, -0.51, -0.48, 0.08, 0.46, drk),
		_box(-0.36, 0.12, -0.51, -0.48, 0.76, 1.14, drk),
		_box(-0.40, -0.34, -0.46, 0.0, -0.14, 1.26, irn),
		_box(0.34, 0.40, -0.46, 0.0, -0.14, 1.26, irn),
	]), detail_png, 0.6]

	# 4m vertical restaurant/industrial grease exhaust stack
	out["kit_x_hv_ch"] = [RoomCreator.merge_meshes([
		_box(-0.34, 0.34, -0.42, 0.0, 0.0, 0.65, stl),
		_box(-0.22, 0.22, -0.32, 0.0, 0.65, 3.85, stl),
		_box(-0.30, 0.30, -0.40, 0.04, 3.85, 4.02, irn),
	]), detail_png, 0.5]


# ---------------------------------------------------------------- 4. Security, Comms, Alley & Interior Realism (16)
static func _build_urban_and_interior(detail_png: PackedByteArray, out: Dictionary) -> void:
	var irn := _reg("mtl_irn")
	var stl := _reg("mtl_stl")
	var drk := _reg("trm_drk")
	var wht := _reg("trm_wht")
	var red := _reg("awn_red")
	var grn := _reg("awn_grn")
	var blu := _reg("awn_blu")
	var cop := _reg("trm_ter")

	# CCTV security camera
	out["kit_x_ur_cam"] = [RoomCreator.merge_meshes([
		_box(-0.05, 0.05, -0.24, 0.0, -0.04, 0.04, irn),
		_box(-0.07, 0.07, -0.44, -0.18, 0.0, 0.14, wht),
		_box(-0.08, 0.08, -0.48, -0.42, 0.08, 0.15, drk),
	]), detail_png, 0.5]

	# Burglar alarm bell & red strobe
	out["kit_x_ur_alm"] = [RoomCreator.merge_meshes([
		_box(-0.16, 0.16, -0.10, 0.0, 0.0, 0.34, stl),
		_cyl(0.0, -0.12, 0.22, 0.32, 0.10, 0.10, 10, red),
		_box(-0.05, 0.05, -0.14, -0.10, 0.04, 0.12, red),
	]), detail_png, 0.5]

	# Entry intercom / keypad
	out["kit_x_ur_int"] = [RoomCreator.merge_meshes([
		_box(-0.10, 0.10, -0.05, 0.0, 0.0, 0.28, stl),
		_box(-0.06, 0.06, -0.06, -0.05, 0.06, 0.22, drk),
	]), detail_png, 0.5]

	# Wall fire extinguisher
	out["kit_x_ur_fex"] = [RoomCreator.merge_meshes([
		_box(-0.10, 0.10, -0.04, 0.0, 0.0, 0.58, irn),
		_cyl(0.0, -0.11, 0.04, 0.48, 0.075, 0.075, 10, red),
		_cyl(0.0, -0.11, 0.48, 0.56, 0.03, 0.02, 8, drk),
	]), detail_png, 0.45]

	# Street fire hydrant
	out["kit_x_ur_fhy"] = [RoomCreator.merge_meshes([
		_cyl(0.0, 0.0, 0.0, 0.14, 0.18, 0.16, 10, red),
		_cyl(0.0, 0.0, 0.14, 0.72, 0.13, 0.12, 10, red),
		_cyl(0.0, 0.0, 0.72, 0.86, 0.15, 0.04, 10, red),
		_box(-0.20, 0.20, -0.05, 0.05, 0.48, 0.58, stl),
	]), detail_png, 0.5]

	# Satellite dish
	out["kit_x_ur_sdh"] = [RoomCreator.merge_meshes([
		_box(-0.06, 0.06, -0.34, 0.0, 0.0, 0.06, irn),
		_cyl(0.0, -0.32, 0.06, 0.40, 0.035, 0.035, 8, irn),
		_box(-0.34, 0.34, -0.44, -0.32, 0.22, 0.78, wht),
		_beam(Vector3(0.0, -0.44, 0.30), Vector3(0.0, -0.76, 0.48), 0.02, 0.02, irn),
	]), detail_png, 0.55]

	# Rooftop/wall TV Yagi antenna
	out["kit_x_ur_ant"] = [RoomCreator.merge_meshes([
		_cyl(0.0, -0.12, 0.0, 1.85, 0.025, 0.025, 8, stl),
		_beam(Vector3(0.0, -0.65, 1.75), Vector3(0.0, 0.35, 1.75), 0.015, 0.015, stl),
		_box(-0.55, 0.55, -0.60, -0.58, 1.74, 1.76, stl),
		_box(-0.42, 0.42, -0.35, -0.33, 1.74, 1.76, stl),
		_box(-0.30, 0.30, -0.10, -0.08, 1.74, 1.76, stl),
	]), detail_png, 0.5]

	# Twin-head exterior security floodlight
	out["kit_x_ur_fl_w"] = [RoomCreator.merge_meshes([
		_box(-0.08, 0.08, -0.06, 0.0, 0.0, 0.16, drk),
		_box(-0.22, -0.06, -0.18, -0.04, 0.04, 0.14, wht),
		_box(0.06, 0.22, -0.18, -0.04, 0.04, 0.14, wht),
	]), detail_png, 0.4]

	# Glowing emergency exit sign
	out["kit_x_ur_em_l"] = [RoomCreator.merge_meshes([
		_box(-0.20, 0.20, -0.08, 0.0, 0.0, 0.24, drk),
		_box(-0.17, 0.17, -0.09, -0.08, 0.03, 0.21, red),
	]), detail_png, 0.35]

	# Alley steel dumpster (1.8m)
	out["kit_x_ur_dmp"] = [RoomCreator.merge_meshes([
		_box(-0.90, 0.90, -0.58, 0.58, 0.0, 1.05, grn),
		_box(-0.94, 0.94, -0.62, 0.62, 1.05, 1.14, drk),
		_box(-1.02, -0.90, -0.14, 0.14, 0.45, 0.62, irn),
		_box(0.90, 1.02, -0.14, 0.14, 0.45, 0.62, irn),
	]), detail_png, 0.7]

	# Exterior gas meter assembly
	out["kit_x_ur_gas"] = [RoomCreator.merge_meshes([
		_box(-0.22, 0.22, -0.26, -0.06, 0.35, 0.72, stl),
		_cyl(-0.14, -0.14, 0.0, 0.85, 0.025, 0.025, 8, irn),
		_cyl(0.14, -0.14, 0.0, 0.85, 0.025, 0.025, 8, irn),
	]), detail_png, 0.55]

	# Cast-iron interior steam radiators (1m & 2m)
	for sz in [1, 2]:
		var hx: float = float(sz) * 0.5
		var rad: Array = [
			_box(-hx, hx, -0.16, -0.04, 0.08, 0.14, irn),
			_box(-hx, hx, -0.16, -0.04, 0.62, 0.68, irn),
		]
		var n_fins: int = sz * 7
		for i in n_fins:
			var rx: float = lerpf(-hx + 0.06, hx - 0.06, float(i) / float(n_fins - 1))
			rad.append(_box(rx - 0.025, rx + 0.025, -0.18, -0.02, 0.0, 0.70, wht))
		rad.append(_box(hx, hx + 0.08, -0.12, -0.06, 0.08, 0.18, cop))
		out["kit_x_ur_rad_%d" % sz] = [RoomCreator.merge_meshes(rad), detail_png, 0.6]

	# Rolled-up storefront security shutter housings (2m & 4m)
	for sz in [2, 4]:
		var hx: float = float(sz) * 0.5
		out["kit_x_ur_sh_%d" % sz] = [RoomCreator.merge_meshes([
			_box(-hx, hx, -0.28, 0.0, 2.38, 2.74, stl),
			_box(-hx, -hx + 0.06, -0.08, 0.0, 0.0, 2.38, irn),
			_box(hx - 0.06, hx, -0.08, 0.0, 0.0, 2.38, irn),
		]), detail_png, 0.55]

	# Dense industrial boiler/pipe manifold wall panel (2m x 2m)
	var pb: Array = [_box(-0.96, 0.96, -0.06, 0.0, 0.0, 2.0, drk)]
	for px in [-0.72, -0.36, 0.0, 0.36, 0.72]:
		pb.append(_cyl(px, -0.12, 0.04, 1.96, 0.04, 0.04, 8, stl if px != 0.0 else cop))
	for pz in [0.45, 1.05, 1.60]:
		pb.append(_beam(Vector3(-0.92, -0.14, pz), Vector3(0.92, -0.14, pz), 0.035, 0.035, irn))
	pb.append(_box(-0.18, 0.18, -0.22, -0.14, 0.96, 1.16, red))
	pb.append(_box(-0.60, -0.30, -0.22, -0.14, 1.48, 1.72, blu))
	out["kit_x_ur_pip_b"] = [RoomCreator.merge_meshes(pb), detail_png, 0.55]


# ---------------------------------------------------------------- 5. Doors, Rooftop Tech, Streetscape & Interior Millwork (31)
static func _build_doors_and_life(detail_png: PackedByteArray, out: Dictionary) -> void:
	var irn := _reg("mtl_irn")
	var stl := _reg("mtl_stl")
	var drk := _reg("trm_drk")
	var wht := _reg("trm_wht")
	var stn := _reg("trm_stn")
	var wod := _reg("dec_wod")
	var cnc := _reg("dec_cnc")
	var gls := _reg("glass")
	var red := _reg("awn_red")
	var blu := _reg("awn_blu")

	# 1. Commercial & Industrial Doors (4)
	var roll: Array = [
		_box(-2.02, 2.02, -0.34, 0.0, 2.55, 2.95, stl),
		_box(-2.02, -1.92, -0.14, 0.0, 0.0, 2.55, irn),
		_box(1.92, 2.02, -0.14, 0.0, 0.0, 2.55, irn),
	]
	for i in 10:
		var rz: float = 0.06 + float(i) * 0.25
		roll.append(_box(-1.92, 1.92, -0.10, -0.04, rz, rz + 0.18, stl))
	out["kit_x_dr_roll_4"] = [RoomCreator.merge_meshes(roll), detail_png, 0.55]

	out["kit_x_dr_dbl_2"] = [RoomCreator.merge_meshes([
		_box(-1.02, -0.92, -0.14, 0.0, 0.0, 2.65, drk),
		_box(0.92, 1.02, -0.14, 0.0, 0.0, 2.65, drk),
		_box(-1.02, 1.02, -0.14, 0.0, 2.55, 2.65, drk),
		_box(-0.92, -0.02, -0.09, -0.03, 0.08, 2.52, gls),
		_box(0.02, 0.92, -0.09, -0.03, 0.08, 2.52, gls),
		_box(-0.02, 0.02, -0.11, -0.02, 0.0, 2.55, drk),
		_box(-0.35, -0.06, -0.15, -0.09, 1.02, 1.08, stl),
		_box(0.06, 0.35, -0.15, -0.09, 1.02, 1.08, stl),
	]), detail_png, 0.45]

	out["kit_x_dr_rev"] = [RoomCreator.merge_meshes([
		_cyl(0.0, 0.0, 0.0, 0.12, 1.12, 1.12, 14, drk),
		_cyl(0.0, 0.0, 0.12, 2.48, 1.05, 1.05, 14, gls),
		_cyl(0.0, 0.0, 2.48, 2.72, 1.14, 1.14, 14, drk),
		_box(-0.98, 0.98, -0.03, 0.03, 0.12, 2.48, stl),
		_box(-0.03, 0.03, -0.98, 0.98, 0.12, 2.48, stl),
	]), detail_png, 0.45]

	out["kit_x_dr_sec"] = [RoomCreator.merge_meshes([
		_box(-0.60, 0.60, -0.14, 0.0, 0.0, 2.30, irn),
		_box(-0.50, 0.50, -0.10, -0.02, 0.02, 2.20, stl),
		_box(-0.14, 0.14, -0.12, -0.09, 1.55, 1.72, gls),
		_box(0.32, 0.42, -0.15, -0.10, 0.98, 1.08, drk),
	]), detail_png, 0.55]

	# 2. Rooftop Solar, Telecom, Helipad & Greenhouse (5)
	for sz in [2, 4]:
		var hx: float = float(sz) * 0.5
		var sol: Array = [
			_box(-hx + 0.12, hx - 0.12, -0.58, -0.52, 0.0, 0.25, irn),
			_box(-hx + 0.12, hx - 0.12, 0.52, 0.58, 0.0, 0.78, irn),
			_beam(Vector3(-hx, -0.65, 0.22), Vector3(-hx, 0.65, 0.82), 0.03, 0.03, stl),
			_beam(Vector3(hx, -0.65, 0.22), Vector3(hx, 0.65, 0.82), 0.03, 0.03, stl),
			_beam(Vector3(0.0, -0.65, 0.24), Vector3(0.0, 0.65, 0.84), hx, 0.03, drk),
		]
		out["kit_x_rt_sol_%d" % sz] = [RoomCreator.merge_meshes(sol), detail_png, 0.35]

	var cell: Array = [_cyl(0.0, 0.0, 0.0, 3.2, 0.08, 0.06, 10, stl)]
	for a_i in 3:
		var a: float = TAU * float(a_i) / 3.0
		cell.append(_beam(Vector3(cos(a) * 0.65, sin(a) * 0.65, 0.0), Vector3(0.0, 0.0, 1.25), 0.03, 0.03, irn))
		cell.append(_box(cos(a) * 0.28 - 0.08, cos(a) * 0.28 + 0.08, sin(a) * 0.28 - 0.05, sin(a) * 0.28 + 0.05, 2.25, 3.15, wht))
	out["kit_x_rt_cell"] = [RoomCreator.merge_meshes(cell), detail_png, 0.55]

	out["kit_x_rt_hel_p"] = [RoomCreator.merge_meshes([
		_box(-2.0, 2.0, -2.0, 2.0, 0.0, 0.14, cnc),
		_box(-0.75, -0.55, -0.95, 0.95, 0.14, 0.17, wht),
		_box(0.55, 0.75, -0.95, 0.95, 0.14, 0.17, wht),
		_box(-0.55, 0.55, -0.10, 0.10, 0.14, 0.17, wht),
		_box(-2.0, 2.0, -2.04, -1.96, 0.14, 0.38, red),
		_box(-2.0, 2.0, 1.96, 2.04, 0.14, 0.38, red),
	]), detail_png, 0.75]

	var grn_h: Array = [
		_box(-2.0, 2.0, -1.20, 1.20, 0.0, 0.45, wht),
		_box(-1.95, 1.95, -1.16, 1.16, 0.45, 2.05, gls),
		_beam(Vector3(-2.0, -1.18, 2.05), Vector3(2.0, 0.0, 2.65), 0.03, 0.03, wht),
		_beam(Vector3(-2.0, 1.18, 2.05), Vector3(2.0, 0.0, 2.65), 0.03, 0.03, wht),
	]
	for px in [-1.96, -0.65, 0.65, 1.96]:
		for py in [-1.18, 1.18]:
			grn_h.append(_box(px - 0.04, px + 0.04, py - 0.04, py + 0.04, 0.45, 2.08, wht))
	out["kit_x_rt_grn_4"] = [RoomCreator.merge_meshes(grn_h), detail_png, 0.4]

	# 3. Streetscape & Courtyard Life (9)
	out["kit_x_st_atm"] = [RoomCreator.merge_meshes([
		_box(-0.42, 0.42, -0.26, 0.0, 0.0, 1.38, drk),
		_box(-0.34, 0.34, -0.34, -0.26, 1.28, 1.38, blu),
		_box(-0.24, 0.24, -0.29, -0.26, 0.76, 1.14, gls),
		_box(-0.20, 0.20, -0.34, -0.26, 0.56, 0.68, stl),
	]), detail_png, 0.5]

	out["kit_x_st_vnm"] = [RoomCreator.merge_meshes([
		_box(-0.56, 0.56, -0.36, 0.36, 0.0, 1.48, blu),
		_box(-0.46, 0.46, -0.39, -0.36, 0.75, 1.35, gls),
		_box(-0.46, 0.46, -0.39, -0.36, 0.18, 0.42, drk),
	]), detail_png, 0.55]

	out["kit_x_st_phn"] = [RoomCreator.merge_meshes([
		_box(-0.48, 0.48, -0.48, 0.48, 0.0, 0.08, drk),
		_box(-0.46, 0.46, -0.46, 0.46, 2.25, 2.42, red),
		_box(-0.42, 0.42, -0.42, 0.42, 0.08, 2.25, gls),
	]), detail_png, 0.45]

	var bus: Array = [
		_box(-2.0, 2.0, -0.75, 0.75, 2.45, 2.58, drk),
		_box(-1.95, 1.95, 0.68, 0.74, 0.10, 2.45, gls),
		_box(-1.60, 1.60, -0.10, 0.45, 0.45, 0.52, wod),
	]
	for px in [-1.94, 0.0, 1.94]:
		bus.append(_box(px - 0.05, px + 0.05, 0.65, 0.75, 0.0, 2.45, drk))
	out["kit_x_st_bus"] = [RoomCreator.merge_meshes(bus), detail_png, 0.5]

	out["kit_x_st_fnt"] = [RoomCreator.merge_meshes([
		_cyl(0.0, 0.0, 0.0, 0.42, 1.22, 1.25, 14, stn),
		_cyl(0.0, 0.0, 0.32, 0.38, 1.10, 1.10, 14, gls),
		_cyl(0.0, 0.0, 0.42, 1.18, 0.24, 0.18, 12, stn),
		_cyl(0.0, 0.0, 1.18, 1.42, 0.18, 0.55, 12, stn),
		_cyl(0.0, 0.0, 1.42, 1.75, 0.08, 0.04, 10, stn),
	]), detail_png, 0.82]

	for sz in [2, 4]:
		var hx: float = float(sz) * 0.5
		var brk: Array = [_box(-hx, hx, -0.18, 0.18, 0.0, 0.04, irn)]
		var n_loops: int = sz + 1
		for i in n_loops:
			var bx: float = lerpf(-hx + 0.24, hx - 0.24, float(i) / float(n_loops - 1))
			brk.append(_box(bx - 0.025, bx + 0.025, -0.32, -0.26, 0.04, 0.78, stl))
			brk.append(_box(bx - 0.025, bx + 0.025, 0.26, 0.32, 0.04, 0.78, stl))
			brk.append(_box(bx - 0.025, bx + 0.025, -0.32, 0.32, 0.74, 0.80, stl))
		out["kit_x_st_brk_%d" % sz] = [RoomCreator.merge_meshes(brk), detail_png, 0.55]

	out["kit_x_st_trsh"] = [RoomCreator.merge_meshes([
		_cyl(0.0, 0.0, 0.0, 0.86, 0.28, 0.30, 12, drk),
		_cyl(0.0, 0.0, 0.86, 1.04, 0.32, 0.22, 12, stl),
	]), detail_png, 0.55]

	out["kit_x_st_hyd_c"] = [RoomCreator.merge_meshes([
		_cyl(0.0, 0.0, 0.0, 2.45, 0.045, 0.045, 8, stl),
		_box(-0.34, 0.34, -0.08, 0.04, 2.20, 2.84, red),
		_box(-0.28, 0.28, -0.10, -0.07, 2.26, 2.78, gls),
	]), detail_png, 0.45]

	# 4. Interior Architectural Millwork, Partitions & Ceiling Lights (13)
	for sz in [2, 4]:
		var hx: float = float(sz) * 0.5
		out["kit_x_in_crn_%d" % sz] = [RoomCreator.merge_meshes([
			_box(-hx, hx, -0.14, 0.0, -0.16, 0.0, wht),
			_box(-hx, hx, -0.22, -0.14, -0.08, 0.0, wht),
		]), detail_png, 0.75]
		out["kit_x_in_bsb_%d" % sz] = [RoomCreator.merge_meshes([
			_box(-hx, hx, -0.04, 0.0, 0.0, 0.18, wod),
			_box(-hx, hx, -0.05, 0.0, 0.16, 0.20, wht),
		]), detail_png, 0.75]
		out["kit_x_in_bar_%d" % sz] = [RoomCreator.merge_meshes([
			_box(-hx, hx, -0.34, 0.34, 0.0, 0.98, wod),
			_box(-hx - 0.04, hx + 0.04, -0.44, 0.38, 0.98, 1.06, stn),
			_box(-hx, hx, -0.42, -0.38, 0.14, 0.18, stl),
		]), detail_png, 0.7]
		var shl: Array = [
			_box(-hx, hx, -0.36, 0.0, 0.0, 2.40, wod),
			_box(-hx, -hx + 0.06, -0.40, 0.0, 0.0, 2.40, wod),
			_box(hx - 0.06, hx, -0.40, 0.0, 0.0, 2.40, wod),
		]
		for z in [0.06, 0.65, 1.25, 1.85, 2.34]:
			shl.append(_box(-hx + 0.05, hx - 0.05, -0.38, -0.02, z, z + 0.05, wod))
		out["kit_x_in_shl_%d" % sz] = [RoomCreator.merge_meshes(shl), detail_png, 0.75]
		var igls: Array = [
			_box(-hx, hx, -0.06, 0.06, 0.0, 0.12, drk),
			_box(-hx, hx, -0.06, 0.06, 2.90, 3.00, drk),
			_box(-hx + 0.04, hx - 0.04, -0.02, 0.02, 0.12, 2.90, gls),
		]
		var n_mul: int = sz + 1
		for i in n_mul:
			var mx: float = lerpf(-hx + 0.04, hx - 0.04, float(i) / float(n_mul - 1))
			igls.append(_box(mx - 0.03, mx + 0.03, -0.05, 0.05, 0.12, 2.90, drk))
		out["kit_x_in_gls_%d" % sz] = [RoomCreator.merge_meshes(igls), detail_png, 0.4]

	out["kit_x_in_chnd"] = [RoomCreator.merge_meshes([
		_cyl(0.0, 0.0, -0.65, 0.0, 0.04, 0.04, 8, irn),
		_cyl(0.0, 0.0, -0.75, -0.65, 0.55, 0.55, 14, irn),
		_cyl(0.0, 0.0, -0.95, -0.75, 0.35, 0.35, 12, wht),
	]), detail_png, 0.35]

	var trkl: Array = [_box(-2.0, 2.0, -0.04, 0.04, -0.06, 0.0, drk)]
	for sx in [-1.5, -0.5, 0.5, 1.5]:
		trkl.append(_cyl(sx, 0.0, -0.22, -0.06, 0.05, 0.05, 8, drk))
		trkl.append(_cyl(sx, 0.0, -0.24, -0.22, 0.04, 0.04, 8, wht))
	out["kit_x_in_trkl_4"] = [RoomCreator.merge_meshes(trkl), detail_png, 0.4]

	out["kit_x_in_neon_4"] = [RoomCreator.merge_meshes([
		_box(-2.0, 2.0, -0.06, 0.06, -0.24, -0.16, wht),
		_box(-1.52, -1.48, -0.02, 0.02, -0.16, 0.0, stl),
		_box(1.48, 1.52, -0.02, 0.02, -0.16, 0.0, stl),
	]), detail_png, 0.3]


static func build_all(detail_png: PackedByteArray) -> Dictionary:
	var out := {}
	_build_pipes(detail_png, out)
	_build_wires_and_elec(detail_png, out)
	_build_hvac(detail_png, out)
	_build_urban_and_interior(detail_png, out)
	_build_doors_and_life(detail_png, out)
	return out


static func all_models() -> PackedStringArray:
	return PackedStringArray([
		"kit_x_pi_h2_stl", "kit_x_pi_h4_stl",
		"kit_x_pi_h2_cop", "kit_x_pi_h4_cop",
		"kit_x_pi_h2_irn", "kit_x_pi_h4_irn",
		"kit_x_pi_el_stl", "kit_x_pi_el_irn",
		"kit_x_pi_vlv",
		"kit_x_pi_v3_dbl", "kit_x_pi_v4_dbl",
		"kit_x_pi_gsp_3", "kit_x_pi_gsp_4",
		"kit_x_pi_sp_4",
		"kit_x_wr_2_sag", "kit_x_wr_4_sag", "kit_x_wr_6_sag",
		"kit_x_wr_h2", "kit_x_wr_h4",
		"kit_x_wr_v3", "kit_x_wr_v4",
		"kit_x_wr_tr_4",
		"kit_x_el_box_s", "kit_x_el_box_l",
		"kit_x_el_mtr", "kit_x_el_xfm", "kit_x_el_gen", "kit_x_el_sw",
		"kit_x_hv_d2", "kit_x_hv_d4",
		"kit_x_hv_r2", "kit_x_hv_r4",
		"kit_x_hv_el",
		"kit_x_hv_vnt_s", "kit_x_hv_vnt_l",
		"kit_x_hv_fan", "kit_x_hv_ac_2", "kit_x_hv_ch",
		"kit_x_ur_cam", "kit_x_ur_alm", "kit_x_ur_int",
		"kit_x_ur_fex", "kit_x_ur_fhy",
		"kit_x_ur_sdh", "kit_x_ur_ant",
		"kit_x_ur_fl_w", "kit_x_ur_em_l",
		"kit_x_ur_dmp", "kit_x_ur_gas",
		"kit_x_ur_rad_1", "kit_x_ur_rad_2",
		"kit_x_ur_sh_2", "kit_x_ur_sh_4",
		"kit_x_ur_pip_b",
		"kit_x_dr_roll_4", "kit_x_dr_dbl_2", "kit_x_dr_rev", "kit_x_dr_sec",
		"kit_x_rt_sol_2", "kit_x_rt_sol_4", "kit_x_rt_cell", "kit_x_rt_hel_p", "kit_x_rt_grn_4",
		"kit_x_st_atm", "kit_x_st_vnm", "kit_x_st_phn", "kit_x_st_bus", "kit_x_st_fnt",
		"kit_x_st_brk_2", "kit_x_st_brk_4", "kit_x_st_trsh", "kit_x_st_hyd_c",
		"kit_x_in_crn_2", "kit_x_in_crn_4", "kit_x_in_bsb_2", "kit_x_in_bsb_4",
		"kit_x_in_bar_2", "kit_x_in_bar_4", "kit_x_in_shl_2", "kit_x_in_shl_4",
		"kit_x_in_gls_2", "kit_x_in_gls_4",
		"kit_x_in_chnd", "kit_x_in_trkl_4", "kit_x_in_neon_4",
	])


static func generate_family(dir: String, atlases: Dictionary) -> Dictionary:
	var meshes := build_all(atlases["detail"])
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
