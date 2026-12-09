## Building Archetype Kit v4 (`ext_arch_v4`): 32 pure, mix-and-match exterior elements —
## Canopies & Projections, MEP & Urban Utility, Sculpted Facade Accents, and Rooftop Skyline & Tech.
class_name BuildKitArchetypesV4
extends RefCounted

const CATEGORIES := [
	["proj", "Canopies & Projections"],
	["util", "MEP & Urban Utility"],
	["accn", "Sculpted Facade Accents"],
]

const PARTS := {
	# 1. Canopies, Banners & Wall Projections
	"glasscan": {"label": "Suspended Glass Canopy", "cat": "proj", "wall": "stnw", "roof": false},
	"sidewalk": {"label": "Sidewalk Shed", "cat": "proj", "wall": "brkr", "roof": false},
	"bladeban": {"label": "Blade Banners", "cat": "proj", "wall": "plsw", "roof": false},
	"flagrack": {"label": "Angled Flagpoles", "cat": "proj", "wall": "stnw", "roof": false},
	"glassbal": {"label": "Wrap Glass Balcony", "cat": "proj", "wall": "conc", "roof": false},
	"trellis": {"label": "Living Ivy Trellis", "cat": "proj", "wall": "brkr", "roof": false},
	"extelev": {"label": "Glass Exterior Elevator", "cat": "proj", "wall": "conp", "roof": false},
	"catwalk": {"label": "Steel Catwalk", "cat": "proj", "wall": "metl", "roof": false},
	# 2. MEP, Ducts & Urban Utility
	"ductrun": {"label": "HVAC Duct Stack", "cat": "util", "wall": "brkd", "roof": false},
	"piperack": {"label": "Utility Pipe Manifold", "cat": "util", "wall": "bloc", "roof": false},
	"meterbnk": {"label": "Meter & Conduit Bank", "cat": "util", "wall": "brkr", "roof": false},
	"extfan": {"label": "Hooded Exhaust Fan", "cat": "util", "wall": "metr", "roof": false},
	"scaffld": {"label": "Steel Scaffolding", "cat": "util", "wall": "conc", "roof": false},
	"cagefenc": {"label": "Chainlink Security Cage", "cat": "util", "wall": "bloc", "roof": false},
	"dumpcor": {"label": "Service Alley Corral", "cat": "util", "wall": "brkd", "roof": false},
	"ladder": {"label": "Caged Roof Ladder", "cat": "util", "wall": "metl", "roof": false},
	# 3. Sculpted Facade Accents
	"rosette": {"label": "Medallion Frieze", "cat": "accn", "wall": "stnw", "roof": false},
	"balust": {"label": "Stone Balustrade", "cat": "accn", "wall": "trvt", "roof": false},
	"corbel": {"label": "Bracketed Cornice", "cat": "accn", "wall": "brkr", "roof": false},
	"niche": {"label": "Arched Stone Niche", "cat": "accn", "wall": "plsc", "roof": false},
	"portico": {"label": "Glass Entry Vestibule", "cat": "accn", "wall": "stnw", "roof": false},
	"fancypl": {"label": "Pedestal Topiaries", "cat": "accn", "wall": "plsw", "roof": false},
	"lantern": {"label": "Carriage Lanterns", "cat": "accn", "wall": "brkd", "roof": false},
	"clockbr": {"label": "Bracket Street Clock", "cat": "accn", "wall": "brkr", "roof": false},
	# 4. Rooftop Skyline, Domes & Tech
	"satdish": {"label": "Satellite Dishes", "cat": "roof", "wall": "conp", "roof": true},
	"cellmast": {"label": "5G Antenna Mast", "cat": "roof", "wall": "conp", "roof": true},
	"cooltwr": {"label": "Cooling Tower", "cat": "roof", "wall": "conc", "roof": true},
	"skylt": {"label": "Pyramid Skylight", "cat": "roof", "wall": "stnw", "roof": true},
	"cupola": {"label": "Copper Dome Cupola", "cat": "roof", "wall": "brkr", "roof": true},
	"billrig": {"label": "Billboard Truss Rig", "cat": "roof", "wall": "conp", "roof": true},
	"penthse": {"label": "Glass Roof Pavilion", "cat": "roof", "wall": "conp", "roof": true},
	"helilgt": {"label": "Tall Exhaust Stacks", "cat": "roof", "wall": "metl", "roof": true},
}


