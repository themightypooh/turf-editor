## Home â†’ Open area. Pick a spot on the Leonida map, choose how much to load, and open it in the editor.
class_name AreaOpen
extends Window

signal picked(dir: String)

const IslandMapWindow := preload("res://app/map3d_window.gd")

## [label, radius in metres, what it is]
const SIZES := [
	["S", 20.0, "One shop or house"],
	["M", 40.0, "A storefront row"],
	["L", 80.0, "A city block"],
	["XL", 150.0, "A few blocks. Heavy"],
]
## Above this many placements the editor gets slow to open.
const HEAVY := 3000

var _status: Label
var _set_game_btn: Button
var _game_dialog: FileDialog
var _map_note: Label
var _readout: Label
var _query: LineEdit
var _list: ItemList
var _map: _Map
var _open_btn: Button
var _island_win: Window
var _hits: Array = []
var _radius := 40.0
var _indexed := false
var _closing := false
var _thread := Thread.new()
var _focus_id := ""


func _ready() -> void:
	title = "Open area"
	size = Vector2i(1280, 880)
	min_size = Vector2i(860, 600)
	unresizable = false
	close_requested.connect(_close)
	window_input.connect(func(e: InputEvent):
		if e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_ESCAPE and not _query.has_focus():
			_close())
	var bg := Panel.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.add_theme_stylebox_override("panel", UITheme.box(UITheme.BG0))
	add_child(bg)
	var root := MarginContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "top", "right", "bottom"]:
		root.add_theme_constant_override("margin_" + side, 16)
	add_child(root)
	var col := UITheme.col(10)
	root.add_child(col)
	col.add_child(UITheme.label("Open area", "Title"))
	col.add_child(UITheme.label("Click the map to put the square down, drag it to move it. Right-drag pans, the wheel zooms."))

	var top := UITheme.row(8)
	col.add_child(top)
	_query = LineEdit.new()
	_query.placeholder_text = "Jump to: int_sho_3, parking_meter, or -211, 2240"
	_query.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_query.text_submitted.connect(func(_t): _search())
	top.add_child(_query)
	var go := UITheme.button("Find", "", "Find a model, interior or coordinates and jump the map there")
	go.pressed.connect(_search)
	top.add_child(go)
	var overview := UITheme.button("Leonida overview", "", "Open the whole island as a 3D map")
	overview.pressed.connect(_show_overview)
	top.add_child(overview)

	var bar := UITheme.row(6)
	col.add_child(bar)
	bar.add_child(UITheme.label("Size"))
	var group := ButtonGroup.new()
	for s in SIZES:
		var b := UITheme.button(str(s[0]), "", "%s: %d x %d m" % [str(s[2]), int(s[1]) * 2, int(s[1]) * 2])
		b.toggle_mode = true
		b.button_group = group
		b.custom_minimum_size.x = 44
		b.button_pressed = is_equal_approx(float(s[1]), _radius)
		var r := float(s[1])
		b.pressed.connect(func(): _set_radius(r))
		bar.add_child(b)
	_readout = UITheme.label("")
	bar.add_child(_readout)
	bar.add_child(UITheme.spacer())
	_open_btn = UITheme.button("Open", "Primary", "Load everything inside the square into the editor")
	_open_btn.pressed.connect(_open)
	_open_btn.disabled = true
	bar.add_child(_open_btn)

	var status_row := UITheme.row(8)
	col.add_child(status_row)
	_status = UITheme.label("")
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_row.add_child(_status)
	_set_game_btn = UITheme.button("Set game folder", "", "Choose the folder containing levels.rpf")
	_set_game_btn.pressed.connect(_choose_game)
	status_row.add_child(_set_game_btn)
	_map_note = UITheme.label("")
	_map_note.add_theme_color_override("font_color", UITheme.TEXT2)
	_map_note.hide()
	col.add_child(_map_note)

	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 12)
	col.add_child(split)
	_map = _Map.new()
	_map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map.moved.connect(_on_moved)
	split.add_child(_map)
	_list = ItemList.new()
	_list.custom_minimum_size = Vector2(300, 0)
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(_jump_to_hit)
	_list.visible = false
	split.add_child(_list)

	popup_centered()
	_map.set_overview_fallback(preload("res://assets/map/leonida_relief.png"))
	_restore_last()
	_start_index()


