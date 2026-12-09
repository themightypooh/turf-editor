## Uses the real picker, warm game index and detailed editor at the airport.
## Run in a disposable project copy since Open writes a room and remembers the pick.
## Pass a scratch folder after -- to capture the picker and editor on a GPU.
extends SceneTree

const LANDMARKS := [
	["ap_07_nterminalc01", Vector2(-2557.449, -558.764), Vector2(389.102, 477.527)],
	["ap_07_nterminalc02", Vector2(-2519.280, -510.089), Vector2(465.439, 380.178)],
	["ap_07_nterminalc01_b_02", Vector2(-2661.432, -481.207), Vector2(181.136, 322.415)],
	["s01_w06_014_hd", Vector2(-2720, -416), Vector2(64, 192)],
]
const OPEN_PIXEL := Vector2(224.892, 313.561)
const OPEN_POINT := Vector2(-2640.818, -479.758)
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(condition: bool, description: String) -> void:
	print("PASS " if condition else "FAIL ", description)
	if not condition:
		failures += 1


func capture(directory: String, name: String) -> void:
	if directory.is_empty():
		return
	await process_frame
	RenderingServer.force_draw(false)
	var frame := root.get_texture().get_image()
	check(frame.save_png(directory.path_join(name)) == OK, "captured " + name)


func mouse_button(map: Control, kind: MouseButton, at: Vector2, pressed: bool) -> void:
	var input := InputEventMouseButton.new()
	input.button_index = kind
	input.position = at
	input.pressed = pressed
	map._gui_input(input)


