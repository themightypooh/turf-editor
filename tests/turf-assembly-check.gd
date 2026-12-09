## Headless check for the assembly tools: edge snapping, repeat bays / stack floors, and what Build exports
## (full rotation, scale refusal, lights warning). Scratch rooms only.
## Run: Godot_console.exe --path . --script res://tests/turf-assembly-check.gd -- <scratch_dir>
extends SceneTree

var errors := 0
var scratch := "C:/Users/themi/AppData/Local/Temp/turf-assembly-check"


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


func check_snap_maths(ed: Editor) -> void:
	var target := [[AABB(Vector3(2.1, 0, 0), Vector3(2, 1, 3)), 7]]
	var near := ed.edge_snap_shift(AABB(Vector3(0, 0, 0), Vector3(2, 1, 3)), target, Vector3(1, 1, 0))
	check(0 in near.axes and is_equal_approx(near.shift.x, 0.1), "a piece 10 cm from a neighbour snaps flush beside it")
	var far := ed.edge_snap_shift(AABB(Vector3(-0.5, 0, 0), Vector3(2, 1, 3)), target, Vector3(1, 1, 0))
	check(not (0 in far.axes) and far.shift.x == 0.0, "a piece 60 cm away is not pulled sideways")
	var aligned := ed.edge_snap_shift(AABB(Vector3(2.15, 1.05, 0), Vector3(2, 1, 3)), target, Vector3(1, 1, 0))
	check(is_equal_approx(aligned.shift.x, -0.05) and is_equal_approx(aligned.shift.y, -0.05), "corner snap: fronts and sides line up on both axes")
	var other_floor := ed.edge_snap_shift(AABB(Vector3(0, 0, 4), Vector3(2, 1, 3)), target, Vector3(1, 1, 0))
	check(other_floor.hits.is_empty(), "a piece on another storey does not snap sideways")
	var stack := ed.edge_snap_shift(AABB(Vector3(2.1, 0, 3.08), Vector3(2, 1, 3)), target, Vector3(0, 0, 1))
	check(stack.hits == [7] and is_equal_approx(stack.shift.z, -0.08), "a storey lowered near the one below lands on top of it")


func check_repeat(shell: Control, path: String) -> void:
	check(RoomCreator.create(path, Vector3(30, 30, 4), "asm", "building").is_empty(), "assembly test building created")
	var ui := EditorUI.new()
	shell.add_child(ui)
	if not ui.open_room(path).is_empty():
		check(false, "assembly test building opened")
		ui.queue_free()
		return
	ui.set_mode("props")
	await process_frame
	var ed := ui.ed
	check_snap_maths(ed)
	var model := "kit_x_wtk"
	var a := ed.place_model(model, [2.0, 2.0, 0.0])
	await wait_for_models(ui)
	ed.select([a])
	var before := ed.prop_count()
	var width := ed.box_of(a).size.x
	ed.repeat_sel("along", 3)
	check(ed.prop_count() == before + 2 and ed.sel.size() == 3, "Repeat along makes two copies and selects the row")
	var xs: Array = ed.sel.map(func(i): return snappedf(ed.objs[i].position.x, 0.01))
	xs.sort()
	check(xs.size() == 3 and is_equal_approx(xs[1] - xs[0], snappedf(width, 0.01)) and is_equal_approx(xs[2] - xs[1], xs[1] - xs[0]), "bays step by the piece's own width (%.2f m)" % width)
	ed.undo()
	check(ed.prop_count() == before, "one undo removes the whole row")
	ed.select([a])
	var height := ed.box_of(a).size.z
	ed.repeat_sel("up", 2, 0.0)
	var zs: Array = ed.sel.map(func(i): return ed.objs[i].position.z)
	zs.sort()
	check(zs.size() == 2 and is_equal_approx(snappedf(zs[1] - zs[0], 0.01), snappedf(height, 0.01)), "Up stacks a copy exactly one height above")
	# drag snapping through the 3D view's own helper
	ed.undo()
	var b := ed.place_model(model, [2.0 + width + 0.1, 2.0, 0.0])
	await wait_for_models(ui)
	var view := ui.view3d
	view._drag = {"type": "slide", "from": {a: ed.objs[a].position}, "snap_box0": ed.group_box([a]), "snap_targets": ed.snap_targets([a]), "outlines_before": {}}
	var res := view._edge_snap(Vector3.ZERO, Vector3(1, 1, 0), "normal", false)
	check(res.hits.has(b) and is_equal_approx(snappedf(res.shift.x, 0.01), 0.1), "dragging a piece near another snaps it flush")
	var free := view._edge_snap(Vector3.ZERO, Vector3(1, 1, 0), "normal", true)
	check(free.hits.is_empty(), "Alt drags without snapping")
	view._drag = {}
	ui.queue_free()
	await process_frame


func near_arr(a: Array, b: Array, eps := 1e-3) -> bool:
	if a.size() != b.size():
		return false
	for k in a.size():
		if absf(float(a[k]) - float(b[k])) > eps:
			return false
	return true


func near_deg(a: Array, b: Array, eps := 1e-3) -> bool:
	if a.size() != b.size():
		return false
	for k in a.size():
		if absf(rad_to_deg(angle_difference(deg_to_rad(float(a[k])), deg_to_rad(float(b[k]))))) > eps:
			return false
	return true


## Order 2 Euler (pitch, roll, yaw degrees) back to a quaternion: Rz(yaw)·Ry(roll)·Rx(pitch).
func from_euler2(e: Array) -> Quaternion:
	return (Quaternion(Vector3(0, 0, 1), deg_to_rad(e[2])) * Quaternion(Vector3(0, 1, 0), deg_to_rad(e[1]))
			* Quaternion(Vector3(1, 0, 0), deg_to_rad(e[0])))


