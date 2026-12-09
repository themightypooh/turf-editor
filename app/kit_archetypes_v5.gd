## Building Archetype Kit v5 (`ext_arch_v5`): 32 pure wall-mounted exterior attachments —
## Neon Signs & Displays, Wall Lights & Street Fixtures, Wall Greenery & Relief Panels,
## and Wall Hardware & Urban Grit.
class_name BuildKitArchetypesV5
extends RefCounted

const CATEGORIES := [
	["sign", "Neon Signs & Displays"],
	["fixt", "Wall Lights & Street Fixtures"],
	["artg", "Wall Greenery & Relief Panels"],
	["grit", "Wall Hardware & Urban Grit"],
]

const PARTS := {
	# 1. Neon Signs & Displays
	"neonsign": {"label": "Projecting Neon Blade", "cat": "sign", "wall": "plsd"},
	"menuscrn": {"label": "Backlit Menu Trio", "cat": "sign", "wall": "brkr"},
	"neonwave": {"label": "Art Deco Neon Wave", "cat": "sign", "wall": "plsp"},
	"billwall": {"label": "Wall Billboard Frame", "cat": "sign", "wall": "conp"},
	"marquee2": {"label": "Storefront Lightbox", "cat": "sign", "wall": "brkd"},
	"arrowsgn": {"label": "Retro Neon Arrow", "cat": "sign", "wall": "plsd"},
	"ledstrip": {"label": "Architectural LED Bars", "cat": "sign", "wall": "stns"},
	"chalkbrd": {"label": "Bistro Menu Wall", "cat": "sign", "wall": "brkr"},
	# 2. Wall Lights & Street Fixtures
	"cctvpair": {"label": "CCTV & Floodlights", "cat": "fixt", "wall": "conc"},
	"gooselmp": {"label": "Gooseneck Barn Lamps", "cat": "fixt", "wall": "brkr"},
	"sconcrow": {"label": "Up/Down Wall Sconces", "cat": "fixt", "wall": "stnw"},
	"payphone": {"label": "Street Payphone & Mail", "cat": "fixt", "wall": "brkr"},
	"fireconn": {"label": "Fire Standpipe & Bell", "cat": "fixt", "wall": "brkr"},
	"intercom": {"label": "Entry Intercom & Hood", "cat": "fixt", "wall": "stnb"},
	"vending": {"label": "Wall Vending Alcove", "cat": "fixt", "wall": "bloc"},
	"bikerack": {"label": "Wall Bench & Bike Rack", "cat": "fixt", "wall": "brkr"},
	# 3. Wall Greenery & Relief Panels
	"planters": {"label": "Tiered Wall Planters", "cat": "artg", "wall": "plsw"},
	"pergwall": {"label": "Ivy Timber Pergola", "cat": "artg", "wall": "plsc"},
	"breezblk": {"label": "Breeze-Block Screen", "cat": "artg", "wall": "plsm"},
	"fluted": {"label": "Vertical Fluted Relief", "cat": "artg", "wall": "trvt"},
	"diamond": {"label": "Art Deco Diamond Relief", "cat": "artg", "wall": "stnw"},
	"muralfrm": {"label": "Framed Street Art", "cat": "artg", "wall": "brkd"},
	"fountain": {"label": "Wall Basin Fountain", "cat": "artg", "wall": "terc"},
	"shutter2": {"label": "Bahama Storm Shutters", "cat": "artg", "wall": "plsb"},
	# 4. Wall Hardware & Urban Grit
	"juliet": {"label": "Juliet Balconette", "cat": "grit", "wall": "plsc"},
	"laundry": {"label": "Balcony Clothesline", "cat": "grit", "wall": "stuc"},
	"acbank": {"label": "Stacked AC Rack", "cat": "grit", "wall": "brkd"},
	"cabletr": {"label": "Cable Tray & Conduit", "cat": "grit", "wall": "conc"},
	"graffpan": {"label": "Wheatpaste Poster Wall", "cat": "grit", "wall": "bloc"},
	"rollup2": {"label": "Accordion Security Gate", "cat": "grit", "wall": "brkd"},
	"awning2": {"label": "Dome Barrel Awning", "cat": "grit", "wall": "brkr"},
	"rainchn": {"label": "Copper Rain Chain", "cat": "grit", "wall": "wdhr"},
}


