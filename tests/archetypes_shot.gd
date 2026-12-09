## Builds ext_shop v3 + ext_arch_t v1, validates names & reshape survival,
## and renders all 8 building archetype treatments into scratch/archetypes/.
## Godot_console.exe --path . --script res://tests/archetypes_shot.gd
extends SceneTree

const OUT := "C:/Users/themi/AIScratch/mod-platform/archetypes"
const PROPS_MANIFEST := "D:/POOH6-mods/props/manifest.jsonl"
const PROPS_DIR := "D:/POOH6-mods/props"
const Shape := preload("res://app/shape.gd")

var _prop_glbs: Dictionary = {}


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	var bad := 0
	for nm in BuildKitShop.all_models():
		var n := str(nm)
		if n.length() > 25 or (n.begins_with("kit_bld_gl_") and n.length() > 18):
			print("LONG SHOP ", n)
			bad += 1
	for nm in BuildKitArchetypes.all_models():
		var n := str(nm)
		if n.length() > 25 or (n.begins_with("kit_bld_gl_") and n.length() > 18):
			print("LONG ARCH ", n)
			bad += 1
	if bad > 0:
		quit(1)
		return

	var gen := BuildKit.ensure_generated(false, true)
	print("GEN ", gen)
	if not bool(gen.get("ok", false)):
		quit(1)
		return

	_load_prop_manifest()

	if not _test_reshape_preserves_shop():
		quit(1)
		return

	await _render_all()
	quit(0)


func _load_prop_manifest() -> void:
	if not FileAccess.file_exists(PROPS_MANIFEST):
		return
	var f := FileAccess.open(PROPS_MANIFEST, FileAccess.READ)
	while not f.eof_reached():
		var ln := f.get_line().strip_edges()
		if ln == "":
			continue
		var d: Variant = JSON.parse_string(ln)
		if d is Dictionary:
			var nm := str((d as Dictionary).get("name", ""))
			if nm in ["prop_am_aircon_m_01a", "prop_am_roof_vent_01b", "mint_security_antenna_01a"]:
				for fp in (d as Dictionary).get("files", []):
					var fps := str(fp)
					if fps.ends_with("/model.glb"):
						_prop_glbs[nm] = PROPS_DIR.path_join(fps)
						break


var _doc_seq := 0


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
	var door := {"cell": door_cell, "side": door_dir}
	var res := Shape.apply(doc, cells, door, {}, upper)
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


func _test_reshape_preserves_shop() -> bool:
	var doc := _make_doc([Vector2i(0, 0)], Vector2i(0, 0), "e", false, 4.0)
	var front := _south_segs(doc, 0)
	if front.is_empty():
		print("RESHAPE TEST: no front seg")
		return false
	var sk := str(front[0].segkey)
	doc.source["exterior"] = {
		"version": 1,
		"segments": {
			sk: {"bays": [{"kind": "shop", "width": 4.0, "at": 0.0, "pier": "chev", "upper": "wave", "fascia": "wht", "mullions": "std", "door": "dbl", "name": "CALLUS", "soffit": true}]}
		}
	}
	Exterior.apply(doc)
	# Reshape the back wall (add cell (0, 1))
	RoomDoc.write_json(doc.work.path_join("source.json"), doc.source)
	var res := Shape.apply(doc, {Vector2i(0, 0): true, Vector2i(0, 1): true}, {"cell": Vector2i(0, 0), "side": "e"})
	if str(res.get("err", "")) != "":
		print("RESHAPE FAIL ", res)
		return false
	doc.open_dir(doc.work)
	var pcs: Array = Exterior.pieces(doc).pieces
	var has_fascia := false
	for p in pcs:
		if str(p.get("model", "")) == "kit_bld_fs4_4_wht":
			has_fascia = true
			break
	print("RESHAPE PRESERVED SHOP: ", has_fascia)
	return has_fascia


func _model_path(model: String) -> String:
	var kit_p := BuildKit.kit_dir().path_join(model + ".glb")
	if FileAccess.file_exists(kit_p):
		return kit_p
	if _prop_glbs.has(model):
		return str(_prop_glbs[model])
	return ""