func same_q(a: Quaternion, b: Quaternion) -> bool:
	return absf(absf(a.dot(b)) - 1.0) < 1e-5


func check_export(shell: Control, path: String) -> void:
	check(RoomCreator.create(path, Vector3(20, 20, 4), "exp", "building").is_empty(), "export test building created")
	var ui := EditorUI.new()
	shell.add_child(ui)
	if not ui.open_room(path).is_empty():
		check(false, "export test building opened")
		ui.queue_free()
		return
	ui.set_mode("props")
	await process_frame
	var ed := ui.ed
	var doc := ed.doc
	doc.source["anchor"] = {"origin": [100.0, 200.0, 30.0], "yaw_deg": 30.0}
	var model := "kit_x_wtk"
	var a := ed.place_model(model, [2.0, 2.0, 0.0], deg_to_rad(90.0))
	var b := ed.place_model(model, [5.0, 2.0, 0.0])
	doc.set_edit(b, {"rotation": RoomDoc.to_stored_q(Quaternion(Vector3(1, 0, 0), deg_to_rad(10.0)))})
	var c := ed.place_model(model, [8.0, 2.0, 0.0])
	var mixed_q := (Quaternion(Vector3(0, 0, 1), deg_to_rad(45.0)) * Quaternion(Vector3(0, 1, 0), deg_to_rad(-15.0))
			* Quaternion(Vector3(1, 0, 0), deg_to_rad(20.0)))
	var m := ed.place_model(model, [11.0, 2.0, 0.0])
	doc.set_edit(m, {"rotation": RoomDoc.to_stored_q(mixed_q)})
	# unscaled first: nothing blocks on scale
	check(not RoomBuild.preflight(doc).any(func(w): return w.code == "scale_not_supported"), "unscaled props don't trip the scale check")
	doc.set_edit(c, {"scale": [1.5, 1.5]})
	var by := {}
	for s in RoomBuild.spawns_doc(doc)[0].spawns:
		by[int(s.slot)] = s
	check(near_deg(by[a].rotation_deg, [0.0, 0.0, 120.0]) and is_equal_approx(snappedf(by[a].heading_deg, 1e-3), 120.0),
		"yaw 90° at anchor 30°: rotation (0, 0, 120), heading 120 (got %s, %s)" % [by[a].rotation_deg, by[a].heading_deg])
	check(near_arr(by[a].rotation_local, [0.0, 0.0, sin(PI / 4), cos(PI / 4)]), "yaw 90° local quaternion is (0, 0, sin45, cos45)")
	check(near_deg(by[b].rotation_deg, [10.0, 0.0, 30.0]) and is_equal_approx(snappedf(by[b].heading_deg, 1e-3), 30.0),
		"tilt 10° about X: rotation (10, 0, 30), heading unchanged at 30 (got %s, %s)" % [by[b].rotation_deg, by[b].heading_deg])
	check(near_arr(by[b].rotation_local, [sin(deg_to_rad(5.0)), 0.0, 0.0, cos(deg_to_rad(5.0))]), "tilt local quaternion is (sin5, 0, 0, cos5)")
	check(near_deg(by[c].rotation_deg, [0.0, 0.0, 30.0]) and near_arr(by[c].scale, [1.5, 1.5]), "scaled piece exports its rotation and its scale")
	check(not by[a].has("scale") and not by[b].has("scale"), "unscaled pieces carry no scale field")
	var world_m := RoomBuild.world_q(30.0, doc.state(m).rotation)
	check(same_q(from_euler2(by[m].rotation_deg), world_m), "mixed yaw/pitch/roll: order-2 Euler round-trips to the world quaternion (%s)" % [by[m].rotation_deg])
	check(same_q(from_euler2(by[b].rotation_deg), RoomBuild.world_q(30.0, doc.state(b).rotation)), "tilted piece round-trips too")
	var pre := RoomBuild.preflight(doc)
	var sc: Array = pre.filter(func(w): return w.code == "scale_not_supported")
	check(sc.size() == 1 and sc[0].level == "err" and int(sc[0].slot) == c, "a scaled prop gives one scale_not_supported error naming its slot")
	var info := RoomBuild.build_info(doc, true)
	check(info.blocked and info.code == "scale_not_supported", "Build is blocked, even when forced, until the size is reset")
	doc.set_edit(c, {"scale": [1.0, 1.0]})
	check(not RoomBuild.preflight(doc).any(func(w): return w.code == "scale_not_supported"), "resetting Size clears the block")
	# live link sends tilted pieces as a full rotation and level ones as a heading
	var tilt_b := LiveLink._tilt_of(by[b])
	check(tilt_b.size() == 3 and LiveLink._tilt_of(by[a]).is_empty(), "live link: tilted piece gets a rotation, level piece a heading")
	var ll := LiveLink.new()
	var cmds := ll._place_cmds("7", {"pos": Vector3.ZERO, "h": 30.0, "rot": tilt_b, "door": false}, false)
	ll.free()
	check(cmds.any(func(x): return str(x).begins_with("SET_ENTITY_ROTATION 7 0.174533 ") and str(x).ends_with(" 2 false")),
		"live link sends SET_ENTITY_ROTATION in radians, order 2 (%s)" % [cmds])
	ui.queue_free()
	await process_frame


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
	await check_repeat(shell, base.path_join("asm"))
	await check_export(shell, base.path_join("exp"))
	print("RESULT ", "PASS" if errors == 0 else "FAIL (%d)" % errors)
	quit(0 if errors == 0 else 1)
