## Screenshots of Building styles in use (not shipped: tests/* is excluded from export).
## Run hidden: Godot_console.exe --path . --position -6000,-6000 --script res://tests/turf-styles-shots.gd -- <out_dir>
extends SceneTree

var out_dir := OS.get_temp_dir().path_join("turf-styles-shots")


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() >= 1:
		out_dir = a[0]
	run.call_deferred()


func shot(name: String, wait := 2.5) -> void:
	await create_timer(wait).timeout
	await process_frame
	await process_frame
	var p := out_dir.path_join("%s.png" % name)
	root.get_texture().get_image().save_png(p)
	print("SHOT ", p)


func run() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1440, 860)
	get_root().get_window().size = Vector2i(1440, 860)
	LiveLink.dir_override = out_dir.path_join("no-game")
	var live := LiveLink.new()
	live.name = "LiveLink"
	root.add_child(live)
	var shell := Control.new()
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shell.theme = UITheme.make()
	root.add_child(shell)
	var room := out_dir.path_join("rooms-%d" % Time.get_ticks_usec()).path_join("styles")
	print("room: ", RoomCreator.create(room, Vector3(12, 12, 4), "styles", "building"))
	var ui := EditorUI.new()
	shell.add_child(ui)
	var err: String = ui.open_room(room)
	if err != "":
		print("OPEN FAIL ", err)
		quit(1)
		return
	await create_timer(2.0).timeout
	ui.set_mode("props")
	ui.open_asset_browser("Building Styles")
	await shot("1-building-styles")
	ui.library._select_tree("top", "Building Styles", "Wall attachments")
	await shot("2-wall-attachments")
	# a front wall piece with a style, stacked attachments, and three rooftop pieces
	var doc := ui.doc
	var picked: Dictionary = {}
	for seg in Exterior.segments(doc):
		if not seg.is_diag and not seg.is_door and float(seg.length) >= 3.9 and int(seg.floor) == 0:
			picked = seg
			break
	ui._select_wall_side([str(picked.segkey)])
	ui.apply_wall_styles(ui.wall_targets(), [["arch3", "pharmacy"], ["arch5", "cctvpair"], ["arch5", "sconcrow"], ["arch4", "ductrun"]])
	for pair in [["arch3", "wtower"], ["arch4", "satdish"], ["arch4", "cooltwr"]]:
		ui.toggle_roof_style(pair[0], pair[1])
	ui.close_inspector()
	ui.set_view("3d")
	if not ui.view3d.outside:
		ui._toggle_outside()
	await shot("3-building", 4.0)
	print("DONE")
	quit(0)
