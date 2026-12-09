## Run interactively with --script res://tests/map3d-preview.gd.
## Capture with --position -6000,-6000 --script res://tests/map3d-preview.gd -- --capture <folder>.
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


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var capture := args.find("--capture")
	var map := AirportMap.new()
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
