## The whole-island 3D map as a screen inside the main window (Home → Open map).
## Hosts app/map3d.gd (island build) in a SubViewport with its own world, so
## the streamed island never touches the editor's scene; freeing the view frees
## the map and drains the stream's worker jobs. Home button or Esc goes back.
extends Control

signal back

const IslandMap := preload("res://app/map3d.gd")

var _map: Node3D


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var container := SubViewportContainer.new()
	container.stretch = true
	container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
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
	var home := UITheme.button("Home", "", "Back to the home screen (Esc)")
	home.position = Vector2(16, 16)
	home.pressed.connect(back.emit)
	add_child(home)


func _unhandled_key_input(ev: InputEvent) -> void:
	if is_visible_in_tree() and ev is InputEventKey and ev.pressed and ev.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		back.emit()
