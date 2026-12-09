## Building Archetype Kit v3 (`ext_arch_v3`): 64 additional architectural treatments
## organized into 8 categories x 8 styles (Commercial, Hospitality, Civic, Residential,
## Modern, Industrial, Cultural, Streetscape & Rooftop).
class_name BuildKitArchetypesV3
extends RefCounted

const CATEGORIES := [
	["comm", "Commercial & Retail"],
	["hosp", "Hospitality & Nightlife"],
	["civc", "Civic & Heritage"],
	["resd", "Residential & Townhouse"],
	["modn", "Modern & Futuristic"],
	["inds", "Industrial & Maritime"],
	["cult", "Cultural & Regional"],
	["strt", "Streetscape & Rooftop"],
]

const ARCHETYPES := {
	# 1. Commercial & Retail
	"bakery": {"label": "Patisserie", "cat": "comm", "wall": "plsc", "roof": false},
	"barber": {"label": "Barber Shop", "cat": "comm", "wall": "brkr", "roof": false},
	"pharmacy": {"label": "Pharmacy", "cat": "comm", "wall": "tile", "roof": false},
	"cinema": {"label": "Movie Theater", "cat": "comm", "wall": "plsd", "roof": false},
	"arcade": {"label": "Neon Arcade", "cat": "comm", "wall": "plsd", "roof": false},
	"pawn": {"label": "Pawn & Loan", "cat": "comm", "wall": "brkd", "roof": false},
	"laundro": {"label": "Laundromat", "cat": "comm", "wall": "plsb", "roof": false},
	"florist": {"label": "Corner Florist", "cat": "comm", "wall": "sage", "roof": false},
	# 2. Hospitality & Nightlife
	"nightclub": {"label": "VIP Nightclub", "cat": "hosp", "wall": "plsd", "roof": false},
	"jazz": {"label": "Jazz Lounge", "cat": "hosp", "wall": "brkd", "roof": false},
	"tiki": {"label": "Tiki Bar", "cat": "hosp", "wall": "wdhr", "roof": false},
	"skybar": {"label": "Sky Lounge", "cat": "hosp", "wall": "conc", "roof": false},
	"pub": {"label": "Corner Pub", "cat": "hosp", "wall": "brkr", "roof": false},
	"pizzeria": {"label": "Brick Oven Pizzeria", "cat": "hosp", "wall": "terc", "roof": false},
	"sushi": {"label": "Izakaya / Sushi", "cat": "hosp", "wall": "wddk", "roof": false},
	"porte": {"label": "Hotel Porte-Cochere", "cat": "hosp", "wall": "stnw", "roof": false},
	# 3. Civic & Heritage
	"bank": {"label": "Neoclassical Bank", "cat": "civc", "wall": "stnw", "roof": false},
	"court": {"label": "Courthouse Portico", "cat": "civc", "wall": "trvt", "roof": false},
	"library": {"label": "Carnegie Library", "cat": "civc", "wall": "stnw", "roof": false},
	"firehouse": {"label": "Historic Firehouse", "cat": "civc", "wall": "brkr", "roof": false},
	"postoff": {"label": "Art Moderne Post", "cat": "civc", "wall": "stnw", "roof": false},
	"museum": {"label": "Modern Art Museum", "cat": "civc", "wall": "plsw", "roof": false},
	"clock": {"label": "Civic Clock Facade", "cat": "civc", "wall": "brkr", "roof": false},
	"chapel": {"label": "Gothic Chapel", "cat": "civc", "wall": "stnc", "roof": false},
	# 4. Residential & Townhouse
	"victorian": {"label": "Victorian Porch", "cat": "resd", "wall": "plsp", "roof": false},
	"brownst": {"label": "NY Brownstone", "cat": "resd", "wall": "stnb", "roof": false},
	"craftsm": {"label": "Craftsman Bungalow", "cat": "resd", "wall": "wood", "roof": false},
	"tudor": {"label": "Tudor Half-Timber", "cat": "resd", "wall": "plsc", "roof": false},
	"colonial": {"label": "Colonial Georgian", "cat": "resd", "wall": "brkr", "roof": false},
	"ranch": {"label": "Mid-Century Ranch", "cat": "resd", "wall": "plsc", "roof": false},
	"chalet": {"label": "Alpine Chalet", "cat": "resd", "wall": "wdhr", "roof": false},
	"adobe": {"label": "Pueblo Adobe", "cat": "resd", "wall": "ochr", "roof": false},
	# 5. Modern & Futuristic
	"diagrid": {"label": "Diagrid Skyscraper", "cat": "modn", "wall": "cglb", "roof": false},
	"cyber": {"label": "Cyberpunk Tower", "cat": "modn", "wall": "plsd", "roof": false},
	"minimal": {"label": "Minimalist White", "cat": "modn", "wall": "plsw", "roof": false},
	"biophil": {"label": "Biophilic Green", "cat": "modn", "wall": "conc", "roof": false},
	"kinetic": {"label": "Kinetic Louvers", "cat": "modn", "wall": "cglk", "roof": false},
	"cantilv": {"label": "Cantilevered Pod", "cat": "modn", "wall": "conp", "roof": false},
	"coppmod": {"label": "Patina Copper", "cat": "modn", "wall": "copr", "roof": false},
	"neonoff": {"label": "Retro-Futurist", "cat": "modn", "wall": "plsw", "roof": false},
	# 6. Industrial & Maritime
	"hangar": {"label": "Aircraft Hangar", "cat": "inds", "wall": "metl", "roof": false},
	"foundry": {"label": "Steel Foundry", "cat": "inds", "wall": "brkd", "roof": false},
	"autoshop": {"label": "Auto Repair", "cat": "inds", "wall": "bloc", "roof": false},
	"gascan": {"label": "Service Canopy", "cat": "inds", "wall": "plsw", "roof": false},
	"boathse": {"label": "Marina Boathouse", "cat": "inds", "wall": "sidw", "roof": false},
	"silo": {"label": "Brewery / Silo", "cat": "inds", "wall": "metr", "roof": false},
	"substat": {"label": "Power Substation", "cat": "inds", "wall": "conc", "roof": false},
	"coldstr": {"label": "Cold Storage", "cat": "inds", "wall": "metl", "roof": false},
	# 7. Cultural & Regional
	"machiya": {"label": "Japanese Machiya", "cat": "cult", "wall": "wddk", "roof": false},
	"pagoda": {"label": "East Asian Pavilion", "cat": "cult", "wall": "plsc", "roof": false},
	"riad": {"label": "Moroccan Riad", "cat": "cult", "wall": "terc", "roof": false},
	"greek": {"label": "Cycladic White", "cat": "cult", "wall": "plsw", "roof": false},
	"nordic": {"label": "Nordic Timber", "cat": "cult", "wall": "wddk", "roof": false},
	"havana": {"label": "Old Havana", "cat": "cult", "wall": "plsm", "roof": false},
	"bavaria": {"label": "Bavarian Facade", "cat": "cult", "wall": "plsc", "roof": false},
	"nouveau": {"label": "Art Nouveau", "cat": "cult", "wall": "stnw", "roof": false},
	# 8. Streetscape & Rooftop
	"metro": {"label": "Subway Entrance", "cat": "strt", "wall": "conc", "roof": false},
	"busshel": {"label": "Transit Arcade", "cat": "strt", "wall": "conp", "roof": false},
	"driveth": {"label": "Drive-Thru Booth", "cat": "strt", "wall": "plsw", "roof": false},
	"atmalc": {"label": "ATM Vestibule", "cat": "strt", "wall": "stns", "roof": false},
	"grnhse": {"label": "Glass Conservatory", "cat": "strt", "wall": "brkr", "roof": false},
	"helipad": {"label": "Rooftop Helipad", "cat": "strt", "wall": "conp", "roof": true},
	"wtower": {"label": "NYC Water Tower", "cat": "strt", "wall": "brkr", "roof": true},
	"solarr": {"label": "Solar & Skylight", "cat": "strt", "wall": "conp", "roof": true},
}


