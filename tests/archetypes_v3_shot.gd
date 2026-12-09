## Builds ext_arch_v3 v1 (64 models) and renders 8 category showcase sheets (4x2 buildings each)
## into C:/Users/themi/AIScratch/mod-platform/archetypes_v3/.
extends SceneTree

const OUT := "C:/Users/themi/AIScratch/mod-platform/archetypes_v3"
const Shape := preload("res://app/shape.gd")

var _doc_seq := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	var models := BuildKitArchetypesV3.all_models()
	print("v3 model count: ", models.size())
	for nm in models:
		if str(nm).length() > 25:
			print("LONG V3 ", nm)
			quit(1)
			return
	if models.size() != 64:
		print("EXPECTED 64 MODELS, GOT ", models.size())
		quit(1)
		return

	var gen := BuildKit.ensure_generated(false, true)
	print("GEN ", gen)
	if not bool(gen.get("ok", false)):
		quit(1)
		return

	await _render_categories()
	quit(0)


func _make_bldg(id: String, info: Dictionary) -> Node3D:
	_doc_seq += 1
	var doc := RoomDoc.new()
	doc.work = OUT.path_join("_tmp_doc_%d" % _doc_seq)
	DirAccess.make_dir_recursive_absolute(doc.work)
	doc.source = {
		"kind": "building",
		"version": 1,
		"size": [4.0, 4.0, 4.0],
		"anchor": {"origin": [0.0, 0.0, 0.0], "yaw_deg": 0.0},
	}
	Shape.apply(doc, {Vector2i(0, 0): true}, {"cell": Vector2i(0, 0), "side": "e"})
	doc.open_dir(doc.work)
	var wall := str(info.get("wall", "plsw"))
	var is_roof := bool(info.get("roof", false))
	var front_sk := ""
	for seg in Exterior.segments(doc):
		if int(seg.floor) == 0 and Vector2(seg.normal).y < -0.7:
			front_sk = str(seg.segkey)
			break
	if is_roof:
		doc.source["exterior"] = {"version": 1, "default": {"style": wall}, "roof": {"kind": "flat", "rail": "irn", "arch3": id}}
	else:
		doc.source["exterior"] = {"version": 1, "default": {"style": wall}, "segments": {front_sk: {"style": wall, "arch3": id}}}
	Exterior.apply(doc)

	var node := Node3D.new()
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
			continue
		var p: Array = st.position
		var r: Array = st.rotation
		n.position = Vector3(float(p[0]), float(p[1]), float(p[2]))
		n.quaternion = Quaternion(float(r[0]), float(r[1]), float(r[2]), float(r[3]))
		node.add_child(n)
	return node


func _render_categories() -> void:
	root.size = Vector2i(1600, 900)
	var env_n := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.58, 0.66, 0.76)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.76, 0.76, 0.79)
	env.ambient_light_energy = 0.62
	env_n.environment = env
	root.add_child(env_n)
	var sun := DirectionalLight3D.new()
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	root.add_child(sun)
	sun.look_at_from_position(Vector3(-12.0, -18.0, 22.0), Vector3(0.0, 0.0, 2.0), Vector3(0.0, 0.0, 1.0))
	var cam := Camera3D.new()
	cam.fov = 38.0
	root.add_child(cam)
	cam.current = true

	var shots := [
		["comm", "cat1_commercial.png"],
		["hosp", "cat2_hospitality.png"],
		["civc", "cat3_civic.png"],
		["resd", "cat4_residential.png"],
		["modn", "cat5_modern.png"],
		["inds", "cat6_industrial.png"],
		["cult", "cat7_cultural.png"],
		["strt", "cat8_street_rooftop.png"],
	]
	for sh in shots:
		var cat := str(sh[0])
		var fname := str(sh[1])
		var world := Node3D.new()
		var g := MeshInstance3D.new()
		var gm := BoxMesh.new()
		gm.size = Vector3(36.0, 26.0, 0.08)
		g.mesh = gm
		var gmat := StandardMaterial3D.new()
		gmat.albedo_color = Color(0.54, 0.55, 0.57)
		g.material_override = gmat
		g.position = Vector3(0.0, 2.0, -0.04)
		world.add_child(g)

		var idx := 0
		for aid in BuildKitArchetypesV3.ARCHETYPES.keys():
			var info: Dictionary = BuildKitArchetypesV3.ARCHETYPES[aid]
			if str(info.get("cat", "")) != cat:
				continue
			var col := idx % 4
			var row := idx / 4
			var b := _make_bldg(str(aid), info)
			b.position = Vector3((float(col) - 1.5) * 6.4, float(row) * 8.2, 0.0)
			world.add_child(b)
			idx += 1

		root.add_child(world)
		if cat == "strt":
			cam.look_at_from_position(Vector3(3.5, -26.0, 14.5), Vector3(0.0, 3.0, 2.8), Vector3(0.0, 0.0, 1.0))
		else:
			cam.look_at_from_position(Vector3(3.2, -25.0, 10.5), Vector3(0.0, 3.0, 2.2), Vector3(0.0, 0.0, 1.0))
		await process_frame
		await process_frame
		await process_frame
		var out_p := OUT.path_join(fname)
		root.get_texture().get_image().save_png(out_p)
		print("SHOT ", out_p)
		root.remove_child(world)
		world.queue_free()
