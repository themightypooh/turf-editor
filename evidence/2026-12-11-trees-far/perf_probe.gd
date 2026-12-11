extends RefCounted
## Trees-and-props probe: TURF.exe -- --turf-probe <this> <outdir>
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
# Task 2 (trees and props back in the quadtree stream): the downtown park
# view (zoom 2, heading 120, as probe_rot's park shots), closer downtown,
# and Seashell, which only has trees once a Seashell patch is baked.
const VIEWS := [
	["overview", 0.0, 0.02, Vector2(-475.27, -293.47), 55.0],
	["z0.7", 0.0, 0.7, Vector2(-475.27, -293.47), 55.0],
	["park_z1.5", 120.0, 1.5, Vector2(-475.27, -293.47), 55.0],
	["z3", 0.0, 3.0, Vector2(-475.27, -293.47), 55.0],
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

func _measure(tag: String, frames: int) -> void:
	var rid := _vp.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	var ms := []; var cpu := []; var gpu := []; var proc := []
	var last := Time.get_ticks_usec()
	for i in frames:
		var t0 := Time.get_ticks_usec()
		await _frame()
		var now := Time.get_ticks_usec()
		ms.append((now - last) / 1000.0); last = now
		cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(rid))
		gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
		proc.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
	for a in [ms, cpu, gpu, proc]: a.sort()
	var p := func(a: Array) -> float: return a[int(a.size() * 0.95) - 1]
	var dc := RenderingServer.viewport_get_render_info(rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
	var ob := RenderingServer.viewport_get_render_info(rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME)
	var pr := RenderingServer.viewport_get_render_info(rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
	var sdc := RenderingServer.viewport_get_render_info(rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
	var spr := RenderingServer.viewport_get_render_info(rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
	var s = _map._stream
	var fol := 0
	for n in s._drawn:
		if n.scenery != null: fol += n.scenery.get_child_count()
	_say("PERF %-14s frame_p95=%.1f med=%.1f rcpu_p95=%.1f rgpu_p95=%.1f process_p95=%.1f draws=%d objects=%d prims=%d shadow_draws=%d shadow_prims=%d drawn=%d resident=%d scenery_mmi=%d" % [tag, p.call(ms), ms[ms.size()/2], p.call(cpu), p.call(gpu), p.call(proc), dc, ob, pr, sdc, spr, s._drawn.size(), s.resident_nodes, fol])

func run(main: Node, args: PackedStringArray) -> int:
	_tree = main.get_tree()
	_out = args[0]
	DirAccess.make_dir_recursive_absolute(_out)
	_logf = FileAccess.open("%s/perf_probe.log" % _out, FileAccess.WRITE)
	DisplayServer.window_set_position(Vector2i(-6000, -6000))
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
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
		_say("PERF map not ready")
		return 1
	if _map._load_panel != null:
		_map._load_panel.queue_free()
		_map._load_panel = null
	for rep in 2:
		for v in VIEWS:
			_map.set_hour(13.0)
			_map._pitch = sin(deg_to_rad(v[4]))
			_map._next_pitch = _map._pitch
			_map.show_view(v[1], v[2], v[3])
			await _measure("move>" + v[0], 40)
			var ok := await _settle(60000)
			await _measure(v[0], 90)
	_say("PERF DONE")
	return 0
