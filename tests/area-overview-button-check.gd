## Presses the area picker's own "Leonida overview" button the way a user
## does and asserts it opens the 3D island map window: whole island at the
## overview first, then downtown streams in with the resident foliage
## inside the stream's triangle budget.
## Run with --position -6000,-6000 --script res://tests/area-overview-button-check.gd
extends SceneTree

const TileStream := preload("res://app/map3d_stream.gd")
const DOWNTOWN := Vector2(-475.27, -293.47)
const SETTLE_MS := 20000

var _picker: AreaOpen
var _map


func _initialize() -> void:
	run.call_deferred()


func _find_button(node: Node) -> Button:
	if node is Button and node.text == "Leonida overview":
		return node
	for child in node.get_children():
		var hit := _find_button(child)
		if hit != null:
			return hit
	return null


func _settled() -> bool:
	var r: Array = _map._stream.residency()
	return r[0] == r[1] and r[2] == r[3] and r[4] == r[5] and _map._stream._jobs.is_empty()


func _fail(msg: String) -> void:
	printerr("AREA OVERVIEW BUTTON: ", msg)
	quit(1)


func run() -> void:
	_picker = AreaOpen.new()
	root.add_child(_picker)
	for i in 6:
		await process_frame
	var button := _find_button(_picker)
	if button == null:
		_fail("Leonida overview button not found in the area picker")
		return
	button.pressed.emit()
	await process_frame
	if not is_instance_valid(_picker._island_win):
		_fail("button did not open an island window")
		return
	_picker._island_win.position = Vector2i(-6000, -6000)
	_map = _picker._island_win._map
	if _map == null or not _map.ready_to_view:
		_fail("island map not ready")
		return
	if not _map.island:
		_fail("window did not open the island")
		return
	# Overview first: the whole island up, no detailed tiles resident.
	for i in 12:
		await process_frame
	if not _map._stream._loaded.is_empty():
		_fail("detailed tiles resident at overview")
		return
	_map.show_view(0.0, 2.0, DOWNTOWN)
	# Settled means settled for a full second of frames (same rule as the
	# island window check: the viewport reaches its real size a few frames
	# after opening, and the wanted set only stabilises after that).
	var start := Time.get_ticks_msec()
	var stable := 0
	while stable < 30 and Time.get_ticks_msec() - start < SETTLE_MS:
		await process_frame
		stable = stable + 1 if _settled() else 0
	if not _settled():
		_fail("downtown did not finish streaming")
		return
	var foliage: Array = _map._stream.foliage_stats()
	print("AREA OVERVIEW BUTTON downtown foliage triangles ", foliage[0], ", tiles close/mid/far ", str(foliage[1]))
	if int(foliage[0]) > int(TileStream.FOLIAGE_TRIANGLE_BUDGET * 1.02):
		_fail("foliage over budget")
		return
	print("AREA OVERVIEW BUTTON: PASS")
	quit(0)
