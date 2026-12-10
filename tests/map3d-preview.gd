## Run interactively with --script res://tests/map3d-preview.gd [-- --island].
## Capture with --position -6000,-6000 --script res://tests/map3d-preview.gd -- --capture <folder> [--island].
extends SceneTree

const AirportMap := preload("res://app/map3d.gd")
const CAPTURE_SIZE := Vector2i(1440, 1040)
const SHOTS := [
	["heading-minus23", -23.0, 2.0, Vector2.INF],
	["heading-67", 67.0, 2.0, Vector2.INF],
	["heading-157", 157.0, 2.0, Vector2.INF],
	["heading-247", 247.0, 2.0, Vector2.INF],
	["close", -23.0, 6.0, Vector2(-2565, -508)],
	["overview", -23.0, 0.85, Vector2.INF],
]
const DOWNTOWN := Vector2(-475.27, -293.47)
const AIRPORT := Vector2(-2557.449, -558.764)
const SEASHELL := Vector2(1917.964, 455.931)
const KALAGA := Vector2(-3347.831, 6783.876)
const KEY_LENTO := Vector2(-2086.140, -5681.410)
const ISLAND_SHOTS := [
	["island-overview", -23.0, 0.043, Vector2.INF],
	["downtown", 0.0, 2.0, DOWNTOWN],
	["downtown-close", 0.0, 6.0, DOWNTOWN],
	["airport", 0.0, 2.0, AIRPORT],
	["seashell", 0.0, 2.0, SEASHELL],
	["seashell-67", 67.0, 2.0, SEASHELL],
	["seashell-close", 0.0, 6.0, Vector2(1850.0, 500.0)],
	["mount-kalaga", 0.0, 2.0, KALAGA],
	["key-lento", 0.0, 2.0, KEY_LENTO],
]
## Every expected ground tile and block set must arrive within this time.
const SETTLE_MS := 15000

var _viewport: SubViewport
var _map
var _frames: PackedFloat64Array = []
var _gpu: PackedFloat64Array = []
var _peak_video := 0.0
var _peak_static := 0.0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var capture := args.find("--capture")
	var map := AirportMap.new()
	map.island = args.has("--island")
	if capture < 0:
		root.add_child(map)
		if not map.ready_to_view:
			quit(1)
		return

	if capture + 1 >= args.size() or DisplayServer.get_name() == "headless":
		printerr("Capture needs an output folder and a rendering display driver.")
		quit(1)
		return
	var output := args[capture + 1]
	if DirAccess.make_dir_recursive_absolute(output) != OK:
		quit(1)
		return

	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	OS.low_processor_usage_mode = false
	var viewport := SubViewport.new()
	viewport.size = CAPTURE_SIZE
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	map.interactive = false
	viewport.add_child(map)
	if not map.ready_to_view:
		quit(1)
		return
	if map.island:
		_viewport = viewport
		_map = map
		if args.has("--time-check"):
			quit(await _capture_time(output))
		elif args.has("--plan-check"):
			quit(await _capture_plan(output))
		else:
			quit(await _capture_island(output, args.has("--region-check")))
		return

	var gpu_samples: PackedFloat64Array = []
	RenderingServer.viewport_set_measure_render_time(viewport.get_viewport_rid(), true)
	var samples: PackedFloat64Array = []
	for shot in SHOTS:
		map.show_view(shot[1], shot[2], shot[3])
		for frame in 12:
			await RenderingServer.frame_post_draw
		var last := Time.get_ticks_usec()
		for frame in 24:
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			samples.append((now - last) / 1000.0)
			var gpu := RenderingServer.viewport_get_measured_render_time_gpu(viewport.get_viewport_rid())
			if gpu > 0.0:
				gpu_samples.append(gpu)
			last = now
		var image := viewport.get_texture().get_image()
		if image == null or image.is_empty() or image.save_png(output.path_join(shot[0] + ".png")) != OK:
			printerr("Could not capture ", shot[0])
			quit(1)
			return
	samples.sort()
	print("MAP3D PERF frame median %.2f ms p95 %.2f ms (%d frames)" %
		[samples[ceili(samples.size() * 0.5) - 1], samples[ceili(samples.size() * 0.95) - 1], samples.size()])
	if not gpu_samples.is_empty():
		gpu_samples.sort()
		print("MAP3D PERF GPU median %.2f ms p95 %.2f ms (%d samples)" %
			[gpu_samples[ceili(gpu_samples.size() * 0.5) - 1],
			 gpu_samples[ceili(gpu_samples.size() * 0.95) - 1], gpu_samples.size()])
	print("MAP3D TRIANGLES terrain %d roofs %d walls %d total %d" %
		[map.terrain_triangles, map.roof_triangles, map.wall_triangles,
		map.terrain_triangles + map.roof_triangles + map.wall_triangles])
	quit()


