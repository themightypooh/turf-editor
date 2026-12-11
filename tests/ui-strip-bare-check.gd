## Proof for the bare editor (branch ui-strip-bare). Runs the real app (main.tscn) in a hidden window.
##
##   godot --path . --position -6000,-6000 --resolution 1440x1040 --script res://tests/ui-strip-bare-check.gd -- --phase bare --room <scratch room copy> --out <dir>
##   ... --phase edit --room <scratch room copy> --out <dir>
##   ... --phase map  --area=<room dir whose circle to reopen> --out <dir>
##
## bare: the room opens with only the 3D view + the Asset Browser button, the camera moves, the button
##       opens the Asset Browser in one click, nothing in the room folder changes, then Ctrl+Q quits.
## edit: an edit made through EditorOps, saved with Ctrl+S, reloads identical in a fresh editor; undo/redo.
## map:  Home -> Open area -> the map -> Open on a picked circle -> the bare editor shows that area.
## Writes <out>/<phase>.json (checks) and PNG screenshots. Use scratch copies of rooms: edit/map write to them.
extends SceneTree

var out := ""
var results := []
var facts := {}
var failed := 0


func _initialize() -> void:
	DisplayServer.window_set_position(Vector2i(-6000, -6000))
	_run.call_deferred()


## --name value, or --name=value (the = form keeps a room path away from main.gd's own room argument).
func arg(name: String, def := "") -> String:
	var a := OS.get_cmdline_user_args()
	for i in a.size():
		if a[i] == name and i + 1 < a.size():
			return a[i + 1]
		if a[i].begins_with(name + "="):
			return a[i].substr(name.length() + 1)
	return def


func check(ok: bool, what: String) -> bool:
	results.append({"ok": ok, "check": what})
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		failed += 1
	return ok


func frames(n: int) -> void:
	for k in n:
		await process_frame


func shot(name: String) -> void:
	await frames(6)
	RenderingServer.force_draw()
	await frames(2)
	var img := root.get_texture().get_image()
	img.save_png(out.path_join(name))
	print("SHOT ", out.path_join(name))


func write_results(phase: String) -> void:
	var f := FileAccess.open(out.path_join(phase + ".json"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"phase": phase, "failed": failed, "checks": results, "facts": facts}, "  "))
	f.close()


## sha256 of every file in a room folder (recursively), so "nothing changed" covers every file.
static func folder_hashes(dir: String, rel := "") -> Dictionary:
	var outd := {}
	var d := DirAccess.open(dir.path_join(rel))
	if d == null:
		return outd
	d.include_hidden = true
	for f in d.get_files():
		var p := rel.path_join(f) if rel != "" else f
		outd[p] = FileAccess.get_sha256(dir.path_join(p))
	for sub in d.get_directories():
		outd.merge(folder_hashes(dir, rel.path_join(sub) if rel != "" else sub))
	return outd


func start_main() -> Control:
	var main: Control = load("res://main.tscn").instantiate()
	root.add_child(main)
	await frames(3)
	return main


