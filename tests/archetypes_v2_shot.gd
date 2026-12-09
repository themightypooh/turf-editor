## Builds ext_arch_v2 v1, validates names, and renders all 10 new architectural treatments
## into C:/Users/themi/AIScratch/mod-platform/archetypes_v2/.
extends SceneTree

const OUT := "C:/Users/themi/AIScratch/mod-platform/archetypes_v2"
const Shape := preload("res://app/shape.gd")

var _doc_seq := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	var bad := 0
	for nm in BuildKitArchetypesV2.all_models():
		var n := str(nm)
		if n.length() > 25:
			print("LONG V2 ", n)
			bad += 1
	if bad > 0:
		quit(1)
		return

	var gen := BuildKit.ensure_generated(false, true)
	print("GEN ", gen)
	if not bool(gen.get("ok", false)):
		quit(1)
		return

	await _render_all()
	quit(0)


func _make_doc(cells_arr: Array, door_cell: Vector2i, door_dir: String, two_story := false, height_m := 4.0) -> RoomDoc:
	_doc_seq += 1
	var doc := RoomDoc.new()
	doc.work = OUT.path_join("_tmp_doc_%d" % _doc_seq)
	DirAccess.make_dir_recursive_absolute(doc.work)
	doc.source = {
		"kind": "building",
		"version": 1,
		"size": [4.0, 4.0, height_m],
		"anchor": {"origin": [0.0, 0.0, 0.0], "yaw_deg": 0.0},
	}
	var cells := {}
	var upper := {}
	for c in cells_arr:
		cells[c] = true
		if two_story:
			upper[c] = true
	var res := Shape.apply(doc, cells, {"cell": door_cell, "side": door_dir}, {}, upper)
	if str(res.get("err", "")) != "":
		print("SHAPE FAIL ", res)
	doc.open_dir(doc.work)
	return doc


func _south_segs(doc: RoomDoc, floor_idx := 0) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for seg in Exterior.segments(doc):
		if int(seg.floor) == floor_idx and Vector2(seg.normal).y < -0.7:
			out.append(seg)
	out.sort_custom(func(a, b): return float(a.pos.x) < float(b.pos.x))
	return out


func _build_world(doc: RoomDoc) -> Node3D:
	Exterior.apply(doc)
	var missing := Exterior.validate_models_exist(Exterior.pieces(doc).pieces)
	if not missing.is_empty():
		print("MISSING MODELS: ", missing)
	var world := Node3D.new()
	var g := MeshInstance3D.new()
	var gm := BoxMesh.new()
	gm.size = Vector3(26.0, 20.0, 0.08)
	g.mesh = gm
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.55, 0.56, 0.58)
	g.material_override = gmat
	g.position = Vector3(0.0, -2.0, -0.04)
	world.add_child(g)

	for i in doc.slots.size():
		var st := doc.state(i)
		if st.hidden:
			continue
		var m := str(st.model)
		var path := BuildKit.kit_dir().path_join(m + ".glb")
		if not FileAccess.file_exists(path):
			continue
		var n := ModelCache.load_glb(path)
		if n == null:
			print("LOAD FAIL ", m)
			continue
		var p: Array = st.position
		var r: Array = st.rotation
		n.position = Vector3(float(p[0]), float(p[1]), float(p[2]))
		n.quaternion = Quaternion(float(r[0]), float(r[1]), float(r[2]), float(r[3]))
		world.add_child(n)
	return world


func _snap(world: Node3D, cam: Camera3D, eye: Vector3, target: Vector3, filename: String) -> void:
	root.add_child(world)
	cam.look_at_from_position(eye, target, Vector3(0.0, 0.0, 1.0))
	await process_frame
	await process_frame
	await process_frame
	var path := OUT.path_join(filename)
	root.get_texture().get_image().save_png(path)
	print("SHOT ", path)
	root.remove_child(world)
	world.queue_free()