func run() -> void:
	if not AreaIndex.cache_ready():
		printerr("The airport check needs a warm area index for the selected game build.")
		quit(1)
		return
	var args := OS.get_cmdline_user_args()
	var shots := args[0] if not args.is_empty() and DisplayServer.get_name() != "headless" else ""
	root.size = Vector2i(1360, 905)
	root.gui_embed_subwindows = true
	var shell := Control.new()
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shell.theme = UITheme.make()
	root.add_child(shell)

	var picker := AreaOpen.new()
	picker.theme = shell.theme
	shell.add_child(picker)
	for attempt in 200:
		if picker._indexed:
			break
		await create_timer(0.05).timeout
	check(picker._indexed, "real picker loaded the game index")
	if not picker._indexed:
		quit(1)
		return
	picker.position = Vector2i(10, 10)
	picker.size = Vector2i(1340, 885)
	await process_frame
	var map := picker._map
	map.fit()
	check(map._to_game(map._to_screen(Vector2(-211.315, 2240.317))).distance_to(Vector2(-211.315, 2240.317)) < 0.02,
		"overview still resolves the shop door outside the airport")
	await capture(shots, "overview.png")

	picker._jump_to_airport()
	check(map._angled, "Airport preview shows the angled map")
	var image_size := map.AIRPORT_MAP.get_size()
	for landmark in LANDMARKS:
		var expected: Vector2 = landmark[1]
		var pixel: Vector2 = landmark[2]
		var tile := map._airport_poster_rect()
		var point := map._to_game(map._poster_to_screen(tile.position + pixel * tile.size / image_size))
		var exists := AreaIndex.load_near(expected, 0.1).any(func(record: Dictionary) -> bool:
			var p: Array = record.position
			return record.model == landmark[0] and Vector2(p[0], p[1]).distance_to(expected) < 0.01)
		check(exists and point.distance_to(expected) < 0.02,
			"%s archive placement and picker pixel agree within %.4f m" % [landmark[0], point.distance_to(expected)])

	var tile := map._airport_poster_rect()
	var high_roof := map._poster_to_screen(tile.position + Vector2(619.167, 382.270) * tile.size / image_size)
	check(map._pick_game(high_roof).distance_to(Vector2(-2450, -529)) < 0.02,
		"18 m terminal roof picks the footprint below it")
	var at := map._poster_to_screen(tile.position + OPEN_PIXEL * tile.size / image_size)
	mouse_button(map, MOUSE_BUTTON_WHEEL_UP, at, true)
	check(map._pick_game(at).distance_to(OPEN_POINT) < 0.02, "wheel zoom keeps the airport point under the cursor")
	var before := map.center
	mouse_button(map, MOUSE_BUTTON_RIGHT, at, true)
	var drag := InputEventMouseMotion.new()
	drag.position = at + Vector2(45, 25)
	map._gui_input(drag)
	mouse_button(map, MOUSE_BUTTON_RIGHT, drag.position, false)
	check(map.center == before and map._pick_game(drag.position).distance_to(OPEN_POINT) < 0.02,
		"right drag pans without changing the pick")
	picker._jump_to_airport()
	tile = map._airport_poster_rect()
	at = map._poster_to_screen(tile.position + OPEN_PIXEL * tile.size / image_size)
	mouse_button(map, MOUSE_BUTTON_LEFT, at, true)
	mouse_button(map, MOUSE_BUTTON_LEFT, at, false)
	check(map.center.distance_to(OPEN_POINT) < 0.02, "left click selects the intended airport spot")
	var size_buttons := {}
	for button in picker._readout.get_parent().get_children():
		if button is Button and button.toggle_mode:
			size_buttons[button.text] = button
	for size in picker.SIZES:
		var button: Button = size_buttons.get(str(size[0]))
		if button == null:
			check(false, "size button %s exists" % size[0])
			continue
		button.set_pressed_no_signal(true)
		button.pressed.emit()
		check(is_equal_approx(picker._radius, float(size[1])) and is_equal_approx(map.radius, float(size[1])),
			"size button %s sets a %d m circle" % [size[0], int(size[1])])

	## Left drag moves the circle with the cursor and lands where it is released.
	var drag_from := at
	var drag_to := at + Vector2(30, -20)
	mouse_button(map, MOUSE_BUTTON_LEFT, drag_from, true)
	var move := InputEventMouseMotion.new()
	move.position = drag_to
	map._gui_input(move)
	mouse_button(map, MOUSE_BUTTON_LEFT, drag_to, false)
	check(map.center.distance_to(map._pick_game(drag_to)) < 0.02 and map.center.distance_to(OPEN_POINT) > 1.0,
		"left drag moves the circle to the release point")

	## Middle drag pans like right drag: the view moves, the circle does not.
	var placed := map.center
	var origin_before: Vector2 = map.origin
	mouse_button(map, MOUSE_BUTTON_MIDDLE, at, true)
	var pan := InputEventMouseMotion.new()
	pan.position = at + Vector2(-60, 35)
	map._gui_input(pan)
	mouse_button(map, MOUSE_BUTTON_MIDDLE, pan.position, false)
	check(map.center == placed and map.origin != origin_before, "middle drag pans without moving the circle")

	## Leonida overview: back to the whole map, circle kept.
	picker._show_overview()
	check(is_equal_approx(map.zoom, map._fit_zoom()) and map.center == placed,
		"Leonida overview fits the whole map and keeps the circle")
	var overview_button := false
	for button in picker.find_children("*", "Button", true, false):
		overview_button = overview_button or (button as Button).text == "Leonida overview"
	check(overview_button, "Open area shows a Leonida overview button")

	## Back to the intended spot for the detailed Open below.
	picker._jump_to_airport()
	tile = map._airport_poster_rect()
	at = map._poster_to_screen(tile.position + OPEN_PIXEL * tile.size / image_size)
	mouse_button(map, MOUSE_BUTTON_LEFT, at, true)
	mouse_button(map, MOUSE_BUTTON_LEFT, at, false)
	size_buttons["S"].set_pressed_no_signal(true)
	size_buttons["S"].pressed.emit()
	await capture(shots, "airport-picker.png")

	picker._set_radius(80.0)
	var opened := [""]
	picker.picked.connect(func(path: String): opened[0] = path)
	picker._open_btn.pressed.emit()
	for attempt in 600:
		if opened[0] != "":
			break
		await create_timer(0.2).timeout
	check(opened[0] != "", "Open produced an editor room")
	if opened[0] == "":
		quit(1)
		return
	var document: Dictionary = RoomDoc.read_json(opened[0].path_join("source.json"), {})
	var selected: Array = document.get("center", [INF, INF])
	check(Vector2(selected[0], selected[1]).distance_to(OPEN_POINT) < 0.02 and document.get("radius") == 80.0,
		"room received the selected game coordinates and 80 m radius")

	var ui := EditorUI.new()
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shell.add_child(ui)
	var error = ui.open_room(opened[0])
	check(error == "" and ui.ed.doc.n > 0, "detailed room opened with %d slots" % ui.ed.doc.n)
	## Wait for the game meshes the room needs (fetched in the background) and the editor to load them.
	for attempt in 3000:
		if not is_instance_valid(AreaFetch.live) and not ui.ed.models.busy() and ui.ed.models.done >= ui.ed.models.total:
			break
		await create_timer(0.2).timeout
	var rendered := 0
	var has_terminal_mesh := false
	for slot in ui.ed.doc.n:
		var model := str(ui.ed.doc.state(slot).model)
		if ui.ed.models.templates.get(model) != null:
			rendered += 1
			has_terminal_mesh = has_terminal_mesh or model == "ap_07_nterminalc01"
	check(has_terminal_mesh, "terminal uses an editor mesh")
	check(rendered == ui.ed.doc.n, "every object in the 80 m room has a real mesh (%d of %d)" % [rendered, ui.ed.doc.n])
	await create_timer(0.6).timeout
	await capture(shots, "airport-editor.png")
	print("AIRPORT-PREVIEW-CHECK ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(1 if failures else 0)

