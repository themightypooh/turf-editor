## Headless check for the prop right-click tools: cut/copy/paste (incl. the hand-off clipboard
## file), mirror, fill a line, scatter, lock, group, plus the Part 4 fixes that ride with them
## (3D drag dropped by a view flip, Plan one-click placement, per-room install check).
## Run: Godot_console.exe --path . --script res://tests/turf-prop-tools-check.gd -- <scratch_dir>
extends SceneTree

var errors := 0
var scratch := "C:/Users/themi/AppData/Local/Temp/turf-prop-tools-check"
var clip_existed := false


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() >= 1:
		scratch = a[0]
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		errors += 1


func wait_for_models(ui: EditorUI) -> void:
	for attempt in 120:
		if not ui.ed.objs.any(func(n): return n.visible and not n.get_meta("loaded", false)):
			break
		await create_timer(0.03).timeout


func close_to(a: float, b: float, tol := 0.02) -> bool:
	return absf(a - b) <= tol


func mb_press(button: int, pos: Vector2, shift := false) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.pressed = true
	e.position = pos
	e.shift_pressed = shift
	return e


func mouse_move(pos: Vector2) -> InputEventMouseMotion:
	var m := InputEventMouseMotion.new()
	m.position = pos
	return m


func run() -> void:
	root.size = Vector2i(1280, 720)
	LiveLink.dir_override = scratch.path_join("no-game")
	var live := LiveLink.new()
	root.add_child(live)
	var shell := Control.new()
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shell.theme = UITheme.make()
	root.add_child(shell)
	var base := scratch.path_join("rooms-%d" % Time.get_ticks_usec())
	clip_existed = FileAccess.file_exists(Editor.new().clip_path())

	await check_prop_tools(shell, base.path_join("tools"))
	await check_plan_and_view(shell, base.path_join("plan"))
	check_install_record(shell, base.path_join("tools"))
	if not clip_existed:
		var stray := Editor.new().clip_path()
		if FileAccess.file_exists(stray):
			DirAccess.remove_absolute(stray)
	print("RESULT ", "PASS" if errors == 0 else "FAIL (%d)" % errors)
	quit(0 if errors == 0 else 1)


