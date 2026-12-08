## Close-up roof corner screenshots (not shipped: tests/* is excluded from export).
## Run windowed: Godot_console.exe --path . --script res://tests/turf-roof-corners.gd -- <out_dir> <tag>
## For each roof kind on a rectangle and an L plan: every outer eave corner and the inner corner,
## seen from close up, plus the ridge ends.
extends SceneTree

var out_dir := "C:/Users/themi/AIScratch/mod-platform/shots/corners"
var tag := "c"


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() >= 1:
		out_dir = a[0]
	if a.size() >= 2:
		tag = a[1]
	run.call_deferred()


func shot(name: String) -> void:
	Input.warp_mouse(Vector2(4, 4))   # keep the hover highlight off the roof
	await create_timer(0.35).timeout
	await process_frame
	await process_frame
	var p := out_dir.path_join("%s-%s.png" % [tag, name])
	root.get_texture().get_image().save_png(p)
	print("SHOT ", p)


func make_l(dir: String) -> String:
	var e := RoomCreator.create(dir, Vector3(16, 24, 4), "roof_l", "building")
	if e != "":
		return e
	var d := RoomDoc.new()
	e = d.open_dir(dir)
	if e != "":
		return e
	var cells: Dictionary = EditorUI.Shape.cells_from_doc(d)
	var keep := {}
	var xs := []
	var ys := []
	for c in cells:
		xs.append(c.x)
		ys.append(c.y)
	var x0: int = xs.min()
	var y0: int = ys.min()
	for c in cells:
		if c.x - x0 >= 2 and c.y - y0 >= 3:
			continue
		keep[c] = true
	var door := EditorUI.Shape.door_from_doc(d, keep)
	var res: Dictionary = EditorUI.Shape.apply(d, keep, door)
	return str(res.get("err", ""))


func roof_box(ui: EditorUI) -> AABB:
	var box := AABB()
	var first := true
	for i in ui.doc.n:
		var m := str(ui.doc.state(i).model)
		if not m.begins_with("kit_bld_q") or ui.doc.state(i).hidden:
			continue
		var p: Vector3 = ui.ed.objs[i].global_position
		if first:
			box = AABB(p, Vector3.ZERO)
			first = false
		else:
			box = box.expand(p)
	return box


func run() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1100, 760)
	get_root().get_window().size = Vector2i(1100, 760)
	LiveLink.dir_override = out_dir.path_join("no-game")
	var live := LiveLink.new()
	live.name = "LiveLink"
	root.add_child(live)
	var shell := Control.new()
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shell.theme = UITheme.make()
	root.add_child(shell)
	var scratch := out_dir.path_join("rooms-%d" % Time.get_ticks_usec())
	var plans := [
		["rect", func(d): return RoomCreator.create(d, Vector3(8, 12, 4), "roof_rect", "building")],
		["L", func(d): return make_l(d)],
	]
	for pl in plans:
		var dir: String = scratch.path_join("b_" + str(pl[0]))
		var err: String = pl[1].call(dir)
		if err != "":
			print("PLAN FAIL ", pl[0], " ", err)
			continue
		var ui := EditorUI.new()
		shell.add_child(ui)
		if ui.open_room(dir) != "":
			continue
		ui.set_mode("props")
		ui._set_left_open(false)
		await create_timer(1.5).timeout
		for kind in ["gable", "hip", "shed"]:
			ui.apply_roof_fields({"kind": kind, "mat": "ter", "infill": "match"})
			await create_timer(1.2).timeout
			var b := roof_box(ui)
			var lo := b.position
			var hi := b.end
			var y := lo.y
			var corners := [Vector3(lo.x, y, lo.z), Vector3(hi.x, y, lo.z), Vector3(hi.x, y, hi.z), Vector3(lo.x, y, hi.z)]
			for ci in corners.size():
				var c: Vector3 = corners[ci]
				var out := Vector3(c.x - b.get_center().x, 0, c.z - b.get_center().z).normalized()
				ui.view3d.target = c + Vector3(0, 0.6, 0)
				ui.view3d.yaw = atan2(out.x, out.z)
				ui.view3d.pitch = -0.45
				ui.view3d.dist = 5.5
				ui.view3d._update_cam()
				await shot("%s-%s-corner%d" % [pl[0], kind, ci])
				if ci == 0:
					# looking almost straight down at the eave corner
					ui.view3d.target = c + Vector3(0, 0.3, 0)
					ui.view3d.pitch = -1.25
					ui.view3d.dist = 3.0
					ui.view3d._update_cam()
					await shot("%s-%s-down%d" % [pl[0], kind, ci])
			# overview from above
			ui.view3d.target = b.get_center()
			ui.view3d.yaw = 0.8
			ui.view3d.pitch = -0.7
			ui.view3d.dist = b.size.length() * 1.1 + 6.0
			ui.view3d._update_cam()
			await shot("%s-%s-top" % [pl[0], kind])
		ui.queue_free()
		await process_frame
	print("DONE")
	quit(0)
