extends RefCounted
## Shape-fix probe: TURF.exe -- --turf-probe <this> <outdir>
## Same offscreen setup as variant_probe.gd; fixed views of the tower patch
## (thin poles, glass, weld) and downtown (floating buildings), hour 13.
const IslandMap := preload("res://app/map3d.gd")
var _tree: SceneTree
var _map
var _vp: SubViewport
var _out := ""
var _logf: FileAccess

# name, heading deg, zoom, centre (game x, y), pitch deg
const VIEWS := [
	["tower_z3", 0.0, 3.0, Vector2(-155.0, -905.0), 55.0],
	["tower_z6", 0.0, 6.0, Vector2(-155.0, -905.0), 40.0],
	["tower_z6_e", 90.0, 6.0, Vector2(-155.0, -905.0), 40.0],
	["tower_z9_top", 0.0, 9.0, Vector2(-155.0, -905.0), 35.0],
	["patch_z2", 0.0, 2.0, Vector2(-60.0, -900.0), 55.0],
	["downtown_z4", 0.0, 4.0, Vector2(-475.27, -293.47), 55.0],
	["downtown_z6_low", 0.0, 6.0, Vector2(-475.27, -293.47), 35.0],
	["downtown_z6_s", 180.0, 6.0, Vector2(-475.27, -293.47), 35.0],
	["downtown_z6_w", 270.0, 6.0, Vector2(-475.27, -293.47), 35.0],
	["downtown_z2", 0.0, 2.0, Vector2(-475.27, -293.47), 55.0],
	# Task 1 (Duet, 2026-12-10): the two pinned sky shells, the glass tower.
	["shell_downtown_z4", 0.0, 4.0, Vector2(-240.0, -195.0), 45.0],
	["shell_marina_z4", 0.0, 4.0, Vector2(-669.0, -123.0), 45.0],
	["glass_tower_z6", 0.0, 6.0, Vector2(-31.0, -918.0), 40.0],
	["glass_tower_z6_w", 270.0, 6.0, Vector2(-31.0, -918.0), 40.0],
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
	_logf = FileAccess.open("%s/shape_probe.log" % _out, FileAccess.WRITE)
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
		_say("SHAPE map not ready")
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
	_say("SHAPE DONE")
	return 0
