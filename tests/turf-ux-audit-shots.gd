## UX audit screenshots of every screen (not shipped: tests/* is excluded from export).
## Run in a HIDDEN window (never a visible one):
##   Start-Process <godot_console.exe> -WindowStyle Hidden -ArgumentList '--path','<proj>','--position','-6000,-6000','--script','res://tests/turf-ux-audit-shots.gd','--','<out_dir>','<tag>'
extends SceneTree

var out_dir := "C:/Users/themi/AIScratch/mod-platform/shots/audit"
var tag := "u"


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() >= 1:
		out_dir = a[0]
	if a.size() >= 2:
		tag = a[1]
	run.call_deferred()


func shot(name: String, wait := 0.8) -> void:
	Input.warp_mouse(Vector2(4, 4))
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
	root.gui_embed_subwindows = true
	LiveLink.dir_override = out_dir.path_join("no-game")
	var live := LiveLink.new()
	live.name = "LiveLink"
	root.add_child(live)
	var shell := Control.new()
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shell.theme = UITheme.make()
	root.add_child(shell)

	var home := HomeScreen.new()
	shell.add_child(home)
	await shot("01-home", 1.5)
	home.queue_free()
	await process_frame

	var scratch := out_dir.path_join("rooms-%d" % Time.get_ticks_usec())
	var full := scratch.path_join("building_a")
	RoomCreator.create(full, Vector3(12, 16, 4), "building_a", "building")
	var ui := EditorUI.new()
	shell.add_child(ui)
	if ui.open_room(full) != "":
		quit(1)
		return
	await create_timer(2.0).timeout
	ui.set_mode("props")
	await shot("02-editor-start", 1.0)

	# a prop selected
	for i in ui.doc.n:
		if ui.doc.movable(i) and not ui.doc.state(i).hidden:
			ui.ed.select([i])
			break
	await shot("03-prop-selected")
	ui.ed.select([])

	ui.open_asset_browser("")
	await shot("04-asset-browser", 2.5)
	ui.open_asset_browser("zzzznothing")
	await shot("05-asset-browser-no-hits", 1.0)
	ui.set_tab("library")

	for key in ["signs", "place", "generate"]:
		ui._open_building_bar(key)
		await shot("06-bar-%s" % key, 1.0)
	ui.close_inspector()

	ui.set_view("plan")
	await shot("07-plan-view", 1.2)
	ui.set_view("3d")

	ui.open_history()
	await shot("08-history")
	ui.close_palette()
	ui._input(_esc())

	ui.open_build_popover()
	await shot("09-build-popover")
	ui._input(_esc())

	ui._toggle_help(true)
	await shot("10-help")
	ui._toggle_help(false)

	ui.toast("Saved.", "ok", 4000)
	await shot("11-toast", 0.3)

	ui.open_shape()
	await shot("12-shape-existing", 1.2)
	ui.set_mode("props")

	ui._set_left_open(false)
	await shot("13-left-closed")
	print("DONE")
	quit(0)


func _esc() -> InputEventKey:
	var k := InputEventKey.new()
	k.keycode = KEY_ESCAPE
	k.pressed = true
	return k