func _start_index() -> void:
	_indexed = false
	_map_note.hide()
	_refresh_readout()
	var has_game := not ModelLoad.saved_game().is_empty()
	_set_game_btn.visible = not has_game
	_query.placeholder_text = "Jump to: int_sho_3, parking_meter, or -211, 2240" if has_game else "Jump to coordinates, e.g. -211, 2240"
	if not has_game:
		_status.text = "Set your game folder to open this area"
		return
	_status.text = "Loading the game index..."
	_thread.start(_index_job)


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
	_start_index()


func _restore_last() -> void:
	var last = RoomDoc.read_json(AreaLoad.last_path(), {})
	var c := Vector2(AreaIndex.SHOP_DOOR[0], AreaIndex.SHOP_DOOR[1])
	if typeof(last) == TYPE_DICTIONARY and last.has("center"):
		c = Vector2(float(last.center[0]), float(last.center[1]))
		_radius = float(last.get("radius", _radius))
		for b in _readout.get_parent().get_children():
			if b is Button and b.toggle_mode:
				for s in SIZES:
					if str(s[0]) == b.text:
						b.set_pressed_no_signal(is_equal_approx(float(s[1]), _radius))
	_map.radius = _radius
	_map.center = c
	_map.fit.call_deferred()
	_refresh_readout()


## ---------------------------------------------------------------- index (thread)
func _index_job() -> void:
	var err := AreaIndex.ensure_index(func(text: String, _d: int, _n: int): _progress.call_deferred(text))
	_indexed_done.call_deferred(err)


func _progress(text: String) -> void:
	if not _closing:
		_status.text = text + " First time only."


func _indexed_done(err: String) -> void:
	_thread.wait_to_finish()
	if _closing:
		queue_free()
		return
	if err != "":
		_status.text = err
		_set_game_btn.show()
		return
	_indexed = true
	var index: Dictionary = RoomDoc.read_json(AreaIndex.blocks_path(), {})
	_map_note.text = "The map may be slightly out of date."
	_map_note.visible = _map.tiles.build_differs(index.get("fingerprint", {}))
	var total := 0
	for row in AreaIndex.block_table():
		total += int(row.get("count", 0))
	_status.text = "%d placements indexed. Put the square down, then Open." % total
	_refresh_readout()


func _close() -> void:
	if (_thread.is_started() and _thread.is_alive()) or (_export_thread.is_started() and _export_thread.is_alive()):
		## The index keeps writing; free when it is done so nothing is left half-written.
		_closing = true
		hide()
		return
	queue_free()


## ---------------------------------------------------------------- picking
func _show_overview() -> void:
	## The overview is the 3D island map now. One window only: a second
	## press brings it forward, same rule as the home screen's island entry.
	if is_instance_valid(_island_win) and not _island_win.is_queued_for_deletion():
		_island_win.show()
		_island_win.grab_focus()
		return
	var w := IslandMapWindow.new()
	_island_win = w
	add_child(w)


func _set_radius(r: float) -> void:
	_radius = r
	_map.radius = r
	_map.queue_redraw()
	_refresh_readout()


func _on_moved(final: bool) -> void:
	_focus_id = ""
	if final:
		_refresh_readout()
	else:
		_readout.text = "  %.0f, %.0f  Â·  %d x %d m" % [_map.center.x, _map.center.y, int(_radius) * 2, int(_radius) * 2]


func _refresh_readout() -> void:
	var c := _map.center
	var text := "  %.0f, %.0f  Â·  %d x %d m" % [c.x, c.y, int(_radius) * 2, int(_radius) * 2]
	_open_btn.disabled = true
	if _indexed:
		var n := AreaIndex.count_near(c, _radius)
		text += "  Â·  %d placements inside" % n
		if n == 0:
			text += " (open water or not indexed)"
		elif n > HEAVY:
			text += "  Â·  heavy, try a smaller size"
		_open_btn.disabled = n == 0
		_readout.add_theme_color_override("font_color", UITheme.WARN if n > HEAVY else UITheme.TEXT2)
	_readout.text = text