static func all_models() -> PackedStringArray:
	var out := PackedStringArray()
	for id in ARCHETYPES.keys():
		out.append("kit_bld_a3_" + str(id))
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
			return {"ok": false, "models": written, "err": "Archetype v3 name too long: %s" % name_s}
		var e := RoomCreator.write_glb(dir.path_join(name_s + ".glb"), spec[0], spec[1], name_s, float(spec[2]), false)
		if e != OK:
			return {"ok": false, "models": written, "err": "Could not write %s.glb (%s)" % [name_s, error_string(e)]}
		written.append(name_s)
	return {"ok": true, "models": written, "err": ""}


static func _d(key: String) -> Array:
	return BuildKitExtTex.detail_region(key)


static func _s(key: String) -> Array:
	return BuildKitExtTex.sign_region(key)


static func _box(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, reg: Array) -> Dictionary:
	return BuildKitExtTex.ext_box_all(x0, x1, y0, y1, z0, z1, reg)


static func _m(parts: Array) -> Dictionary:
	return RoomCreator.merge_meshes(parts)


static func catalog(atlases: Dictionary, with_mesh: bool) -> Dictionary:
	var out := {}
	var detail: PackedByteArray = atlases.get("detail", PackedByteArray()) if with_mesh else PackedByteArray()
	var sign: PackedByteArray = atlases.get("sign", PackedByteArray()) if with_mesh else PackedByteArray()
	for id_v in ARCHETYPES.keys():
		var id := str(id_v)
		var nm := "kit_bld_a3_" + id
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
	var fblk := _d("frm_blk")
	var slt := _d("rof_slt")
	var rter := _d("rof_ter")
	var cop := _d("rof_cop")
	var thc := _d("rof_thc")
	var rws := _d("awn_rws")
	var gws := _d("awn_gws")
	var bws := _d("awn_bws")
	var awb := _d("awn_blk")
	var sht_g := _d("sht_grn")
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
	var pg := _s("pnt_gld")

	match id:
		# 1. COMMERCIAL
		"bakery":
			return [_m([
				_box(-1.6, 1.6, -0.22, -0.15, 0.0, 0.72, wod),
				_box(-1.65, 1.65, -0.45, -0.15, 0.72, 0.82, stn),
				_box(-1.55, 1.55, -0.18, -0.155, 0.82, 2.35, gls),
				_box(-1.6, -1.48, -0.24, -0.15, 0.82, 2.45, fwht),
				_box(1.48, 1.6, -0.24, -0.15, 0.82, 2.45, fwht),
				_box(-0.06, 0.06, -0.24, -0.15, 0.82, 2.45, fwht),
				BuildKitArch._ext_yz(-1.75, 1.75, [Vector2(-1.3, 2.25), Vector2(-0.15, 2.78), Vector2(-0.15, 2.86), Vector2(-1.3, 2.33)], bws),
				_box(-1.75, 1.75, -1.32, -1.26, 2.10, 2.28, bws),
			]), false, 0.72]
		"barber":
			return [_m([
				_box(-1.7, 1.7, -0.20, -0.15, 0.0, 0.75, fblk),
				_box(-1.6, 1.6, -0.18, -0.155, 0.75, 2.45, gls),
				_box(-1.7, 1.7, -0.24, -0.15, 2.45, 2.90, drk),
				BuildKitArch._cyl(-1.82, -0.28, 0.65, 2.15, 0.09, 0.09, 10, rws),
				BuildKitArch._cyl(1.82, -0.28, 0.65, 2.15, 0.09, 0.09, 10, rws),
				_box(-1.92, -1.72, -0.34, -0.15, 0.58, 0.65, stl),
				_box(1.72, 1.92, -0.34, -0.15, 0.58, 0.65, stl),
				_box(-1.92, -1.72, -0.34, -0.15, 2.15, 2.22, stl),
				_box(1.72, 1.92, -0.34, -0.15, 2.15, 2.22, stl),
			]), false, 0.55]
		"pharmacy":
			return [_m([
				_box(-1.8, 1.8, -0.20, -0.15, 0.0, 0.80, sb),
				_box(-1.7, 1.7, -0.24, -0.15, 2.45, 3.05, sw),
				# Glowing green cross sign
				_box(-1.45, -1.15, -0.36, -0.18, 2.55, 3.35, ng),
				_box(-1.68, -0.92, -0.36, -0.18, 2.82, 3.08, ng),
				_box(1.15, 1.45, -0.36, -0.18, 2.55, 3.35, ng),
				_box(0.92, 1.68, -0.36, -0.18, 2.82, 3.08, ng),
				_box(-1.6, 1.6, -0.18, -0.155, 0.80, 2.45, sb),
			]), true, 0.35]
		"cinema":
			return [_m([
				_box(-1.9, 1.9, -0.22, -0.15, 0.0, 2.40, sb),
				_box(-1.55, -0.75, -0.26, -0.18, 0.85, 2.05, ny),
				_box(0.75, 1.55, -0.26, -0.18, 0.85, 2.05, ny),
				# V-shaped projecting marquee
				BuildKitArch._beam(Vector3(-1.9, -0.15, 2.85), Vector3(0.0, -1.95, 2.85), 0.16, 0.38, sb),
				BuildKitArch._beam(Vector3(1.9, -0.15, 2.85), Vector3(0.0, -1.95, 2.85), 0.16, 0.38, sb),
				BuildKitArch._beam(Vector3(-1.92, -0.15, 3.22), Vector3(0.0, -2.0, 3.22), 0.05, 0.05, np),
				BuildKitArch._beam(Vector3(1.92, -0.15, 3.22), Vector3(0.0, -2.0, 3.22), 0.05, 0.05, np),
				BuildKitArch._beam(Vector3(-1.92, -0.15, 2.48), Vector3(0.0, -2.0, 2.48), 0.05, 0.05, nc),
				BuildKitArch._beam(Vector3(1.92, -0.15, 2.48), Vector3(0.0, -2.0, 2.48), 0.05, 0.05, nc),
			]), true, 0.35]
		"arcade":
			return [_m([
				_box(-1.85, 1.85, -0.20, -0.15, 0.0, 3.10, sb),
				_box(-1.75, -1.62, -0.32, -0.18, 0.2, 3.0, nc),
				_box(1.62, 1.75, -0.32, -0.18, 0.2, 3.0, np),
				_box(-1.8, 1.8, -0.95, -0.15, 2.55, 2.85, sb),
				_box(-1.82, 1.82, -0.98, -0.88, 2.65, 2.75, np),
				_box(-1.4, 1.4, -0.24, -0.18, 1.85, 2.25, nc),
			]), true, 0.35]
		"pawn":
			return [_m([
				_box(-1.8, 1.8, -0.22, -0.15, 0.0, 0.72, drk),
				_box(-1.7, 1.7, -0.18, -0.155, 0.72, 2.38, gls),
				_box(-1.8, 1.8, -0.28, -0.15, 2.38, 2.95, ter),
			] + _bars(-1.65, 1.65, -0.24, 0.72, 2.38, 0.22, irn)), false, 0.65]
		"laundro":
			return [_m([
				_box(-1.85, 1.85, -0.22, -0.15, 0.0, 0.85, rib),
				_box(-1.85, 1.85, -0.24, -0.15, 2.45, 2.85, fwht),
				_box(-1.75, 1.75, -0.18, -0.155, 0.85, 2.45, gls),
			] + _porthole_frames([-1.15, 0.0, 1.15], 1.65, 0.44, fwht)), false, 0.55]
		"florist":
			return [_m([
				_box(-1.7, 1.7, -0.18, -0.155, 0.6, 2.35, gls),
				BuildKitArch._ext_yz(-1.85, 1.85, [Vector2(-1.35, 2.20), Vector2(-0.15, 2.75), Vector2(-0.15, 2.82), Vector2(-1.35, 2.27)], gws),
				_box(-1.85, 1.85, -1.38, -1.32, 2.05, 2.22, gws),
				_box(-1.75, 1.75, -0.95, -0.18, 0.0, 0.38, wod),
				_box(-1.65, 1.65, -0.88, -0.24, 0.38, 0.78, fol),
				_box(-1.75, 1.75, -0.58, -0.18, 0.38, 0.68, wod),
				_box(-1.65, 1.65, -0.52, -0.22, 0.68, 1.05, fol),
			]), false, 0.78]

		# 2. HOSPITALITY
		"nightclub":
			return [_m([
				_box(-1.9, 1.9, -0.24, -0.15, 0.0, 3.4, sb),
				_box(-1.4, -1.25, -0.32, -0.20, 0.1, 3.2, np),
				_box(1.25, 1.4, -0.32, -0.20, 0.1, 3.2, nc),
				_box(-1.3, 1.3, -1.25, -0.15, 2.45, 2.75, sb),
				_box(-1.32, 1.32, -1.28, -1.18, 2.52, 2.66, np),
				BuildKitArch._cyl(-1.05, -1.55, 0.0, 0.92, 0.04, 0.04, 8, pg),
				BuildKitArch._cyl(1.05, -1.55, 0.0, 0.92, 0.04, 0.04, 8, pg),
				_box(-1.05, 1.05, -1.58, -1.52, 0.72, 0.78, sr),
			]), true, 0.35]
		"jazz":
			return [_m([
				_box(-1.6, 1.6, -0.22, -0.15, 0.0, 2.8, sb),
				_box(-1.3, 1.3, -0.26, -0.15, 2.25, 2.65, pg),
				_box(-1.2, 1.2, -1.15, -0.15, 2.25, 2.48, sb),
				_box(-1.22, 1.22, -1.18, -1.10, 2.30, 2.42, ny),
				_box(-1.55, -1.35, -0.32, -0.20, 1.45, 1.85, ny),
				_box(1.35, 1.55, -0.32, -0.20, 1.45, 1.85, ny),
			]), true, 0.4]
		"tiki":
			return [_m([
				BuildKitArch._cyl(-1.65, -1.25, 0.0, 2.25, 0.09, 0.09, 8, wod),
				BuildKitArch._cyl(1.65, -1.25, 0.0, 2.25, 0.09, 0.09, 8, wod),
				BuildKitArch._ext_yz(-1.95, 1.95, [Vector2(-1.65, 2.15), Vector2(-0.15, 2.95), Vector2(-0.15, 3.12), Vector2(-1.65, 2.32)], thc),
				_box(-1.85, 1.85, -1.55, -1.45, 1.95, 2.22, wod),
				_box(-1.7, 1.7, -0.22, -0.15, 0.0, 0.95, wod),
			]), false, 0.8]
		"skybar":
			return [_m([
				_box(-1.9, 1.9, -1.45, -0.15, 0.0, 0.14, cnc),
				_box(-1.9, 1.9, -1.42, -1.38, 0.14, 1.05, gls),
				_box(-1.9, 1.9, -1.44, -1.36, 1.02, 1.08, stl),
				_box(-1.3, 1.3, -1.05, -0.55, 0.14, 0.98, wod),
				_box(-1.85, 1.85, -1.45, -0.15, 2.85, 3.05, wod),
			]), false, 0.65]
		"pub":
			return [_m([
				_box(-1.8, 1.8, -0.22, -0.15, 0.0, 0.95, wod),
				_box(-1.7, 1.7, -0.18, -0.155, 0.95, 2.45, gls),
				_box(-1.8, 1.8, -0.24, -0.15, 2.45, 2.75, wod),
				_box(-0.04, 0.04, -0.24, -0.15, 0.95, 2.45, wod),
				_box(-1.8, 1.8, -0.24, -0.15, 1.65, 1.72, wod),
				_box(1.55, 1.65, -0.95, -0.15, 2.65, 2.72, irn),
				_box(1.56, 1.64, -0.88, -0.28, 2.05, 2.62, wod),
			]), false, 0.72]
		"pizzeria":
			return [_m([
				_box(-1.75, 1.75, -0.24, -0.15, 0.0, 2.35, stn),
				_box(-1.45, 1.45, -0.18, -0.155, 0.65, 2.15, gls),
				BuildKitArch._ext_yz(-1.85, 1.85, [Vector2(-1.4, 2.25), Vector2(-0.15, 2.78), Vector2(-0.15, 2.86), Vector2(-1.4, 2.33)], rws),
				_box(-1.85, 1.85, -1.42, -1.36, 2.10, 2.28, rws),
			]), false, 0.78]
		"sushi":
			return [_m([
				_box(-1.8, 1.8, -0.20, -0.15, 0.0, 0.85, drk),
				BuildKitArch._ext_yz(-1.9, 1.9, [Vector2(-0.95, 2.18), Vector2(-0.15, 2.65), Vector2(-0.15, 2.74), Vector2(-0.95, 2.27)], slt),
			] + _slats(-1.65, 1.65, -0.24, 0.85, 2.20, 0.16, wod)), false, 0.72]
		"porte":
			return [_m([
				_box(-1.85, -1.45, -2.25, -1.85, 0.0, 2.85, stn),
				_box(1.45, 1.85, -2.25, -1.85, 0.0, 2.85, stn),
				_box(-1.95, 1.95, -2.35, -0.15, 2.75, 3.05, irn),
				_box(-1.75, 1.75, -2.15, -0.25, 2.82, 2.95, gls),
			]), false, 0.65]

		# 3. CIVIC
		"bank":
			return [_m([
				_box(-1.9, -1.55, -0.34, -0.15, 0.0, 3.45, stn),
				_box(1.55, 1.9, -0.34, -0.15, 0.0, 3.45, stn),
				_box(-0.22, 0.22, -0.34, -0.15, 0.0, 3.45, stn),
				_box(-1.55, 1.55, -0.18, -0.155, 0.65, 2.75, gls),
				_box(-1.95, 1.95, -0.42, -0.15, 3.35, 3.72, stn),
			] + _bars(-1.45, 1.45, -0.24, 0.65, 2.75, 0.24, irn)), false, 0.8]
		"court":
			return [_m([
				_box(-1.95, 1.95, -1.85, -0.15, 0.0, 0.45, stn),
				BuildKitArch._cyl(-1.45, -1.45, 0.45, 3.35, 0.22, 0.19, 12, stn),
				BuildKitArch._cyl(1.45, -1.45, 0.45, 3.35, 0.22, 0.19, 12, stn),
				_box(-1.95, 1.95, -1.85, -0.15, 3.35, 3.85, stn),
			]), false, 0.85]
		"library":
			return [_m([
				_box(-1.85, 1.85, -0.24, -0.15, 0.0, 0.65, stn),
				_box(-1.85, 1.85, -0.28, -0.15, 2.85, 3.25, stn),
				_box(-1.6, -0.7, -0.18, -0.155, 0.85, 2.65, gls),
				_box(-0.45, 0.45, -0.18, -0.155, 0.85, 2.65, gls),
				_box(0.7, 1.6, -0.18, -0.155, 0.85, 2.65, gls),
				_box(-1.68, -0.62, -0.24, -0.15, 2.55, 2.75, stn),
				_box(-0.53, 0.53, -0.24, -0.15, 2.55, 2.75, stn),
				_box(0.62, 1.68, -0.24, -0.15, 2.55, 2.75, stn),
			]), false, 0.82]
		"firehouse":
			return [_m([
				_box(-1.8, 1.8, -0.26, -0.15, 2.45, 2.78, stn),
				_box(-1.65, -1.48, -0.22, -0.15, 0.0, 2.45, ter),
				_box(1.48, 1.65, -0.22, -0.15, 0.0, 2.45, ter),
				_box(-1.48, 1.48, -0.18, -0.155, 0.0, 2.45, rib),
				_box(-0.22, 0.22, -0.32, -0.15, 2.42, 2.86, stn),
			]), false, 0.78]
		"postoff":
			return [_m([
				_box(-1.9, 1.9, -0.24, -0.15, 0.0, 0.55, stn),
				_box(-1.9, 1.9, -0.24, -0.15, 2.65, 3.15, stn),
				_box(-1.65, 1.65, -0.18, -0.155, 0.55, 2.65, gls),
			] + _bars(-1.55, 1.55, -0.22, 0.55, 2.65, 0.35, stl)), false, 0.75]
		"museum":
			return [_m([
				_box(-1.95, 1.95, -0.75, -0.15, 1.65, 3.65, wht),
				_box(-1.85, 1.85, -0.18, -0.155, 0.0, 1.65, gls),
				_box(-1.95, -1.78, -0.75, -0.15, 0.0, 1.65, wht),
			]), false, 0.82]
		"clock":
			return [_m([
				_box(-1.1, 1.1, -0.45, -0.15, 0.0, 3.85, stn),
				_box(-0.72, 0.72, -0.52, -0.42, 1.85, 3.25, fwht),
				_box(-0.04, 0.04, -0.56, -0.50, 2.55, 3.05, irn),
				_box(0.0, 0.45, -0.56, -0.50, 2.51, 2.59, irn),
				_box(-1.25, 1.25, -0.55, -0.15, 3.75, 4.05, stn),
			]), false, 0.82]
		"chapel":
			return [_m([
				_box(-1.85, -1.55, -0.55, -0.15, 0.0, 3.4, stn),
				_box(1.55, 1.85, -0.55, -0.15, 0.0, 3.4, stn),
				_box(-1.2, -0.5, -0.18, -0.155, 0.5, 2.8, gls),
				_box(-0.35, 0.35, -0.18, -0.155, 0.5, 3.05, gls),
				_box(0.5, 1.2, -0.18, -0.155, 0.5, 2.8, gls),
				_box(-0.18, 0.18, -0.35, -0.15, 3.35, 3.95, stn),
			]), false, 0.82]

		# 4. RESIDENTIAL
		"victorian":
			return [_m([
				_box(-1.85, 1.85, -1.25, -0.15, 0.0, 0.28, wod),
				_box(-1.75, -1.63, -1.20, -1.08, 0.28, 2.45, fwht),
				_box(1.63, 1.75, -1.20, -1.08, 0.28, 2.45, fwht),
				_box(-1.85, 1.85, -1.25, -0.15, 2.45, 2.65, fwht),
				_box(-1.85, 1.85, -1.22, -1.16, 2.15, 2.45, fwht),
				BuildKitArch._railing_x(-1.63, 1.63, -1.14, 0.28, "wod"),
			]), false, 0.78]
		"brownst":
			return [_m([
				_box(-1.25, 1.25, -1.45, -0.15, 0.0, 0.45, drk),
				_box(-1.6, -0.6, -0.26, -0.15, 2.35, 2.55, drk),
				_box(0.6, 1.6, -0.26, -0.15, 2.35, 2.55, drk),
				_box(-1.5, -0.7, -0.18, -0.155, 0.95, 2.35, gls),
				_box(0.7, 1.5, -0.18, -0.155, 0.95, 2.35, gls),
				_box(-1.9, 1.9, -0.45, -0.15, 3.25, 3.65, drk),
			]), false, 0.82]
		"craftsm":
			return [_m([
				_box(-1.85, -1.35, -1.35, -0.85, 0.0, 1.15, stn),
				_box(1.35, 1.85, -1.35, -0.85, 0.0, 1.15, stn),
				_box(-1.75, -1.45, -1.25, -0.95, 1.15, 2.45, wod),
				_box(1.45, 1.75, -1.25, -0.95, 1.15, 2.45, wod),
				_box(-1.95, 1.95, -1.45, -0.15, 2.45, 2.72, wod),
			]), false, 0.8]
		"tudor":
			return [_m([
				_box(-1.9, 1.9, -0.22, -0.15, 1.45, 1.58, wod),
				_box(-1.9, 1.9, -0.22, -0.15, 2.85, 2.98, wod),
				_box(-1.25, -1.12, -0.22, -0.15, 0.0, 2.95, wod),
				_box(1.12, 1.25, -0.22, -0.15, 0.0, 2.95, wod),
				_box(-0.06, 0.06, -0.22, -0.15, 0.0, 2.95, wod),
				_box(-0.95, 0.95, -0.45, -0.15, 1.58, 2.85, gls),
			]), false, 0.78]
		"colonial":
			return [_m([
				_box(-1.45, -0.65, -0.18, -0.155, 0.95, 2.35, gls),
				_box(0.65, 1.45, -0.18, -0.155, 0.95, 2.35, gls),
				_box(-1.80, -1.48, -0.22, -0.15, 0.95, 2.35, sht_g),
				_box(-0.62, -0.30, -0.22, -0.15, 0.95, 2.35, sht_g),
				_box(0.30, 0.62, -0.22, -0.15, 0.95, 2.35, sht_g),
				_box(1.48, 1.80, -0.22, -0.15, 0.95, 2.35, sht_g),
				_box(-0.55, 0.55, -0.38, -0.15, 2.35, 2.65, fwht),
			]), false, 0.78]
		"ranch":
			return [_m([
				_box(-1.85, 1.85, -0.18, -0.155, 2.15, 2.75, gls),
				_box(-1.95, 1.95, -1.15, -0.15, 2.75, 2.95, wod),
				_box(-1.8, 0.2, -0.28, -0.15, 0.0, 1.15, stn),
			]), false, 0.8]
		"chalet":
			return [_m([
				_box(-1.9, 1.9, -1.35, -0.15, 0.85, 1.05, wod),
				BuildKitArch._railing_x(-1.85, 1.85, -1.30, 1.05, "wod"),
				_box(-1.95, 1.95, -1.45, -0.15, 2.85, 3.05, wod),
				_box(-1.4, 1.4, -0.18, -0.155, 1.05, 2.65, gls),
			]), false, 0.78]
		"adobe":
			return [_m([
				_box(-1.55, -0.45, -0.24, -0.15, 2.25, 2.42, wod),
				_box(0.45, 1.55, -0.24, -0.15, 2.25, 2.42, wod),
				_box(-1.4, -0.6, -0.18, -0.155, 1.05, 2.25, gls),
				_box(0.6, 1.4, -0.18, -0.155, 1.05, 2.25, gls),
			] + _vigas([-1.5, -0.75, 0.0, 0.75, 1.5], 3.15, wod)), false, 0.82]

		# 5. MODERN
		"diagrid":
			return [_m([
				_box(-1.9, 1.9, -0.18, -0.155, 0.0, 3.6, gls),
				BuildKitArch._beam(Vector3(-1.9, -0.22, 0.0), Vector3(1.9, -0.22, 3.6), 0.10, 0.10, stl),
				BuildKitArch._beam(Vector3(1.9, -0.22, 0.0), Vector3(-1.9, -0.22, 3.6), 0.10, 0.10, stl),
				_box(-1.95, 1.95, -0.26, -0.15, 0.0, 0.14, stl),
				_box(-1.95, 1.95, -0.26, -0.15, 3.46, 3.60, stl),
			]), false, 0.5]
		"cyber":
			return [_m([
				_box(-1.9, 1.9, -0.24, -0.15, 0.0, 3.6, sb),
				_box(-1.65, -1.52, -0.36, -0.20, 0.1, 3.5, nc),
				_box(1.52, 1.65, -0.36, -0.20, 0.1, 3.5, np),
				_box(-1.35, 1.35, -0.75, -0.18, 1.15, 2.55, sb),
				_box(-1.25, 1.25, -0.78, -0.70, 1.25, 2.45, nc),
			]), true, 0.35]
		"minimal":
			return [_m([
				_box(-1.95, 1.95, -0.55, -0.15, 0.0, 0.25, wht),
				_box(-1.95, 1.95, -0.55, -0.15, 3.35, 3.60, wht),
				_box(-1.95, -1.72, -0.55, -0.15, 0.25, 3.35, wht),
				_box(1.72, 1.95, -0.55, -0.15, 0.25, 3.35, wht),
				_box(-1.72, 1.72, -0.18, -0.155, 0.25, 3.35, gls),
			]), false, 0.72]
		"biophil":
			return [_m([
				_box(-1.85, -0.95, -0.28, -0.15, 0.0, 3.5, fol),
				_box(0.95, 1.85, -0.28, -0.15, 0.0, 3.5, fol),
				_box(-0.95, 0.95, -0.18, -0.155, 0.35, 3.25, gls),
				_box(-0.98, 0.98, -0.24, -0.15, 0.0, 0.35, cnc),
			]), false, 0.78]
		"kinetic":
			return [_m([
				_box(-1.85, 1.85, -0.18, -0.155, 0.3, 3.3, gls),
			] + _slats(-1.8, 1.8, -0.34, 0.35, 3.25, 0.24, cop)), false, 0.55]
		"cantilv":
			return [_m([
				_box(-1.55, 1.55, -0.95, -0.15, 0.85, 1.05, irn),
				_box(-1.55, 1.55, -0.95, -0.15, 2.75, 2.95, irn),
				_box(-1.52, 1.52, -0.92, -0.15, 1.05, 2.75, gls),
			]), false, 0.45]
		"coppmod":
			return [_m([
				_box(-1.9, -1.45, -0.28, -0.15, 0.0, 3.5, cop),
				_box(1.45, 1.9, -0.28, -0.15, 0.0, 3.5, cop),
				_box(-1.45, 1.45, -0.18, -0.155, 0.45, 3.15, gls),
				_box(-1.9, 1.9, -0.28, -0.15, 3.15, 3.5, cop),
			]), false, 0.55]
		"neonoff":
			return [_m([
				_box(-1.95, 1.95, -0.35, -0.15, 0.0, 0.65, sw),
				_box(-1.95, 1.95, -0.35, -0.15, 2.75, 3.45, sw),
				_box(-1.96, 1.96, -0.38, -0.32, 0.52, 0.62, nc),
				_box(-1.96, 1.96, -0.38, -0.32, 2.78, 2.88, nc),
				_box(-1.85, 1.85, -0.18, -0.155, 0.65, 2.75, sb),
			]), true, 0.35]

		# 6. INDUSTRIAL
		"hangar":
			return [_m([
				_box(-1.9, 1.9, -0.20, -0.15, 0.0, 3.25, rib),
				_box(-1.95, 1.95, -0.32, -0.15, 3.25, 3.65, irn),
				_box(-0.06, 0.06, -0.26, -0.15, 0.0, 3.25, irn),
			]), false, 0.6]
		"foundry":
			return [_m([
				_box(-1.9, -1.55, -0.48, -0.15, 0.0, 3.5, irn),
				_box(1.55, 1.9, -0.48, -0.15, 0.0, 3.5, irn),
				_box(-1.55, 1.55, -0.22, -0.15, 0.65, 2.65, rib),
				_box(-1.9, 1.9, -0.35, -0.15, 2.65, 2.95, irn),
			]), false, 0.6]
		"autoshop":
			return [_m([
				_box(-1.75, -0.15, -0.18, -0.155, 0.0, 2.35, rib),
				_box(0.15, 1.75, -0.18, -0.155, 0.0, 2.35, rib),
				_box(-1.85, 1.85, -0.24, -0.15, 2.35, 2.85, ter),
				_box(-1.85, 1.85, -0.25, -0.15, 2.52, 2.66, wht),
			]), false, 0.65]
		"gascan":
			return [_m([
				BuildKitArch._cyl(-1.45, -1.85, 0.0, 3.05, 0.14, 0.14, 10, sw),
				BuildKitArch._cyl(1.45, -1.85, 0.0, 3.05, 0.14, 0.14, 10, sw),
				_box(-1.98, 1.98, -2.55, -0.15, 3.05, 3.55, sw),
				_box(-1.99, 1.99, -2.58, -2.50, 3.18, 3.34, sr),
				_box(-1.99, 1.99, -2.58, -2.50, 3.38, 3.48, ny),
			]), true, 0.45]
		"boathse":
			return [_m([
				BuildKitArch._cyl(-1.65, -0.95, 0.0, 2.4, 0.12, 0.12, 8, wod),
				BuildKitArch._cyl(1.65, -0.95, 0.0, 2.4, 0.12, 0.12, 8, wod),
				_box(-1.8, 1.8, -0.95, -0.15, 0.0, 0.22, wod),
			] + _porthole_frames([-0.9, 0.9], 1.75, 0.42, stl)), false, 0.72]
		"silo":
			return [_m([
				BuildKitArch._cyl(-0.95, -0.55, 0.0, 3.65, 0.75, 0.75, 12, stl),
				BuildKitArch._cyl(0.95, -0.55, 0.0, 3.65, 0.75, 0.75, 12, stl),
				_box(-1.85, 1.85, -1.35, -0.15, 2.15, 2.28, irn),
			]), false, 0.55]
		"substat":
			return [_m([
				_box(-1.9, -1.5, -0.45, -0.15, 0.0, 3.4, cnc),
				_box(1.5, 1.9, -0.45, -0.15, 0.0, 3.4, cnc),
				_box(-1.4, 1.4, -0.22, -0.15, 0.55, 2.45, rib),
				BuildKitArch._cyl(-0.8, -0.35, 2.55, 3.15, 0.09, 0.06, 8, ter),
				BuildKitArch._cyl(0.0, -0.35, 2.55, 3.15, 0.09, 0.06, 8, ter),
				BuildKitArch._cyl(0.8, -0.35, 2.55, 3.15, 0.09, 0.06, 8, ter),
			]), false, 0.72]
		"coldstr":
			return [_m([
				_box(-1.55, 1.55, -0.20, -0.15, 0.0, 2.55, rib),
				_box(-1.65, 1.65, -0.42, -0.15, 2.45, 2.75, drk),
				_box(-1.65, -1.45, -0.42, -0.15, 0.0, 2.45, drk),
				_box(1.45, 1.65, -0.42, -0.15, 0.0, 2.45, drk),
				_box(-0.9, 0.9, -0.45, -0.15, 2.95, 3.55, stl),
			]), false, 0.55]

		# 7. CULTURAL
		"machiya":
			return [_m([
				BuildKitArch._ext_yz(-1.95, 1.95, [Vector2(-0.85, 2.25), Vector2(-0.15, 2.72), Vector2(-0.15, 2.82), Vector2(-0.85, 2.35)], slt),
			] + _slats(-1.75, 1.75, -0.22, 0.0, 2.25, 0.14, wod)), false, 0.72]
		"pagoda":
			return [_m([
				BuildKitArch._cyl(-1.65, -0.85, 0.0, 2.45, 0.10, 0.10, 10, ter),
				BuildKitArch._cyl(1.65, -0.85, 0.0, 2.45, 0.10, 0.10, 10, ter),
				BuildKitArch._ext_yz(-2.05, 2.05, [Vector2(-1.25, 2.35), Vector2(-0.15, 2.95), Vector2(-0.15, 3.12), Vector2(-1.25, 2.52)], slt),
				_box(-1.5, 1.5, -0.22, -0.15, 0.65, 2.25, wod),
			]), false, 0.72]
		"riad":
			return [_m([
				_box(-1.8, 1.8, -0.22, -0.15, 0.0, 0.95, bws),
				_box(-0.95, 0.95, -0.58, -0.15, 1.15, 2.65, wod),
				_box(-1.8, 1.8, -0.26, -0.15, 2.65, 2.95, ter),
			]), false, 0.78]
		"greek":
			return [_m([
				_box(-1.9, 1.9, -0.24, -0.15, 3.25, 3.65, wht),
				_box(-1.15, 1.15, -0.24, -0.15, 3.65, 4.05, wht),
				_box(-0.85, 0.85, -0.18, -0.155, 0.85, 2.45, sht_b),
				_box(-1.85, 1.85, -0.85, -0.15, 0.0, 0.25, wht),
			]), false, 0.82]
		"nordic":
			return [_m([
				_box(-1.65, 1.65, -0.18, -0.155, 0.55, 2.85, gls),
				_box(-1.72, 1.72, -0.28, -0.15, 2.85, 3.05, fblk),
				_box(-1.72, -1.60, -0.28, -0.15, 0.55, 2.85, fblk),
				_box(1.60, 1.72, -0.28, -0.15, 0.55, 2.85, fblk),
			] + _slats(-1.85, -1.72, -0.22, 0.0, 3.4, 0.12, wod)), false, 0.68]
		"havana":
			return [_m([
				BuildKitArch._arch_mesh(4.0, 3.4, 0.35, wht, wht),
				_box(-1.6, -0.8, -0.24, -0.15, 0.85, 2.35, sht_g),
				_box(0.8, 1.6, -0.24, -0.15, 0.85, 2.35, sht_g),
				BuildKitArch._railing_x(-1.8, 1.8, -0.45, 0.85, "irn"),
			]), false, 0.78]
		"bavaria":
			return [_m([
				_box(-1.9, 1.9, -0.22, -0.15, 3.2, 3.55, wht),
				_box(-1.2, 1.2, -0.22, -0.15, 3.55, 3.9, wht),
				_box(-0.55, 0.55, -0.22, -0.15, 3.9, 4.25, wht),
				_box(-1.35, -0.55, -0.18, -0.155, 1.0, 2.3, gls),
				_box(0.55, 1.35, -0.18, -0.155, 1.0, 2.3, gls),
				_box(-1.45, -0.45, -0.42, -0.15, 0.72, 1.0, fol),
				_box(0.45, 1.45, -0.42, -0.15, 0.72, 1.0, fol),
			]), false, 0.78]
		"nouveau":
			return [_m([
				_box(-1.75, 1.75, -0.18, -0.155, 0.45, 2.95, gls),
				_box(-1.85, 1.85, -1.25, -0.15, 2.45, 2.65, sht_g),
				_box(-1.85, -1.65, -0.35, -0.15, 0.0, 3.15, stn),
				_box(1.65, 1.85, -0.35, -0.15, 0.0, 3.15, stn),
			]), false, 0.75]

		# 8. STREETSCAPE & ROOFTOP
		"metro":
			return [_m([
				_box(-1.65, -1.45, -1.85, -0.15, 0.0, 1.05, sht_g),
				_box(1.45, 1.65, -1.85, -0.15, 0.0, 1.05, sht_g),
				_box(-1.75, -1.55, -1.85, -1.65, 0.0, 2.95, sht_g),
				_box(1.55, 1.75, -1.85, -1.65, 0.0, 2.95, sht_g),
				_box(-1.85, 1.85, -1.92, -1.58, 2.65, 3.10, drk),
			]), false, 0.65]
		"busshel":
			return [_m([
				_box(-1.85, 1.85, -1.45, -0.15, 2.35, 2.52, irn),
				_box(-1.85, 1.85, -1.42, -1.35, 0.0, 2.35, gls),
				_box(-1.85, -1.75, -1.45, -1.35, 0.0, 2.35, irn),
				_box(1.75, 1.85, -1.45, -1.35, 0.0, 2.35, irn),
				_box(-1.2, 1.2, -0.95, -0.55, 0.0, 0.45, wod),
			]), false, 0.55]
		"driveth":
			return [_m([
				_box(-1.1, 1.1, -0.85, -0.15, 0.0, 2.35, fwht),
				_box(-0.85, 0.85, -0.88, -0.80, 0.95, 2.05, gls),
				_box(-1.45, 1.45, -1.55, -0.15, 2.45, 2.75, ter),
				BuildKitArch._cyl(-1.45, -1.25, 0.0, 1.05, 0.08, 0.08, 8, ter),
				BuildKitArch._cyl(1.45, -1.25, 0.0, 1.05, 0.08, 0.08, 8, ter),
			]), false, 0.72]
		"atmalc":
			return [_m([
				_box(-1.4, 1.4, -0.25, -0.15, 0.0, 2.55, stl),
				_box(-1.1, -0.2, -0.28, -0.22, 0.85, 1.75, drk),
				_box(0.2, 1.1, -0.28, -0.22, 0.85, 1.75, drk),
				_box(-1.45, 1.45, -0.75, -0.15, 2.35, 2.65, bws),
			]), false, 0.5]
		"grnhse":
			return [_m([
				_box(-1.85, 1.85, -1.45, -0.15, 0.0, 0.65, stn),
				BuildKitArch._ext_yz(-1.85, 1.85, [Vector2(-1.45, 2.05), Vector2(-0.15, 2.95), Vector2(-0.15, 3.02), Vector2(-1.45, 2.12)], gls),
				_box(-1.85, 1.85, -1.45, -1.38, 0.65, 2.05, gls),
				_box(-1.85, -1.78, -1.45, -0.15, 0.65, 2.05, fwht),
				_box(1.78, 1.85, -1.45, -0.15, 0.65, 2.05, fwht),
			]), false, 0.45]
		"helipad":
			return [_m([
				_box(-2.2, 2.2, -2.2, 2.2, 0.0, 0.35, irn),
				_box(-2.0, 2.0, -2.0, 2.0, 0.35, 0.42, drk),
				_box(-0.75, -0.55, -0.85, 0.85, 0.42, 0.45, wht),
				_box(0.55, 0.75, -0.85, 0.85, 0.42, 0.45, wht),
				_box(-0.55, 0.55, -0.10, 0.10, 0.42, 0.45, wht),
			]), false, 0.65]
		"wtower":
			return [_m([
				_box(-1.1, -0.92, -1.1, -0.92, 0.0, 1.85, irn),
				_box(0.92, 1.1, -1.1, -0.92, 0.0, 1.85, irn),
				_box(-1.1, -0.92, 0.92, 1.1, 0.0, 1.85, irn),
				_box(0.92, 1.1, 0.92, 1.1, 0.0, 1.85, irn),
				_box(-1.25, 1.25, -1.25, 1.25, 1.85, 2.02, irn),
				BuildKitArch._cyl(0.0, 0.0, 2.02, 4.15, 1.05, 1.05, 12, wod),
				BuildKitArch._cyl(0.0, 0.0, 4.15, 4.85, 1.15, 0.06, 12, slt),
			]), false, 0.72]
		"solarr":
			var p_arr: Array = []
			for sy in [-1.2, 0.8]:
				p_arr.append(BuildKitArch._ext_yz(-1.85, 1.85, [Vector2(sy - 0.6, 0.15), Vector2(sy + 0.6, 0.75), Vector2(sy + 0.6, 0.82), Vector2(sy - 0.6, 0.22)], drk))
				p_arr.append(_box(-1.7, -1.55, sy + 0.45, sy + 0.58, 0.0, 0.75, irn))
				p_arr.append(_box(1.55, 1.7, sy + 0.45, sy + 0.58, 0.0, 0.75, irn))
			return [_m(p_arr), false, 0.45]

	return [_box(-1.0, 1.0, -0.2, -0.15, 0.0, 2.0, stn), false, 0.8]


