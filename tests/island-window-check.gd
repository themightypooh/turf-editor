## Opens the island map window the way the home screen does: the whole
## island must come up at the overview, then downtown must stream in with
## the resident foliage inside the stream's triangle budget.
## Run with --position -6000,-6000 --script res://tests/island-window-check.gd
extends SceneTree

const IslandWindow := preload("res://app/map3d_window.gd")
const TileStream := preload("res://app/map3d_stream.gd")
const DOWNTOWN := Vector2(-475.27, -293.47)
const SETTLE_MS := 20000

var _window: Window
var _map


func _initialize() -> void:
	run.call_deferred()


func _settled() -> bool:
	var r: Array = _map._stream.residency()
	return r[0] == r[1] and r[2] == r[3] and r[4] == r[5] and _map._stream._jobs.is_empty()


func run() -> void:
	_window = IslandWindow.new()
	_window.position = Vector2i(-6000, -6000)
	root.add_child(_window)
	await process_frame
	_map = _window._map
	if _map == null or not _map.ready_to_view:
		printerr("ISLAND WINDOW: map not ready")
		quit(1)
		return
	if not _map.island:
		printerr("ISLAND WINDOW: window did not open the island")
		quit(1)
		return
	# Overview first: the whole island up, no detailed tiles resident.
	for i in 12:
		await process_frame
	if not _map._stream._loaded.is_empty():
		printerr("ISLAND WINDOW: detailed tiles resident at overview")
		quit(1)
		return
	_map.show_view(0.0, 2.0, DOWNTOWN)
	# Settled means settled for a full second of frames: the window's
	# viewport reaches its real size a few frames after it opens, and the
	# wanted set (and the foliage budget) only stabilises after that.
	var start := Time.get_ticks_msec()
	var stable := 0
	while stable < 30 and Time.get_ticks_msec() - start < SETTLE_MS:
		await process_frame
		stable = stable + 1 if _settled() else 0
	if not _settled():
		printerr("ISLAND WINDOW: downtown did not finish streaming")
		quit(1)
		return
	var foliage: Array = _map._stream.foliage_stats()
	print("ISLAND WINDOW downtown foliage triangles ", foliage[0], ", tiles close/mid/far ", str(foliage[1]))
	if int(foliage[0]) > int(TileStream.FOLIAGE_TRIANGLE_BUDGET * 1.02):
		printerr("ISLAND WINDOW: foliage over budget")
		quit(1)
		return
	print("ISLAND WINDOW: PASS")
	quit(0)