func check_prop_tools(shell: Control, path: String) -> void:
	check(RoomCreator.create(path, Vector3(20, 20, 4), "tools", "building").is_empty(), "prop-tools building created")
	var ui := EditorUI.new()
	shell.add_child(ui)
	if not ui.open_room(path).is_empty():
		check(false, "prop-tools building opened")
		ui.queue_free()
		return
	ui.set_mode("props")
	await process_frame
	var ed := ui.ed
	var doc := ui.doc
	var model := "kit_x_wtk"
	var a := ed.place_model(model, [2.0, 2.0, 0.0])
	var b := ed.place_model(model, [4.0, 2.0, 0.0])
	check(a >= 0 and b >= 0, "two props placed")
	await wait_for_models(ui)
	doc.set_edit(a, {"rotation": RoomDoc.yaw_q(0.3)})
	doc.set_edit(b, {"rotation": RoomDoc.yaw_q(-0.2)})
	ed.refresh(a)
	ed.refresh(b)

	# ---------------------------------------------------------------- mirror
	ed.select([a, b])
	var yaw_a := ed.yaw_of(a)
	var yaw_b := ed.yaw_of(b)
	ed.mirror_sel("x")
	var pa: Array = doc.state(a).position
	var pb: Array = doc.state(b).position
	check(close_to(float(pa[0]), 4.0) and close_to(float(pb[0]), 2.0), "mirror left-right flips x about the selection centre")
	check(close_to(float(pa[1]), 2.0) and close_to(float(pb[1]), 2.0), "mirror leaves y alone")
	check(close_to(ed.yaw_of(a), -yaw_a, 0.05) and close_to(ed.yaw_of(b), -yaw_b, 0.05), "mirrored props turn the opposite way, no negative scale")
	var sc: Array = doc.state(a).scale
	check(float(sc[0]) > 0.0 and float(sc[1]) > 0.0, "mirror keeps a positive scale")
	ed.undo()
	ed.select([a, b])
	ed.mirror_sel("y")
	pa = doc.state(a).position
	check(close_to(float(pa[0]), 2.0) and close_to(float(pa[1]), 2.0), "mirror front-back flips y about the selection centre")
	ed.undo()

	# ---------------------------------------------------------------- clipboard (copy / cut / paste)
	ed.select([a])
	check(ed.clip_copy(false) and ed.clip_has(), "Copy fills the prop clipboard")
	var clip: String = ed.clip_path()
	check(FileAccess.file_exists(clip), "the clipboard is written to a file so it survives a restart")
	var copied: Array = ed.clip_entries()
	check(copied.size() == 1 and str(copied[0].model) == model, "the clipboard stores the copied model")
	var before := ed.prop_count()
	var at := Vector3(6.0, 6.0, 0.0)
	ed.select([])
	var pasted := ed.clip_paste(at)
	check(pasted == 1 and ed.prop_count() == before + 1, "Paste here adds one copy")
	var pp: Array = doc.state(int(ed.sel[0])).position
	check(close_to(float(pp[0]), at.x) and close_to(float(pp[1]), at.y) and close_to(float(pp[2]), at.z), "Paste here lands the prop's bottom-centre on the point")
	ed.undo()

	ed.select([a])
	before = ed.prop_count()
	check(ed.clip_copy(true), "Cut copies the props")
	check(doc.state(a).hidden, "Cut hides the originals")
	ed.undo()
	check(not doc.state(a).hidden, "one undo brings a cut back")
	ed.select([a])

	# ---------------------------------------------------------------- fill a line
	doc.set_edit(a, {"rotation": RoomDoc.yaw_q(0.0)})
	ed.refresh(a)
	ed.select([a])
	var fwd := Vector3(2.0, 10.0, 0.0)
	var plan := ed.fill_line_plan(fwd, 0.3)
	var spacing := float(plan.spacing)
	check(int(plan.count) >= 1, "fill a line counts the copies that fit (%.2f m spacing)" % spacing)
	before = ed.prop_count()
	var made := ed.fill_line(fwd, {"gap": 0.3, "follow": true, "jitter": 0.0})
	check(made == int(plan.count) and ed.prop_count() == before + made, "fill a line places every copy it counted")
	var ys: Array = ed.sel.map(func(i): return float(doc.state(i).position[1]))
	ys.sort()
	var even := ys.size() >= 2
	for k in range(1, ys.size()):
		even = even and close_to(ys[k] - ys[k - 1], spacing, 0.03)
	check(even, "fill copies step by the prop's size plus the gap")
	var front: float = -sin(ed.yaw_of(int(ed.sel[-1]))) if made > 0 else 99.0
	check(made > 0 and close_to(front, 0.0, 0.05), "following copies turn along the line")
	ed.undo()

	# ---------------------------------------------------------------- scatter
	ed.select([a])
	before = ed.prop_count()
	var scattered := ed.scatter_here(Vector3(10.0, 10.0, 0.0), {"count": 5, "radius": 2.0, "turn": 30.0})
	check(scattered >= 1 and ed.prop_count() == before + scattered, "scatter places copies from the selected props")
	var on_floor := true
	for i in ed.sel:
		on_floor = on_floor and float(doc.state(i).position[2]) >= -0.01
	check(on_floor, "scattered copies land on the floor or a surface below them")
	var spread := 0.0
	for i in ed.sel:
		var q: Array = doc.state(i).position
		spread = maxf(spread, Vector2(float(q[0]) - 10.0, float(q[1]) - 10.0).length())
	check(spread <= 2.2, "scatter stays inside the spread radius")
	ed.undo()

	# ---------------------------------------------------------------- lock / unlock
	ed.select([a])
	ed.lock_sel()
	check(doc.state(a).user_locked, "Lock records the prop as locked")
	check(ed.movable_sel().is_empty(), "a locked prop is not movable (drag, delete, mirror skip it)")
	var f := ed.footprint(a)
	var centre := Vector2((f.pts[0].x + f.pts[2].x) * 0.5, (f.pts[0].y + f.pts[2].y) * 0.5)
	var plan_hit: int = ui.plan.hit(ui.plan.sp(centre), true)
	check(plan_hit != a, "Plan picking skips a locked prop")
	check("Locked" in ed.tooltip_of(a), "the prop tooltip says the prop is locked")
	check(ed.save(false), "a locked prop saves")
	var reopened := RoomDoc.new()
	var err := reopened.open_dir(path)
	check(err.is_empty() and reopened.state(a).user_locked, "the lock is saved in the layout and reopens")
	ed.unlock_slots([a])
	check(not doc.state(a).user_locked and not ed.movable_sel().is_empty(), "Unlock makes the prop movable again")

	# ---------------------------------------------------------------- group / ungroup
	ed.select([a, b])
	ed.group_sel()
	var ga := ed.group_of(a)
	check(ga != "" and ed.group_of(b) == ga, "Group puts the props in one group")
	ed.select([])
	ed.select_slot_or_group(a)
	check(ed.sel.has(a) and ed.sel.has(b), "clicking one grouped prop selects the group")
	ed.ungroup_sel()
	check(ed.group_of(a) == "" and ed.group_of(b) == "", "Ungroup clears the group")

	# ---------------------------------------------------------------- right-click opens the menu
	var view := ui.view3d
	view.fly_to(view.to_world(Vector3(2.0, 2.0, 0.0)), 8.0, Vector3(0.001, 1, 0.02), true)
	var prop_at := view.cam.unproject_position(view.to_world(Vector3(2.0, 1.0, 0.0)))
	var fired: Array = []
	var spy := func(_pos: Vector2, slot: int): fired.append(slot)
	view.context_requested.connect(spy)
	view._down(mb_press(MOUSE_BUTTON_RIGHT, prop_at))
	view._move(mouse_move(prop_at + Vector2(2, 0)))
	view._up(mb_press(MOUSE_BUTTON_RIGHT, prop_at + Vector2(2, 0)))
	check(fired.size() == 1 and int(fired[0]) == a, "a right-click with under 4 px of travel opens the prop menu")
	view._down(mb_press(MOUSE_BUTTON_RIGHT, prop_at))
	view._move(mouse_move(prop_at + Vector2(30, 12)))
	view._up(mb_press(MOUSE_BUTTON_RIGHT, prop_at + Vector2(30, 12)))
	check(fired.size() == 1, "a right-drag looks around and opens no menu")
	view.context_requested.disconnect(spy)
	ui._on_view_context(prop_at, a)
	check(ui._prop_menu.item_count > 10 and ui._prop_menu.get_item_text(0).begins_with("Cut"), "the prop menu lists the prop tools")
	ui._prop_menu.hide()
	ui._on_view_context(Vector2(-50, -50), -1)
	check(ui._empty_menu.item_count >= 2 and ui._empty_menu.get_item_text(0).begins_with("Paste"), "empty space offers Paste here")
	ui._empty_menu.hide()

	ui.queue_free()
	await process_frame