func wait_models(ui, seconds: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < seconds * 1000.0:
		if ui.ed and not is_instance_valid(AreaFetch.live) and not ui.ed.models.busy() and ui.ed.models.done >= ui.ed.models.total:
			break
		await create_timer(0.2).timeout
	await frames(10)


## Every visible Control / Window that is not the 3D view or the Asset Browser drawer (its bar, handle and grid).
func stray_ui(main: Control, ui) -> Array:
	var allowed_roots: Array = [ui.view3d, ui.asset_drawer, ui.drawer_handle, ui._bar, ui._msg]
	var bad := []
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var skip := false
		for a in allowed_roots:
			if n == a:
				skip = true
		if skip:
			continue
		if n is Window and n != root and (n as Window).visible:
			bad.append("Window " + str(n.get_path()))
		if n is Control and (n as Control).is_visible_in_tree():
			var plain: bool = n == main or n == ui or n == ui.workspace or n == ui.view_box or (n is ColorRect and n.get_parent() == ui)
			if not plain:
				bad.append("%s (%s)" % [str(n.get_path()), n.get_class()])
				continue
		for c in n.get_children():
			stack.append(c)
	return bad


func key(code: Key, ctrl := false) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.ctrl_pressed = ctrl
	e.pressed = true
	Input.parse_input_event(e)
	await frames(2)
	var u := e.duplicate()
	u.pressed = false
	Input.parse_input_event(u)
	await frames(2)


func mouse_button(pos: Vector2, button: MouseButton, pressed: bool, mask := 0) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.position = pos
	e.global_position = pos
	e.pressed = pressed
	e.button_mask = mask
	Input.parse_input_event(e)
	await frames(2)


func mouse_move(pos: Vector2, rel: Vector2, mask: int) -> void:
	var e := InputEventMouseMotion.new()
	e.position = pos
	e.global_position = pos
	e.relative = rel
	e.button_mask = mask
	Input.parse_input_event(e)
	await frames(1)


func click(pos: Vector2) -> void:
	var m := InputEventMouseMotion.new()
	m.position = pos
	m.global_position = pos
	Input.parse_input_event(m)
	await frames(2)
	await mouse_button(pos, MOUSE_BUTTON_LEFT, true, MOUSE_BUTTON_MASK_LEFT)
	await mouse_button(pos, MOUSE_BUTTON_LEFT, false, 0)


func cam_state(v: View3D) -> Dictionary:
	var p := v.cam.global_position
	return {"pos": [snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001)], "yaw": v.yaw, "pitch": v.pitch, "dist": v.dist}


func _run() -> void:
	out = arg("--out", OS.get_user_data_dir())
	DirAccess.make_dir_recursive_absolute(out)
	var phase := arg("--phase", "bare")
	await frames(2)
	# keep the window off every screen (some launches leave it at 0, 0)
	if DisplayServer.window_get_position() != Vector2i(-6000, -6000):
		print("window was at %s: moving it to -6000,-6000" % DisplayServer.window_get_position())
		DisplayServer.window_set_position(Vector2i(-6000, -6000))
	await frames(3)
	var wp := DisplayServer.window_get_position()
	var ws := DisplayServer.window_get_size()
	print("PHASE %s  window at %s size %s  os-focused=%s  no_focus=%s" % [phase, wp, ws, DisplayServer.window_is_focused(), DisplayServer.window_get_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS)])
	facts["window_position"] = [wp.x, wp.y]
	facts["window_size"] = [ws.x, ws.y]
	facts["window_no_focus_flag"] = DisplayServer.window_get_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS)
	match phase:
		"bare":
			await phase_bare()
		"edit":
			await phase_edit()
		"map":
			await phase_map()
	write_results(phase)
	print("DONE %s failed=%d" % [phase, failed])
	quit(1 if failed > 0 else 0)


