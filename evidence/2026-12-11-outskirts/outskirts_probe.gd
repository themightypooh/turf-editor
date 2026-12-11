extends RefCounted
## Outskirts probe: TURF.exe -- --turf-probe <this> <outdir>
## The shape probe's offscreen setup at hour 13; per view it also logs the
## stream's vegetation triangles and nodes per plant level of detail
## (quadtree foliage_stats: close, mid, far), so a build without trees
## shows as FOLIAGE n/a.
const IslandMap := preload("res://app/map3d.gd")
var _tree: SceneTree
var _map
var _vp: SubViewport
var _out := ""
var _logf: FileAccess

# name, heading deg, zoom, centre (game x, y), pitch deg
# Task 4 (outskirts proof): Mount Kalaga and Key Lento, the two outskirts
# spots from the 2026-12-10 check shots, plus Seashell for comparison.
# Run once on data without these regions (before) and once on the task 4
# patch (after); same exe both times, so only the data differs.
const VIEWS := [
	["kalaga_z2", 0.0, 2.0, Vector2(-3347.831, 6783.876), 55.0],
	["kalaga_z4", 0.0, 4.0, Vector2(-3347.831, 6783.876), 45.0],
	["kalaga_z6_low", 0.0, 6.0, Vector2(-3347.831, 6783.876), 30.0],
	["keylento_z2", 0.0, 2.0, Vector2(-2086.140, -5681.410), 55.0],
	["keylento_z4", 0.0, 4.0, Vector2(-2086.140, -5681.410), 45.0],
	["keylento_z6_low", 0.0, 6.0, Vector2(-2086.140, -5681.410), 30.0],
	["seashell_z2", 0.0, 2.0, Vector2(1917.964, 455.931), 55.0],
	["seashell_z6", 0.0, 6.0, Vector2(1850.0, 500.0), 40.0],
]

func _say(m: String) -> void:
	print(m)
	if _logf: _logf.store_line(m); _logf.flush()

func _frame() -> void:
	await _tree.process_frame

func _view_ready() -> bool:
	var s = _map._stream
	if not s._leaving.is_empty():
		return false
	for n in s._drawn:
		if n.fade < 1.0:
			return false
	for n in s._all:
		if n.wanted and n.state != 3:
			return false
	return true

func _settle(max_ms: int) -> bool:
	var start := Time.get_ticks_msec()
	var stable := 0
	while stable < 25 and Time.get_ticks_msec() - start < max_ms:
		await _frame()
		var moving: bool = absf(_map._zoom - _map._next_zoom) > 0.0005 or _map._center.distance_to(_map._next_center) > 0.05
		stable = 0 if moving or not _view_ready() else stable + 1
	return stable >= 25

func run(main: Node, args: PackedStringArray) -> int:
	_tree = main.get_tree()
	_out = args[0]
	DirAccess.make_dir_recursive_absolute(_out)
	_logf = FileAccess.open("%s/outskirts_probe.log" % _out, FileAccess.WRITE)
	DisplayServer.window_set_position(Vector2i(-6000, -6000))
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 120
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_vp.size = Vector2i(1280, 880)
	main.add_child(_vp)
	_map = IslandMap.new()
	_map.island = true
	_map.interactive = false
	_vp.add_child(_map)
	await _frame()
	if _map == null or not _map.ready_to_view or _map._stream == null:
		_say("OUTSKIRTS map not ready")
		return 1
	if _map._load_panel != null:
		_map._load_panel.queue_free()
		_map._load_panel = null
	for v in VIEWS:
		_map.set_hour(13.0)
		_map._pitch = sin(deg_to_rad(v[4]))
		_map._next_pitch = _map._pitch
		_map.show_view(v[1], v[2], v[3])
		var ok := await _settle(60000)
		for i in 20:
			await _frame()
		await RenderingServer.frame_post_draw
		_vp.get_texture().get_image().save_png("%s/%s.png" % [_out, v[0]])
		_say("SHOT %s settled=%s" % [v[0], str(ok)])
		if _map._stream.has_method("foliage_stats"):
			var stats: Array = _map._stream.foliage_stats()
			_say("FOLIAGE %s tris=%d close=%d mid=%d far=%d" % [v[0], int(stats[0]), int(stats[1][0]), int(stats[1][1]), int(stats[1][2])])
		else:
			_say("FOLIAGE %s n/a" % v[0])
	_say("OUTSKIRTS DONE")
	return 0
