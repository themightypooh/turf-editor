## End-to-end check of the bulk prop loader against the real game (needs D:/POOH6 and a window for
## the previews; run hidden off-screen). Loads one group into a scratch library, then checks every
## prop arrived with editor-size textures and a saved preview, and that a second start resumes.
## Run: Godot_console.exe --path . --position -6000,-6000 --script res://tests/turf-prop-loader-check.gd -- <scratch> [group] [fast_index_dir] [full_index_dir]
extends SceneTree

var errors := 0


func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		errors += 1


func _initialize() -> void:
	run.call_deferred()


func _copy_index(src: String, dst: String) -> void:
	_copy_tree(src.path_join("index"), dst.path_join("index"))


func _copy_tree(src: String, dst: String) -> void:
	DirAccess.make_dir_recursive_absolute(dst)
	for f in DirAccess.get_files_at(src):
		DirAccess.copy_absolute(src.path_join(f), dst.path_join(f))
	for d in DirAccess.get_directories_at(src):
		_copy_tree(src.path_join(d), dst.path_join(d))


func run() -> void:
	var a := OS.get_cmdline_user_args()
	var scratch: String = a[0]
	var group: String = a[1] if a.size() > 1 else "lights"
	var game := "D:/POOH6"
	ModelLoad.base_override = scratch.path_join("base")
	DirAccess.make_dir_recursive_absolute(ModelLoad.base_override)
	var cf := ModelLoad.load_cfg()
	cf.set_value("library", "sixng", "D:/POOH6-mods/dist/turf/sixng.exe")
	ModelLoad.save_cfg(cf)
	# reuse indexes built before so the check takes minutes, not the 9 minute first read
	if a.size() > 2 and not FileAccess.file_exists(ModelLoad.work_dir().path_join("index/levels.json")):
		_copy_index(a[2], ModelLoad.work_dir())
	if a.size() > 3 and not ModelLoad.coverage_ready(game):
		_copy_index(a[3], ModelLoad.coverage_work(game))
		FileAccess.open(ModelLoad.coverage_work(game).path_join("ready"), FileAccess.WRITE)
	var ld := PropLoader.get_or_make(self)
	await process_frame
	var t0 := Time.get_ticks_msec()
	var err := ld.start(game, [group], false)
	check(err == "", "loader starts (%s)" % err)
	var last := 0
	while ld.busy() and Time.get_ticks_msec() - t0 < 1200000:
		await create_timer(0.5).timeout
		if Time.get_ticks_msec() - last > 5000:
			last = Time.get_ticks_msec()
			print("  %s: %d/%d props, %d failed, %d previews, %.0f%%, eta %d s" % [ld.stage_text(), ld.extracted, ld.total, ld.failed, ld.rendered, ld.progress() * 100.0, ld.eta_seconds()])
	var secs := (Time.get_ticks_msec() - t0) / 1000.0
	print("TIME %.1f s for %d props (%.1f props/s), %d failed" % [secs, ld.total, ld.total / maxf(secs, 0.1), ld.failed])
	check(not ld.busy(), "load finished")
	check(ld.total > 0 and ld.extracted + ld.failed == ld.total, "every queued prop was handled (%d + %d of %d)" % [ld.extracted, ld.failed, ld.total])
	check(ld.failed <= ld.total / 50, "few props failed to export (%d)" % ld.failed)
	# every prop on disk has a preview
	var root := ModelLoad.props_root()
	var doc := RoomDoc.new()
	doc._scan_root(root)
	for m in doc.model_index:
		doc.shared_from[m] = root
	var no_thumb := doc.model_index.keys().filter(func(m): return not FileAccess.file_exists(doc.thumb_path(m)))
	check(doc.model_index.size() >= ld.extracted and no_thumb.is_empty(), "every loaded prop has a saved preview (%d props, missing %s)" % [doc.model_index.size(), no_thumb.slice(0, 4)])
	# editor-size textures, full-size ones emptied
	var web := DirAccess.get_files_at(root.path_join("textures_web/ttpf")).size() if DirAccess.dir_exists_absolute(root.path_join("textures_web/ttpf")) else 0
	var full_bytes := 0
	var web_bytes := 0
	for f in DirAccess.get_files_at(root.path_join("textures/ttpf")):
		full_bytes += FileAccess.get_size(root.path_join("textures/ttpf").path_join(f))
	for f in DirAccess.get_files_at(root.path_join("textures_web/ttpf")):
		web_bytes += FileAccess.get_size(root.path_join("textures_web/ttpf").path_join(f))
	print("DISK textures: full %.1f MB left, web %.1f MB in %d files" % [full_bytes / 1048576.0, web_bytes / 1048576.0, web])
	check(web > 0 and full_bytes < web_bytes, "textures cut to editor size and the full-size copies emptied")
	# a loaded model uses the small textures
	var some: String = doc.model_index.values()[doc.model_index.size() / 2]
	var node := ModelCache.load_glb(some)
	var biggest := 0
	var textured := 0
	for mi in node.find_children("*", "MeshInstance3D", true, false):
		for si in (mi as MeshInstance3D).mesh.get_surface_count():
			var mat = (mi as MeshInstance3D).mesh.surface_get_material(si)
			if mat is ShaderMaterial:
				for pr in mat.shader.get_shader_uniform_list():
					var v = mat.get_shader_parameter(pr.name)
					if v is Texture2D:
						textured += 1
						biggest = maxi(biggest, maxi(v.get_width(), v.get_height()))
	check(textured > 0 and biggest <= 512, "a loaded prop is textured from the small copies (%d textures, largest %d px)" % [textured, biggest])
	node.free()
	# resume: a second start finds everything done
	var t1 := Time.get_ticks_msec()
	ld.start(game, [group], false)
	while ld.busy() and Time.get_ticks_msec() - t1 < 300000:
		await create_timer(0.25).timeout
	check(ld.extracted == ld.total - ld.failed and (Time.get_ticks_msec() - t1) < 60000, "starting again only checks what is there (%.1f s)" % ((Time.get_ticks_msec() - t1) / 1000.0))
	print("RESULT ", "PASS" if errors == 0 else "FAIL (%d)" % errors)
	quit(0 if errors == 0 else 1)
