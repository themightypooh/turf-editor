## Screenshots of the asset browser's category tree (not shipped: tests/* is excluded from export).
## Run: Godot_console.exe --path . --script res://tests/turf-library-shots.gd -- <out_dir>
extends SceneTree

var out_dir := OS.get_temp_dir().path_join("turf-library-shots")


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() >= 1:
		out_dir = a[0]
	run.call_deferred()


func shot(name: String) -> void:
	await create_timer(2.5).timeout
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
	var room := out_dir.path_join("rooms-%d" % Time.get_ticks_usec()).path_join("building_3")
	print("room: ", RoomCreator.create(room, Vector3(12, 16, 4), "building_3", "building"))
	var ui := EditorUI.new()
	shell.add_child(ui)
	var err: String = ui.open_room(room)
	if err != "":
		print("OPEN FAIL ", err)
		quit(1)
		return
	await create_timer(2.0).timeout
	ui.set_mode("props")
	ui.open_asset_browser("Interior")
	await shot("1-interior")
	ui.library._select_tree("top", "Interior", "Seating/Chairs")
	await shot("2-seating-chairs")
	ui.library._select_tree("top", "Signs", "Road & traffic/Exits")
	await shot("3-signs-exits")
	ui.library._select_tree("top", "Letters", "Neon/Pink")
	await shot("4-letters-neon-pink")
	ui.library._select_tree("top", "MoreProps", "Food & drink")
	await shot("5-everything-else")
	var lib: LibraryPanel = ui.library
	print("DEFAULT W ", lib._split.get_child(0).size.x, " off=", lib._split.split_offset, " tw=", lib._tree_w, " split=", lib._split.size, " props=", lib._split.get_property_list().filter(func(p): return str(p.name).begins_with("split")).map(func(p): return p.name))
	var split: HSplitContainer = lib.find_children("*", "HSplitContainer", true, false)[0]
	split.split_offset = 0
	await shot("6-tree-narrow")
	print("RIGHT MIN ", (split.get_child(1) as Control).get_combined_minimum_size(), " expand ", (split.get_child(1) as Control).size_flags_horizontal, " left flags ", (split.get_child(0) as Control).size_flags_horizontal)
	var c: Control = split.get_child(0)
	while c:
		print("MIN %s %s size=%s" % [c.get_class(), c.get_combined_minimum_size(), c.size])
		c = c.get_child(0) as Control if c.get_child_count() > 0 else null
	split.split_offset = 340
	await shot("7-tree-wide")
	print("cat=%s q=%s group=%s shown=%d" % [lib.cat, lib.quick_filter, lib.group, lib._row_of.size()])
	print("DONE")
	quit(0)
