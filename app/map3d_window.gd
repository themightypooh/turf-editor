## The whole-island 3D map in its own window, opened from the home screen.
## Hosts app/map3d.gd (island build) in a SubViewport with its own world, so
## the streamed island never touches the editor's scene; closing the window
## frees the map and drains the stream's worker jobs.
extends Window

const IslandMap := preload("res://app/map3d.gd")

var _map: Node3D


func _ready() -> void:
	title = "Leonida — 3D island map"
	size = Vector2i(1280, 880)
	min_size = Vector2i(640, 480)
	close_requested.connect(queue_free)
	var container := SubViewportContainer.new()
	container.stretch = true
	container.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(container)
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	container.add_child(viewport)
	_map = IslandMap.new()
	_map.island = true
	_map.interactive = true
	viewport.add_child(_map)
	if not _map.ready_to_view:
		var label := Label.new()
		label.text = "The 3D island assets are not built yet (manifest format_version 3 required)."
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", 20)
		label.set_anchors_preset(Control.PRESET_CENTER)
		add_child(label)