# ================================================================ bare: open, look, browse, untouched, Ctrl+Q
func phase_bare() -> void:
	var room := arg("--room")
	var before := folder_hashes(room)
	facts["room"] = room
	facts["files_before"] = before
	var main := await start_main()
	var ui = main._editor
	if not check(ui != null and ui is EditorUI and ui.ed != null, "old room opened in the editor via main.gd --room"):
		return
	await wait_models(ui, 120.0)
	check(ui.doc.n > 0, "room has %d placements loaded" % ui.doc.n)
	check(ui.ed.mode == "3d" and ui.view3d.is_visible_in_tree(), "3D view is showing")
	var stray := stray_ui(main, ui)
	facts["stray_ui_closed"] = stray
	check(stray.is_empty(), "bare: nothing visible but the 3D view and the Asset Browser drawer bar (strays: %s)" % str(stray))
	var vp_rect := Rect2(Vector2.ZERO, root.get_visible_rect().size)
	var br: Rect2 = ui.asset_button.get_global_rect()
	facts["asset_button"] = {"text": ui.asset_button.text, "rect": [br.position.x, br.position.y, br.size.x, br.size.y],
		"font_size": ui.asset_button.get_theme_font_size("font_size")}
	check(ui.asset_button.is_visible_in_tree() and vp_rect.encloses(br) and br.size.x > 150 and br.size.y > 40,
		"Asset Browser button is on screen and big (%dx%d px at %d,%d)" % [br.size.x, br.size.y, br.position.x, br.position.y])
	check(ui.asset_button.get_theme_font_size("font_size") >= 20, "Asset Browser button text is %d px" % ui.asset_button.get_theme_font_size("font_size"))
	check(not ui.is_asset_browser_open(), "Asset Browser starts closed")
	var bar: Rect2 = ui.asset_drawer.get_global_rect()
	check(bar.end.y >= vp_rect.end.y - 1.0 and bar.size.x >= vp_rect.size.x - 1.0, "the drawer bar runs along the bottom of the window (%s)" % str(bar))
	await shot("bare_room.png")

	# ---- camera: wheel zoom, middle-drag orbit, shift+middle-drag pan, all through real input events
	var v: View3D = ui.view3d
	var c := v.get_global_rect().get_center()
	var c0 := cam_state(v)
	for k in 3:
		await mouse_button(c, MOUSE_BUTTON_WHEEL_UP, true)
		await mouse_button(c, MOUSE_BUTTON_WHEEL_UP, false)
	await frames(4)
	var c1 := cam_state(v)
	await mouse_button(c, MOUSE_BUTTON_MIDDLE, true, MOUSE_BUTTON_MASK_MIDDLE)
	var p := c
	for k in 12:
		p += Vector2(14, 4)
		await mouse_move(p, Vector2(14, 4), MOUSE_BUTTON_MASK_MIDDLE)
	await mouse_button(p, MOUSE_BUTTON_MIDDLE, false)
	await frames(4)
	var c2 := cam_state(v)
	facts["camera"] = {"start": c0, "after_zoom": c1, "after_orbit": c2}
	check(c1.dist < c0.dist - 0.01, "camera zooms with the wheel (distance %.2f -> %.2f)" % [c0.dist, c1.dist])
	check(absf(c2.yaw - c1.yaw) > 0.05 and c2.pos != c1.pos, "camera orbits with middle-drag (yaw %.3f -> %.3f)" % [c1.yaw, c2.yaw])
	check(ui.ed.sel.is_empty() and not ui.ed.is_dirty(), "moving the camera edited nothing")
	await shot("camera_moved.png")

	# ---- Asset Browser: one click on the button opens it, a second closes it
	await click(ui.asset_button.get_global_rect().get_center())
	await frames(20)
	check(ui.is_asset_browser_open() and ui.library.is_visible_in_tree(), "one click on the bar opened the Asset Browser")
	var grid_count: int = ui.library._grid.item_count
	facts["asset_browser_items"] = grid_count
	check(grid_count > 0, "Asset Browser lists %d assets" % grid_count)
	check(ui.library.get_global_rect().size.y > 150, "Asset Browser panel has room (%d px tall)" % ui.library.get_global_rect().size.y)
	var stray_open := stray_ui(main, ui)
	check(stray_open.is_empty(), "with it open, nothing else appeared (strays: %s)" % str(stray_open))
	await create_timer(1.5).timeout   # let thumbnails land
	check(ui.drawer_handle.is_visible_in_tree(), "the resize handle shows above the open drawer")
	var h0: float = ui.asset_drawer.size.y
	var hc: Vector2 = ui.drawer_handle.get_global_rect().get_center()
	await mouse_move(hc, Vector2.ZERO, 0)   # hover first, as a real mouse would
	await mouse_button(hc, MOUSE_BUTTON_LEFT, true, MOUSE_BUTTON_MASK_LEFT)
	for k in 6:
		hc += Vector2(0, -10)
		await mouse_move(hc, Vector2(0, -10), MOUSE_BUTTON_MASK_LEFT)
	await mouse_button(hc, MOUSE_BUTTON_LEFT, false)
	await frames(6)
	facts["drawer_drag"] = [h0, ui.asset_drawer.size.y]
	check(ui.asset_drawer.size.y > h0 + 20.0, "dragging the handle up makes the drawer taller (%d -> %d px)" % [h0, ui.asset_drawer.size.y])
	await shot("asset_browser_open.png")
	await click(ui.asset_button.get_global_rect().get_center())
	await frames(10)
	check(not ui.is_asset_browser_open(), "the same bar closes it again (back to the bare view)")

	# ---- nothing in the room folder changed (well past the 0.3 s autosave debounce)
	await create_timer(2.0).timeout
	var after := folder_hashes(room)
	facts["files_after"] = after
	check(after == before, "room files unchanged after open + camera + Asset Browser (%d files, same sha256)" % before.size())
	check(not ui.ed.is_dirty(), "editor has nothing unsaved")

	# ---- Ctrl+Q: write results first, the process must then exit on its own
	write_results("bare")
	print("SENDING Ctrl+Q")
	await key(KEY_Q, true)
	await create_timer(8.0).timeout
	check(false, "Ctrl+Q did not quit within 8 s")


