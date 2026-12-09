## Screenshots of "What should T.U.R.F. load?" and the home screen while props load (not shipped).
## Run hidden: Godot_console.exe --path . --position -6000,-6000 --script res://tests/turf-load-chooser-shots.gd -- <out_dir> <fast_index_dir> <full_index_dir>
extends SceneTree


func _initialize() -> void:
	run.call_deferred()


func shot(out: String, name: String, wait := 1.0) -> void:
	await create_timer(wait).timeout
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))
	print("SHOT ", name)


func _copy_tree(src: String, dst: String) -> void:
	DirAccess.make_dir_recursive_absolute(dst)
	for f in DirAccess.get_files_at(src):
		DirAccess.copy_absolute(src.path_join(f), dst.path_join(f))
	for d in DirAccess.get_directories_at(src):
		_copy_tree(src.path_join(d), dst.path_join(d))


func run() -> void:
	var a := OS.get_cmdline_user_args()
	var out: String = a[0]
	DirAccess.make_dir_recursive_absolute(out)
	root.size = Vector2i(1440, 860)
	get_root().get_window().size = Vector2i(1440, 860)
	get_root().gui_embed_subwindows = true   # dialogs inside the window, so the screenshot has them
	ModelLoad.base_override = out.path_join("base")
	DirAccess.make_dir_recursive_absolute(ModelLoad.base_override)
	var cf := ModelLoad.load_cfg()
	cf.set_value("library", "sixng", "D:/POOH6-mods/dist/turf/sixng.exe")
	cf.set_value("library", "game", "D:/POOH6")
	ModelLoad.save_cfg(cf)
	var shell := Control.new()
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shell.theme = UITheme.make()
	root.add_child(shell)
	var ch := LoadChooser.new()
	shell.add_child(ch)
	ch.open()
	await shot(out, "1-chooser-first-run")
	ch._preset("Everything")
	await shot(out, "2-chooser-everything", 0.3)
	ch.hide()
	# with the user's own index read: real counts, loaded groups marked
	_copy_tree(a[1].path_join("index"), ModelLoad.work_dir().path_join("index"))
	_copy_tree(a[2].path_join("index"), ModelLoad.coverage_work("D:/POOH6").path_join("index"))
	FileAccess.open(ModelLoad.coverage_work("D:/POOH6").path_join("ready"), FileAccess.WRITE)
	var ld := PropLoader.get_or_make(self)
	await process_frame
	ld.start("D:/POOH6", ["lights"], false)
	var home := HomeScreen.new()
	shell.add_child(home)
	await create_timer(12.0).timeout
	home._ml_refresh()
	await shot(out, "3-home-loading", 0.5)
	while ld.busy():
		await create_timer(1.0).timeout
	home._ml_refresh()
	ch.open()
	await shot(out, "4-load-more", 0.5)
	print("DONE")
	quit(0)
