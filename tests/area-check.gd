## Open area: index two blocks, move one parking meter +1 m on game X, rebuild twice.
## Run: Godot_console.exe --headless --path src/roomeditor-native --script res://tests/area-check.gd -- <scratch>
extends SceneTree

var errors := 0
var scratch := "C:/Users/themi/AIScratch/mod-platform/open-area"
const TARGET_MODEL := "prop_am_parking_meter_01a"
const DOOR := Vector2(-211.315, 2240.317)


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() >= 1:
		scratch = a[0]
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		errors += 1


func run() -> void:
	var cache := AreaIndex.cache_dir()
	_wipe_cache(cache)
	var t0 := Time.get_ticks_msec()
	var err := AreaIndex.ensure_index()
	var cold := Time.get_ticks_msec() - t0
	check(err == "", "cold index: " + err)
	var t1 := Time.get_ticks_msec()
	err = AreaIndex.ensure_index()
	var warm := Time.get_ticks_msec() - t1
	check(err == "" and warm < 3000, "warm reopen %d ms" % warm)
	var records := AreaIndex.load_index()
	check(records.size() > 100, "index has %d records" % records.size())
	var fp: Dictionary = RoomDoc.read_json(cache.path_join("fingerprint.json"), {})
	print("INDEX cold_ms=%d warm_ms=%d records=%d named=%s" % [cold, warm, records.size(), str(fp.get("named", ""))])

	var casino := _find_model(records, "nm_38_casino")
	check(not casino.is_empty(), "nm_38_casino is in the nm1 block")
	if not casino.is_empty():
		var p: Array = casino.position
		check(absf(float(p[0]) + 120.493) < 0.02 and absf(float(p[1]) - 3106.91) < 0.02 and absf(float(p[2]) - 12.828) < 0.02,
				"casino position %s" % str(p))
		var shown := AreaIndex.display_of(p)
		var back := AreaIndex.game_of_display(shown)
		check(absf(float(back[0]) - float(p[0])) < 1e-4 and absf(float(back[1]) - float(p[1])) < 1e-4 and absf(float(back[2]) - float(p[2])) < 1e-4,
				"display round trip %s -> %s" % [str(shown), str(back)])

	var blocks := {}
	for rec in records:
		blocks[str(rec.block)] = int(blocks.get(str(rec.block), 0)) + 1
	check(int(blocks.get("nm1", 0)) > 0 and int(blocks.get("nm2", 0)) > 0, "both blocks indexed %s" % str(blocks))

	var meter := _nearest(records, TARGET_MODEL, DOOR)
	check(not meter.is_empty(), "parking meter near the shop door")
	if meter.is_empty():
		_finish()
		return
	var id := str(meter.id)
	print("TARGET %s pos=%s resource=%s index=%s" % [id, str(meter.position), str(meter.resource), str(meter.index)])
	var control := _second(records, TARGET_MODEL, id, Vector2(float(meter.position[0]), float(meter.position[1])))
	check(not control.is_empty() and str(control.resource) != str(meter.resource),
			"control meter %s" % str(control.get("id", "")))

	var room := scratch.path_join("area-room")
	err = AreaIndex.materialize(records, meter.position, 32.0, room, id, "nm01b shop")
	check(err == "", "materialize: " + err)
	var doc := RoomDoc.new()
	check(doc.open_dir(room) == "", "room opens")
	var seen := 0
	var nm02 := 0
	var nm01b := 0
	for i in doc.n:
		if str(doc.slots[i].get("placement_id", "")) == id:
			seen += 1
		var res := str(doc.slots[i].get("resource", ""))
		if res.contains("nm_02"):
			nm02 += 1
		if res.contains("nm_01b"):
			nm01b += 1
	check(seen == 1, "target appears once (%d)" % seen)
	check(nm01b > 0 and nm02 > 0, "area crosses nm_01b (%d) into nm_02 (%d)" % [nm01b, nm02])
	var mem_before := OS.get_static_memory_usage()

	var shell := Control.new()
	shell.theme = UITheme.make()
	root.add_child(shell)
	var ui := EditorUI.new()
	shell.add_child(ui)
	check(ui.open_room(room) == "", "editor opens the area")
	await _wait_models(ui, 90.0)
	var detailed := 0
	for model in ui.ed.models.templates.keys():
		if ui.ed.models.templates[model] != null:
			detailed += 1
	var mem_peak := OS.get_static_memory_usage()
	print("MESHES detailed=%d templates=%d peak_static_bytes=%d" % [detailed, ui.ed.models.templates.size(), mem_peak])
	var slot := AreaIndex.slot_of(ui.ed.doc, id)
	check(slot >= 0 and ui.ed.sel.has(slot), "editor selected %s" % id)
	ui.inspector.show_sel(false)
	var before: Dictionary = AreaIndex.resolve(ui.ed.doc, id)
	var x0 := float(before.position[0])
	var y0 := float(before.position[1])
	var z0 := float(before.position[2])
	ui.inspector._commit_field("x", x0 + 1.0)
	var moved: Dictionary = AreaIndex.resolve(ui.ed.doc, id)
	check(absf(float(moved.position[0]) - (x0 + 1.0)) <= 0.001, "inspector X +1 -> %s" % str(moved.position[0]))
	check(absf(float(moved.position[1]) - y0) <= 0.001 and absf(float(moved.position[2]) - z0) <= 0.001, "Y and Z held")
	ui.ed.undo()
	var undone: Dictionary = AreaIndex.resolve(ui.ed.doc, id)
	check(absf(float(undone.position[0]) - x0) <= 0.001, "undo restores X")
	ui.ed.redo()
	var redone: Dictionary = AreaIndex.resolve(ui.ed.doc, id)
	check(absf(float(redone.position[0]) - (x0 + 1.0)) <= 0.001, "redo restores the metre")
	ui.ed.undo()
	var api := AreaIndex.submit(ui.ed, id, [x0 + 1.0, y0, z0])
	var via: Dictionary = AreaIndex.resolve(ui.ed.doc, id)
	check(api == "" and absf(float(via.position[0]) - float(redone.position[0])) <= 0.001, "submit matches the inspector")
	check(ui.ed.save(false), "save")
	var saved_pos: Array = via.position.duplicate()
	ui.queue_free()
	await process_frame

	var again := RoomDoc.new()
	check(again.open_dir(room) == "", "reopen after save")
	var kept: Dictionary = AreaIndex.resolve(again, id)
	check(absf(float(kept.position[0]) - float(saved_pos[0])) <= 0.001, "saved X survived reopen")
	var placed := AreaIndex.slot_of(again, id)
	var b1: Array = RoomBuild.build(again)
	var entry := str(again.slots[placed].archive)
	var out_path := again.work.path_join("mod").path_join(entry)
	var first_bytes := FileAccess.get_file_as_bytes(out_path)
	var b2: Array = RoomBuild.build(again)
	check(b1[0] and b2[0], "two builds: %s | %s" % [b1[1], b2[1]])
	var orig_path := again.work.path_join(str(again.source.resources[str(again.slots[placed].resource)].file))
	check(FileAccess.file_exists(out_path), "patched file " + out_path)
	check(first_bytes == FileAccess.get_file_as_bytes(out_path), "second build matches the first")
	var py_index := str(int(again.slots[placed].get("index", -1)))
	var py := ["python", "-I", RoomDoc.project_dir().path_join("src").path_join("roomkit").path_join("check_area_patch.py"),
			orig_path, out_path, py_index]
	var py_out: Array = []
	var code := OS.execute("python", PackedStringArray(py.slice(1)), py_out, true)
	print("".join(py_out))
	check(code == 0, "independent decode exit %d" % code)

	var fixture := scratch.path_join("existing-room")
	_copy_dir(RoomDoc.rooms_dir().path_join("building-1"), fixture)
	var old := RoomDoc.new()
	var open_err := old.open_dir(fixture)
	check(open_err == "", "existing room opens: " + open_err)
	var save_err := old.save_layout()
	check(save_err == "", "existing room saves: " + save_err)
	print("MEMORY before_editor=%d peak=%d" % [mem_before, mem_peak])
	_finish()


