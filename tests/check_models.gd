## Headless: load a sample of each kind of model and print its bounds, materials and texture paths.
extends SceneTree


func _init() -> void:
	var doc := RoomDoc.new()
	var rooms := RoomDoc.list_rooms()
	if rooms.is_empty():
		print("SKIP: no rooms to sample")
		quit(0)
		return
	doc.open_dir(RoomDoc.rooms_dir().path_join(rooms[0]))
	print("models indexed: %d, custom: %s" % [doc.model_index.size(), ", ".join(doc.customs.keys())])
	var sample := ["bld_floor_4m", "bld_wall_door_4m", "prop_am_door_comind_01a_r"]
	var k := 0
	for m in doc.model_index:
		if k >= 4:
			break
		if doc.model_index[m].contains("rsflx") or k == 0:
			sample.append(m)
			k += 1
	var bad := 0
	for m in sample:
		var t0 := Time.get_ticks_msec()
		var path := doc.model_path(m)
		var node := ModelCache.load_glb(path) if path != "" else null
		if node == null:
			print("FAIL %s (%s)" % [m, path])
			bad += 1
			continue
		var mats := 0
		var tex := 0
		for mi in node.find_children("*", "MeshInstance3D", true, false):
			for s in mi.mesh.get_surface_count():
				var mat := mi.get_active_material(s) as ShaderMaterial
				if mat:
					mats += 1
					if mat.get_shader_parameter("has_albedo"):
						tex += 1
		print("ok %s: %s, %d materials (%d textured), %d ms" % [m, ModelCache.bounds_of(node), mats, tex, Time.get_ticks_msec() - t0])
		node.free()
	print("RESULT: ", "PASS" if bad == 0 else "FAIL")
	quit(0 if bad == 0 else 1)
