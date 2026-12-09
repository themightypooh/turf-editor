## Run with Godot --headless --path . --script res://tests/area-landmark-check.gd
## Rooms go under TURF_CHECK_DIR when set, else user://area-landmark-check.
## Coordinate fixtures come from sixng placements on the original map resources.
extends SceneTree

var OUT := OS.get_environment("TURF_CHECK_DIR") if OS.has_environment("TURF_CHECK_DIR") else ProjectSettings.globalize_path("user://area-landmark-check")
const RADIUS := 20.0
const TOLERANCE := 0.02
const ANCHORS := [
	["North terminal", "ap_07_nterminalc01", "1e15bf010#1",
		"42e6e057fbd0d20a", Vector3(-2557.448975, -558.763672, 6.747243)],
	["Seashell Hotel", "sb_23_seashellhotel", "396570010#136",
		"38a37541c021f629", Vector3(1917.964355, 455.931213, 13.329918)],
	["Mount Kalaga sign", "fh_shl_04_am_e_mountkalaga_stonesign_cln", "4aa46f010#71",
		"badb43559c5adadf", Vector3(-3347.830811, 6783.876465, 166.878769)],
	["Port Gellhorn impound", "tw10_12_portgellhornimpound", "57cb9a010#133",
		"9071ffbeed99cc40", Vector3(-6251.375, 3177.329102, 5.048217)],
	["Key Lento hangar", "ky_33_hangar", "7161d5010#43",
		"29e8c588d90134bc", Vector3(-2086.139893, -5681.410156, 8.468770)],
	["Grassrivers visitor center", "tr_sby_01_grassrivers_vc", "73087a010#186",
		"d97f433b74815a8f", Vector3(-2701.514160, -4789.666016, 6.904455)],
]

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(condition: bool, message: String) -> bool:
	print("PASS " if condition else "FAIL ", message)
	if not condition:
		failures += 1
	return condition


func run() -> void:
	if not check(AreaIndex.cache_ready(), "warm index for the fixture game build"):
		quit(1)
		return

	var output := OUT.path_join("landmarks-%d-%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id()])
	if not check(DirAccess.make_dir_recursive_absolute(output) == OK, "scratch room destination"):
		quit(1)
		return

	root.gui_embed_subwindows = true
	root.size = Vector2i(1280, 880)
	var picker := AreaOpen.new()
	picker.theme = UITheme.make()
	root.add_child(picker)
	for attempt in 200:
		if picker._indexed:
			break
		await create_timer(0.05).timeout
	if not check(picker._indexed, "Open area loaded the coordinate index"):
		picker.queue_free()
		await process_frame
		quit(1)
		return

	for anchor in ANCHORS:
		verify_landmark(picker, output, anchor)

	picker._query.text = "1917.964355, 455.931213"
	picker._search()
	check(picker._map.center.distance_to(Vector2(1917.964355, 455.931213)) <= TOLERANCE,
		"Find accepts game coordinates on the custom overview")
	picker.queue_free()
	await process_frame
	print("AREA-LANDMARK-CHECK ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(1 if failures else 0)


func verify_landmark(picker: AreaOpen, output: String, anchor: Array) -> void:
	var label := String(anchor[0])
	var model := String(anchor[1])
	var id := String(anchor[2])
	var guid := String(anchor[3])
	var expected: Vector3 = anchor[4]
	var ground := Vector2(expected.x, expected.y)

	# Convert the fixture's original XY to the independently recorded atlas grid.
	var map := picker._map
	map.fit()
	var atlas_rect: Rect2 = map._map_rect(map.LEONIDA_BOUNDS)
	var uv := Vector2((ground.x + 10240.0) / (1728.0 * 8.0), (10240.0 - ground.y) / (2368.0 * 8.0))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = map._poster_to_screen(atlas_rect.position + uv * atlas_rect.size)
	click.pressed = true
	map._gui_input(click)
	click.pressed = false
	map._gui_input(click)
	var selected: Vector2 = map.center
	if not check(selected.distance_to(ground) <= TOLERANCE, label + " overview click lands on the fixture XY"):
		return

	var records := AreaIndex.load_near(selected, RADIUS)
	var match_record: Dictionary = {}
	for record in records:
		if record.get("id") == id:
			match_record = record
			break
	if not check(matches(match_record, model, guid, expected), label + " resolves the original archived placement"):
		return

	var dest := output.path_join(id.replace("#", "-"))
	if not check(not DirAccess.dir_exists_absolute(dest), label + " has a fresh scratch room"):
		return
	var error := AreaIndex.materialize(records, [selected.x, selected.y, expected.z], RADIUS, dest, id, label, true)
	if not check(error.is_empty(), label + " materializes its room " + error):
		return

	var source: Dictionary = RoomDoc.read_json(dest.path_join("source.json"), {})
	var room: Dictionary = RoomDoc.read_json(dest.path_join("interior.json"), {})
	var resource := "levels.rpf@" + id.get_slice("#", 0)
	var resource_path := str(source.get("resources", {}).get(resource, {}).get("file", ""))
	var same_slot := false
	for slot in room.get("slots", []):
		if slot.get("placement_id") == id and matches(slot, model, guid, expected):
			same_slot = slot.get("resource") == resource
			break
	check(same_slot and resource_path != "" and FileAccess.file_exists(dest.path_join(resource_path)),
		label + " room preserves the placement and its source map file")


func matches(record: Dictionary, model: String, guid: String, expected: Vector3) -> bool:
	var p: Array = record.get("position", [])
	if record.get("model") != model or p.size() != 3:
		return false
	var recorded_guid := str(record.get("guid", "")).to_lower().trim_prefix("0x")
	var actual := Vector3(float(p[0]), float(p[1]), float(p[2]))
	return recorded_guid == guid and actual.distance_to(expected) <= TOLERANCE

