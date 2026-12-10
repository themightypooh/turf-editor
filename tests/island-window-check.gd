## Opens the island map window the way the home screen does. It must open
## straight on downtown behind the loading cover (never the zoomed-out
## island first), keep the cover up until loading is done, then stream
## downtown in with the resident foliage inside the stream's triangle budget.
## Run with --position -6000,-6000 --script res://tests/island-window-check.gd
## Optional: -- <data root> to read a scoped test bake (<root>/island) instead.
extends SceneTree

const IslandWindow := preload("res://app/map3d_window.gd")
const IslandMap := preload("res://app/map3d.gd")
const TileStream := preload("res://app/map3d_stream.gd")
const IslandOpenCheck := preload("res://tests/island-open-check.gd")
const SETTLE_MS := 20000

var _window: Window
var _map


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		IslandMap._root = args[0]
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
	var problem := await IslandOpenCheck.watch(self, _map, SETTLE_MS)
	if problem != "":
		printerr("ISLAND WINDOW: ", problem)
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