func _search() -> void:
	var q := _query.text.strip_edges()
	var coords = AreaIndex.parse_coords(q)
	if coords != null:
		_list.visible = false
		_map.center = Vector2(coords[0], coords[1])
		_map.fly_to(_map.center, 1.0)
		_refresh_readout()
		return
	if not _indexed:
		return
	_hits = AreaIndex.search_all(q, 40)
	_list.clear()
	for rec in _hits:
		var p: Array = rec.position
		var tag := "interior" if str(rec.kind) == "landmark" else str(rec.block)
		_list.add_item("%s\n%s  (%.0f, %.0f)" % [str(rec.model), tag, p[0], p[1]])
	_list.visible = not _hits.is_empty()
	if _hits.is_empty():
		_status.text = "Nothing named like \"%s\"." % q
	else:
		_status.text = "%d matches. Pick one to jump there." % _hits.size()
		_list.select(0)
		_jump_to_hit(0)


func _jump_to_hit(i: int) -> void:
	if i < 0 or i >= _hits.size():
		return
	var rec: Dictionary = _hits[i]
	_map.center = Vector2(float(rec.position[0]), float(rec.position[1]))
	_focus_id = "" if str(rec.kind) == "landmark" else str(rec.id)
	_map.fly_to(_map.center, 1.5)
	_refresh_readout()


## ---------------------------------------------------------------- open
func _open() -> void:
	if not _indexed:
		return
	if _open_btn.disabled:
		return
	_open_btn.disabled = true
	_status.text = "Loading the placements inside the square…"
	await get_tree().process_frame
	var err := AreaLoad.open(get_tree(), _map.center, _radius, _focus_id, func(dir: String):
		picked.emit(dir)
		_close())
	if err != "":
		_status.text = err
		_open_btn.disabled = false


var _export_thread := Thread.new()
var _export_dest := ""


func _export_job(models: Array) -> void:
	var res := AreaIndex.export_models(models, func(text: String): _progress_export.call_deferred(text))
	_exported.call_deferred(res)


func _progress_export(text: String) -> void:
	if not _closing:
		_status.text = text


func _exported(res: Dictionary) -> void:
	_export_thread.wait_to_finish()
	if _closing:
		## Closed while models were coming in: the room is written, it just doesn't open now.
		queue_free()
		return
	var missing: Array = res.get("missing", [])
	print("AREA export: %d exported, %d without a mesh %s" % [int(res.get("exported", 0)), missing.size(), str(missing.slice(0, 20))])
	RoomDoc.write_json(_export_dest.path_join("meshes.json"), res)
	picked.emit(_export_dest)
	queue_free()


func _exit_tree() -> void:
	if _thread.is_started():
		_thread.wait_to_finish()
	if _export_thread.is_started():
		_export_thread.wait_to_finish()


