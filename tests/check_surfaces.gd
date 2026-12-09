## Headless test: verify Wall C (16 styles), new pitched roof materials (slt/cop/thc),
## and ext_surfaces (32 wallpapers, 8 ceilings, 8 roof/floor panels).
extends SceneTree

const BuildKitSurfaces := preload("res://app/kit_surfaces.gd")


func _init() -> void:
	var bad := 0
	var gen := BuildKit.ensure_generated(false, true)
	if not bool(gen.get("ok", false)):
		print("FAIL ensure_generated: ", gen.get("err", ""))
		quit(1)
		return

	var models := BuildKitSurfaces.all_models()
	print("ext_surfaces model count: ", models.size())
	var check_list: Array[String] = []
	for m in models:
		check_list.append(str(m))
	for st in BuildKitExtTex.WALL_C_STYLES:
		check_list.append("kit_bld_sk_4_4_%s" % st)
		check_list.append("kit_bld_kb1_sgl_4_%s" % st)
	for rm in ["slt", "cop", "thc"]:
		check_list.append("kit_bld_rs_4_%s" % rm)
		check_list.append("kit_bld_rr_4_%s" % rm)
		check_list.append("kit_bld_rh_8_%s" % rm)

	for m in check_list:
		if m.length() > 25:
			print("FAIL name > 25 chars: ", m)
			bad += 1
		var p := BuildKit.kit_dir().path_join(m + ".glb")
		if not FileAccess.file_exists(p):
			print("FAIL missing GLB: ", p)
			bad += 1
			continue
		var n := ModelCache.load_glb(p)
		if n == null:
			print("FAIL load_glb: ", m)
			bad += 1
		else:
			var b := ModelCache.bounds_of(n)
			if b.size.length() < 0.05:
				print("FAIL degenerate bounds for %s: %s" % [m, b])
				bad += 1
			n.free()

	var scratch := "C:/Users/themi/AIScratch/mod-platform/test-surfaces"
	if DirAccess.dir_exists_absolute(scratch):
		OS.execute("cmd", ["/c", "rmdir", "/s", "/q", scratch.replace("/", "\\")])
	var cerr := RoomCreator.create(scratch, Vector3(12, 16, 4.0), "surf_test", "building")
	if cerr != "":
		print("FAIL RoomCreator.create: ", cerr)
		bad += 1
	else:
		var doc := RoomDoc.new()
		var oerr := doc.open_dir(scratch)
		if oerr != "":
			print("FAIL open_dir: ", oerr)
			bad += 1
		else:
			var root := Node3D.new()
			var ed := Editor.new()
			ed.setup(doc, root)
			for m in models:
				if doc.cat_of(m) != "Wallpapers & Surfaces":
					print("FAIL category for %s: %s" % [m, doc.cat_of(m)])
					bad += 1
				var lbl := BuildKit.label_of(m)
				if lbl.is_empty():
					print("FAIL empty label for ", m)
					bad += 1
			for m in ["kit_x_wp_4_dec", "kit_x_wp4_dec"]:
				if ed.mounting_style(m) != "stand":
					print("FAIL mounting_style for %s: %s" % [m, ed.mounting_style(m)])
					bad += 1
			if ed.mounting_style("kit_x_clg_4_tin") != "ceil":
				print("FAIL mounting_style for kit_x_clg_4_tin: ", ed.mounting_style("kit_x_clg_4_tin"))
				bad += 1
			if ed.mounting_style("kit_x_rfp_4_grs") != "stand":
				print("FAIL mounting_style for kit_x_rfp_4_grs: ", ed.mounting_style("kit_x_rfp_4_grs"))
				bad += 1
			ed.place_model("kit_x_wp_4_dec", [0.0, -2.0, 0.0], 0.0)
			ed.place_model("kit_x_clg_4_tin", [0.0, 0.0, 3.8], 0.0)
			ed.place_model("kit_x_rfp_4_grs", [0.0, 0.0, 4.3], 0.0)
			root.free()
			var res := RoomBuild.build(doc)
			if res.is_empty() or not res[0]:
				print("FAIL RoomBuild.build: ", res)
				bad += 1
		if DirAccess.dir_exists_absolute(scratch):
			OS.execute("cmd", ["/c", "rmdir", "/s", "/q", scratch.replace("/", "\\")])

	print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d)" % bad)
	quit(0 if bad == 0 else 1)
