## Wave 2 Procedural 3D Architectural Kit ("ext_arch" expansion) for TURF.
## Adds rooftop structures, dormers, pediments, louvers, skybridges, loading docks,
## verandas, ramps, mezzanines, spiral stairs, coffered ceilings, fireplaces, niches,
## gazebos, fencing, bollards, vine trellises, scaffolding, benches, and streetlamps.
class_name BuildKitArchMore
extends RefCounted

const BuildKitArch := preload("res://app/kit_arch.gd")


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


# ---------------------------------------------------------------- 1. Rooftop Life & Skyline
static func _build_rooftop(detail_png: PackedByteArray, wall_a_png: PackedByteArray, out: Dictionary) -> void:
	var stn := _reg("trm_stn")
	var wht := _reg("trm_wht")
	var drk := _reg("trm_drk")
	var irn := _reg("mtl_irn")
	var stl := _reg("mtl_stl")
	var cnc := _reg("dec_cnc")
	var ter := _reg("rof_ter")
	var shg := _reg("rof_shg")
	var gls := _reg("glass")
	var brk := BuildKitExtTex.wall_a_region("brkr")

	# Chimneys (brick & stone)
	for spec in [["brk", brk, wall_a_png], ["stn", stn, detail_png]]:
		var mk := str(spec[0])
		var reg: Array = spec[1]
		var png: PackedByteArray = spec[2]
		var chm: Array = [
			_box(-0.50, 0.50, -0.50, 0.50, 0.0, 0.35, reg),
			_box(-0.42, 0.42, -0.42, 0.42, 0.35, 2.05, reg),
			_box(-0.52, 0.52, -0.52, 0.52, 2.05, 2.25, reg),
		]
		out["kit_x_rt_chm_%s" % mk] = [RoomCreator.merge_meshes(chm), png, 0.85]

	# Rooftop stairwell penthouse / bulkhead
	for spec in [["cnc", cnc, detail_png], ["brk", brk, wall_a_png]]:
		var mk := str(spec[0])
		var reg: Array = spec[1]
		var png: PackedByteArray = spec[2]
		var pgh: Array = [
			_box(-1.20, 1.20, -1.60, 1.60, 0.0, 2.45, reg),
			_box(-1.28, 1.28, -1.68, 1.68, 2.45, 2.65, reg),
		]
		out["kit_x_rt_pgh_%s" % mk] = [RoomCreator.merge_meshes(pgh), png, 0.85]

	# Commercial rooftop HVAC chiller
	out["kit_x_rt_hvac"] = [RoomCreator.merge_meshes([
		_box(-1.10, 1.10, -0.70, 0.70, 0.0, 0.14, irn),
		_box(-1.05, 1.05, -0.65, 0.65, 0.14, 1.15, stl),
		_box(-0.98, 0.98, -0.68, -0.64, 0.25, 1.00, drk),
		_cyl(-0.52, 0.0, 1.15, 1.32, 0.36, 0.38, 12, drk),
		_cyl(0.52, 0.0, 1.15, 1.32, 0.36, 0.38, 12, drk),
	]), detail_png, 0.6]

	# Raised pitched glass skylights (2m & 4m)
	for sz in [2, 4]:
		var hx: float = float(sz) * 0.5
		var sky: Array = [
			_box(-hx, hx, -0.75, 0.75, 0.0, 0.22, drk),
			_ext_yz(-hx + 0.04, hx - 0.04, [
				Vector2(-0.70, 0.22), Vector2(0.0, 0.72), Vector2(0.70, 0.22),
			], gls),
			_beam(Vector3(-hx, 0.0, 0.72), Vector3(hx, 0.0, 0.72), 0.04, 0.04, drk),
		]
		var n_mull: int = sz + 1
		for i in n_mull:
			var mx: float = lerpf(-hx + 0.04, hx - 0.04, float(i) / float(n_mull - 1))
			sky.append(_beam(Vector3(mx, -0.72, 0.22), Vector3(mx, 0.0, 0.73), 0.025, 0.03, drk))
			sky.append(_beam(Vector3(mx, 0.72, 0.22), Vector3(mx, 0.0, 0.73), 0.025, 0.03, drk))
		out["kit_x_rt_sky_%d" % sz] = [RoomCreator.merge_meshes(sky), detail_png, 0.4]

	# Rooftop cupola / lantern tower
	for spec in [["wht", wht, shg], ["ter", wht, ter]]:
		var mk := str(spec[0])
		var breg: Array = spec[1]
		var rreg: Array = spec[2]
		var cup: Array = [
			_box(-0.90, 0.90, -0.90, 0.90, 0.0, 0.70, breg),
			_box(-0.96, 0.96, -0.96, 0.96, 0.65, 0.76, breg),
			_box(-0.74, 0.74, -0.74, 0.74, 0.76, 1.80, gls),
			_box(-0.92, 0.92, -0.92, 0.92, 1.76, 1.92, breg),
			_cyl(0.0, 0.0, 1.92, 2.55, 1.15, 0.04, 4, rreg),
			_cyl(0.0, 0.0, 2.55, 2.95, 0.03, 0.01, 8, irn),
		]
		for cx in [-0.78, 0.78]:
			for cy in [-0.78, 0.78]:
				cup.append(_box(cx - 0.08, cx + 0.08, cy - 0.08, cy + 0.08, 0.76, 1.78, breg))
		out["kit_x_rt_cup_%s" % mk] = [RoomCreator.merge_meshes(cup), detail_png, 0.75]

	# Rooftop billboard truss frame (4m)
	var bill: Array = [
		_box(-2.05, 2.05, -0.08, 0.04, 0.95, 2.95, wht),
		_box(-2.10, 2.10, -0.10, 0.06, 0.90, 0.98, drk),
		_box(-2.10, 2.10, -0.10, 0.06, 2.92, 3.00, drk),
		_box(-2.00, 2.00, -0.70, -0.10, 0.80, 0.88, stl),
	]
	for px in [-1.65, 0.0, 1.65]:
		bill.append(_box(px - 0.05, px + 0.05, -0.05, 0.05, 0.0, 2.95, irn))
		bill.append(_box(px - 0.05, px + 0.05, 0.85, 0.95, 0.0, 0.12, irn))
		bill.append(_beam(Vector3(px, 0.0, 2.75), Vector3(px, 0.90, 0.05), 0.035, 0.035, irn))
		bill.append(_beam(Vector3(px, 0.0, 0.84), Vector3(px, -0.68, 0.84), 0.03, 0.03, irn))
	out["kit_x_rt_bill_4"] = [RoomCreator.merge_meshes(bill), detail_png, 0.55]

	# Industrial rooftop exhaust stacks
	out["kit_x_rt_hel"] = [RoomCreator.merge_meshes([
		_box(-0.80, 0.80, -0.45, 0.45, 0.0, 0.25, cnc),
		_cyl(-0.40, 0.0, 0.25, 1.95, 0.18, 0.18, 12, stl),
		_cyl(0.40, 0.0, 0.25, 2.35, 0.16, 0.16, 12, stl),
		_cyl(-0.40, 0.0, 2.02, 2.22, 0.28, 0.02, 12, irn),
		_cyl(0.40, 0.0, 2.42, 2.62, 0.26, 0.02, 12, irn),
	]), detail_png, 0.55]


