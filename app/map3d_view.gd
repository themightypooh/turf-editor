## The whole-island 3D map as a screen inside the main window (Home → Open map).
## Hosts app/map3d.gd (island build) in a SubViewport with its own world, so
## the streamed island never touches the editor's scene; freeing the view frees
## the map and drains the stream's worker jobs. Home button or Esc goes back.
##
## Click a spot to select it: a ring shows the area, the bar below picks its
## size and Edit area opens it in the editor (AreaLoad). Right click or Esc
## clears the selection.
extends Control

signal back
## The area room to open in the editor.
signal open_area(dir: String)

const IslandMap := preload("res://app/map3d.gd")

## [label, radius in metres, what it is]
const SIZES := [
	["S", 20.0, "One shop or house"],
	["M", 40.0, "A storefront row"],
	["L", 80.0, "A city block"],
	["XL", 150.0, "A few blocks. Heavy"],
]
## Above this many placements the editor gets slow to open.
const HEAVY := 3000

var _map: Node3D
var _bar: PanelContainer
var _place: Label
var _readout: Label
var _status: Label
var _edit: Button
var _set_game: Button
var _size_buttons: Array[Button] = []
var _game_dialog: FileDialog
var _spot := Vector3.INF
var _radius := 40.0
var _indexed := false
var _thread := Thread.new()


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
	_build_bar()
	_map.spot_clicked.connect(_select)
	_map.spot_cleared.connect(_clear)
	var last = RoomDoc.read_json(AreaLoad.last_path(), {})
	if last is Dictionary:
		_set_radius(float(last.get("radius", _radius)))
	_start_index()


func _build_bar() -> void:
	_bar = PanelContainer.new()
	_bar.add_theme_stylebox_override("panel", UITheme.box(UITheme.BG1, Color.TRANSPARENT, 10, Vector4(14, 10, 14, 10)))
	_bar.anchor_left = 0.5
	_bar.anchor_right = 0.5
	_bar.anchor_top = 1.0
	_bar.anchor_bottom = 1.0
	_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_bar.offset_bottom = -20
	_bar.custom_minimum_size.x = 620
	_bar.visible = false
	add_child(_bar)
	var col := UITheme.col(6)
	_bar.add_child(col)
	var top := UITheme.row(8)
	col.add_child(top)
	_place = UITheme.label("", "Title")
	top.add_child(_place)
	top.add_child(UITheme.spacer())
	var close := UITheme.button("✕", "", "Clear the selection (right click or Esc)")
	close.pressed.connect(_clear)
	top.add_child(close)
	var row := UITheme.row(6)
	col.add_child(row)
	row.add_child(UITheme.label("Size"))
	var group := ButtonGroup.new()
	for s in SIZES:
		var b := UITheme.button(str(s[0]), "", "%s: %d x %d m" % [str(s[2]), int(s[1]) * 2, int(s[1]) * 2])
		b.toggle_mode = true
		b.button_group = group
		b.custom_minimum_size.x = 44
		var r := float(s[1])
		b.pressed.connect(func(): _set_radius(r))
		b.set_meta("radius", r)
		_size_buttons.append(b)
		row.add_child(b)
	_readout = UITheme.label("")
	_readout.add_theme_color_override("font_color", UITheme.TEXT2)
	row.add_child(_readout)
	row.add_child(UITheme.spacer())
	_set_game = UITheme.button("Set game folder", "", "Choose the folder containing levels.rpf")
	_set_game.pressed.connect(_choose_game)
	row.add_child(_set_game)
	_edit = UITheme.button("Edit area", "Primary", "Open everything inside the ring in the editor")
	_edit.pressed.connect(_open)
	row.add_child(_edit)
	_status = UITheme.label("")
	_status.add_theme_color_override("font_color", UITheme.TEXT2)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_status)


func _select(game: Vector3) -> void:
	_spot = game
	_map.show_selection(game, _radius)
	## Compass form like the game's own grid names.
	_place.text = "%s%d  %s%d" % ["W" if game.x < 0.0 else "E", int(round(absf(game.x))), "S" if game.y < 0.0 else "N", int(round(absf(game.y)))]
	_bar.visible = true
	_refresh()


func _clear() -> void:
	_spot = Vector3.INF
	_map.hide_selection()
	_bar.visible = false


func _set_radius(r: float) -> void:
	_radius = r
	for b in _size_buttons:
		b.set_pressed_no_signal(is_equal_approx(float(b.get_meta("radius")), r))
	if _spot != Vector3.INF:
		_map.show_selection(_spot, _radius)
		_refresh()


func _refresh() -> void:
	var text := "%d x %d m" % [int(_radius) * 2, int(_radius) * 2]
	_edit.disabled = true
	_readout.remove_theme_color_override("font_color")
	_readout.add_theme_color_override("font_color", UITheme.TEXT2)
	if _indexed and _spot != Vector3.INF:
		var n := AreaIndex.count_near(Vector2(_spot.x, _spot.y), _radius)
		text += "  ·  %d placements" % n
		if n == 0:
			text += " (open water or not indexed)"
		elif n > HEAVY:
			text += "  ·  heavy, try a smaller size"
			_readout.add_theme_color_override("font_color", UITheme.WARN)
		_edit.disabled = n == 0
	_readout.text = text


## ---------------------------------------------------------------- game index (thread)
func _start_index() -> void:
	_indexed = false
	var has_game := not ModelLoad.saved_game().is_empty()
	_set_game.visible = not has_game
	if not has_game:
		_status.text = "Set your game folder to edit areas."
		return
	_status.text = "Loading the game index… (first time only)"
	_thread.start(_index_job)


func _index_job() -> void:
	var err := AreaIndex.ensure_index(func(text: String, _d: int, _n: int): _progress.call_deferred(text))
	_indexed_done.call_deferred(err)


func _progress(text: String) -> void:
	_status.text = text + " First time only."


func _indexed_done(err: String) -> void:
	_thread.wait_to_finish()
	if err != "":
		_status.text = err
		_set_game.show()
		return
	_indexed = true
	_status.text = ""
	_refresh()


func _choose_game() -> void:
	if _game_dialog == null:
		_game_dialog = FileDialog.new()
		_game_dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
		_game_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_game_dialog.use_native_dialog = true
		_game_dialog.title = "Choose the folder containing levels.rpf"
		_game_dialog.dir_selected.connect(_game_selected)
		add_child(_game_dialog)
	_game_dialog.popup_centered_ratio(0.6)


func _game_selected(directory: String) -> void:
	if not FileAccess.file_exists(directory.path_join(ModelLoad.ARCHIVE)):
		_status.text = "Choose the folder containing levels.rpf"
		return
	var config := ModelLoad.load_cfg()
	config.set_value("library", "game", directory)
	ModelLoad.save_cfg(config)
	if not _thread.is_started():
		_start_index()


## ---------------------------------------------------------------- open
func _open() -> void:
	if not _indexed or _spot == Vector3.INF or _edit.disabled:
		return
	_edit.disabled = true
	_status.text = "Loading the placements inside the ring…"
	await get_tree().process_frame
	var err := AreaLoad.open(get_tree(), Vector2(_spot.x, _spot.y), _radius, "", open_area.emit)
	if err != "":
		_status.text = err
		_edit.disabled = false


func _unhandled_key_input(ev: InputEvent) -> void:
	if is_visible_in_tree() and ev is InputEventKey and ev.pressed and ev.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		if _bar.visible:
			_clear()
		else:
			back.emit()


func _exit_tree() -> void:
	if _thread.is_started():
		_thread.wait_to_finish()
