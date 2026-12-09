## Run from a disposable project if using --rooms (Open writes room and library data).
extends SceneTree

const AIRPORT := Vector2(-2557.449, -558.764)
const AIRPORT_ROOF := Vector2(-2442.25, -510.25)
const AIRPORT_FOOTPRINT := Vector2(-2449.72, -527.86)
const TERMINAL_ID := "1e15bf010#3"
const TOLERANCE := 0.5
const AREAS := [
	["Downtown", Vector2(-475.27, -293.47)],
	["Airport", AIRPORT],
	["Seashell Hotel", Vector2(1917.964, 455.931)],
	["Mount Kalaga sign", Vector2(-3347.831, 6783.876)],
	["Key Lento", Vector2(-2086.140, -5681.410)],
]

var failures := 0
var frames: PackedInt64Array = []
var args := OS.get_cmdline_user_args()


func _initialize() -> void:
	run.call_deferred()


func check(condition: bool, description: String) -> bool:
	print("PASS " if condition else "FAIL ", description)
	if not condition:
		failures += 1
	return condition


func run() -> void:
	root.gui_embed_subwindows = true
	root.size = Vector2i(1440, 940)
	if args.has("--rooms-only"):
		for location in AREAS:
			for area_size in AreaOpen.SIZES:
				await verify_room(location[0], location[1], area_size)
		print("AREA-ROOM-CHECK ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
		quit(1 if failures else 0)
		return
	var picker := AreaOpen.new()
	picker.theme = UITheme.make()
	root.add_child(picker)
	await process_frame
	await process_frame
	var map := picker._map
	if not check(map.tiles.ok, "bundled map manifest loaded"):
		quit(1)
		return

	if not args.has("--airport-only"):
		var game_build: Dictionary = map.tiles.manifest.get("game_build", {})
		check(not game_build.is_empty(), "manifest records the source game build")
		if not game_build.is_empty():
			var different := game_build.duplicate()
			different.levels_size = int(game_build.levels_size) + 1
			check(not map.tiles.build_differs(game_build) and map.tiles.build_differs(different),
				"build mismatch uses the archive fingerprint")

	if args.has("--offline"):
		check(not picker._indexed and picker._open_btn.disabled and picker._set_game_btn.visible
			and picker._status.text == "Set your game folder to open this area",
			"clean install shows game setup and disables Open")
	else:
		await wait_for_index(picker)
		check(picker._indexed and not picker._map_note.visible, "matching index is ready without a mismatch note")

	var route: Array = [["Airport", AIRPORT]] if args.has("--airport-only") else AREAS
	for location in route:
		await stream_to(map, location[0], location[1])
		verify_ground_click(map, location[0], location[1])
	verify_terminal_roof(map)

	if args.has("--offline"):
		check(picker._open_btn.disabled and picker._status.text == "Set your game folder to open this area",
			"browsing and placing the circle keep Open disabled")
	report_time("frame interval", frames)
	report_time("tile request to upload", map.tiles.latencies)
	picker.queue_free()
	await process_frame
	if args.has("--rooms"):
		for location in route:
			for area_size in AreaOpen.SIZES:
				await verify_room(location[0], location[1], area_size)
	print("AIRPORT-PREVIEW-CHECK ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(1 if failures else 0)


func wait_for_index(picker: AreaOpen) -> void:
	for attempt in 200:
		if picker._indexed:
			return
		await create_timer(0.05).timeout


func stream_to(map: Control, label: String, point: Vector2) -> void:
	map.fit()
	await process_frame
	map.fly_to(point, 3.0, 0.6)
	var previous := Time.get_ticks_usec()
	var covered := true
	for tick in 120:
		await process_frame
		var now := Time.get_ticks_usec()
		frames.append(now - previous)
		previous = now
		covered = visible_tiles_ready(map, false) and covered
		if not map._fly.is_running() and visible_tiles_ready(map, true):
			break
	check(covered, label + " has a resident tile or ancestor throughout the zoom")
	check(visible_tiles_ready(map, true), label + " finishes loading all visible street tiles")
	var center_tile: Array = map.tiles.tiles_in(map.tiles.zmax, Rect2(point, Vector2.ZERO))
	check(not center_tile.is_empty() and map.tiles.has_tile(map.tiles.zmax, center_tile[0].x, center_tile[0].y),
		label + " has a street tile in the manifest")


func visible_tiles_ready(map: Control, full_detail: bool) -> bool:
	var tiles: MapTiles = map.tiles
	var view: MapView = map.view
	var z := tiles.level_for(1.0 / view.zoom)
	for xy: Vector2i in tiles.tiles_in(z, view.visible_game_rect(map.size)):
		if not tiles.has_tile(z, xy.x, xy.y):
			continue
		var lod := z
		var x := xy.x
		var y := xy.y
		while tiles.texture(lod, x, y) == null:
			if full_detail or lod == 0:
				return false
			lod -= 1
			x >>= 1
			y >>= 1
	return true


func verify_ground_click(map: Control, label: String, point: Vector2) -> void:
	map.fit()
	click(map, map.view.to_screen(point))
	check(map.center.distance_to(point) <= TOLERANCE, label + " ground click agrees within 0.5 m")


func verify_terminal_roof(map: Control) -> void:
	var view: MapView = map.view
	view.show_at(AIRPORT_ROOF, 3.0, map.size)
	map.queue_redraw()
	var on_roof := view.to_screen(AIRPORT_ROOF)
	var id: int = map.pick_id(on_roof)
	var places = JSON.parse_string(FileAccess.get_file_as_string("res://map/places.json"))
	var terminal := false
	if places is Array:
		for row in places:
			if int(row[0]) == id and row[2] == TERMINAL_ID:
				terminal = true
				break
	click(map, on_roof)
	check(terminal and map.center.distance_to(AIRPORT_FOOTPRINT) <= TOLERANCE,
		"north terminal roof resolves to its footprint (%.3f m error)" % map.center.distance_to(AIRPORT_FOOTPRINT))


func click(map: Control, position: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = position
	event.pressed = true
	map._gui_input(event)
	event.pressed = false
	map._gui_input(event)


func report_time(label: String, samples: PackedInt64Array) -> void:
	if samples.is_empty():
		check(false, label + " recorded at least one sample")
		return
	samples.sort()
	var median := samples[ceili(samples.size() * 0.5) - 1] / 1000.0
	var p95 := samples[ceili(samples.size() * 0.95) - 1] / 1000.0
	print("PERF %s median %.2f ms p95 %.2f ms (%d samples)" % [label, median, p95, samples.size()])


func verify_room(label: String, point: Vector2, area_size: Array) -> void:
	var picker := AreaOpen.new()
	picker.theme = UITheme.make()
	root.add_child(picker)
	await wait_for_index(picker)
	var name := "%s %s" % [label, area_size[0]]
	if not check(picker._indexed, name + " index ready"):
		picker.queue_free()
		return
	verify_ground_click(picker._map, name, point)
	for button in picker._readout.get_parent().get_children():
		if button is Button and button.toggle_mode and button.text == area_size[0]:
			button.set_pressed_no_signal(true)
			button.pressed.emit()
			break
	check(is_equal_approx(picker._radius, float(area_size[1])), name + " size button set radius")
	var opened := [""]
	var errors := [""]
	var ui := EditorUI.new()
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	picker.picked.connect(func(dir: String):
		root.add_child(ui)
		errors[0] = ui.open_room(dir)
		opened[0] = dir)
	picker._open_btn.pressed.emit()
	for attempt in 1200:
		if opened[0] != "":
			break
		await create_timer(0.1).timeout
	if check(opened[0] != "" and errors[0] == "", name + " opened through the editor"):
		var source: Dictionary = RoomDoc.read_json(opened[0].path_join("source.json"), {})
		var center: Array = source.get("center", [INF, INF])
		check(Vector2(center[0], center[1]).distance_to(point) <= TOLERANCE
			and is_equal_approx(float(source.get("radius", 0.0)), float(area_size[1])),
			name + " room persisted the picked center and radius")
		for attempt in 6000:
			if not is_instance_valid(AreaFetch.live) and not ui.ed.models.busy() and ui.ed.models.done >= ui.ed.models.total:
				break
			await create_timer(0.1).timeout
		var missing := {}
		for i in ui.ed.doc.n:
			var model: String = ui.ed.doc.state(i).model
			if ui.ed.models.templates.get(model) == null:
				missing[model] = int(missing.get(model, 0)) + 1
		check(ui.ed.doc.n > 0 and missing.is_empty(), "%s all %d slots have real meshes. Missing: %s"
			% [name, ui.ed.doc.n, str(missing)])
	if is_instance_valid(picker):
		picker.queue_free()
	if ui.is_inside_tree():
		ui.queue_free()
	else:
		ui.free()
	await process_frame