func _wait_models(ui: EditorUI, seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		if ui.ed.models.total == 0 or ui.ed.models.done >= ui.ed.models.total:
			return
		await create_timer(0.25).timeout
		t += 0.25


func _find_model(records: Array, model: String) -> Dictionary:
	for rec in records:
		if str(rec.get("model", "")) == model:
			return rec
	return {}


func _nearest(records: Array, model: String, at: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_d := 1e12
	for rec in records:
		if str(rec.get("model", "")) != model or str(rec.get("kind", "")) != "entity":
			continue
		var p: Array = rec.position
		var d := Vector2(float(p[0]), float(p[1])).distance_to(at)
		if d < best_d:
			best_d = d
			best = rec
	return best


func _second(records: Array, model: String, skip_id: String, at: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_d := 1e12
	for rec in records:
		if str(rec.get("id", "")) == skip_id or str(rec.get("model", "")) != model:
			continue
		var p: Array = rec.position
		var d := Vector2(float(p[0]), float(p[1])).distance_to(at)
		if d < best_d:
			best_d = d
			best = rec
	return best


func _wipe_cache(dir: String) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f in d.get_files():
		DirAccess.remove_absolute(dir.path_join(f))


func _copy_dir(src: String, dest: String) -> void:
	DirAccess.make_dir_recursive_absolute(dest)
	var d := DirAccess.open(src)
	if d == null:
		return
	for f in d.get_files():
		DirAccess.copy_absolute(src.path_join(f), dest.path_join(f))
	for sub in d.get_directories():
		_copy_dir(src.path_join(sub), dest.path_join(sub))


func _finish() -> void:
	print("AREA-CHECK %s" % ("PASS" if errors == 0 else "FAIL %d" % errors))
	quit(0 if errors == 0 else 1)
