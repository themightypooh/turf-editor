## Headless test: generate the ext_arch kit, load every GLB, verify metadata & placement/build.
extends SceneTree

const BuildKitArch := preload("res://app/kit_arch.gd")


func _init() -> void:
	var bad := 0
	var gen := BuildKit.ensure_generated(false, true)
	if not bool(gen.get("ok", false)):
		print("FAIL ensure_generated: ", gen.get("err", ""))
		quit(1)
		return

	var models := BuildKitArch.all_models()
	print("ext_arch model count: ", models.size())
	var doc := RoomDoc.new()
	var ed := Editor.new()
	ed.doc = doc
	for m in models:
		if m.length() > 25:
			print("FAIL name > 25 chars: ", m)
			bad += 1
		var path := BuildKit.kit_dir().path_join(m + ".glb")
		if not FileAccess.file_exists(path):
			print("FAIL missing GLB: ", path)
			bad += 1
			continue
		var node := ModelCache.load_glb(path)
		if node == null:
			print("FAIL load_glb: ", m)
			bad += 1
		else:
			var b := ModelCache.bounds_of(node)
			if b.size.length() < 0.05:
				print("FAIL degenerate bounds for %s: %s" % [m, b])
				bad += 1
			node.free()
		var lbl := BuildKit.label_of(m)
		if lbl.is_empty():
			print("FAIL empty label for ", m)
			bad += 1
		if not ed.front_faces_neg_y(m):
			print("FAIL front_faces_neg_y false for ", m)
			bad += 1

	# Verify mounting_style expectations
	for m in ["kit_x_ov_4_drk", "kit_x_fe_full4", "kit_x_bw_2_wht", "kit_x_cb_stn", "kit_x_ac_w", "kit_x_pt_4_drk", "kit_x_dm_wht", "kit_x_pd_4_stn", "kit_x_lv_4_drk"]:
		if ed.mounting_style(m) != "hang":
			print("FAIL expected hang mounting_style for %s, got %s" % [m, ed.mounting_style(m)])
			bad += 1
	for m in ["kit_x_co_4_wht", "kit_x_bm_4_wod"]:
		if ed.mounting_style(m) != "ceil":
			print("FAIL expected ceil mounting_style for %s, got %s" % [m, ed.mounting_style(m)])
			bad += 1
	for m in ["kit_x_wk_4_irn", "kit_x_ar_4_stn", "kit_x_st_4_wod", "kit_x_rl_4_irn", "kit_x_pg_4_wod", "kit_x_br_4_gls", "kit_x_sp_4_irn", "kit_x_mz_4_wod", "kit_x_rt_pgh_cnc", "kit_x_fp_brk", "kit_x_gz_4_wod", "kit_x_st_lp_irn", "kit_x_fl_4_stn", "kit_x_tr_2_wod", "kit_x_in_ar_wht"]:
		if ed.mounting_style(m) != "stand":
			print("FAIL expected stand mounting_style for %s, got %s" % [m, ed.mounting_style(m)])
			bad += 1

	# Place representative pieces in a temporary building room and run RoomBuild.build()
	var scratch := "C:/Users/themi/AIScratch/mod-platform/test-arch"
	if DirAccess.dir_exists_absolute(scratch):
		OS.execute("cmd", ["/c", "rmdir", "/s", "/q", scratch.replace("/", "\\")])
	var cerr := RoomCreator.create(scratch, Vector3(12, 16, 4.0), "arch_test", "building")
	if cerr != "":
		print("FAIL RoomCreator.create: ", cerr)
		bad += 1
	else:
		var bdoc := RoomDoc.new()
		var oerr := bdoc.open_dir(scratch)
		if oerr != "":
			print("FAIL open_dir: ", oerr)
			bad += 1
		else:
			for m in models:
				var cat := bdoc.cat_of(m)
				var ok_cat := cat == "Lighting" if m.begins_with("kit_x_st_lp_") else (cat in ["Architecture", "Power & Utility"])
				if not ok_cat:
					print("FAIL unexpected category for %s: %s" % [m, cat])
					bad += 1
			var root := Node3D.new()
			var bed := Editor.new()
			bed.setup(bdoc, root)
			var sample := ["kit_x_wk_4_irn", "kit_x_ov_4_drk", "kit_x_ar_4_stn", "kit_x_fe_full4", "kit_x_bw_2_wht", "kit_x_pl_2_stn", "kit_x_br_4_gls", "kit_x_sp_4_irn", "kit_x_mz_4_wod", "kit_x_rt_pgh_cnc", "kit_x_fp_brk", "kit_x_tr_2_wod", "kit_x_st_lp_irn"]
			for idx in sample.size():
				var slot := bed.place_model(sample[idx], [float(idx) * 2.0, -4.0, 0.0], 0.0)
				if slot < 0:
					print("FAIL place_model: ", sample[idx])
					bad += 1
			root.free()
			var res := RoomBuild.build(bdoc)
			if res.is_empty() or not res[0]:
				print("FAIL RoomBuild.build: ", res)
				bad += 1
			else:
				print("RoomBuild.build ok: ", res[1])
		if DirAccess.dir_exists_absolute(scratch):
			OS.execute("cmd", ["/c", "rmdir", "/s", "/q", scratch.replace("/", "\\")])

	print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d)" % bad)
	quit(0 if bad == 0 else 1)
