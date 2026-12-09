## One frame of the shop corner. Needs a GPU window: do not pass --headless.
extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var out := "C:/Users/themi/AIScratch/mod-platform/open-area/shop-corner.png"
	root.size = Vector2i(1440, 860)
	get_root().get_window().size = Vector2i(1440, 860)
	var shell := Control.new()
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shell.theme = UITheme.make()
	root.add_child(shell)
	var ui := EditorUI.new()
	shell.add_child(ui)
	var err := ui.open_room("C:/Users/themi/Projects/mod-platform/rooms/nm01b-shop")
	print("OPEN ", err)
	var t := 0.0
	while t < 90.0 and ui.ed.models.done < ui.ed.models.total:
		await create_timer(0.5).timeout
		t += 0.5
	print("MESHES ", ui.ed.models.done, "/", ui.ed.models.total)
	await create_timer(1.0).timeout
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png(out)
	print("SHOT ", out)
	quit(0)
