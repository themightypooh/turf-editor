## Roof screenshots (not shipped: tests/* is excluded from export).
## Run windowed: Godot_console.exe --path . --script res://tests/turf-roof-shots.gd -- <out_dir> <tag> [legacy]
## Renders flat / gable / hip / shed on a long rectangle, an L-shaped grid plan and a long polygon,
## each from three angles, and prints piece counts.
extends SceneTree

var out_dir := "C:/Users/themi/AppData/Local/Temp/turf-roofs"
var tag := "after"


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() >= 1:
		out_dir = a[0]
	if a.size() >= 2:
		tag = a[1]
	if a.size() >= 3 and a[2] == "legacy":
		Exterior.legacy_roofs = true
	run.call_deferred()


func shot(name: String) -> void:
	await create_timer(0.6).timeout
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


func make_poly(dir: String) -> String:
	var e := RoomCreator.create_blank(dir, "roof_poly")
	if e != "":
		return e
	var d := RoomDoc.new()
	e = d.open_dir(dir)
	if e != "":
		return e
	var poly: Array[Vector2] = [Vector2(0, 0), Vector2(32, 0), Vector2(32, 12), Vector2(0, 12)]
	var res: Dictionary = EditorUI.Shape.apply_polygon(d, poly, {"edge": 0, "t": 0.5}, 4.0)
	return str(res.get("err", ""))


func run() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1280, 800)
	get_root().get_window().size = Vector2i(1280, 800)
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
		["rect", func(d): return RoomCreator.create(d, Vector3(8, 20, 4), "roof_rect", "building")],
		["L", func(d): return make_l(d)],
		["poly", func(d): return make_poly(d)],
	]
	for pl in plans:
		var dir: String = scratch.path_join("b_" + str(pl[0]))
		var err: String = pl[1].call(dir)
		if err != "":
			print("PLAN FAIL ", pl[0], " ", err)
			continue
		var ui := EditorUI.new()
		shell.add_child(ui)
		var oe := ui.open_room(dir)
		if oe != "":
			print("OPEN FAIL ", oe)
			ui.queue_free()
			continue
		ui.set_mode("props")
		await create_timer(1.5).timeout
		for kind in ["flat", "gable", "hip", "shed"]:
			if kind == "flat":
				ui.apply_roof_field("kind", "flat")
			else:
				ui.apply_roof_fields({"kind": kind, "mat": "ter" if kind != "gable" else "shg", "infill": "sidw"})
			var res := Exterior.pieces(ui.doc)
			var n_roof := 0
			for p in res.pieces:
				if str(p.key).begins_with("roof:"):
					n_roof += 1
			print("PIECES %s %s roof=%d warn=%s" % [pl[0], kind, n_roof, res.warnings])
			ui.view3d.frame(true)
			var d0: float = ui.view3d.dist
			var angles := [[0.7, -0.42], [2.6, -0.3], [-1.9, -0.75]]
			for ai in angles.size():
				ui.view3d.yaw = angles[ai][0]
				ui.view3d.pitch = angles[ai][1]
				ui.view3d.dist = d0 * 1.05
				ui.view3d._update_cam()
				await create_timer(0.8 if ai == 0 else 0.3).timeout
				await shot("%s-%s-%d" % [pl[0], kind, ai])
		ui.queue_free()
		await process_frame
	print("DONE")
	quit(0)