# ---------------------------------------------------------------- 2. Dormers, Pediments, Louvers, Screens & Fins
static func _build_facade_extras(detail_png: PackedByteArray, out: Dictionary) -> void:
	var stn := _reg("trm_stn")
	var wht := _reg("trm_wht")
	var drk := _reg("trm_drk")
	var wod := _reg("dec_wod")
	var irn := _reg("mtl_irn")
	var shg := _reg("rof_shg")
	var gls := _reg("glass")

	# Gabled roof dormers (1.8m wide, y in [-1.4, 0])
	for spec in [["wht", wht], ["wod", wod]]:
		var mk := str(spec[0])
		var reg: Array = spec[1]
		var dm: Array = [
			_box(-0.90, -0.78, -1.35, 0.0, 0.0, 1.45, reg),
			_box(0.78, 0.90, -1.35, 0.0, 0.0, 1.45, reg),
			_box(-0.90, 0.90, -1.35, -1.25, 0.0, 0.35, reg),
			_box(-0.78, 0.78, -1.30, -1.22, 0.35, 1.40, gls),
			_box(-0.04, 0.04, -1.36, -1.22, 0.35, 1.40, reg),
			_ext_yz(-1.02, 0.0, [Vector2(-1.45, 1.40), Vector2(0.0, 2.15), Vector2(0.0, 2.02), Vector2(-1.45, 1.28)], shg),
			_ext_yz(0.0, 1.02, [Vector2(-1.45, 1.40), Vector2(0.0, 2.15), Vector2(0.0, 2.02), Vector2(-1.45, 1.28)], shg),
			_ext_xz(-1.42, -1.25, [Vector2(-0.94, 1.42), Vector2(0.94, 1.42), Vector2(0.0, 2.08)], reg),
		]
		out["kit_x_dm_%s" % mk] = [RoomCreator.merge_meshes(dm), detail_png, 0.78]

	# Classical triangular pediments (2m & 4m)
	for spec in [[2, "stn", stn], [4, "stn", stn], [2, "wht", wht]]:
		var sz: int = int(spec[0])
		var mk := str(spec[1])
		var reg: Array = spec[2]
		var hx: float = float(sz) * 0.5
		var peak: float = 0.55 if sz == 2 else 0.95
		var pd: Array = [
			_box(-hx - 0.08, hx + 0.08, -0.34, 0.0, 0.0, 0.14, reg),
			_ext_xz(-0.24, 0.0, [Vector2(-hx, 0.14), Vector2(hx, 0.14), Vector2(0.0, 0.14 + peak)], reg),
			_beam(Vector3(-hx - 0.10, -0.18, 0.12), Vector3(0.0, -0.18, 0.16 + peak), 0.18, 0.06, reg),
			_beam(Vector3(hx + 0.10, -0.18, 0.12), Vector3(0.0, -0.18, 0.16 + peak), 0.18, 0.06, reg),
		]
		out["kit_x_pd_%d_%s" % [sz, mk]] = [RoomCreator.merge_meshes(pd), detail_png, 0.84]

	# Brise-soleil / sun-louver overhangs (2m & 4m)
	for spec in [[2, "drk", drk], [2, "wod", wod], [4, "drk", drk]]:
		var sz: int = int(spec[0])
		var mk := str(spec[1])
		var reg: Array = spec[2]
		var hx: float = float(sz) * 0.5
		var lv: Array = [
			_box(-hx, -hx + 0.06, -0.85, 0.0, -0.06, 0.06, irn),
			_box(hx - 0.06, hx, -0.85, 0.0, -0.06, 0.06, irn),
		]
		for i in 6:
			var ly: float = lerpf(-0.80, -0.12, float(i) / 5.0)
			lv.append(_box(-hx + 0.04, hx - 0.04, ly - 0.04, ly + 0.04, -0.03, 0.03, reg))
		out["kit_x_lv_%d_%s" % [sz, mk]] = [RoomCreator.merge_meshes(lv), detail_png, 0.65]

	# Slatted privacy / breeze screens (2m x 3m)
	for spec in [["drk", drk], ["wod", wod]]:
		var mk := str(spec[0])
		var reg: Array = spec[1]
		var sc: Array = [
			_box(-1.00, -0.92, -0.05, 0.05, 0.0, 3.0, reg),
			_box(0.92, 1.00, -0.05, 0.05, 0.0, 3.0, reg),
			_box(-1.00, 1.00, -0.05, 0.05, 0.0, 0.08, reg),
			_box(-1.00, 1.00, -0.05, 0.05, 2.92, 3.0, reg),
		]
		for i in 12:
			var sx: float = lerpf(-0.84, 0.84, float(i) / 11.0)
			sc.append(_box(sx - 0.025, sx + 0.025, -0.04, 0.04, 0.08, 2.92, reg))
		out["kit_x_sc_2_%s" % mk] = [RoomCreator.merge_meshes(sc), detail_png, 0.72]

	# Fluted facade fins (2m & 4m, 3m tall)
	for sz in [2, 4]:
		var hx: float = float(sz) * 0.5
		var fl: Array = []
		var n_fins: int = sz * 3
		for i in n_fins:
			var fx: float = lerpf(-hx + 0.16, hx - 0.16, float(i) / float(n_fins - 1))
			fl.append(_box(fx - 0.06, fx + 0.06, -0.28, 0.0, 0.0, 3.0, stn))
		out["kit_x_fl_%d_stn" % sz] = [RoomCreator.merge_meshes(fl), detail_png, 0.85]


