## Home -> Open map in the main window: loading screen, then the map, then Esc back home.
extends RefCounted


func run(main: Node, args: PackedStringArray) -> int:
	var out := args[0]
	var tree := main.get_tree()
	main._show_home()
	await tree.process_frame
	var windows_before := tree.root.get_children().filter(func(n): return n is Window).size()
	main._home.open_map.emit()
	var view: Control = main._map_view
	if view == null or view.get_parent() != main or main._home.visible:
		print("FAIL: map view not hosted in main window")
		return 1
	var map = view._map
	var started := Time.get_ticks_msec()
	var shot_loading := false
	while map.is_loading() and Time.get_ticks_msec() - started < 240000:
		await tree.process_frame
		if not shot_loading and Time.get_ticks_msec() - started > 1500:
			await RenderingServer.frame_post_draw
			tree.root.get_texture().get_image().save_png(out + "/1-loading.png")
			shot_loading = true
	var load_ms := Time.get_ticks_msec() - started
	for i in 30:
		await tree.process_frame
	await RenderingServer.frame_post_draw
	tree.root.get_texture().get_image().save_png(out + "/2-map.png")
	var windows_during := tree.root.get_children().filter(func(n): return n is Window).size()
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	Input.parse_input_event(esc)
	for i in 10:
		await tree.process_frame
	await RenderingServer.frame_post_draw
	tree.root.get_texture().get_image().save_png(out + "/3-home.png")
	print("RESULT load_ms=%d loaded=%s windows_before=%d windows_during=%d home_visible=%s view_freed=%s" % [
		load_ms, str(not map.is_loading() if is_instance_valid(map) else true), windows_before, windows_during,
		str(main._home.visible), str(not is_instance_valid(view))])
	return 0 if main._home.visible and not is_instance_valid(view) and windows_during == windows_before else 1
