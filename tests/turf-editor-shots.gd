## Screenshot harness for the editor redesign (not shipped: tests/* is excluded from export).
## Run: Godot_console.exe --path . --script res://tests/turf-editor-shots.gd -- <out_dir> <tag>
extends SceneTree

var out_dir := "C:/Users/themi/AppData/Local/Temp/turf-shots"
var tag := "x"


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() >= 1:
		out_dir = a[0]
	if a.size() >= 2:
		tag = a[1]
	run.call_deferred()


func shot(name: String) -> void:
	await create_timer(0.8).timeout
	await process_frame
	await process_frame
	var p := out_dir.path_join("%s-%s.png" % [tag, name])
	root.get_texture().get_image().save_png(p)
	print("SHOT ", p)


func open(shell: Control, dir: String) -> EditorUI:
	var ui := EditorUI.new()
	shell.add_child(ui)
	var err := ui.open_room(dir)
	if err != "":
		print("OPEN FAIL ", err)
		return null
	return ui


func click(se: Control, at: Vector2) -> void:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.position = at
	mb.pressed = true
	se._gui_input(mb)
	var up := mb.duplicate()
	up.pressed = false
	se._gui_input(up)


func run() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1440, 860)
	get_root().get_window().size = Vector2i(1440, 860)
	LiveLink.dir_override = out_dir.path_join("no-game")   # talk to nothing
	var live := LiveLink.new()
	live.name = "LiveLink"
	root.add_child(live)
	var shell := Control.new()
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shell.theme = UITheme.make()
	root.add_child(shell)
	var scratch := out_dir.path_join("rooms-%d" % Time.get_ticks_usec())
	var blank := scratch.path_join("building_2")
	print("blank: ", RoomCreator.create_blank(blank, "building_2"))
	var ui := open(shell, blank)
	if ui == null:
		quit(1)
		return
	await create_timer(1.5).timeout
	await shot("1-shape-empty")
	var se = ui.shape_ed
	se.set_tool("draw")
	var c: Vector2 = se.size * 0.5
	for off in [Vector2(-120, -80), Vector2(120, -80), Vector2(120, 80)]:
		click(se, c + off)
	await shot("2-shape-drawing")
	click(se, c + Vector2(-120, 80))
	var k := InputEventKey.new()
	k.keycode = KEY_ENTER
	k.pressed = true
	ui._input(k)
	await shot("3-shape-ready-to-apply")
	se.discard()
	ui.set_mode("props")
	ui.queue_free()
	await process_frame
	var full := scratch.path_join("building_3")
	print("full: ", RoomCreator.create(full, Vector3(12, 16, 4), "building_3", "building"))
	var ui2 := open(shell, full)
	if ui2 == null:
		quit(1)
		return
	await create_timer(2.0).timeout
	ui2.set_mode("props")
	await shot("4-3d-nothing-selected")
	var segs := Exterior.segments(ui2.doc)
	for seg in segs:
		if not seg.is_door and not seg.is_diag and seg.length >= 2:
			ui2._select_wall(seg)
			break
	await shot("5-3d-wall-selected")
	ui2._clear_wall_selection()
	var picked := -1
	for slot in ui2.doc.n:
		if ui2.doc.movable(slot) and ui2.ed.objs[slot].visible:
			picked = slot
			break
	print("prop slot ", picked)
	if picked >= 0:
		ui2.ed.select([picked])
		await shot("6-3d-prop-selected")
	ui2.ed.select([])
	ui2._show_building_section("roof")
	await shot("7-3d-roof")
	ui2.set_mode("props")
	ui2.open_shape()
	await shot("8-shape-existing")
	print("DONE")
	quit(0)