# ---------------------------------------------------------------- 3. Skybridges, Loading Docks, Verandas & Ramps
static func _build_connectors(detail_png: PackedByteArray, out: Dictionary) -> void:
	var irn := _reg("mtl_irn")
	var stl := _reg("mtl_stl")
	var cnc := _reg("dec_cnc")
	var wod := _reg("dec_wod")
	var wht := _reg("trm_wht")
	var drk := _reg("trm_drk")
	var gls := _reg("glass")

	# Enclosed skybridges (4m x 2.2m x 2.8m)
	for mk in ["gls", "irn"]:
		var br: Array = [
			_box(-2.0, 2.0, -1.10, 1.10, -0.22, 0.0, cnc),
			_box(-2.0, 2.0, -1.10, 1.10, 2.68, 2.85, drk),
		]
		for px in [-1.92, -0.64, 0.64, 1.92]:
			for py in [-1.04, 1.04]:
				br.append(_box(px - 0.06, px + 0.06, py - 0.06, py + 0.06, 0.0, 2.68, irn))
		if mk == "gls":
			br.append(_box(-1.95, 1.95, -1.04, -1.00, 0.10, 2.65, gls))
			br.append(_box(-1.95, 1.95, 1.00, 1.04, 0.10, 2.65, gls))
		else:
			br.append(BuildKitArch._railing_x(-1.95, 1.95, -1.04, 0.0, "irn"))
			br.append(BuildKitArch._railing_x(-1.95, 1.95, 1.04, 0.0, "irn"))
			for i in 3:
				var x0: float = -1.92 + float(i) * 1.28
				br.append(_beam(Vector3(x0, -1.04, 0.10), Vector3(x0 + 1.28, -1.04, 2.65), 0.03, 0.03, irn))
				br.append(_beam(Vector3(x0, 1.04, 0.10), Vector3(x0 + 1.28, 1.04, 2.65), 0.03, 0.03, irn))
		out["kit_x_br_4_%s" % mk] = [RoomCreator.merge_meshes(br), detail_png, 0.55]

	# Industrial loading dock platform (4m x 2.2m x 1.0m)
	var ld: Array = [
		_box(-2.0, 2.0, -1.10, 1.10, 0.0, 1.00, cnc),
		_box(-1.70, -1.50, -1.22, -1.10, 0.55, 0.98, drk),
		_box(1.50, 1.70, -1.22, -1.10, 0.55, 0.98, drk),
		BuildKitArch._railing_x(-2.0, 2.0, 1.05, 1.0, "irn"),
	]
	for i in 4:
		var sx: float = 2.0 + float(i) * 0.35
		ld.append(_box(sx, sx + 0.35, -0.50, 0.50, 0.0, 0.80 - float(i) * 0.20, cnc))
	out["kit_x_ld_4_cnc"] = [RoomCreator.merge_meshes(ld), detail_png, 0.82]

	# Covered veranda / porch bay modules (4m x 2.2m x 3.0m)
	for spec in [["wod", wod], ["wht", wht]]:
		var mk := str(spec[0])
		var reg: Array = spec[1]
		var vr: Array = [
			_box(-2.0, 2.0, -1.10, 1.10, 0.0, 0.22, wod),
			BuildKitArch._railing_x(-1.90, -0.60, -1.04, 0.22, "wod"),
			BuildKitArch._railing_x(0.60, 1.90, -1.04, 0.22, "wod"),
			_ext_yz(-2.08, 2.08, [Vector2(1.10, 3.05), Vector2(1.10, 3.18), Vector2(-1.25, 2.75), Vector2(-1.25, 2.64)], reg),
		]
		for px in [-1.90, -0.60, 0.60, 1.90]:
			vr.append(_box(px - 0.08, px + 0.08, -1.08, -0.92, 0.22, 2.72, reg))
		out["kit_x_vr_4_%s" % mk] = [RoomCreator.merge_meshes(vr), detail_png, 0.78]

	# Sloped access ramps (4m long, 0.8m rise, 1.4m wide)
	for spec in [["cnc", cnc], ["irn", stl]]:
		var mk := str(spec[0])
		var reg: Array = spec[1]
		var rm: Array = [
			_ext_xz(-0.70, 0.70, [Vector2(-2.0, 0.0), Vector2(2.0, 0.0), Vector2(2.0, 0.80), Vector2(-2.0, 0.08)], reg),
		]
		for sy in [-0.66, 0.66]:
			rm.append(_beam(Vector3(-2.0, sy, 0.90), Vector3(2.0, sy, 1.70), 0.025, 0.025, irn))
			for k in 5:
				var t: float = float(k) / 4.0
				var rx: float = lerpf(-1.95, 1.95, t)
				var rz: float = lerpf(0.04, 0.80, t)
				rm.append(_box(rx - 0.02, rx + 0.02, sy - 0.02, sy + 0.02, rz, rz + 0.90, irn))
		out["kit_x_rm_4_%s" % mk] = [RoomCreator.merge_meshes(rm), detail_png, 0.75]


