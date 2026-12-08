## Headless test: create a temporary building and sky room in AIScratch, load all generated GLBs,
## open via RoomDoc, and build spawns.json via RoomBuild.
extends SceneTree


func _init() -> void:
	var scratch := "C:/Users/themi/AIScratch/mod-platform/test-creator"
	_rmdir(scratch)
	var bad := 0

	var bld := scratch.path_join("bld-test")
	var err := RoomCreator.create(bld, Vector3(12, 16, 4.5), "bld_test", "building")
	if err != "":
		print("FAIL building create: ", err)
		bad += 1
	else:
		var doc := RoomDoc.new()
		var oe := doc.open_dir(bld)
		if oe != "":
			print("FAIL building open_dir: ", oe)
			bad += 1
		else:
			var dw = RoomBuild.find_doorway(doc)
			var sp_n := doc.spares().size()
			var ds = doc.source.get("doorway", {}).get("door_slot")
			print("building: %d slots, spares=%d, door_slot=%s, doorway=%s" % [doc.n, sp_n, ds, dw != null])
			if dw == null or sp_n != 300 or ds == null:
				bad += 1
			for m in ["bld_floor_4m", "bld_roof_4m", "bld_wall_4m", "bld_wall_door_4m", "bld_corner"]:
				var p := doc.model_path(m)
				var n := ModelCache.load_glb(p)
				if n == null:
					print("FAIL load_glb: ", m, " at ", p)
					bad += 1
				else:
					print("  glb ok %s bounds=%s" % [m, ModelCache.bounds_of(n)])
					n.free()
			# create() no longer silently builds; this test builds explicitly.
			# RoomBuild.build returns [ok, message].
			var res := RoomBuild.build(doc)
			if res.is_empty() or not res[0]:
				print("FAIL building build: ", res)
				bad += 1
			var sp = RoomDoc.read_json(bld.path_join("spawns.json"))
			if typeof(sp) != TYPE_DICTIONARY or sp.get("spawns", []).is_empty():
				print("FAIL building spawns.json")
				bad += 1

	var sky := scratch.path_join("sky-test")
	var serr := RoomCreator.create(sky, Vector3(16, 12, 4.5), "sky_test", "sky")
	if serr != "":
		print("FAIL sky create: ", serr)
		bad += 1
	else:
		var sdoc := RoomDoc.new()
		var soe := sdoc.open_dir(sky)
		if soe != "":
			print("FAIL sky open_dir: ", soe)
			bad += 1
		else:
			var sp_n := sdoc.spares().size()
			print("sky: %d slots, spares=%d" % [sdoc.n, sp_n])
			if sp_n != 300:
				bad += 1
			for m in ["sky_floor_4m_shell", "sky_ceiling_4m_shell", "sky_wall_x_4m_shell", "sky_wall_y_4m_shell"]:
				var p := sdoc.model_path(m)
				var n := ModelCache.load_glb(p)
				if n == null:
					print("FAIL load_glb: ", m, " at ", p)
					bad += 1
				else:
					print("  glb ok %s bounds=%s" % [m, ModelCache.bounds_of(n)])
					n.free()
			# create() no longer silently builds; this test builds explicitly.
			var res2 := RoomBuild.build(sdoc)
			if res2.is_empty() or not res2[0]:
				print("FAIL sky build: ", res2)
				bad += 1
			var sp = RoomDoc.read_json(sky.path_join("spawns.json"))
			if typeof(sp) != TYPE_DICTIONARY or sp.get("spawns", []).is_empty():
				print("FAIL sky spawns.json")
				bad += 1

	_rmdir(scratch)
	print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d)" % bad)
	quit(0 if bad == 0 else 1)


static func _rmdir(path: String) -> void:
	if DirAccess.dir_exists_absolute(path):
		OS.execute("cmd", ["/c", "rmdir", "/s", "/q", path.replace("/", "\\")])
