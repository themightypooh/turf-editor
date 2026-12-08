## Headless test: verify ext_details (53 pipes, wires, HVAC, electrical, security, alley & interior pieces).
extends SceneTree

const BuildKitDetails := preload("res://app/kit_details.gd")
const LibraryPanel := preload("res://app/library.gd")


func _init() -> void:
	var bad := 0
	var gen := BuildKit.ensure_generated(false, true)
	if not bool(gen.get("ok", false)):
		print("FAIL ensure_generated: ", gen.get("err", ""))
		quit(1)
		return

	var models := BuildKitDetails.all_models()
	print("ext_details model count: ", models.size())
	for m in models:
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
		if BuildKit.label_of(m).is_empty():
			print("FAIL empty label for ", m)
			bad += 1

	for lm in ["kit_x_ur_fl_w", "kit_x_ur_em_l", "kit_x_in_chnd", "kit_x_in_trkl_4", "kit_x_in_neon_4"]:
		if not LibraryPanel.is_light_model(lm):
			print("FAIL is_light_model false for ", lm)
			bad += 1

	var scratch := "C:/Users/themi/AIScratch/mod-platform/test-details"
	if DirAccess.dir_exists_absolute(scratch):
		OS.execute("cmd", ["/c", "rmdir", "/s", "/q", scratch.replace("/", "\\")])
	var cerr := RoomCreator.create(scratch, Vector3(12, 16, 4.0), "det_test", "building")
	if cerr != "":
		print("FAIL RoomCreator.create: ", cerr)
		bad += 1
	else:
		var doc := RoomDoc.new()
		if doc.open_dir(scratch) != "":
			print("FAIL open_dir")
			bad += 1
		else:
			var root := Node3D.new()
			var ed := Editor.new()
			ed.setup(doc, root)
			for m in ["kit_x_pi_sp_4", "kit_x_wr_tr_4", "kit_x_in_crn_4", "kit_x_in_chnd", "kit_x_in_trkl_4", "kit_x_in_neon_4"]:
				if ed.mounting_style(m) != "ceil":
					print("FAIL ceil mounting_style for ", m)
					bad += 1
			for m in ["kit_x_pi_h4_stl", "kit_x_wr_4_sag", "kit_x_hv_d4", "kit_x_el_box_l", "kit_x_ur_cam", "kit_x_st_atm"]:
				if ed.mounting_style(m) != "hang":
					print("FAIL hang mounting_style for ", m)
					bad += 1
			for m in ["kit_x_el_gen", "kit_x_ur_fhy", "kit_x_ur_dmp", "kit_x_ur_rad_2", "kit_x_dr_roll_4", "kit_x_in_bar_4", "kit_x_in_gls_4", "kit_x_st_bus"]:
				if ed.mounting_style(m) != "stand":
					print("FAIL stand mounting_style for ", m)
					bad += 1
			for m in models:
				var cat := doc.cat_of(m)
				if not (cat in ["Power & Utility", "Alley & Trash", "Architecture", "Lighting", "Doors", "Street & Exterior"]):
					print("FAIL unexpected category for %s: %s" % [m, cat])
					bad += 1
			for m in ["kit_x_wr_4_sag", "kit_x_pi_h4_stl", "kit_x_hv_d4", "kit_x_ur_rad_2", "kit_x_ur_dmp", "kit_x_ur_cam"]:
				ed.place_model(m, [0.0, -4.0, 1.0], 0.0)
			root.free()
			var res := RoomBuild.build(doc)
			if res.is_empty() or not res[0]:
				print("FAIL RoomBuild.build: ", res)
				bad += 1
		if DirAccess.dir_exists_absolute(scratch):
			OS.execute("cmd", ["/c", "rmdir", "/s", "/q", scratch.replace("/", "\\")])

	print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d)" % bad)
	quit(0 if bad == 0 else 1)