# ---------------------------------------------------------------- 4. Interior & Structural Features
static func _build_interior_and_loft(detail_png: PackedByteArray, wall_a_png: PackedByteArray, out: Dictionary) -> void:
	var irn := _reg("mtl_irn")
	var wod := _reg("dec_wod")
	var stn := _reg("trm_stn")
	var wht := _reg("trm_wht")
	var drk := _reg("trm_drk")
	var brk := BuildKitExtTex.wall_a_region("brkr")

	# Mezzanine / loft decks (4m x 3m at z = 2.8m)
	for spec in [["wod", wod], ["irn", irn]]:
		var mk := str(spec[0])
		var reg: Array = spec[1]
		var mz: Array = [
			_box(-2.0, 2.0, -1.50, 1.50, 2.65, 2.85, reg),
			BuildKitArch._railing_x(-1.95, 1.95, -1.44, 2.85, mk),
		]
		for px in [-1.88, 1.88]:
			for py in [-1.38, 1.38]:
				mz.append(_box(px - 0.09, px + 0.09, py - 0.09, py + 0.09, 0.0, 2.65, reg))
		out["kit_x_mz_4_%s" % mk] = [RoomCreator.merge_meshes(mz), detail_png, 0.7]

	# Spiral staircases (3m & 4m)
	for hspec in [[3, 3.0, 12], [4, 4.0, 16]]:
		var hk: int = int(hspec[0])
		var H: float = float(hspec[1])
		var n_steps: int = int(hspec[2])
		var sp: Array = [_cyl(0.0, 0.0, 0.0, H + 0.90, 0.10, 0.10, 12, irn)]
		var prev_outer := Vector3(0.95, 0.0, 0.90)
		for i in n_steps:
			var a0: float = TAU * float(i) / float(n_steps)
			var a1: float = TAU * float(i + 1) / float(n_steps)
			var z: float = H * float(i) / float(n_steps)
			var p0 := Vector2(cos(a0) * 0.12, sin(a0) * 0.12)
			var p1 := Vector2(cos(a0) * 1.00, sin(a0) * 1.00)
			var p2 := Vector2(cos(a1) * 1.00, sin(a1) * 1.00)
			var p3 := Vector2(cos(a1) * 0.12, sin(a1) * 0.12)
			var m := BuildKitExt._mk_mesh()
			BuildKitExt._add_quad(m, Vector3(p0.x, p0.y, z + 0.04), Vector3(p1.x, p1.y, z + 0.04), Vector3(p2.x, p2.y, z + 0.04), Vector3(p3.x, p3.y, z + 0.04), irn)
			BuildKitExt._add_quad(m, Vector3(p3.x, p3.y, z), Vector3(p2.x, p2.y, z), Vector3(p1.x, p1.y, z), Vector3(p0.x, p0.y, z), irn)
			sp.append(m)
			var cur_outer := Vector3(cos(a0) * 0.96, sin(a0) * 0.96, z + 0.90)
			sp.append(_box(cur_outer.x - 0.02, cur_outer.x + 0.02, cur_outer.y - 0.02, cur_outer.y + 0.02, z, cur_outer.z, irn))
			if i > 0:
				sp.append(_beam(prev_outer, cur_outer, 0.02, 0.02, irn))
			prev_outer = cur_outer
		out["kit_x_sp_%d_irn" % hk] = [RoomCreator.merge_meshes(sp), detail_png, 0.55]

	# Coffered ceiling grids (4m x 4m)
	for spec in [["wht", wht], ["wod", wod]]:
		var mk := str(spec[0])
		var reg: Array = spec[1]
		var co: Array = [_box(-2.0, 2.0, -2.0, 2.0, -0.06, 0.0, reg)]
		for p in [-1.94, -0.66, 0.66, 1.94]:
			co.append(_box(p - 0.08, p + 0.08, -2.0, 2.0, -0.24, -0.06, reg))
			co.append(_box(-2.0, 2.0, p - 0.08, p + 0.08, -0.24, -0.06, reg))
		out["kit_x_co_4_%s" % mk] = [RoomCreator.merge_meshes(co), detail_png, 0.78]

	# Fireplaces & chimney breasts (stone & brick)
	for spec in [["stn", stn, detail_png], ["brk", brk, wall_a_png]]:
		var mk := str(spec[0])
		var reg: Array = spec[1]
		var png: PackedByteArray = spec[2]
		var fp: Array = [
			_box(-0.95, 0.95, -0.65, 0.0, 0.0, 0.14, stn),
			_box(-0.85, -0.45, -0.55, 0.0, 0.14, 1.25, reg),
			_box(0.45, 0.85, -0.55, 0.0, 0.14, 1.25, reg),
			_box(-0.45, 0.45, -0.50, 0.0, 0.14, 1.05, drk),
			_box(-0.85, 0.85, -0.55, 0.0, 1.05, 1.35, reg),
			_box(-0.95, 0.95, -0.64, 0.0, 1.35, 1.48, stn),
			_box(-0.55, 0.55, -0.44, 0.0, 1.48, 3.00, reg),
		]
		out["kit_x_fp_%s" % mk] = [RoomCreator.merge_meshes(fp), png, 0.85]

	# Interior arched display niches (1.6m x 2.6m)
	for spec in [["wht", wht], ["wod", wod]]:
		var mk := str(spec[0])
		var reg: Array = spec[1]
		var ni: Array = [
			_box(-0.80, -0.66, -0.32, 0.0, 0.0, 1.95, reg),
			_box(0.66, 0.80, -0.32, 0.0, 0.0, 1.95, reg),
			_box(-0.80, 0.80, -0.32, 0.0, 0.0, 0.10, reg),
			_box(-0.66, 0.66, -0.28, 0.0, 0.65, 0.70, reg),
			_box(-0.66, 0.66, -0.28, 0.0, 1.25, 1.30, reg),
			_box(-0.66, 0.66, -0.06, 0.0, 0.10, 2.55, drk),
		]
		for i in 8:
			var a0: float = PI * float(i) / 8.0
			var a1: float = PI * float(i + 1) / 8.0
			ni.append(_ext_xz(-0.32, 0.0, [
				Vector2(cos(a0) * 0.66, 1.95 + sin(a0) * 0.66),
				Vector2(cos(a0) * 0.80, 1.95 + sin(a0) * 0.80),
				Vector2(cos(a1) * 0.80, 1.95 + sin(a1) * 0.80),
				Vector2(cos(a1) * 0.66, 1.95 + sin(a1) * 0.66),
			], reg))
		out["kit_x_in_ar_%s" % mk] = [RoomCreator.merge_meshes(ni), detail_png, 0.78]