## ---------------------------------------------------------------- the map
## One continuous oblique map of Leonida, streamed from tiles (MapTiles) and viewed through MapView:
## the whole island down to street level. This class only handles input and drawing.
class _Map extends Control:
	signal moved(final: bool)

	var tex: Texture2D
	var tiles := MapTiles.new()
	var view := MapView.new(tiles.manifest)
	var center := Vector2.ZERO    # game metres
	var radius := 40.0            # game metres
	var _drag := ""               # "", "place", "pan"
	var _last := Vector2.ZERO
	var _fly: Tween
	## Frame times while the map is moving, for the smoothness check.
	var frame_usec: PackedInt64Array = []
	var _moving_until := 0

	var zoom: float:
		get: return view.zoom
	var origin: Vector2:
		get: return view.origin

	func _init() -> void:
		clip_contents = true
		mouse_default_cursor_shape = Control.CURSOR_CROSS
		focus_mode = Control.FOCUS_CLICK

	func _exit_tree() -> void:
		tiles.shutdown()

	func set_overview_fallback(t: Texture2D) -> void:
		tex = t
		tiles.prime_overview()
		fit()

	func _fit_zoom() -> float:
		return view.fit_zoom(size)

	func fit() -> void:
		view.zoom = view.fit_zoom(size)
		view.center_on(MapView.LEONIDA.get_center(), size)
		queue_redraw()

	## Centre on a game point at an absolute zoom (screen px per metre).
	func show_at(game: Vector2, z: float) -> void:
		if _fly and _fly.is_valid():
			_fly.kill()
		view.show_at(game, z, size)
		queue_redraw()

	## Glide to a game point: zoom changes in log space so it feels even.
	func fly_to(game: Vector2, target_zoom: float, seconds := 0.6) -> void:
		if _fly and _fly.is_valid():
			_fly.kill()
		var from_zoom := view.zoom
		var from_center := view.to_game(size * 0.5)
		target_zoom = view.clamp_zoom(target_zoom, size)
		_fly = create_tween()
		_fly.tween_method(func(t: float):
			var e := t * t * (3.0 - 2.0 * t)
			view.zoom = exp(lerpf(log(from_zoom), log(target_zoom), e))
			view.center_on(from_center.lerp(game, e), size)
			_moving_until = Time.get_ticks_msec() + 250
			queue_redraw(), 0.0, 1.0, seconds)

	func _to_screen(game: Vector2) -> Vector2:
		return view.to_screen(game)

	func _to_game(screen: Vector2) -> Vector2:
		return view.to_game(screen)

	func _pick_game(screen: Vector2) -> Vector2:
		return view.ground_at(screen, tiles)

	## Placement id under a screen point (0 for ground or water).
	func pick_id(screen: Vector2) -> int:
		return int(tiles.pick(view.to_game(screen)).get("id", 0))

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED and view.zoom < view.fit_zoom(size):
			fit()

	func _process(_dt: float) -> void:
		var t0 := Time.get_ticks_usec()
		if tiles.poll():
			queue_redraw()
		if Time.get_ticks_msec() < _moving_until:
			frame_usec.append(Time.get_ticks_usec() - t0)

	func _gui_input(e: InputEvent) -> void:
		if e is InputEventMouseButton:
			var mb := e as InputEventMouseButton
			if mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
				if _fly and _fly.is_valid():
					_fly.kill()
				var f := 1.2 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.2
				view.zoom_about(mb.position, view.zoom * f, size)
				_moving_until = Time.get_ticks_msec() + 250
				queue_redraw()
				accept_event()
			elif mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_drag = "place"
					center = _pick_game(mb.position)
					moved.emit(false)
				else:
					if _drag == "place":
						center = _pick_game(mb.position)
					_drag = ""
					moved.emit(true)
				queue_redraw()
				accept_event()
			elif mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
				_drag = "pan" if mb.pressed else ""
				_last = mb.position
				mouse_default_cursor_shape = Control.CURSOR_DRAG if mb.pressed else Control.CURSOR_CROSS
				accept_event()
		elif e is InputEventMouseMotion:
			var mm := e as InputEventMouseMotion
			if _drag == "place":
				center = _pick_game(mm.position)
				moved.emit(false)
				queue_redraw()
			elif _drag == "pan":
				view.pan(mm.position - _last)
				_last = mm.position
				_moving_until = Time.get_ticks_msec() + 250
				queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), tiles.ocean if tiles.ok else Color("0b2a33"))
		draw_set_transform_matrix(view.canvas())
		if tiles.ok:
			_draw_tiles()
		elif tex != null:
			draw_texture_rect(tex, MapView.plane_rect(MapView.LEONIDA), false)
		draw_set_transform_matrix(Transform2D.IDENTITY)
		var c := view.to_screen(center)
		var outline := PackedVector2Array()
		for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1)]:
			outline.append(view.to_screen(center + corner * radius))
		draw_colored_polygon(outline.slice(0, 4), Color(1.0, 0.24, 0.65, 0.13))
		draw_polyline(outline, UITheme.ACCENT, 2.0, true)
		_draw_compass()
		if radius * view.zoom < 14.0:
			## Too small to see when zoomed out: a pin over the spot.
			draw_line(c, c + Vector2(0, -22), UITheme.ACCENT, 2.0, true)
			draw_circle(c + Vector2(0, -26), 6.0, UITheme.ACCENT)
			draw_circle(c + Vector2(0, -26), 2.5, Color.WHITE)
		draw_line(c + Vector2(-5, 0), c + Vector2(5, 0), Color.WHITE, 1.0)
		draw_line(c + Vector2(0, -5), c + Vector2(0, 5), Color.WHITE, 1.0)
		_draw_scale()

	## Visible tiles at the level matching the zoom. A tile that is still loading is covered by the
	## matching part of its closest loaded ancestor, so the map never shows holes while streaming.
	func _draw_tiles() -> void:
		var seen := view.visible_game_rect(size)
		var level := tiles.level_for(1.0 / maxf(view.zoom, 1e-6))
		## The island-wide levels are the fallback under everything and cheap to keep.
		for z in range(0, mini(level, 2) + 1):
			for t in tiles.tiles_in(z, seen):
				tiles.request(z, t.x, t.y, true)
		var prefetch := maxi(level - 2, 0)
		for t in tiles.tiles_in(prefetch, seen):
			tiles.request(prefetch, t.x, t.y)
		var mid := view.to_game(size * 0.5)
		var wanted := tiles.tiles_in(level, seen)
		wanted.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
			return tiles.tile_rect(level, a.x, a.y).get_center().distance_squared_to(mid) \
				< tiles.tile_rect(level, b.x, b.y).get_center().distance_squared_to(mid))
		for t in wanted:
			if not tiles.has_tile(level, t.x, t.y):
				continue
			var rect := MapView.plane_rect(tiles.tile_rect(level, t.x, t.y))
			var own := tiles.texture(level, t.x, t.y)
			if own != null:
				draw_texture_rect(own, rect, false)
				continue
			tiles.request(level, t.x, t.y)
			var ax: int = t.x
			var ay: int = t.y
			for up in range(1, level + 1):
				ax >>= 1
				ay >>= 1
				var parent := tiles.texture(level - up, ax, ay)
				if parent == null:
					continue
				var span := 1 << up
				var part := float(tiles.tile_px) / span
				draw_texture_rect_region(parent, rect, Rect2((t.x - ax * span) * part, (t.y - ay * span) * part, part, part))
				break

	func _draw_compass() -> void:
		var at := Vector2(size.x - 29, size.y - 31)
		var north := (view.to_screen(Vector2(0, 100)) - view.to_screen(Vector2.ZERO)).normalized()
		draw_circle(at, 20, Color(0.04, 0.10, 0.13, 0.83), true, -1, true)
		draw_line(at - north * 8, at + north * 9, Color.WHITE, 1.5, true)
		draw_string(get_theme_default_font(), at + north * 14 + Vector2(-4, 4), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.WHITE)

	func _draw_scale() -> void:
		var px_per_m := view.px_per_metre_x()
		var metres := 10.0
		for m in [5.0, 10.0, 25.0, 50.0, 100.0, 250.0, 500.0, 1000.0, 2000.0, 5000.0]:
			metres = m
			if m * px_per_m >= 70.0:
				break
		var w := metres * px_per_m
		var y := size.y - 18.0
		draw_rect(Rect2(10, y - 14, w + 16, 24), Color(0, 0, 0, 0.55))
		draw_line(Vector2(18, y), Vector2(18 + w, y), Color.WHITE, 2.0)
		draw_line(Vector2(18, y - 4), Vector2(18, y + 4), Color.WHITE, 2.0)
		draw_line(Vector2(18 + w, y - 4), Vector2(18 + w, y + 4), Color.WHITE, 2.0)
		var label := "%d m" % int(metres) if metres < 1000.0 else "%d km" % int(metres / 1000.0)
		draw_string(get_theme_default_font(), Vector2(22, y - 4), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)