func _render_all() -> void:
	root.size = Vector2i(1280, 800)
	var env_n := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.60, 0.68, 0.77)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.76, 0.76, 0.79)
	env.ambient_light_energy = 0.62
	env_n.environment = env
	root.add_child(env_n)
	var sun := DirectionalLight3D.new()
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	root.add_child(sun)
	sun.look_at_from_position(Vector3(-8.0, -11.0, 13.0), Vector3(0.0, 0.0, 2.0), Vector3(0.0, 0.0, 1.0))
	var cam := Camera3D.new()
	cam.fov = 38.0
	root.add_child(cam)
	cam.current = true

	# 1. Art Deco Hotel
	var d1 := _make_doc([Vector2i(-1, 0), Vector2i(0, 0)], Vector2i(0, 0), "e", true, 4.0)
	var segs1 := {}
	for sg in _south_segs(d1, 0):
		segs1[str(sg.segkey)] = {"style": "plsp", "bays": [{"kind": "bnd", "width": 2.0, "at": 0.0, "frame": "wht"}], "deco": {"eyebrow": true, "fins": true, "col": "wht", "neon": "cyn"}}
	for sg in _south_segs(d1, 1):
		segs1[str(sg.segkey)] = {"style": "plsp", "bays": [{"kind": "bnd", "width": 2.0, "at": 0.0, "frame": "wht"}], "deco": {"crown": true, "eyebrow": true, "fins": true, "col": "wht", "neon": "pnk"}}
	d1.source["exterior"] = {"version": 1, "default": {"style": "plsp"}, "segments": segs1}
	await _snap(_build_world(d1), cam, Vector3(4.8, -14.5, 4.8), Vector3(-2.0, 0.0, 4.2), "01_art_deco.png")

	# 2. Neon Diner
	var d2 := _make_doc([Vector2i(-1, 0), Vector2i(0, 0)], Vector2i(0, 0), "e", false, 4.0)
	var segs2 := {}
	for sg in _south_segs(d2, 0):
		segs2[str(sg.segkey)] = {"style": "plsw", "bays": [{"kind": "diner", "width": 4.0, "at": 0.0, "neon": "pnk", "marquee": true}]}
	d2.source["exterior"] = {"version": 1, "default": {"style": "plsw"}, "segments": segs2}
	await _snap(_build_world(d2), cam, Vector3(4.5, -13.0, 2.6), Vector3(-2.0, 0.0, 2.0), "02_neon_diner.png")

	# 3. Mediterranean / Spanish Revival
	var d3 := _make_doc([Vector2i(-1, 0), Vector2i(0, 0)], Vector2i(0, 0), "e", true, 3.0)
	var segs3 := {}
	for sg in _south_segs(d3, 0):
		segs3[str(sg.segkey)] = {"style": "plsc", "med": {"arcade": true, "mat": "plsc"}}
	for sg in _south_segs(d3, 1):
		segs3[str(sg.segkey)] = {"style": "plsc", "bays": [{"kind": "tal", "width": 1.0, "at": 0.0, "frame": "wod"}], "med": {"hood": true, "grille": true, "mat": "plsc"}}
	d3.source["exterior"] = {"version": 1, "default": {"style": "plsc"}, "segments": segs3, "roof": {"kind": "hip", "mat": "ter", "overhang": "2"}}
	await _snap(_build_world(d3), cam, Vector3(5.2, -14.2, 4.6), Vector3(-2.0, 0.0, 3.5), "03_mediterranean.png")

	# 4. Brutalist Concrete Tower
	var d4 := _make_doc([Vector2i(-1, 0), Vector2i(0, 0)], Vector2i(0, 0), "e", true, 4.0)
	var segs4 := {}
	for sg in _south_segs(d4, 0):
		segs4[str(sg.segkey)] = {"style": "brtl", "bays": [{"kind": "brut", "width": 4.0, "at": 0.0, "style": "fins"}]}
	for sg in _south_segs(d4, 1):
		segs4[str(sg.segkey)] = {"style": "brtl", "bays": [{"kind": "brut", "width": 4.0, "at": 0.0, "style": "waffle"}]}
	d4.source["exterior"] = {"version": 1, "default": {"style": "brtl"}, "segments": segs4}
	await _snap(_build_world(d4), cam, Vector3(4.8, -14.0, 4.6), Vector3(-2.0, 0.0, 3.8), "04_brutalist.png")

	# 5. Coastal Motel
	var d5 := _make_doc([Vector2i(-1, 0), Vector2i(0, 0)], Vector2i(0, 0), "e", true, 3.0)
	var segs5 := {}
	for sg in _south_segs(d5, 0):
		segs5[str(sg.segkey)] = {"style": "plsm", "motel": {"unit": true}}
	for sg in _south_segs(d5, 1):
		segs5[str(sg.segkey)] = {"style": "plsm", "motel": {"breezeway": true, "unit": true}}
	d5.source["exterior"] = {"version": 1, "default": {"style": "plsm"}, "segments": segs5}
	await _snap(_build_world(d5), cam, Vector3(4.8, -13.5, 3.8), Vector3(-2.0, 0.0, 3.0), "05_coastal_motel.png")

	# 6. Industrial Brick Loft
	var d6 := _make_doc([Vector2i(-1, 0), Vector2i(0, 0)], Vector2i(0, 0), "e", true, 4.0)
	var segs6 := {}
	for fl in [0, 1]:
		for sg in _south_segs(d6, fl):
			segs6[str(sg.segkey)] = {"style": "brkr", "bays": [{"kind": "loft", "width": 4.0, "at": 0.0, "beam": true}]}
	d6.source["exterior"] = {"version": 1, "default": {"style": "brkr"}, "segments": segs6}
	await _snap(_build_world(d6), cam, Vector3(4.8, -14.0, 4.5), Vector3(-2.0, 0.0, 3.8), "06_industrial_loft.png")

	# 7. Street Cafe / Bistro
	var d7 := _make_doc([Vector2i(-1, 0), Vector2i(0, 0)], Vector2i(0, 0), "e", false, 4.0)
	var segs7 := {}
	for sg in _south_segs(d7, 0):
		segs7[str(sg.segkey)] = {"style": "stnw", "bays": [{"kind": "cafe", "width": 4.0, "at": 0.0, "awning": "rws", "terrace": true, "doors": true}]}
	d7.source["exterior"] = {"version": 1, "default": {"style": "stnw"}, "segments": segs7}
	await _snap(_build_world(d7), cam, Vector3(4.8, -13.5, 2.8), Vector3(-2.0, 0.0, 1.8), "07_street_cafe.png")

	# 8. Beaux-Arts / Parisian Stone
	var d8 := _make_doc([Vector2i(-1, 0), Vector2i(0, 0)], Vector2i(0, 0), "e", true, 3.0)
	var segs8 := {}
	for sg in _south_segs(d8, 0):
		segs8[str(sg.segkey)] = {"style": "stnw", "beaux": {"surround": true}}
	for sg in _south_segs(d8, 1):
		segs8[str(sg.segkey)] = {"style": "stnw", "beaux": {"mansard": true, "surround": true}}
	d8.source["exterior"] = {"version": 1, "default": {"style": "stnw"}, "segments": segs8}
	await _snap(_build_world(d8), cam, Vector3(5.0, -14.0, 4.5), Vector3(-2.0, 0.0, 3.6), "08_beaux_arts.png")

	# 9. Modern Tropical / Timber Villa
	var d9 := _make_doc([Vector2i(-1, 0), Vector2i(0, 0)], Vector2i(0, 0), "e", true, 3.0)
	var segs9 := {}
	for sg in _south_segs(d9, 0):
		segs9[str(sg.segkey)] = {"style": "plsw", "bays": [{"kind": "trop", "width": 4.0, "at": 0.0, "planter": false}]}
	for sg in _south_segs(d9, 1):
		segs9[str(sg.segkey)] = {"style": "plsw", "bays": [{"kind": "trop", "width": 4.0, "at": 0.0, "planter": true}]}
	d9.source["exterior"] = {"version": 1, "default": {"style": "plsw"}, "segments": segs9}
	await _snap(_build_world(d9), cam, Vector3(4.8, -13.5, 3.8), Vector3(-2.0, 0.0, 3.0), "09_modern_tropical.png")

	# 10. Rooftop Penthouse & Skyline Crown
	var d10 := _make_doc([Vector2i(-1, 0), Vector2i(0, 0), Vector2i(-1, 1), Vector2i(0, 1)], Vector2i(0, 0), "s", false, 4.0)
	d10.source["exterior"] = {
		"version": 1,
		"default": {"style": "conp"},
		"roof": {"kind": "flat", "rail": "gls", "crown": {"pergola": true, "billboard": "pnk", "screen": true, "spire": "cyn"}},
	}
	await _snap(_build_world(d10), cam, Vector3(7.2, -13.5, 9.8), Vector3(-2.0, 2.0, 5.2), "10_rooftop_crown.png")