static func all_models() -> PackedStringArray:
	var out := PackedStringArray()
	for id in PARTS.keys():
		out.append("kit_bld_a5_" + str(id))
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
		if name_s.length() > 25:
			return {"ok": false, "models": written, "err": "Archetype v5 name too long: %s" % name_s}
		var e := RoomCreator.write_glb(dir.path_join(name_s + ".glb"), spec[0], spec[1], name_s, float(spec[2]), false)
		if e != OK:
			return {"ok": false, "models": written, "err": "Could not write %s.glb (%s)" % [name_s, error_string(e)]}
		written.append(name_s)
	return {"ok": true, "models": written, "err": ""}


static func _d(k: String) -> Array:
	return BuildKitExtTex.detail_region(k)


static func _s(k: String) -> Array:
	return BuildKitExtTex.sign_region(k)


static func _box(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, reg: Array) -> Dictionary:
	return BuildKitExtTex.ext_box_all(x0, x1, y0, y1, z0, z1, reg)


static func _m(parts: Array) -> Dictionary:
	return RoomCreator.merge_meshes(parts)


static func catalog(atlases: Dictionary, with_mesh: bool) -> Dictionary:
	var out := {}
	var detail: PackedByteArray = atlases.get("detail", PackedByteArray()) if with_mesh else PackedByteArray()
	var sign: PackedByteArray = atlases.get("sign", PackedByteArray()) if with_mesh else PackedByteArray()
	for id_v in PARTS.keys():
		var id := str(id_v)
		var nm := "kit_bld_a5_" + id
		if not with_mesh:
			out[nm] = true
			continue
		var spec := _build_one(id)
		var png := sign if bool(spec[1]) else detail
		out[nm] = [spec[0], png, float(spec[2]), false]
	return out