static func all_models() -> PackedStringArray:
	var out := PackedStringArray()
	for id in PARTS.keys():
		out.append("kit_bld_a4_" + str(id))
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
			return {"ok": false, "models": written, "err": "Archetype v4 name too long: %s" % name_s}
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
		var nm := "kit_bld_a4_" + id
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
	var sb := _s("bkb_blk")
	var sw := _s("bkb_wht")
	var sr := _s("bkb_red")
	var sbl := _s("bkb_blu")
	var np := _s("neo_pnk")
	var nc := _s("neo_cyn")
	var ny := _s("neo_yel")
	var no := _s("neo_org")
	var pg := _s("pnt_gld")

	match id:
		# 1. CANOPIES & PROJECTIONS
		"glasscan":
			return [_m([
				_box(-1.85, 1.85, -1.65, -0.15, 2.38, 2.46, gls),
				_box(-1.88, 1.88, -1.68, -0.15, 2.36, 2.42, stl),
				BuildKitArch._beam(Vector3(-1.55, -0.15, 3.25), Vector3(-1.55, -1.45, 2.44), 0.025, 0.025, stl),
				BuildKitArch._beam(Vector3(1.55, -0.15, 3.25), Vector3(1.55, -1.45, 2.44), 0.025, 0.025, stl),
			]), false, 0.4]
		"sidewalk":
			return [_m([
				BuildKitArch._cyl(-1.75, -1.85, 0.0, 2.65, 0.07, 0.07, 8, irn),
				BuildKitArch._cyl(1.75, -1.85, 0.0, 2.65, 0.07, 0.07, 8, irn),
				_box(-1.95, 1.95, -2.05, -0.15, 2.65, 2.85, irn),
				_box(-1.98, 1.98, -2.08, -1.98, 2.85, 3.45, wod),
			]), false, 0.65]
		"bladeban":
			return [_m([
				_box(-1.45, -1.38, -0.75, -0.15, 2.75, 2.82, sb),
				_box(-1.45, -1.38, -0.75, -0.15, 0.95, 1.02, sb),
				_box(-1.44, -1.39, -0.72, -0.22, 1.02, 2.75, sr),
				_box(1.38, 1.45, -0.75, -0.15, 2.75, 2.82, sb),
				_box(1.38, 1.45, -0.75, -0.15, 0.95, 1.02, sb),
				_box(1.39, 1.44, -0.72, -0.22, 1.02, 2.75, sbl),
			]), true, 0.55]
		"flagrack":
			return [_m([
				BuildKitArch._beam(Vector3(-1.1, -0.15, 2.2), Vector3(-1.1, -1.25, 3.3), 0.025, 0.025, sw),
				BuildKitArch._beam(Vector3(0.0, -0.15, 2.2), Vector3(0.0, -1.25, 3.3), 0.025, 0.025, sw),
				BuildKitArch._beam(Vector3(1.1, -0.15, 2.2), Vector3(1.1, -1.25, 3.3), 0.025, 0.025, sw),
				_box(-1.12, -1.08, -1.22, -0.68, 2.65, 3.18, sr),
				_box(-0.02, 0.02, -1.22, -0.68, 2.65, 3.18, sbl),
				_box(1.08, 1.12, -1.22, -0.68, 2.65, 3.18, ny),
			]), true, 0.65]
		"glassbal":
			return [_m([
				_box(-1.9, 1.9, -1.45, -0.15, 0.0, 0.16, cnc),
				_box(-1.9, 1.9, -1.44, -1.38, 0.16, 1.05, gls),
				_box(-1.9, 1.9, -1.46, -1.36, 1.04, 1.10, stl),
			]), false, 0.45]
		"trellis":
			var tr_p: Array = []
			for x in [-1.5, -0.75, 0.0, 0.75, 1.5]:
				tr_p.append(_box(float(x) - 0.02, float(x) + 0.02, -0.22, -0.15, 0.2, 3.4, irn))
			for z in [0.6, 1.4, 2.2, 3.0]:
				tr_p.append(_box(-1.6, 1.6, -0.22, -0.15, float(z) - 0.02, float(z) + 0.02, irn))
			tr_p.append(_box(-1.35, -0.35, -0.26, -0.16, 0.4, 2.8, fol))
			tr_p.append(_box(0.25, 1.4, -0.26, -0.16, 0.9, 3.2, fol))
			return [_m(tr_p), false, 0.75]
		"extelev":
			return [_m([
				_box(-1.15, 1.15, -1.75, -0.15, 0.0, 0.15, stl),
				_box(-1.15, -1.03, -1.75, -1.63, 0.0, 3.85, stl),
				_box(1.03, 1.15, -1.75, -1.63, 0.0, 3.85, stl),
				_box(-1.05, 1.05, -1.68, -0.25, 0.15, 3.75, gls),
			]), false, 0.45]
		"catwalk":
			return [_m([
				_box(-1.95, 1.95, -1.25, -0.15, 0.0, 0.12, irn),
				BuildKitArch._railing_x(-1.95, 1.95, -1.20, 0.12, "irn"),
				BuildKitArch._beam(Vector3(-1.6, -0.15, -0.65), Vector3(-1.6, -1.15, 0.0), 0.05, 0.05, irn),
				BuildKitArch._beam(Vector3(1.6, -0.15, -0.65), Vector3(1.6, -1.15, 0.0), 0.05, 0.05, irn),
			]), false, 0.55]

		# 2. MEP & URBAN UTILITY
		"ductrun":
			return [_m([
				_box(-0.45, 0.45, -0.75, -0.15, 0.4, 3.8, stl),
				_box(-0.55, 0.55, -0.82, -0.15, 2.2, 2.35, irn),
				_box(-0.55, 0.55, -0.85, -0.15, 3.4, 3.9, stl),
			]), false, 0.5]
		"piperack":
			var pp_r: Array = []
			for px in [-0.9, -0.3, 0.3, 0.9]:
				pp_r.append(BuildKitArch._cyl(float(px), -0.32, 0.0, 3.8, 0.06, 0.06, 8, stl))
			for pz in [0.8, 2.0, 3.2]:
				pp_r.append(_box(-1.15, 1.15, -0.40, -0.15, float(pz) - 0.04, float(pz) + 0.04, irn))
			return [_m(pp_r), false, 0.5]
		"meterbnk":
			var mb: Array = [_box(-1.4, 1.4, -0.32, -0.15, 0.75, 1.95, irn)]
			for mx in [-0.9, -0.3, 0.3, 0.9]:
				mb.append(_box(float(mx) - 0.18, float(mx) + 0.18, -0.38, -0.30, 0.95, 1.65, stl))
				mb.append(BuildKitArch._cyl(float(mx), -0.24, 1.95, 3.6, 0.03, 0.03, 8, stl))
			return [_m(mb), false, 0.55]
		"extfan":
			return [_m([
				_box(-0.95, 0.95, -0.65, -0.15, 1.25, 2.85, stl),
				_box(-0.78, 0.78, -0.72, -0.62, 1.42, 2.68, rib),
				BuildKitArch._ext_yz(-0.95, 0.95, [Vector2(-0.85, 2.55), Vector2(-0.15, 2.95), Vector2(-0.15, 3.05), Vector2(-0.85, 2.65)], irn),
			]), false, 0.5]
		"scaffld":
			var sc: Array = []
			for sx in [-1.8, 0.0, 1.8]:
				for sy in [-1.25, -0.25]:
					sc.append(BuildKitArch._cyl(float(sx), float(sy), 0.0, 3.8, 0.04, 0.04, 8, irn))
			for sz in [1.8, 3.5]:
				sc.append(_box(-1.85, 1.85, -1.25, -0.25, float(sz), float(sz) + 0.08, wod))
				sc.append(_box(-1.85, 1.85, -1.28, -1.22, float(sz) + 0.85, float(sz) + 0.92, irn))
			return [_m(sc), false, 0.65]
		"cagefenc":
			var cf: Array = [
				_box(-1.85, 1.85, -1.45, -1.35, 0.0, 2.25, rib),
				_box(-1.85, -1.75, -1.45, -0.15, 0.0, 2.25, rib),
				_box(1.75, 1.85, -1.45, -0.15, 0.0, 2.25, rib),
			]
			for cx in [-1.8, 0.0, 1.8]:
				cf.append(BuildKitArch._cyl(float(cx), -1.40, 0.0, 2.45, 0.04, 0.04, 8, stl))
			return [_m(cf), false, 0.55]
		"dumpcor":
			return [_m([
				_box(-1.65, 1.65, -1.65, -1.52, 0.0, 1.45, drk),
				_box(-1.65, -1.52, -1.65, -0.15, 0.0, 1.45, drk),
				_box(1.52, 1.65, -1.65, -0.15, 0.0, 1.45, drk),
				BuildKitArch._cyl(-1.75, -1.75, 0.0, 1.1, 0.07, 0.07, 8, ter),
				BuildKitArch._cyl(1.75, -1.75, 0.0, 1.1, 0.07, 0.07, 8, ter),
			]), false, 0.7]
		"ladder":
			var ld: Array = [
				_box(-0.28, -0.22, -0.45, -0.38, 0.0, 4.1, irn),
				_box(0.22, 0.28, -0.45, -0.38, 0.0, 4.1, irn),
			]
			for rz in range(1, 13):
				ld.append(_box(-0.24, 0.24, -0.43, -0.39, float(rz) * 0.32, float(rz) * 0.32 + 0.03, irn))
			for hz in [2.2, 2.9, 3.6]:
				ld.append(_box(-0.42, 0.42, -0.95, -0.42, float(hz), float(hz) + 0.04, irn))
			return [_m(ld), false, 0.5]

		# 3. SCULPTED FACADE ACCENTS
		"rosette":
			var rs: Array = [_box(-1.95, 1.95, -0.42, -0.15, 3.25, 3.68, stn)]
			for rx in [-1.5, -0.75, 0.0, 0.75, 1.5]:
				rs.append(BuildKitArch._cyl(float(rx), -0.44, 3.38, 3.56, 0.16, 0.16, 10, stn))
			return [_m(rs), false, 0.82]
		"balust":
			var bl: Array = [
				_box(-1.95, 1.95, -0.38, -0.15, 0.0, 0.18, stn),
				_box(-1.95, 1.95, -0.38, -0.15, 0.85, 1.02, stn),
			]
			for bx in [-1.6, -1.2, -0.8, -0.4, 0.0, 0.4, 0.8, 1.2, 1.6]:
				bl.append(BuildKitArch._cyl(float(bx), -0.26, 0.18, 0.85, 0.07, 0.05, 8, stn))
			return [_m(bl), false, 0.82]
		"corbel":
			var cb: Array = [_box(-1.95, 1.95, -0.68, -0.15, 3.45, 3.85, stn)]
			for cx in [-1.5, -0.75, 0.0, 0.75, 1.5]:
				cb.append(_box(float(cx) - 0.10, float(cx) + 0.10, -0.58, -0.15, 2.95, 3.45, stn))
			return [_m(cb), false, 0.82]
		"niche":
			return [_m([
				_box(-0.95, -0.65, -0.38, -0.15, 0.65, 2.85, stn),
				_box(0.65, 0.95, -0.38, -0.15, 0.65, 2.85, stn),
				_box(-1.05, 1.05, -0.45, -0.15, 2.85, 3.15, stn),
				_box(-0.65, 0.65, -0.22, -0.155, 0.65, 2.85, drk),
				_box(-0.45, 0.45, -0.55, -0.15, 0.0, 0.95, stn),
			]), false, 0.82]
		"portico":
			return [_m([
				_box(-1.35, -1.18, -1.25, -0.15, 0.0, 2.65, irn),
				_box(1.18, 1.35, -1.25, -0.15, 0.0, 2.65, irn),
				_box(-1.45, 1.45, -1.35, -0.15, 2.65, 2.95, irn),
				_box(-1.18, 1.18, -1.25, -1.18, 0.0, 2.65, gls),
			]), false, 0.5]
		"fancypl":
			return [_m([
				_box(-1.65, -1.05, -0.75, -0.15, 0.0, 0.75, stn),
				_box(1.05, 1.65, -0.75, -0.15, 0.0, 0.75, stn),
				BuildKitArch._cyl(-1.35, -0.45, 0.75, 1.75, 0.28, 0.08, 10, fol),
				BuildKitArch._cyl(1.35, -0.45, 0.75, 1.75, 0.28, 0.08, 10, fol),
			]), false, 0.8]
		"lantern":
			return [_m([
				_box(-1.25, -1.15, -0.45, -0.15, 1.85, 1.92, sb),
				_box(-1.32, -1.08, -0.52, -0.28, 1.52, 1.85, no),
				_box(1.15, 1.25, -0.45, -0.15, 1.85, 1.92, sb),
				_box(1.08, 1.32, -0.52, -0.28, 1.52, 1.85, no),
			]), true, 0.35]
		"clockbr":
			return [_m([
				_box(-0.08, 0.08, -0.95, -0.15, 2.45, 2.58, irn),
				_box(-0.14, 0.14, -1.25, -0.55, 2.10, 2.80, drk),
				_box(-0.16, 0.16, -1.15, -0.65, 2.20, 2.70, fwht),
			]), false, 0.55]

		# 4. ROOFTOP SKYLINE, DOMES & TECH
		"satdish":
			return [_m([
				BuildKitArch._cyl(-1.1, 0.0, 0.0, 0.95, 0.08, 0.08, 8, irn),
				BuildKitArch._cyl(-1.1, -0.15, 0.85, 1.35, 0.65, 0.12, 12, wht),
				BuildKitArch._cyl(1.1, 0.0, 0.0, 0.95, 0.08, 0.08, 8, irn),
				BuildKitArch._cyl(1.1, -0.15, 0.85, 1.35, 0.65, 0.12, 12, wht),
			]), false, 0.65]
		"cellmast":
			return [_m([
				_box(-0.55, 0.55, -0.55, 0.55, 0.0, 0.45, sb),
				BuildKitArch._cyl(0.0, 0.0, 0.45, 4.45, 0.14, 0.06, 8, sw),
				_box(-0.45, 0.45, -0.12, 0.12, 3.6, 4.15, sr),
				_box(-0.10, 0.10, -0.10, 0.10, 4.45, 4.75, np),
			]), true, 0.45]
		"cooltwr":
			return [_m([
				_box(-1.55, 1.55, -1.25, 1.25, 0.0, 2.15, stl),
				_box(-1.45, 1.45, -1.28, 1.28, 0.4, 1.75, rib),
				BuildKitArch._cyl(0.0, 0.0, 2.15, 2.65, 0.95, 1.05, 12, irn),
			]), false, 0.55]
		"skylt":
			return [_m([
				_box(-1.75, 1.75, -1.75, 1.75, 0.0, 0.25, fwht),
				BuildKitArch._cyl(0.0, 0.0, 0.25, 1.55, 2.25, 0.08, 4, gls),
			]), false, 0.35]
		"cupola":
			return [_m([
				_box(-1.25, 1.25, -1.25, 1.25, 0.0, 1.45, stn),
				_box(-0.95, 0.95, -1.28, 1.28, 0.35, 1.15, gls),
				BuildKitArch._cyl(0.0, 0.0, 1.45, 2.75, 1.15, 0.12, 8, cop),
				BuildKitArch._cyl(0.0, 0.0, 2.75, 3.45, 0.05, 0.02, 8, cop),
			]), false, 0.68]
		"billrig":
			return [_m([
				_box(-1.85, -1.72, -0.1, 0.1, 0.0, 2.8, sb),
				_box(1.72, 1.85, -0.1, 0.1, 0.0, 2.8, sb),
				_box(-1.95, 1.95, -0.22, -0.05, 1.05, 2.75, sw),
				_box(-1.98, 1.98, -0.25, -0.18, 2.68, 2.78, nc),
				_box(-1.98, 1.98, -0.25, -0.18, 1.02, 1.12, nc),
				_box(-1.95, 1.95, -0.85, -0.15, 0.85, 0.95, sb),
			]), true, 0.35]
		"penthse":
			return [_m([
				_box(-1.85, 1.85, -1.65, 1.65, 0.0, 0.18, cnc),
				_box(-1.75, 1.75, -1.55, 1.55, 0.18, 2.55, gls),
				_box(-1.95, 1.95, -1.85, 1.85, 2.55, 2.82, irn),
			]), false, 0.45]
		"helilgt":
			return [_m([
				BuildKitArch._cyl(-0.95, 0.0, 0.0, 3.95, 0.24, 0.24, 10, stl),
				BuildKitArch._cyl(0.95, 0.0, 0.0, 3.95, 0.24, 0.24, 10, stl),
				_box(-1.35, 1.35, -0.28, 0.28, 1.85, 2.02, irn),
			]), false, 0.5]

	return [_box(-1.0, 1.0, -0.25, -0.15, 0.0, 2.0, stn), false, 0.8]
