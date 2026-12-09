## Re-render model thumbnails with the current ThumbCache lighting (not shipped: tests/* is excluded from export).
## Preview a random sample into a folder:  Godot_console.exe --path . --script res://tests/turf-thumb-bake.gd -- sample <out_dir> [count]
## Re-bake stale thumbnails in place:      Godot_console.exe --path . --script res://tests/turf-thumb-bake.gd -- all
## ("all" only redoes files older than app/thumbs.gd, so it can be re-run after an interruption)
## Render missing Building styles previews:  Godot_console.exe --path . --script res://tests/turf-thumb-bake.gd -- styles
## (needs a window: the renders use the GPU, so do not pass --headless)
extends SceneTree

var thumbs: ThumbCache
var left := 0
var total := 0
var failed := 0
var t0 := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var a := OS.get_cmdline_user_args()
	var mode := a[0] if a.size() >= 1 else "sample"
	var doc := RoomDoc.new()
	var rooms := RoomDoc.list_rooms()
	if rooms.is_empty() and not mode in ["styles", "dir"]:
		print("FAIL: no rooms")
		quit(1)
		return
	if not rooms.is_empty():
		doc.open_dir(RoomDoc.rooms_dir().path_join(rooms[0]))
	var models := ModelCache.new()
	models.doc = doc
	root.add_child(models)
	thumbs = ThumbCache.new()
	thumbs.doc = doc
	thumbs.models = models
	root.add_child(thumbs)
	thumbs.thumb_ready.connect(_on_ready)

	var list: Array = doc.model_index.keys() + doc.kit_models.keys()
	if mode == "sample":
		thumbs.save_dir = a[1] if a.size() >= 2 else OS.get_temp_dir().path_join("turf-thumbs")
		DirAccess.make_dir_recursive_absolute(thumbs.save_dir)
		var n := int(a[2]) if a.size() >= 3 else 40
		var rng := RandomNumberGenerator.new()
		rng.seed = 1
		var pick := []
		while pick.size() < mini(n, list.size()):
			var m = list[rng.randi() % list.size()]
			if not pick.has(m):
				pick.append(m)
		list = pick
	elif mode == "dir":
		# every model under a sixng output root, rendered into a folder (speed probe)
		doc.model_index = {}
		doc._scan_root(a[1])
		list = doc.model_index.keys()
		thumbs.save_dir = a[2]
		thumbs.forget_after = true
		DirAccess.make_dir_recursive_absolute(a[2])
	elif mode == "styles":
		# Building styles previews (archetype kits v3-v5 and the opening cards) that are not saved yet
		list = Array(BuildKitArchetypesV3.all_models()) + Array(BuildKitArchetypesV4.all_models()) + Array(BuildKitArchetypesV5.all_models())
		for op in LibraryPanel.STYLE_OPENINGS:
			list.append(str(op[2]))
		list = list.filter(func(m): return not FileAccess.file_exists(doc.thumb_path(m)))
	else:
		# re-bake only thumbnails already on disk that predate the current lighting (resumable);
		# models never shown get their thumbnail rendered with the new lighting when first seen
		var since := FileAccess.get_modified_time("res://app/thumbs.gd")
		list = list.filter(func(m):
			var p := doc.thumb_path(m)
			return FileAccess.file_exists(p) and FileAccess.get_modified_time(p) < since)
	total = list.size()
	left = total
	t0 = Time.get_ticks_msec()
	print("rendering %d thumbnails (%s)" % [total, mode])
	if total == 0:
		quit(0)
		return
	for m in list:
		thumbs.rerender(m)


func _on_ready(m: String, tex: Texture2D) -> void:
	left -= 1
	if tex == null:
		failed += 1
		print("no model: ", m)
	if left % 100 == 0 or left == 0:
		print("%d / %d done, %d s" % [total - left, total, (Time.get_ticks_msec() - t0) / 1000])
	if left == 0:
		thumbs.flush_saves()
		print("RESULT: %d rendered, %d without a model in %d s" % [total - failed, failed, (Time.get_ticks_msec() - t0) / 1000])
		quit(0)