# ================================================================ edit: EditorOps edit -> Ctrl+S -> reload identical
func phase_edit() -> void:
	var room := arg("--room")
	var lay_path := room.path_join("layout.json")
	var lay_before := FileAccess.get_sha256(lay_path)
	var main := await start_main()
	var ui = main._editor
	if not check(ui != null and ui.ops is EditorOps, "room opened; the bare editor holds an EditorOps"):
		return
	await wait_models(ui, 120.0)
	var ops: EditorOps = ui.ops
	var ed: Editor = ui.ed
	var ui_id: int = ui.get_instance_id()
	var slot := -1
	for i in ed.doc.n:
		var st := ed.doc.state(i)
		if ed.doc.movable(i) and not ed.is_user_locked(i) and not st.hidden and ed.is_shown(i) and not ed.is_ghost(i):
			slot = i
			break
	if not check(slot >= 0, "found a movable placement (slot %d, %s)" % [slot, ed.doc.state(slot).model if slot >= 0 else "-"]):
		return
	var st0 := ed.doc.state(slot)
	facts["slot"] = slot
	facts["state_before"] = st0
	# the edit, only through EditorOps: select, move 1.25 m / -0.5 m / +0.25 m, turn 90°
	ui.ed.protect_map = false   # an area's own objects are locked by default; this edit is on purpose
	ops.select([slot])
	ops.nudge(Vector3(1.25, -0.5, 0.25))
	ops.rotate_quarter()
	var st1 := ed.doc.state(slot)
	var edits_mem := JSON.stringify(ed.doc.edits_json())
	facts["state_after_edit"] = st1
	check(absf(float(st1.position[0]) - float(st0.position[0]) - 1.25) < 1e-3 and absf(float(st1.position[1]) - float(st0.position[1]) + 0.5) < 1e-3
		and absf(float(st1.position[2]) - float(st0.position[2]) - 0.25) < 1e-3, "EditorOps.nudge moved the placement by (1.25, -0.5, 0.25)")
	check(absf(wrapf(RoomDoc.yaw_of_q(RoomDoc.to_world_q(st1.rotation)) - RoomDoc.yaw_of_q(RoomDoc.to_world_q(st0.rotation)) - PI / 2.0, -PI, PI)) < 1e-3
		or JSON.stringify(st1.rotation) != JSON.stringify(st0.rotation), "EditorOps.rotate_quarter turned it")
	check(ed.is_dirty(), "the edit is pending (not on disk yet)")
	# Ctrl+S right away, before the autosave debounce
	await key(KEY_S, true)
	var lay_after := FileAccess.get_sha256(lay_path)
	check(not ed.is_dirty() and lay_after != lay_before, "Ctrl+S wrote layout.json")
	var saved = RoomDoc.read_json(lay_path, null)
	check(saved is Dictionary and saved.keys() == ["edits"] and saved.edits is Dictionary, "layout.json keeps its format: {\"edits\": {...}}")
	check(JSON.stringify(saved.get("edits", {})) == edits_mem, "what Ctrl+S wrote is exactly the in-memory edit")
	# reload in a fresh document and a fresh bare editor
	var fresh := RoomDoc.new()
	check(fresh.open_dir(room) == "" and fresh.validate() == "", "room reloads and validates")
	check(JSON.stringify(fresh.edits_json()) == edits_mem, "reloaded edits identical")
	check(JSON.stringify(fresh.state(slot)) == JSON.stringify(st1), "reloaded placement %d identical (position, turn, scale, model)" % slot)
	main._open_room(room)
	await frames(5)
	var ui2 = main._editor
	await wait_models(ui2, 60.0)
	var g: Node3D = ui2.ed.objs[slot]
	var p1: Array = st1.position
	check(ui2.get_instance_id() != ui_id and g.position.distance_to(Vector3(p1[0], p1[1], p1[2])) < 1e-3, "reopened bare editor shows it at the saved spot")
	await shot("edit_reloaded.png")
	# undo / redo through EditorOps on the reopened room
	var ops2: EditorOps = ui2.ops
	ui2.ed.protect_map = false
	ops2.select([slot])
	ops2.rotate_fine()
	var label := ops2.undo()
	check(label == "Turn" and JSON.stringify(ui2.doc.state(slot)) == JSON.stringify(st1), "EditorOps.undo reverts the last step (%s)" % label)
	ops2.redo()
	check(JSON.stringify(ui2.doc.state(slot)) != JSON.stringify(st1), "EditorOps.redo re-applies it")
	ops2.undo()
	ops2.flush()