func _build_world(doc: RoomDoc) -> Node3D:
	var res := Exterior.apply(doc)
	var missing := Exterior.validate_models_exist(Exterior.pieces(doc).pieces)
	if not missing.is_empty():
		print("MISSING MODELS: ", missing)
	var world := Node3D.new()
	var g := MeshInstance3D.new()
	var gm := BoxMesh.new()
	gm.size = Vector3(24.0, 18.0, 0.08)
	g.mesh = gm
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.56, 0.57, 0.59)
	g.material_override = gmat
	g.position = Vector3(0.0, -2.0, -0.04)
	world.add_child(g)

	for i in doc.slots.size():
		var st := doc.state(i)
		if st.hidden:
			continue
		var m := str(st.model)
		var path := _model_path(m)
		if path == "":
			print("NO PATH ", m)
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
	env.background_color = Color(0.62, 0.69, 0.77)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.76, 0.76, 0.79)
	env.ambient_light_energy = 0.6
	env_n.environment = env
	root.add_child(env_n)
	var sun := DirectionalLight3D.new()
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	root.add_child(sun)
	sun.look_at_from_position(Vector3(-7.0, -10.0, 12.0), Vector3(0.0, 0.0, 2.0), Vector3(0.0, 0.0, 1.0))
	var cam := Camera3D.new()
	cam.fov = 38.0
	root.add_child(cam)
	cam.current = true

	# 1. Shop, finished
	var d1 := _make_doc([Vector2i(0, 0)], Vector2i(0, 0), "n", false, 4.0)
	var s1 := _south_segs(d1, 0)[0]
	d1.source["exterior"] = {"version": 1, "segments": {str(s1.segkey): {"bays": [{"kind": "shop", "width": 4.0, "at": 0.0, "pier": "chev", "upper": "wave", "fascia": "wht", "mullions": "std", "door": "dbl", "name": "CALLUS", "subname": "FOOTWEAR", "riser": "stns", "shutter": "none", "soffit": true, "fake_int": true}]}}}
	await _snap(_build_world(d1), cam, Vector3(0.2, -9.2, 1.8), Vector3(0.0, 0.2, 1.9), "01_shop_front.png")
	await _snap(_build_world(d1), cam, Vector3(5.0, -7.2, 2.1), Vector3(0.0, 0.2, 1.8), "01_shop_angle.png")

	# 2. Shop row
	var d2 := _make_doc([Vector2i(-1, 0), Vector2i(0, 0), Vector2i(1, 0)], Vector2i(0, 0), "n", false, 4.0)
	var s2 := _south_segs(d2, 0)
	var row_names := ["CALLUS", "VERO", "KIOSK"]
	var segs2 := {}
	for i in s2.size():
		segs2[str(s2[i].segkey)] = {"bays": [{"kind": "shop", "width": 4.0, "at": 0.0, "pier": "chev" if i % 2 == 0 else "plsw", "upper": "wave", "fascia": "wht" if i != 1 else "blk", "mullions": "std", "door": "dbl", "name": row_names[i], "riser": "brkr" if i == 1 else "stns", "shutter": "half" if i == 2 else "none", "soffit": true, "fake_int": i != 2}]}
	d2.source["exterior"] = {"version": 1, "segments": segs2}
	await _snap(_build_world(d2), cam, Vector3(2.8, -14.5, 2.4), Vector3(0.0, 0.0, 2.0), "02_shop_row.png")

	# 3. Curtain wall
	var d3 := _make_doc([Vector2i(-1, 0), Vector2i(0, 0)], Vector2i(0, 0), "n", true, 4.0)
	var segs3 := {}
	for fl in [0, 1]:
		for sg in _south_segs(d3, fl):
			segs3[str(sg.segkey)] = {"bays": [{"kind": "ctw", "width": 4.0, "at": 0.0, "glass": "b", "mullions": "s", "pier": "drk", "frame": "blk"}]}
	d3.source["exterior"] = {"version": 1, "segments": segs3}
	await _snap(_build_world(d3), cam, Vector3(4.5, -13.5, 4.2), Vector3(-2.0, 0.0, 3.8), "03_curtain_wall.png")

	# 4. Row house
	var d4 := _make_doc([Vector2i(0, 0)], Vector2i(0, 0), "s", true, 3.0)
	var s4_0 := _south_segs(d4, 0)[0]
	var s4_1 := _south_segs(d4, 1)[0]
	d4.source["exterior"] = {
		"version": 1,
		"default": {"style": "brkr"},
		"segments": {
			str(s4_0.segkey): {"style": "brkr", "base": "stn", "stoop": "stn"},
			str(s4_1.segkey): {"style": "brkr", "bays": [{"kind": "bay", "width": 2.0, "at": 0.0, "frame": "wht"}]},
		},
		"roof": {"kind": "gable", "mat": "slt", "infill": "match", "overhang": "2", "chimney": "brk"},
	}
	await _snap(_build_world(d4), cam, Vector3(5.8, -13.8, 5.2), Vector3(0.0, 0.0, 4.0), "04_row_house.png")

	# 5. Apartment
	var d5 := _make_doc([Vector2i(-1, 0), Vector2i(0, 0)], Vector2i(0, 0), "n", true, 3.0)
	var segs5 := {}
	var s5_0 := _south_segs(d5, 0)
	var s5_1 := _south_segs(d5, 1)
	for i in s5_0.size():
		segs5[str(s5_0[i].segkey)] = {"style": "brkd", "bays": [{"kind": "sgl", "width": 1.0, "at": -1.0, "frame": "wht"}, {"kind": "sgl", "width": 1.0, "at": 1.0, "frame": "wht"}], "ac_sleeves": "half", "downpipe": i == 0}
	for i in s5_1.size():
		segs5[str(s5_1[i].segkey)] = {"style": "brkd", "bays": [{"kind": "sgl", "width": 1.0, "at": -1.0, "frame": "wht"}, {"kind": "sgl", "width": 1.0, "at": 1.0, "frame": "wht"}], "ac_sleeves": "half", "downpipe": i == 0}
	d5.source["exterior"] = {
		"version": 1,
		"default": {"style": "brkd", "trim": {"cor": "stn"}},
		"segments": segs5,
		"balconies": [{"segkeys": [str(s5_1[0].segkey)], "depth": 1.5, "slab": "cnc", "rail": "irn", "door": false}],
		"fire_escapes": [{"segkey": str(s5_1[1].segkey), "width": "2m"}],
	}
	await _snap(_build_world(d5), cam, Vector3(4.8, -13.5, 3.6), Vector3(-2.0, 0.0, 3.0), "05_apartment.png")

	# 6. Warehouse
	var d6 := _make_doc([Vector2i(0, 0)], Vector2i(0, 0), "n", false, 4.0)
	var s6 := _south_segs(d6, 0)[0]
	d6.source["exterior"] = {
		"version": 1,
		"default": {"style": "metr"},
		"segments": {str(s6.segkey): {"style": "metr", "bays": [{"kind": "whs", "width": 4.0, "at": 0.0, "roll": "half", "clerestory": true, "dock": true}]}},
	}
	await _snap(_build_world(d6), cam, Vector3(4.8, -9.8, 2.4), Vector3(0.0, 0.0, 2.0), "06_warehouse.png")

	# 7. Civic
	var d7 := _make_doc([Vector2i(-1, 0), Vector2i(0, 0)], Vector2i(0, 0), "s", false, 4.0)
	var segs7 := {}
	for sg in _south_segs(d7, 0):
		segs7[str(sg.segkey)] = {"style": "stnw", "civic": {"mat": "stn", "colonnade": true, "pediment": bool(sg.is_door), "steps": true}}
	d7.source["exterior"] = {"version": 1, "default": {"style": "stnw", "trim": {"cor": "stn"}}, "segments": segs7}
	await _snap(_build_world(d7), cam, Vector3(4.5, -13.0, 2.8), Vector3(-2.0, 0.0, 2.2), "07_civic.png")

	# 8. Roof life
	var d8 := _make_doc([Vector2i(-1, 0), Vector2i(0, 0), Vector2i(-1, 1), Vector2i(0, 1)], Vector2i(0, 0), "s", false, 4.0)
	d8.source["exterior"] = {
		"version": 1,
		"default": {"style": "conp"},
		"roof": {"kind": "flat", "rail": "irn", "life": {"ac": true, "vents": true, "antennas": true, "layout": "edge", "density": "std"}},
	}
	await _snap(_build_world(d8), cam, Vector3(6.5, -12.0, 9.5), Vector3(-2.0, 2.0, 4.2), "08_roof_life.png")
