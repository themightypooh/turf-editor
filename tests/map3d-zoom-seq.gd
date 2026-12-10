extends SceneTree
const IslandWindow := preload("res://app/map3d_window.gd")
const DOWNTOWN := Vector2(-475.27, -293.47)
func _initialize() -> void:
	run.call_deferred()
func run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	var w: Window = IslandWindow.new()
	w.position = Vector2i(-6000, -6000)
	root.add_child(w)
	await process_frame
	var map = w._map
	map.show_view(0.0, 0.3, DOWNTOWN)
	for i in 30: await process_frame
	var vp: SubViewport = map.get_viewport()
	var t0 := Time.get_ticks_msec()
	var shot := 0
	var next_shot := 0
	var zoom := 0.3
	var last_wheel := 0
	while Time.get_ticks_msec() - t0 < 9000:
		var now := Time.get_ticks_msec() - t0
		if zoom < 8.0 and now - last_wheel > 110:
			zoom = minf(8.0, zoom * 1.2)
			map._next_zoom = zoom
			last_wheel = now
		await process_frame
		if now >= next_shot:
			var r: Array = map._stream.residency()
			print("t=%d zoom=%.2f res=%s jobs=%d fps=%d" % [now, map._zoom, str(r), map._stream._jobs.size(), Engine.get_frames_per_second()])
			vp.get_texture().get_image().save_jpg("%s/f%03d.jpg" % [out, shot], 0.8)
			shot += 1
			next_shot = now + 300
	quit()