static func _build_one(id: String) -> Array:
	var irn := _d("mtl_irn")
	var stl := _d("mtl_stl")
	var rib := _d("mtl_rib")
	var gls := _d("glass")
	var wod := _d("dec_wod")
	var cnc := _d("dec_cnc")
	var stn := _d("trm_stn")
	var wht := _d("trm_wht")
	var drk := _d("trm_drk")
	var ter := _d("trm_ter")
	var fol := _d("plt_fol")
	var fwht := _d("frm_wht")
	var cop := _d("rof_cop")
	var rws := _d("awn_rws")
	var gws := _d("awn_gws")
	var bws := _d("awn_bws")
	var sht_b := _d("sht_blu")
	var sb := _s("bkb_blk")
	var sw := _s("bkb_wht")
	var sr := _s("bkb_red")
	var sbl := _s("bkb_blu")
	var np := _s("neo_pnk")
	var nc := _s("neo_cyn")
	var ny := _s("neo_yel")
	var ng := _s("neo_grn")
	var no := _s("neo_org")
	var nw := _s("neo_wht")
	var p1 := _s("pst_1")
	var p2 := _s("pst_2")
	var p3 := _s("pst_3")
	var p4 := _s("pst_4")

	match id:
		# 1. NEON SIGNS & DISPLAYS
		"neonsign":
			return [_m([
				_box(-0.08, 0.08, -0.45, -0.15, 2.85, 2.94, sb),
				_box(-0.08, 0.08, -0.45, -0.15, 1.35, 1.44, sb),
				_box(-0.10, 0.10, -1.15, -0.35, 1.25, 3.05, sb),
				_box(-0.12, 0.12, -1.18, -0.32, 2.96, 3.04, np),
				_box(-0.12, 0.12, -1.18, -0.32, 1.26, 1.34, np),
				_box(-0.12, 0.12, -0.95, -0.55, 1.55, 2.75, nc),
			]), true, 0.35]
		"menuscrn":
			var ms: Array = []
			for i in 3:
				var cx := (float(i) - 1.0) * 1.05
				ms.append(_box(cx - 0.44, cx + 0.44, -0.22, -0.15, 1.15, 2.25, sb))
				ms.append(_box(cx - 0.38, cx + 0.38, -0.24, -0.20, 1.22, 2.18, [p1, p2, p3][i]))
			return [_m(ms), true, 0.4]
		"neonwave":
			return [_m([
				_box(-1.85, 1.85, -0.22, -0.15, 2.55, 2.95, sb),
				_box(-1.80, 1.80, -0.26, -0.20, 2.82, 2.89, np),
				_box(-1.55, 1.55, -0.26, -0.20, 2.69, 2.76, nc),
				_box(-1.30, 1.30, -0.26, -0.20, 2.58, 2.64, ny),
			]), true, 0.35]
		"billwall":
			return [_m([
				_box(-1.85, 1.85, -0.22, -0.15, 0.95, 3.15, sb),
				_box(-1.72, 1.72, -0.25, -0.20, 1.08, 3.02, p4),
				_box(-1.75, 1.75, -0.65, -0.15, 3.15, 3.24, sb),
				_box(-1.25, -1.15, -0.68, -0.58, 3.08, 3.16, nw),
				_box(1.15, 1.25, -0.68, -0.58, 3.08, 3.16, nw),
			]), true, 0.45]
		"marquee2":
			return [_m([
				_box(-1.85, 1.85, -0.35, -0.15, 2.45, 3.05, sb),
				_box(-1.76, 1.76, -0.38, -0.32, 2.54, 2.96, sw),
				_box(-1.80, 1.80, -0.40, -0.34, 2.94, 3.01, no),
				_box(-1.80, 1.80, -0.40, -0.34, 2.49, 2.56, no),
			]), true, 0.35]
		"arrowsgn":
			return [_m([
				_box(-1.45, 0.85, -0.28, -0.15, 1.95, 2.45, sb),
				_box(-1.40, 0.80, -0.31, -0.26, 2.02, 2.38, sr),
				BuildKitArch._beam(Vector3(0.75, -0.26, 2.65), Vector3(1.45, -0.26, 2.20), 0.10, 0.10, ny),
				BuildKitArch._beam(Vector3(0.75, -0.26, 1.75), Vector3(1.45, -0.26, 2.20), 0.10, 0.10, ny),
			]), true, 0.35]
		"ledstrip":
			return [_m([
				_box(-1.90, -1.78, -0.24, -0.15, 0.25, 3.55, nc),
				_box(1.78, 1.90, -0.24, -0.15, 0.25, 3.55, nc),
				_box(-1.85, 1.85, -0.24, -0.15, 3.45, 3.56, np),
				_box(-1.85, 1.85, -0.24, -0.15, 0.25, 0.36, np),
			]), true, 0.3]
		"chalkbrd":
			return [_m([
				_box(-1.45, 1.45, -0.22, -0.15, 0.85, 2.35, sw),
				_box(-1.35, 1.35, -0.24, -0.20, 0.95, 2.25, sb),
				_box(-1.50, 1.50, -0.38, -0.15, 2.35, 2.45, sb),
				_box(-0.9, -0.8, -0.40, -0.30, 2.28, 2.36, ny),
				_box(0.8, 0.9, -0.40, -0.30, 2.28, 2.36, ny),
			]), true, 0.55]

		# 2. WALL LIGHTS & STREET FIXTURES
		"cctvpair":
			return [_m([
				_box(-1.65, -1.55, -0.48, -0.15, 2.95, 3.04, irn),
				_box(-1.68, -1.52, -0.68, -0.42, 2.86, 3.00, wht),
				_box(1.55, 1.65, -0.48, -0.15, 2.95, 3.04, irn),
				_box(1.52, 1.68, -0.68, -0.42, 2.86, 3.00, wht),
				_box(-0.35, 0.35, -0.38, -0.15, 3.10, 3.35, drk),
			]), false, 0.55]
		"gooselmp":
			var gl: Array = []
			for gx in [-1.2, 0.0, 1.2]:
				var x := float(gx)
				gl.append(_box(x - 0.06, x + 0.06, -0.22, -0.15, 2.65, 2.77, irn))
				gl.append(_box(x - 0.03, x + 0.03, -0.62, -0.18, 2.69, 2.75, irn))
				gl.append(BuildKitArch._cyl(x, -0.62, 2.48, 2.72, 0.22, 0.08, 10, drk))
			return [_m(gl), false, 0.55]
		"sconcrow":
			var sr_p: Array = []
			for sx in [-1.35, -0.45, 0.45, 1.35]:
				var x := float(sx)
				sr_p.append(_box(x - 0.09, x + 0.09, -0.28, -0.15, 1.85, 2.25, irn))
				sr_p.append(_box(x - 0.07, x + 0.07, -0.26, -0.17, 2.24, 2.28, fwht))
				sr_p.append(_box(x - 0.07, x + 0.07, -0.26, -0.17, 1.82, 1.86, fwht))
			return [_m(sr_p), false, 0.5]
		"payphone":
			return [_m([
				_box(-1.15, -0.35, -0.65, -0.15, 1.05, 2.15, stl),
				_box(-1.05, -0.45, -0.58, -0.20, 1.15, 1.95, drk),
				_box(0.45, 1.15, -0.65, -0.15, 0.0, 1.25, ter),
				_box(0.42, 1.18, -0.68, -0.15, 1.18, 1.35, drk),
			]), false, 0.55]
		"fireconn":
			return [_m([
				_box(-1.25, -0.95, -0.32, -0.15, 0.55, 0.85, ter),
				BuildKitArch._cyl(-1.18, -0.38, 0.62, 0.82, 0.07, 0.07, 8, ter),
				BuildKitArch._cyl(-1.02, -0.38, 0.62, 0.82, 0.07, 0.07, 8, ter),
				BuildKitArch._cyl(0.95, -0.25, 2.45, 2.55, 0.24, 0.24, 12, ter),
			]), false, 0.55]
		"intercom":
			return [_m([
				_box(-0.45, 0.45, -0.24, -0.15, 1.15, 1.85, stl),
				_box(-0.35, 0.35, -0.27, -0.22, 1.25, 1.75, drk),
				_box(-0.55, 0.55, -0.65, -0.15, 2.25, 2.42, irn),
			]), false, 0.5]
		"vending":
			return [_m([
				_box(-1.45, 1.45, -0.55, -0.15, 0.0, 2.25, irn),
				_box(-1.25, -0.15, -0.58, -0.50, 0.15, 2.05, rws),
				_box(0.15, 1.25, -0.58, -0.50, 0.15, 2.05, bws),
			]), false, 0.55]
		"bikerack":
			var br: Array = [
				_box(-1.65, -0.15, -0.68, -0.15, 0.45, 0.54, wod),
				_box(-1.55, -1.45, -0.62, -0.15, 0.0, 0.45, irn),
				_box(-0.35, -0.25, -0.62, -0.15, 0.0, 0.45, irn),
			]
			for rx in [0.45, 0.95, 1.45]:
				var x := float(rx)
				br.append(BuildKitArch._cyl(x, -0.45, 0.0, 0.78, 0.03, 0.03, 8, stl))
				br.append(BuildKitArch._cyl(x, -0.85, 0.0, 0.78, 0.03, 0.03, 8, stl))
				br.append(_box(x - 0.03, x + 0.03, -0.88, -0.42, 0.74, 0.80, stl))
			return [_m(br), false, 0.65]

		# 3. WALL GREENERY & RELIEF PANELS
		"planters":
			var pl: Array = []
			for pz in [0.65, 1.65, 2.65]:
				pl.append(_box(-1.55, 1.55, -0.48, -0.15, float(pz), float(pz) + 0.28, wod))
				pl.append(_box(-1.48, 1.48, -0.45, -0.18, float(pz) + 0.28, float(pz) + 0.58, fol))
			return [_m(pl), false, 0.78]
		"pergwall":
			var pg: Array = [
				_box(-1.85, -1.72, -0.45, -0.15, 0.0, 3.25, wod),
				_box(1.72, 1.85, -0.45, -0.15, 0.0, 3.25, wod),
				_box(-1.92, 1.92, -0.85, -0.15, 3.15, 3.35, wod),
				_box(-1.65, -1.25, -0.42, -0.16, 0.4, 2.9, fol),
				_box(1.25, 1.65, -0.42, -0.16, 0.4, 2.9, fol),
			]
			return [_m(pg), false, 0.78]
		"breezblk":
			var bb: Array = [
				_box(-1.85, 1.85, -0.32, -0.15, 0.0, 0.14, wht),
				_box(-1.85, 1.85, -0.32, -0.15, 3.26, 3.40, wht),
			]
			for bx in [-1.5, -1.0, -0.5, 0.0, 0.5, 1.0, 1.5]:
				bb.append(_box(float(bx) - 0.05, float(bx) + 0.05, -0.30, -0.15, 0.14, 3.26, wht))
			for bz in [0.7, 1.4, 2.1, 2.8]:
				bb.append(_box(-1.85, 1.85, -0.30, -0.15, float(bz) - 0.05, float(bz) + 0.05, wht))
			return [_m(bb), false, 0.82]
		"fluted":
			var fl: Array = []
			var fx := -1.85
			while fx <= 1.85:
				fl.append(_box(fx - 0.06, fx + 0.06, -0.24, -0.15, 0.0, 3.55, stn))
				fx += 0.24
			return [_m(fl), false, 0.82]
		"diamond":
			var dm: Array = [_box(-1.85, 1.85, -0.20, -0.15, 0.0, 3.5, stn)]
			for dx in [-1.2, 0.0, 1.2]:
				for dz in [0.9, 2.3]:
					dm.append(BuildKitArch._beam(Vector3(float(dx) - 0.45, -0.22, float(dz)), Vector3(float(dx), -0.22, float(dz) + 0.55), 0.06, 0.06, wht))
					dm.append(BuildKitArch._beam(Vector3(float(dx) + 0.45, -0.22, float(dz)), Vector3(float(dx), -0.22, float(dz) + 0.55), 0.06, 0.06, wht))
					dm.append(BuildKitArch._beam(Vector3(float(dx) - 0.45, -0.22, float(dz)), Vector3(float(dx), -0.22, float(dz) - 0.55), 0.06, 0.06, wht))
					dm.append(BuildKitArch._beam(Vector3(float(dx) + 0.45, -0.22, float(dz)), Vector3(float(dx), -0.22, float(dz) - 0.55), 0.06, 0.06, wht))
			return [_m(dm), false, 0.82]
		"muralfrm":
			return [_m([
				_box(-1.65, 1.65, -0.22, -0.15, 0.65, 2.95, sb),
				_box(-1.52, 1.52, -0.25, -0.20, 0.78, 2.82, p2),
				_box(-1.68, 1.68, -0.26, -0.15, 2.88, 2.98, np),
				_box(-1.68, 1.68, -0.26, -0.15, 0.62, 0.72, nc),
			]), true, 0.45]
		"fountain":
			return [_m([
				_box(-1.05, 1.05, -0.75, -0.15, 0.0, 0.65, stn),
				_box(-0.92, 0.92, -0.68, -0.22, 0.55, 0.68, sht_b),
				_box(-0.65, 0.65, -0.26, -0.15, 0.65, 1.85, stn),
				_box(-0.12, 0.12, -0.35, -0.15, 1.25, 1.45, cop),
			]), false, 0.8]
		"shutter2":
			return [_m([
				_box(-1.55, -0.45, -0.18, -0.155, 0.95, 2.35, gls),
				_box(0.45, 1.55, -0.18, -0.155, 0.95, 2.35, gls),
				BuildKitArch._ext_yz(-1.62, -0.38, [Vector2(-0.78, 1.55), Vector2(-0.15, 2.38), Vector2(-0.15, 2.46), Vector2(-0.78, 1.63)], sht_b),
				BuildKitArch._ext_yz(0.38, 1.62, [Vector2(0.78, 1.55), Vector2(-0.15, 2.38), Vector2(-0.15, 2.46), Vector2(0.78, 1.63)], sht_b),
			]), false, 0.72]

		# 4. WALL HARDWARE & URBAN GRIT
		"juliet":
			return [_m([
				_box(-1.1, 1.1, -0.42, -0.15, 0.85, 0.95, stn),
				BuildKitArch._railing_x(-1.05, 1.05, -0.38, 0.95, "irn"),
				_box(-0.95, 0.95, -0.18, -0.155, 0.95, 2.55, gls),
			]), false, 0.55]
		"laundry":
			var ln: Array = [
				_box(-1.65, -1.58, -0.65, -0.15, 2.05, 2.12, irn),
				_box(1.58, 1.65, -0.65, -0.15, 2.05, 2.12, irn),
				_box(-1.62, 1.62, -0.62, -0.59, 2.07, 2.10, wht),
			]
			var cols := [rws, gws, bws, fwht]
			for i in 4:
				var lx := -1.15 + float(i) * 0.76
				ln.append(_box(lx - 0.24, lx + 0.24, -0.63, -0.58, 1.45, 2.07, cols[i]))
			return [_m(ln), false, 0.75]
		"acbank":
			var ac: Array = []
			for az in [0.65, 1.65, 2.65]:
				ac.append(_box(-1.15, -0.35, -0.55, -0.15, float(az), float(az) + 0.62, wht))
				ac.append(_box(-1.08, -0.42, -0.58, -0.53, float(az) + 0.08, float(az) + 0.54, drk))
				ac.append(_box(0.35, 1.15, -0.55, -0.15, float(az), float(az) + 0.62, wht))
				ac.append(_box(0.42, 1.08, -0.58, -0.53, float(az) + 0.08, float(az) + 0.54, drk))
			return [_m(ac), false, 0.6]
		"cabletr":
			return [_m([
				_box(-1.95, 1.95, -0.28, -0.15, 2.75, 2.86, stl),
				_box(-1.95, 1.95, -0.26, -0.15, 2.25, 2.34, irn),
				BuildKitArch._cyl(-1.45, -0.22, 0.0, 2.75, 0.04, 0.04, 8, stl),
				BuildKitArch._cyl(1.45, -0.22, 0.0, 2.75, 0.04, 0.04, 8, stl),
			]), false, 0.5]
		"graffpan":
			return [_m([
				_box(-1.65, -0.65, -0.18, -0.15, 0.65, 1.95, p1),
				_box(-0.45, 0.45, -0.18, -0.15, 0.95, 2.25, p2),
				_box(0.65, 1.65, -0.18, -0.15, 0.55, 1.85, p3),
			]), true, 0.7]
		"rollup2":
			var rg: Array = [_box(-1.85, 1.85, -0.24, -0.15, 2.45, 2.65, irn)]
			var rx := -1.75
			while rx <= 1.75:
				rg.append(_box(rx - 0.02, rx + 0.02, -0.22, -0.16, 0.0, 2.45, irn))
				rx += 0.25
			for rz in [0.5, 1.25, 2.0]:
				rg.append(_box(-1.8, 1.8, -0.22, -0.16, float(rz) - 0.02, float(rz) + 0.02, irn))
			return [_m(rg), false, 0.5]
		"awning2":
			return [_m([
				BuildKitArch._ext_yz(-1.65, 1.65, [Vector2(-1.15, 2.15), Vector2(-0.65, 2.65), Vector2(-0.15, 2.82), Vector2(-0.15, 2.90), Vector2(-0.65, 2.73), Vector2(-1.15, 2.23)], rws),
				_box(-1.65, 1.65, -1.18, -1.12, 1.98, 2.18, rws),
			]), false, 0.78]
		"rainchn":
			var rc: Array = [_box(-1.95, 1.95, -0.35, -0.15, 3.45, 3.65, cop)]
			for rz in range(1, 14):
				var z := float(rz) * 0.24
				rc.append(_box(-1.55, -1.39, -0.34, -0.24, z, z + 0.14, cop))
				rc.append(_box(1.39, 1.55, -0.34, -0.24, z, z + 0.14, cop))
			return [_m(rc), false, 0.55]

	return [_box(-1.0, 1.0, -0.25, -0.15, 0.0, 2.0, stn), false, 0.8]