# ---------------------------------------------------------------- 5. Courtyard, Fencing, Trellises & Streetlamps
static func _build_courtyard_and_street(detail_png: PackedByteArray, out: Dictionary) -> void:
	var irn := _reg("mtl_irn")
	var stl := _reg("mtl_stl")
	var wod := _reg("dec_wod")
	var stn := _reg("trm_stn")
	var wht := _reg("trm_wht")
	var drk := _reg("trm_drk")
	var shg := _reg("rof_shg")
	var fol := _reg("plt_fol")
	var neo := _reg("glass")

	# Courtyard Gazebos (3.6m x 3.6m)
	for spec in [["wod", wod], ["wht", wht]]:
		var mk := str(spec[0])
		var reg: Array = spec[1]
		var gz: Array = [
			_box(-1.80, 1.80, -1.80, 1.80, 0.0, 0.18, reg),
			_cyl(0.0, 0.0, 2.75, 3.65, 2.65, 0.05, 4, shg),
			_box(-1.88, 1.88, -1.88, 1.88, 2.62, 2.78, reg),
		]
		for px in [-1.65, 1.65]:
			for py in [-1.65, 1.65]:
				gz.append(_box(px - 0.10, px + 0.10, py - 0.10, py + 0.10, 0.18, 2.62, reg))
		gz.append(BuildKitArch._railing_x(-1.60, 1.60, 1.65, 0.18, mk if mk == "wod" else "irn"))
		gz.append(BuildKitArch._railing_y(-1.65, -1.60, 1.60, 0.18, mk if mk == "wod" else "irn"))
		gz.append(BuildKitArch._railing_y(1.65, -1.60, 1.60, 0.18, mk if mk == "wod" else "irn"))
		out["kit_x_gz_4_%s" % mk] = [RoomCreator.merge_meshes(gz), detail_png, 0.8]

	# Wrought-iron & Wood Fences (2m & 4m) + Entry Gate
	for sz in [2, 4]:
		var hx: float = float(sz) * 0.5
		var fn_irn: Array = [
			_box(-hx, hx, -0.14, 0.14, 0.0, 0.28, stn),
			_box(-hx, -hx + 0.22, -0.18, 0.18, 0.0, 1.55, stn),
			_box(hx - 0.22, hx, -0.18, 0.18, 0.0, 1.55, stn),
			_box(-hx + 0.20, hx - 0.20, -0.03, 0.03, 0.42, 0.46, irn),
			_box(-hx + 0.20, hx - 0.20, -0.03, 0.03, 1.32, 1.36, irn),
		]
		var n_pick: int = sz * 5
		for i in n_pick:
			var px: float = lerpf(-hx + 0.30, hx - 0.30, float(i) / float(n_pick - 1))
			fn_irn.append(_box(px - 0.02, px + 0.02, -0.02, 0.02, 0.28, 1.48, irn))
		out["kit_x_fn_%d_irn" % sz] = [RoomCreator.merge_meshes(fn_irn), detail_png, 0.65]

		var fn_wod: Array = [
			_box(-hx, -hx + 0.10, -0.08, 0.08, 0.0, 1.85, wod),
			_box(hx - 0.10, hx, -0.08, 0.08, 0.0, 1.85, wod),
		]
		for i in 8:
			var pz: float = 0.12 + float(i) * 0.22
			fn_wod.append(_box(-hx + 0.08, hx - 0.08, -0.03, 0.03, pz, pz + 0.16, wod))
		out["kit_x_fn_%d_wod" % sz] = [RoomCreator.merge_meshes(fn_wod), detail_png, 0.78]

	# Arched wrought-iron gate (2.4m)
	var gate: Array = [
		_box(-1.20, -0.88, -0.20, 0.20, 0.0, 2.15, stn),
		_box(0.88, 1.20, -0.20, 0.20, 0.0, 2.15, stn),
		_box(-1.26, -0.82, -0.24, 0.24, 2.15, 2.30, stn),
		_box(0.82, 1.26, -0.24, 0.24, 2.15, 2.30, stn),
		_box(-0.88, 0.88, -0.03, 0.03, 0.18, 0.24, irn),
		_box(-0.88, 0.88, -0.03, 0.03, 1.45, 1.51, irn),
	]
	for i in 9:
		var px: float = lerpf(-0.78, 0.78, float(i) / 8.0)
		var top_z: float = 1.65 + 0.45 * cos((px / 0.88) * (PI * 0.5))
		gate.append(_box(px - 0.02, px + 0.02, -0.02, 0.02, 0.18, top_z, irn))
	out["kit_x_fn_g_irn"] = [RoomCreator.merge_meshes(gate), detail_png, 0.65]

	# Bollards (stone & iron)
	for spec in [["stn", stn], ["irn", irn]]:
		var mk := str(spec[0])
		var reg: Array = spec[1]
		var bl: Array = []
		for bx in [-0.95, 0.0, 0.95]:
			bl.append(_cyl(bx, 0.0, 0.0, 0.88, 0.11, 0.09, 10, reg))
			bl.append(_cyl(bx, 0.0, 0.88, 0.96, 0.09, 0.02, 10, reg))
		if mk == "irn":
			bl.append(_box(-0.95, 0.95, -0.02, 0.02, 0.72, 0.76, irn))
		out["kit_x_bl_%s" % mk] = [RoomCreator.merge_meshes(bl), detail_png, 0.65]

	# Climbing vine trellises (2m x 2.8m)
	for spec in [["wod", wod], ["irn", irn]]:
		var mk := str(spec[0])
		var reg: Array = spec[1]
		var tr: Array = [
			_box(-1.00, -0.94, -0.08, 0.0, 0.0, 2.80, reg),
			_box(0.94, 1.00, -0.08, 0.0, 0.0, 2.80, reg),
		]
		for i in 7:
			var gz: float = 0.25 + float(i) * 0.40
			tr.append(_box(-0.94, 0.94, -0.06, -0.02, gz - 0.02, gz + 0.02, reg))
		for i in 5:
			var gx: float = lerpf(-0.65, 0.65, float(i) / 4.0)
			tr.append(_box(gx - 0.02, gx + 0.02, -0.06, -0.02, 0.10, 2.75, reg))
		for v in [[-0.55, 0.65], [0.40, 1.15], [-0.20, 1.85], [0.55, 2.30], [-0.65, 2.40]]:
			tr.append(_box(float(v[0]) - 0.24, float(v[0]) + 0.24, -0.14, -0.04, float(v[1]) - 0.22, float(v[1]) + 0.22, fol))
		out["kit_x_tr_2_%s" % mk] = [RoomCreator.merge_meshes(tr), detail_png, 0.78]

	# Construction scaffolding bay (4m x 3m)
	var sf: Array = [
		_box(-2.0, 2.0, -0.60, 0.60, 2.00, 2.08, wod),
		_box(-2.0, 2.0, -0.60, -0.54, 2.08, 2.22, wod),
		_box(-2.0, 2.0, -0.58, -0.54, 2.92, 2.98, stl),
	]
	for px in [-1.92, 1.92]:
		for py in [-0.56, 0.56]:
			sf.append(_cyl(px, py, 0.0, 3.05, 0.035, 0.035, 8, stl))
	sf.append(_beam(Vector3(-1.92, -0.56, 0.20), Vector3(1.92, -0.56, 2.00), 0.025, 0.025, stl))
	sf.append(_beam(Vector3(-1.92, -0.56, 2.00), Vector3(1.92, -0.56, 0.20), 0.025, 0.025, stl))
	out["kit_x_sf_4_irn"] = [RoomCreator.merge_meshes(sf), detail_png, 0.55]

	# Benches (wood+iron & stone)
	var bn_wod: Array = [
		_box(-0.90, -0.82, -0.32, 0.32, 0.0, 0.45, irn),
		_box(0.82, 0.90, -0.32, 0.32, 0.0, 0.45, irn),
		_box(-1.00, 1.00, -0.34, 0.28, 0.44, 0.50, wod),
		_box(-1.00, 1.00, 0.22, 0.28, 0.58, 0.92, wod),
	]
	out["kit_x_bn_2_wod"] = [RoomCreator.merge_meshes(bn_wod), detail_png, 0.72]
	out["kit_x_bn_2_stn"] = [RoomCreator.merge_meshes([
		_box(-0.85, -0.55, -0.28, 0.28, 0.0, 0.38, stn),
		_box(0.55, 0.85, -0.28, 0.28, 0.0, 0.38, stn),
		_box(-1.00, 1.00, -0.34, 0.34, 0.38, 0.50, stn),
	]), detail_png, 0.85]

	# Streetlamp posts (iron classic & modern dark steel)
	out["kit_x_st_lp_irn"] = [RoomCreator.merge_meshes([
		_cyl(0.0, 0.0, 0.0, 0.65, 0.18, 0.12, 10, irn),
		_cyl(0.0, 0.0, 0.65, 3.05, 0.07, 0.05, 10, irn),
		_box(-0.18, 0.18, -0.18, 0.18, 3.05, 3.45, neo),
		_cyl(0.0, 0.0, 3.45, 3.68, 0.26, 0.03, 6, irn),
	]), detail_png, 0.5]
	out["kit_x_st_lp_mod"] = [RoomCreator.merge_meshes([
		_cyl(0.0, 0.0, 0.0, 3.40, 0.11, 0.07, 10, drk),
		_box(-0.12, 0.12, -0.85, 0.08, 3.36, 3.48, drk),
		_box(-0.10, 0.10, -0.80, -0.42, 3.32, 3.36, wht),
	]), detail_png, 0.55]


