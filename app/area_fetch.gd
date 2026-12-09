## Brings an open area's models in from the game while the editor already shows the area: nearest first,
## a chunk at a time (AreaIndex.export_models). Lives on the scene root, so it outlives the map window
## and keeps going if the editor is reopened. The editor listens to `arrived` and swaps its placeholder
## boxes for the real meshes.
class_name AreaFetch
extends Node

signal arrived(room: String, models: Array)
signal status(room: String, text: String)
signal finished(room: String, result: Dictionary)

static var live: AreaFetch

var room := ""
var total := 0
var got := 0
## Every model name handed over so far: an editor that opens after the first ones landed asks for these again.
var delivered: Array = []
var _thread := Thread.new()
var _stop := false


## Start fetching for a room (a running fetch for another room is stopped first). models: nearest first.
static func begin(tree: SceneTree, room_dir: String, models: Array) -> AreaFetch:
	if is_instance_valid(live):
		if live.room == room_dir and live.running():
			return live
		live.cancel()
	var have := AreaIndex.meshed_models()
	var need: Array = []
	for m in models:
		if not have.has(str(m)) and not str(m).begins_with("unk_"):
			need.append(str(m))
	if need.is_empty():
		return null
	models = need
	var f := AreaFetch.new()
	f.name = "AreaFetch"
	f.room = room_dir
	f.total = models.size()
	tree.root.add_child(f)
	live = f
	f._thread.start(f._job.bind(models))
	return f


## The fetch for this room, if one is running.
static func for_room(room_dir: String) -> AreaFetch:
	if is_instance_valid(live) and live.running() and live.room.simplify_path() == room_dir.simplify_path():
		return live
	return null


func running() -> bool:
	return _thread.is_started() and _thread.is_alive() and not _stop


func cancel() -> void:
	_stop = true
	if _thread.is_started():
		_thread.wait_to_finish()
	queue_free()


func _job(models: Array) -> void:
	var res := AreaIndex.export_models(models,
		func(text: String) -> void: _say.call_deferred(text),
		func(names: Array) -> void: _land.call_deferred(names),
		func() -> bool: return _stop)
	_done.call_deferred(res)


func _say(text: String) -> void:
	status.emit(room, text)


func _land(names: Array) -> void:
	got += names.size()
	delivered.append_array(names)
	arrived.emit(room, names)


func _done(res: Dictionary) -> void:
	if _thread.is_started():
		_thread.wait_to_finish()
	RoomDoc.write_json(room.path_join("meshes.json"), res)
	var missing: Array = res.get("missing", [])
	print("AREA fetch: %d exported in %.1f s, %d without a mesh %s" % [int(res.get("exported", 0)), float(res.get("seconds", 0.0)), missing.size(), str(missing.slice(0, 20))])
	finished.emit(room, res)
	if live == self:
		live = null
	queue_free()


func _exit_tree() -> void:
	## Quitting mid-fetch: stop between chunks (the running extract is killed) and wait for the thread.
	_stop = true
	if _thread.is_started():
		_thread.wait_to_finish()
