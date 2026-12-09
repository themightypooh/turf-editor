## Screenshots for the UI/UX overhaul (not shipped: tests/* is excluded from export).
## Run windowed: Godot_console.exe --path . --script res://tests/turf-overhaul-shots.gd -- <out_dir> <tag>
## Home screen (and its card menu), several walls selected, the roof picker with preview cards,
## a gable roof in 3D, the windows picker and the command palette.
extends SceneTree

var out_dir := "C:/Users/themi/AIScratch/mod-platform/shots/overhaul"
var tag := "after"


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() >= 1:
		out_dir = a[0]
	if a.size() >= 2:
		tag = a[1]
	run.call_deferred()


func shot(name: String, wait := 0.8) -> void:
	await create_timer(wait).timeout
	await process_frame
	await process_frame
	var p := out_dir.path_join("%s-%s.png" % [tag, name])
	root.get_texture().get_image().save_png(p)
	print("SHOT ", p)


func run() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1440, 860)
	get_root().get_window().size = Vector2i(1440, 860)
	root.gui_embed_subwindows = true      # so popups land in the screenshot
	LiveLink.dir_override = out_dir.path_join("no-game")
	var live := LiveLink.new()
	live.name = "LiveLink"
	root.add_child(live)
	var shell := Control.new()
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shell.theme = UITheme.make()
	root.add_child(shell)

	# --- home (reads the real rooms folder; changes nothing)
	var home := HomeScreen.new()
	shell.add_child(home)
	await shot("1-home", 1.5)
	var cards := home.find_children("*", "MenuButton", true, false)
	if not cards.is_empty():
		var mb: MenuButton = cards[0]
		mb.show_popup()
		await shot("2-home-card-menu")
		mb.get_popup().hide()
	home.queue_free()
	await process_frame

	# --- editor on a scratch building
	var scratch := out_dir.path_join("rooms-%d" % Time.get_ticks_usec())
	var full := scratch.path_join("building_x")
	print("full: ", RoomCreator.create(full, Vector3(12, 16, 4), "building_x", "building"))
	var ui := EditorUI.new()
	shell.add_child(ui)
	var err := ui.open_room(full)
	if err != "":
		print("OPEN FAIL ", err)
		quit(1)
		return
	await create_timer(2.0).timeout
	ui.set_mode("props")
	var segs := Exterior.segments(ui.doc)
	var picked := 0
	for seg in segs:
		if not seg.is_door and not seg.is_diag and seg.length >= 2 and picked < 3:
			var have := false
			for t in ui.wall_targets():
				if str(t.segkey) == str(seg.segkey):
					have = true
			if have:
				continue   # a piece of a wall that is already picked; clicking it again would drop it
			var before := ui.wall_targets().size()
			ui._select_wall(seg, false, picked > 0)
			if ui.wall_targets().size() > before:
				picked += 1
	await shot("3-walls-selected")
	var ep = ui.ext_panel
	ep._open_windows_picker()
	await shot("4-windows-picker", 2.5)
	if ep._finish_pop:
		ep._finish_pop.hide()
	ui._clear_wall_selection()
	ui.apply_roof_fields({"kind": "gable", "mat": "ter", "infill": "match"})
	ui._show_building_section("roof")
	await shot("5-roof-picker", 6.0)
	ui.close_inspector()
	ui.view3d.frame(true)
	ui.view3d.yaw = 0.7
	ui.view3d.pitch = -0.42
	ui.view3d._update_cam()
	await shot("6-roof-gable-3d", 1.5)
	ui.apply_roof_fields({"kind": "hip", "mat": "shg"})
	ui.view3d.yaw = 2.4
	ui.view3d._update_cam()
	await shot("7-roof-hip-shingle", 1.5)
	ui.open_palette()
	await shot("8-command-palette")
	ui.close_palette()
	print("DONE")
	quit(0)