static func _bars(x0: float, x1: float, y: float, z0: float, z1: float, step: float, reg: Array) -> Array:
	var out: Array = []
	var x := x0
	while x <= x1 + 0.01:
		out.append(_box(x - 0.018, x + 0.018, y - 0.02, y + 0.02, z0, z1, reg))
		x += step
	return out


static func _slats(x0: float, x1: float, y: float, z0: float, z1: float, step: float, reg: Array) -> Array:
	var out: Array = []
	var x := x0
	while x <= x1 + 0.01:
		out.append(_box(x - 0.025, x + 0.025, y - 0.03, y + 0.03, z0, z1, reg))
		x += step
	return out


static func _porthole_frames(xs: Array, zc: float, r: float, reg: Array) -> Array:
	var out: Array = []
	for xv in xs:
		var x := float(xv)
		out.append(_box(x - r, x + r, -0.22, -0.15, zc - r, zc - r + 0.08, reg))
		out.append(_box(x - r, x + r, -0.22, -0.15, zc + r - 0.08, zc + r, reg))
		out.append(_box(x - r, x - r + 0.08, -0.22, -0.15, zc - r, zc + r, reg))
		out.append(_box(x + r - 0.08, x + r, -0.22, -0.15, zc - r, zc + r, reg))
	return out


static func _vigas(xs: Array, z: float, reg: Array) -> Array:
	var out: Array = []
	for xv in xs:
		var x := float(xv)
		out.append(_box(x - 0.07, x + 0.07, -0.52, -0.15, z, z + 0.14, reg))
	return out
