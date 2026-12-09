## The real Open area window: put the circle on a spot, press Open, show what the editor loaded.
## Needs a GPU window: do not pass --headless. Run after area-map-check.gd has built the index.
## Args: -- <map px x> <map px y> <radius m>
extends SceneTree

## Screenshots go to TURF_SHOT_DIR (default: the user data folder).
var OUT := OS.get_environment("TURF_SHOT_DIR") if OS.get_environment("TURF_SHOT_DIR") != "" else ProjectSettings.globalize_path("user://area-map-shot")


func _initialize() -> void:
	run.call_deferred()


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	var path := OUT.path_join(name)
	root.get_texture().get_image().save_png(path)
	print("SHOT ", path)


func run() -> void:
	var a := OS.get_cmdline_user_args()
	var px := Vector2(float(a[0]), float(a[1])) if a.size() >= 2 else Vector2(1580, 2155)
	var radius := float(a[2]) if a.size() >= 3 else 80.0
	DirAccess.make_dir_recursive_absolute(OUT)
	root.size = Vector2i(1440, 940)
	root.gui_embed_subwindows = true
	var shell := Control.new()
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shell.theme = UITheme.make()
	root.add_child(shell)

	var w := AreaOpen.new()
	w.theme = shell.theme
	shell.add_child(w)
	var opened := [""]
	w.picked.connect(func(dir: String): opened[0] = dir)
	var t := 0.0
	while not w._indexed and t < 600.0:
		await create_timer(0.5).timeout
		t += 0.5
	print("INDEXED ", w._indexed, " ", w._status.text)
	w.position = Vector2i(10, 10)
	w.size = Vector2i(1420, 920)
	await process_frame

	## Whole island, circle placed.
	var game := AreaIndex.map_to_game(px)
	w._set_radius(radius)
	w._map.center = game
	w._map.fit()
	w._refresh_readout()
	await _shot("1-map-whole.png")

	## Zoomed in on the circle, as a person would before pressing Open.
	w._map.zoom_to(game, 6.0)
	w._refresh_readout()
	print("READOUT ", w._readout.text)
	await _shot("2-map-circle.png")

	var t0 := Time.get_ticks_msec()
	w._open()
	t = 0.0
	var mid_shot := false
	while opened[0] == "" and t < 1200.0:
		await create_timer(0.25).timeout
		t += 0.25
		if not mid_shot and t >= 6.0:
			mid_shot = true
			await _shot("2b-loading.png")
	print("OPENED ", opened[0])
	if opened[0] == "":
		quit(1)
		return

	var ui := EditorUI.new()
	shell.add_child(ui)
	var err = ui.open_room(opened[0])
	print("OPEN_ROOM ", err, " editor up after %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
	var first := [-1.0]
	var fetch := AreaFetch.for_room(opened[0])
	if fetch:
		fetch.arrived.connect(func(_r, names):
			if first[0] < 0.0:
				first[0] = (Time.get_ticks_msec() - t0) / 1000.0
				print("FIRST_MESHES %d after %.1f s" % [names.size(), first[0]]))
	t = 0.0
	while t < 1200.0 and (is_instance_valid(AreaFetch.live) or ui.ed.models.busy()):
		await create_timer(0.25).timeout
		t += 0.25
	print("ALL_IN after %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
	while is_instance_valid(w) and t < 1200.0:
		await create_timer(0.1).timeout
		t += 0.1
	print("WINDOW_CLOSED after %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
	print("MESHES ", ui.ed.models.done, "/", ui.ed.models.total, " slots=", ui.ed.doc.n)
	## Which objects got a real mesh, and which would show as a marker box.
	var meshed := 0
	var boxes := {}
	for i in ui.ed.doc.n:
		var m := str(ui.ed.doc.state(i).model)
		if ui.ed.models.templates.get(m) != null:
			meshed += 1
		else:
			boxes[m] = int(boxes.get(m, 0)) + 1
	print("REAL_MESH %d of %d objects; marker boxes %d: %s" % [meshed, ui.ed.doc.n, ui.ed.doc.n - meshed, str(boxes)])
	await create_timer(1.5).timeout
	await _shot("3-editor-loaded.png")
	## A second angle, lower and from the east, to see the ground and building sides.
	var c: Array = ui.ed.doc.source.get("center", [0, 0, 0])
	var look := Vector3(float(c[0]), float(c[1]), float(c[2]))
	ui.view3d._set_from_cam(ui.view3d.to_world(look + Vector3(radius * 1.1, radius * 0.3, radius * 0.35 + 4.0)), ui.view3d.to_world(look))
	ui.view3d._update_cam()
	await create_timer(1.0).timeout
	await _shot("4-editor-side.png")
	quit(0)