# ================================================================ map: Home -> Open area -> pick -> bare editor
func phase_map() -> void:
	var area := arg("--area")
	var src = RoomDoc.read_json(area.path_join("source.json"), {})
	var center: Array = src.get("center", [])
	var radius := float(src.get("radius", 80.0))
	facts["area"] = {"dir": area, "center": center, "radius": radius}
	var main := await start_main()
	var home: HomeScreen = main._home
	if not check(home != null and home.is_visible_in_tree() and main._editor == null, "app starts on the Home screen (map side)"):
		if main._editor:
			await wait_models(main._editor, 120.0)
		return
	await frames(10)
	var btn: Button = null
	var stack: Array = [home]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Label and (n as Label).text in ["Open area", "Open map"]:
			var up: Node = n.get_parent()   # the Open area card on a Home that has rooms: a Button around a Label
			for k in 4:
				if up is Button:
					btn = up
					break
				up = up.get_parent() if up else null
		if n is Button and (n as Button).text in ["Open area", "Open map"]:
			btn = n
		for c in n.get_children():
			stack.append(c)
	if not check(btn != null, "Home has its Open area button"):
		return
	btn.pressed.emit()
	await frames(5)
	var picker: AreaOpen = home._area_win
	if not check(picker != null, "Open area window opened"):
		return
	var t0 := Time.get_ticks_msec()
	while not picker._indexed and Time.get_ticks_msec() - t0 < 180000:
		await create_timer(0.2).timeout
	if not check(picker._indexed, "map index ready (%s)" % picker._status.text):
		return
	picker._map.center = Vector2(float(center[0]), float(center[1]))
	picker._set_radius(radius)
	picker._map.queue_redraw()
	picker._refresh_readout()
	await create_timer(2.0).timeout
	check(not picker._open_btn.disabled, "circle placed on %s, %d m: Open is enabled (%s)" % [str(center), int(radius), picker._readout.text.strip_edges()])
	await shot("map_side.png")
	picker._open_btn.pressed.emit()
	t0 = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 300000:
		if main._editor != null and main._editor.is_visible_in_tree() and get_root().find_children("*", "AreaLoad", true, false).is_empty():
			break
		await create_timer(0.25).timeout
	var ui = main._editor
	if not check(ui != null and ui is EditorUI and ui.is_visible_in_tree(), "Open went through area_open into the editor, now showing"):
		return
	facts["opened_dir"] = ui.doc.work
	check(ui.doc.kind == "area" and ui.doc.work.simplify_path() == area.simplify_path(), "it reopened that area's room (%s)" % ui.doc.work.get_file())
	await wait_models(ui, 120.0)
	await create_timer(1.0).timeout
	var stray := stray_ui(main, ui)
	check(stray.is_empty(), "the area opens bare: only the 3D view and the Asset Browser drawer bar (strays: %s)" % str(stray))
	check(ui.asset_button.is_visible_in_tree(), "Asset Browser button is there")
	await shot("map_to_area.png")