func check_plan_and_view(shell: Control, path: String) -> void:
	check(RoomCreator.create(path, Vector3(20, 20, 4), "plan", "building").is_empty(), "plan test building created")
	var ui := EditorUI.new()
	shell.add_child(ui)
	if not ui.open_room(path).is_empty():
		check(false, "plan test building opened")
		ui.queue_free()
		return
	ui.set_mode("props")
	await process_frame
	var ed := ui.ed
	var model := "kit_x_wtk"
	ed.place_model(model, [3.0, 3.0, 0.0])
	await wait_for_models(ui)
	ui.view3d.fly_to(ui.view3d.to_world(Vector3(3.0, 3.0, 0.4)), 6.0, Vector3(0.3, 1, 0.6), true)
	await process_frame
	var at := ui.view3d.cam.unproject_position(ui.view3d.to_world(Vector3(3.0, 3.0, 0.3)))

	# a 3D drag cut off by a view flip settles instead of dying
	ui.view3d._down(mb_press(MOUSE_BUTTON_LEFT, at))
	ui.view3d._move(mouse_move(at + Vector2(26, 0)))
	check(not ui.view3d._drag.is_empty(), "a 3D drag is in flight")
	ui.set_view("plan")
	check(ui.view3d._drag.is_empty() and ed.dragging.is_empty(), "flipping to Plan drops the drag cleanly")
	ui.set_view("3d")
	await process_frame

	# Plan: one click places one prop, unless Shift keeps it armed
	ui.set_view("plan")
	ui.plan.frame_box([[-5.0, 2.0], [5.0, 18.0]])
	await process_frame
	ui.plan.begin_place_ghost(model)
	var centre: Vector2 = ui.plan.sp(Vector2(0.0, 10.0))
	var before := ed.prop_count()
	ui.plan._down(mb_press(MOUSE_BUTTON_LEFT, centre))
	check(ed.prop_count() == before + 1 and ui.plan._place.is_empty(), "Plan places one prop per click and disarms")
	ui.plan.begin_place_ghost(model)
	before = ed.prop_count()
	ui.plan._down(mb_press(MOUSE_BUTTON_LEFT, centre + Vector2(40, 0), true))
	check(ed.prop_count() == before + 1 and not ui.plan._place.is_empty(), "Shift+click in Plan keeps placing")
	ui.plan.cancel_plan_tool()
	ui.plan._end_place(false)
	ui.set_view("3d")

	# leaving the Generate tab clears the preview instead of leaving ghosts
	ui.gen.visible = true
	ui.gen.preview = [{"model": model}]
	ed.ghosts = [{}, {}]
	ui.gen.visible = false
	check(ui.gen.preview.is_empty() and ed.ghosts.is_empty(), "leaving Generate clears its preview")
	ui.queue_free()
	await process_frame


func check_install_record(shell: Control, path: String) -> void:
	var ui := EditorUI.new()
	shell.add_child(ui)
	if not ui.open_room(path).is_empty():
		check(false, "install-record room opened")
		ui.queue_free()
		return
	ui.doc.editor_settings.erase("installed_hosts")
	check(not ui._is_installed(), "a room with no install record does not claim the mod is installed")
	ui.doc.editor_settings["installed_hosts"] = ["X:/no-such-game/mods"]
	check(not ui._is_installed(), "a recorded host that no longer holds the DLL is not installed")
	ui.queue_free()
	await process_frame