static func build_more(detail_png: PackedByteArray, wall_a_png: PackedByteArray, out: Dictionary) -> void:
	_build_rooftop(detail_png, wall_a_png, out)
	_build_facade_extras(detail_png, out)
	_build_connectors(detail_png, out)
	_build_interior_and_loft(detail_png, wall_a_png, out)
	_build_courtyard_and_street(detail_png, out)


static func more_models() -> PackedStringArray:
	return PackedStringArray([
		"kit_x_rt_chm_brk", "kit_x_rt_chm_stn",
		"kit_x_rt_pgh_cnc", "kit_x_rt_pgh_brk",
		"kit_x_rt_hvac",
		"kit_x_rt_sky_2", "kit_x_rt_sky_4",
		"kit_x_rt_cup_wht", "kit_x_rt_cup_ter",
		"kit_x_rt_bill_4", "kit_x_rt_hel",
		"kit_x_dm_wht", "kit_x_dm_wod",
		"kit_x_pd_2_stn", "kit_x_pd_4_stn", "kit_x_pd_2_wht",
		"kit_x_lv_2_drk", "kit_x_lv_2_wod", "kit_x_lv_4_drk",
		"kit_x_sc_2_drk", "kit_x_sc_2_wod",
		"kit_x_fl_2_stn", "kit_x_fl_4_stn",
		"kit_x_br_4_gls", "kit_x_br_4_irn",
		"kit_x_ld_4_cnc",
		"kit_x_vr_4_wod", "kit_x_vr_4_wht",
		"kit_x_rm_4_cnc", "kit_x_rm_4_irn",
		"kit_x_mz_4_wod", "kit_x_mz_4_irn",
		"kit_x_sp_3_irn", "kit_x_sp_4_irn",
		"kit_x_co_4_wht", "kit_x_co_4_wod",
		"kit_x_fp_stn", "kit_x_fp_brk",
		"kit_x_in_ar_wht", "kit_x_in_ar_wod",
		"kit_x_gz_4_wod", "kit_x_gz_4_wht",
		"kit_x_fn_2_irn", "kit_x_fn_4_irn", "kit_x_fn_g_irn",
		"kit_x_fn_2_wod", "kit_x_fn_4_wod",
		"kit_x_bl_stn", "kit_x_bl_irn",
		"kit_x_tr_2_wod", "kit_x_tr_2_irn",
		"kit_x_sf_4_irn",
		"kit_x_bn_2_wod", "kit_x_bn_2_stn",
		"kit_x_st_lp_irn", "kit_x_st_lp_mod",
	])