static func _stats(values: PackedFloat64Array) -> String:
	if values.is_empty():
		return "n=0"
	var sorted := values.duplicate()
	sorted.sort()
	return "median %.2f p95 %.2f max %.2f (n=%d)" % [sorted[sorted.size() / 2],
		sorted[ceili(sorted.size() * 0.95) - 1], sorted[-1], sorted.size()]


func _frame() -> void:
	var before := Time.get_ticks_usec()
	await RenderingServer.frame_post_draw
	_frames.append((Time.get_ticks_usec() - before) / 1000.0)
	var gpu := RenderingServer.viewport_get_measured_render_time_gpu(_viewport.get_viewport_rid())
	if gpu > 0.0:
		_gpu.append(gpu)
	_peak_video = maxf(_peak_video, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
	_peak_static = maxf(_peak_static, Performance.get_monitor(Performance.MEMORY_STATIC))


func _settled() -> bool:
	var r: Array = _map._stream.residency()
	return r[0] == r[1] and r[2] == r[3] and r[4] == r[5] and _map._stream._jobs.is_empty()


## Eased travel through the real camera smoothing, sampling every frame.
func _travel(heading: float, zoom: float, game_center: Vector2, frames: int) -> void:
	_map._next_heading = deg_to_rad(heading)
	_map._next_zoom = zoom
	_map._next_center = Vector2(game_center.x - _map._origin.x, _map._origin.y - game_center.y)
	for i in frames:
		await _frame()


func _capture_plan(output: String) -> int:
	_map.set_plan_view(true)
	for shot in [["key-lento-plan", Vector2(-2138.0, -5519.0), 4.2],
		["seashell-plan", Vector2(1850.0, 500.0), 6.0]]:
		_map.show_view(0.0, shot[2], shot[1])
		var start := Time.get_ticks_msec()
		await _frame()
		await _frame()
		while not _settled() and Time.get_ticks_msec() - start < SETTLE_MS:
			await _frame()
		if not _settled():
			return 1
		for i in 14:
			await _frame()
		if _viewport.get_texture().get_image().save_png(output.path_join(shot[0] + ".png")) != OK:
			return 1
	return 0


func _capture_time(output: String) -> int:
	RenderingServer.viewport_set_measure_render_time(_viewport.get_viewport_rid(), true)
	_map.show_view(0.0, 2.0, SEASHELL)
	var start := Time.get_ticks_msec()
	await _frame()
	await _frame()
	while not _settled() and Time.get_ticks_msec() - start < SETTLE_MS:
		await _frame()
	if not _settled():
		return 1
	for i in 12:
		await _frame()
	var shore := Rect2i(1200, 80, 200, 840)
	var before := _viewport.get_texture().get_image().get_region(shore).get_data()
	await create_timer(0.48).timeout
	await _frame()
	var after := _viewport.get_texture().get_image().get_region(shore).get_data()
	var changed := 0
	for i in range(0, before.size(), 16):
		if absi(int(before[i]) - int(after[i])) > 1:
			changed += 1
	print("ISLAND SHORE changed sampled channels in stationary camera ", changed)
	if changed < 8:
		printerr("Could not observe the shoreline animation")
		return 1
	for shot in [["seashell-dusk", 18.25], ["seashell-night", 0.0]]:
		_map.set_hour(shot[1])
		var first := _gpu.size()
		for i in 38:
			await _frame()
		print("ISLAND %s GPU ms " % shot[0], _stats(_gpu.slice(first)))
		if _viewport.get_texture().get_image().save_png(output.path_join(shot[0] + ".png")) != OK:
			return 1
	return 0


func _capture_island(output: String, region_check: bool) -> int:
	RenderingServer.viewport_set_measure_render_time(_viewport.get_viewport_rid(), true)
	_map._stream.measure_loads = true
	var failed := false
	for i in 12:
		await _frame()
	if not _map._stream._loaded.is_empty():
		printerr("Overview loaded detailed tiles before zooming in")
		failed = true
	# Zoom from the whole island to Seashell, then pan to downtown, as a user would.
	if not region_check:
		await _travel(-23.0, 2.0, SEASHELL, 150)
		await _travel(-23.0, 2.0, DOWNTOWN, 180)
		await _travel(-23.0, 0.043, DOWNTOWN, 90)
	var travel_frames := _frames.duplicate()
	print("ISLAND TRAVEL frame ms ", _stats(travel_frames))
	for shot in ISLAND_SHOTS:
		if region_check and shot[0] in ["downtown", "downtown-close", "airport"]:
			continue
		_map.show_view(shot[1], shot[2], shot[3])
		var start := Time.get_ticks_msec()
		await _frame()
		await _frame()
		while not _settled() and Time.get_ticks_msec() - start < SETTLE_MS:
			await _frame()
		var r: Array = _map._stream.residency()
		var t: Array = _map._stream.resident_triangles()
		var settle_ms := Time.get_ticks_msec() - start
		print("ISLAND SHOT %s: ground %d/%d, blocks %d/%d, clay %d/%d, %d ms; triangles terrain %d roofs %d walls %d decks %d clay %d" %
			[shot[0], r[1], r[0], r[3], r[2], r[5], r[4], settle_ms, t[0], t[1], t[2], t[3], t[4]])
		if not _settled():
			printerr("%s did not finish streaming within %d ms" % [shot[0], SETTLE_MS])
			failed = true
		if shot[2] >= 0.7 and r[0] == 0:
			printerr("%s has no detailed tiles at street level" % shot[0])
			failed = true
		if shot[2] < 0.7 and r[1] != 0:
			printerr("%s kept %d detailed tiles at overview zoom" % [shot[0], r[1]])
			failed = true
		var first_gpu := _gpu.size()
		for i in 24:
			await _frame()
		print("ISLAND SHOT %s settled GPU ms " % shot[0], _stats(_gpu.slice(first_gpu)))
		var foliage: Array = _map._stream.foliage_stats()
		print("ISLAND SHOT %s foliage triangles %d, tiles close/mid/far %s" % [shot[0], foliage[0], str(foliage[1])])
		var image := _viewport.get_texture().get_image()
		if image == null or image.is_empty() or image.save_png(output.path_join(shot[0] + ".png")) != OK:
			printerr("Could not capture ", shot[0])
			failed = true
	var loads := PackedFloat64Array()
	for v in _map._stream.tile_latency_usec:
		loads.append(v / 1000.0)
	var blocks := PackedFloat64Array()
	for v in _map._stream.block_latency_usec:
		blocks.append(v / 1000.0)
	print("ISLAND PERF timing: off-screen Forward+ SubViewport %dx%d, MSAA 4x, vsync off" % [CAPTURE_SIZE.x, CAPTURE_SIZE.y])
	print("ISLAND PERF frame interval ms ", _stats(_frames))
	print("ISLAND PERF viewport GPU ms ", _stats(_gpu))
	print("ISLAND PERF ground tile load ms ", _stats(loads))
	print("ISLAND PERF block load ms ", _stats(blocks))
	print("ISLAND PERF peak video memory %.1f MiB, peak static memory %.1f MiB" %
		[_peak_video / 1048576.0, _peak_static / 1048576.0])
	print("ISLAND CAPTURE: " + ("FAIL" if failed else "PASS"))
	return 1 if failed else 0
