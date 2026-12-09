## Home → Open area. Pick a spot on the Leonida map, choose how much to load, and open it in the editor.
class_name AreaOpen
extends Window

signal picked(dir: String)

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
var _readout: Label
var _query: LineEdit
var _list: ItemList
var _map: _Map
var _open_btn: Button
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
	col.add_child(UITheme.label("Click the map to put the circle down, drag it to move it. Right-drag pans, the wheel zooms."))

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
	var overview := UITheme.button("Leonida overview", "", "Back to the whole map of Leonida (keeps the circle where it is)")
	overview.pressed.connect(_show_overview)
	top.add_child(overview)
	var airport := UITheme.button("Airport preview", "", "Jump to the custom map of the airport's north terminal")
	airport.pressed.connect(_jump_to_airport)
	top.add_child(airport)
	var seashell := UITheme.button("Seashell preview", "", "Jump to Seashell Hotel and the surrounding terrain")
	seashell.pressed.connect(_jump_to_seashell)
	top.add_child(seashell)

	var bar := UITheme.row(6)
	col.add_child(bar)
	bar.add_child(UITheme.label("Size"))
	var group := ButtonGroup.new()
	for s in SIZES:
		var b := UITheme.button(str(s[0]), "", "%s: %d m radius" % [str(s[2]), int(s[1])])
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
	_open_btn = UITheme.button("Open", "Primary", "Load everything inside the circle into the editor")
	_open_btn.pressed.connect(_open)
	_open_btn.disabled = true
	bar.add_child(_open_btn)

	_status = UITheme.label("Loading the map…")
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_status)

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
	_load_map()
	_restore_last()
	_thread.start(_index_job)


func _load_map() -> void:
	_map.set_texture(preload("res://assets/map/leonida_relief.png"))


func _last_path() -> String:
	return AreaIndex.cache_dir().path_join("last_pick.json")


func _restore_last() -> void:
	var last = RoomDoc.read_json(_last_path(), {})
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
		return
	_indexed = true
	_open_btn.disabled = false
	var total := 0
	for row in AreaIndex.block_table():
		total += int(row.get("count", 0))
	_status.text = "%d placements indexed. Put the circle down, then Open." % total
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
	_map.fit()
	_refresh_readout()


func _jump_to_airport() -> void:
	_list.hide()
	_focus_id = ""
	_map.show_airport()
	_refresh_readout()


func _jump_to_seashell() -> void:
	_list.hide()
	_focus_id = ""
	_map.show_seashell()
	_refresh_readout()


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
		_readout.text = "  %.0f, %.0f  ·  %d m radius" % [_map.center.x, _map.center.y, int(_radius)]


func _refresh_readout() -> void:
	var c := _map.center
	var text := "  %.0f, %.0f  ·  %d m radius" % [c.x, c.y, int(_radius)]
	if _indexed:
		var n := AreaIndex.count_near(c, _radius)
		text += "  ·  %d placements inside" % n
		if n == 0:
			text += " (open water or not indexed)"
		elif n > HEAVY:
			text += "  ·  heavy, try a smaller size"
		_open_btn.disabled = n == 0
		_readout.add_theme_color_override("font_color", UITheme.WARN if n > HEAVY else UITheme.TEXT2)
	_readout.text = text


func _search() -> void:
	if not _indexed:
		_status.text = "Still indexing. Search works once it's done."
		return
	var q := _query.text.strip_edges()
	var coords = AreaIndex.parse_coords(q)
	if coords != null:
		_list.visible = false
		_map.center = Vector2(coords[0], coords[1])
		_map.zoom_to(_map.center, 2.5)
		_refresh_readout()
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
	_map.zoom_to(_map.center, 3.0)
	_refresh_readout()


## ---------------------------------------------------------------- open
func _open() -> void:
	if not _indexed:
		return
	if _open_btn.disabled:
		return
	_open_btn.disabled = true
	var c := _map.center
	_status.text = "Loading the placements inside the circle…"
	await get_tree().process_frame
	var records := AreaIndex.load_near(c, _radius)
	if records.is_empty():
		_status.text = "Nothing is placed inside that circle. Try a spot on land."
		_open_btn.disabled = false
		return
	## Ground height: the nearest placement's Z, so the editor frames the street, not sea level.
	var near := INF
	var z := 0.0
	for rec in records:
		var p: Array = rec.position
		var d := Vector2(float(p[0]), float(p[1])).distance_to(c)
		if d < near:
			near = d
			z = float(p[2])
	var center := [c.x, c.y, z]
	RoomDoc.write_json(_last_path(), {"center": [c.x, c.y], "radius": _radius})
	## The same spot and size again opens that room with its edits; its meshes are still checked below
	## (an earlier open may have been closed before they all came in).
	var dest := AreaIndex.existing_area(center, _radius)
	## Compass form (W2641 S477) like the game's own grid names; a minus sign doesn't survive titles and slugs.
	var ew := "%s%d" % ["W" if c.x < 0.0 else "E", int(round(absf(c.x)))]
	var ns := "%s%d" % ["S" if c.y < 0.0 else "N", int(round(absf(c.y)))]
	var slug := "area-%s-%s-%dm" % [ew.to_lower(), ns.to_lower(), int(_radius)]
	if dest == "":
		dest = RoomDoc.rooms_dir().path_join(slug)
		if DirAccess.dir_exists_absolute(dest):
			## Same name, but not a room this index made for this circle: keep it, use a new name.
			var n := 2
			while DirAccess.dir_exists_absolute("%s-%d" % [dest, n]):
				n += 1
			dest = "%s-%d" % [dest, n]
		var err := AreaIndex.materialize(records, center, _radius, dest, _focus_id, "Area %s %s (%d m)" % [ew, ns, int(_radius)], true)
		if err != "":
			_status.text = err
			_open_btn.disabled = false
			return
	## Every model in the circle needs a mesh: buildings and ground pieces are not in the prop library.
	## The editor opens now with every placement in place; the meshes stream in behind it, the ones that
	## reach closest to the centre first (a building's or ground piece's footprint counts, not its pivot).
	var near_of := {}
	for rec in records:
		if str(rec.kind) != "entity":
			continue
		var p: Array = rec.position
		var sc: Array = rec.scale
		var reach := AreaIndex.footprint(int(rec.archetype)) * maxf(absf(float(sc[0])), absf(float(sc[1])))
		var d := maxf(0.0, Vector2(float(p[0]), float(p[1])).distance_to(c) - reach)
		var m := str(rec.model)
		near_of[m] = minf(float(near_of.get(m, INF)), d)
	var order: Array = near_of.keys()
	order.sort_custom(func(a, b): return float(near_of[a]) < float(near_of[b]))
	AreaFetch.begin(get_tree(), dest, order)
	picked.emit(dest)
	queue_free()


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
class _Map extends Control:
	signal moved(final: bool)

	## North-up artwork anchored by the terrain grid, in game metres.
	const AIRPORT_MAP := preload("res://assets/map/airport_preview.png")
	# The grayscale texture stores eight units per metre of projected height.
	const AIRPORT_HEIGHTS := preload("res://assets/map/airport_pick.png")
	const SEASHELL_MAP := preload("res://assets/map/seashell_preview.png")
	const SEASHELL_HEIGHTS := preload("res://assets/map/seashell_pick.png")
	# Inverse projection of pure vertical rise, in game XY per metre.
	const AIRPORT_ROOF_SHIFT := Vector2(0.4213, 0.9925)
	const AIRPORT_HEADING := -23.0
	const AIRPORT_PITCH_SCALE := 0.68
	const LEONIDA_BOUNDS := Rect2(-10240, -8704, 13824, 18944)
	const AIRPORT_BOUNDS := Rect2(-2752, -640, 384, 320)
	const SEASHELL_BOUNDS := Rect2(1664, 320, 384, 320)
	const AIRPORT_TERMINAL := Vector2(-2557.449, -558.764)
	const SEASHELL_HOTEL := Vector2(1917.964, 455.931)
	const AIRPORT_MAX_ZOOM := 32.0

	var tex: Texture2D
	var center := Vector2.ZERO    # game metres
	var radius := 40.0            # game metres
	var zoom := 0.25              # screen px per map px
	var origin := Vector2.ZERO    # projected map px at the control's top-left
	var _projection := Transform2D.IDENTITY
	var _angled := false
	var _drag := ""               # "", "place", "pan"
	var _last := Vector2.ZERO
	var _height_image := AIRPORT_HEIGHTS.get_image()
	var _seashell_heights := SEASHELL_HEIGHTS.get_image()

	func _init() -> void:
		clip_contents = true
		mouse_default_cursor_shape = Control.CURSOR_CROSS
		focus_mode = Control.FOCUS_CLICK

	func set_texture(t: Texture2D) -> void:
		tex = t
		fit()

	func _fit_zoom() -> float:
		if tex == null or size.x < 1.0 or size.y < 1.0:
			return 0.25
		var world: Rect2 = _projection * _map_rect(LEONIDA_BOUNDS)
		return minf(size.x / world.size.x, size.y / world.size.y)

	func fit() -> void:
		if tex == null:
			return
		_set_angled(true)
		zoom = _fit_zoom()
		_center_on(LEONIDA_BOUNDS.get_center())
		queue_redraw()

	## Centre the view on a game point at zoom times the fit zoom.
	func zoom_to(game: Vector2, times: float) -> void:
		if tex == null:
			return
		zoom = _fit_zoom() * times
		_center_on(game)
		queue_redraw()

	func show_airport() -> void:
		_show_detail(AIRPORT_BOUNDS, AIRPORT_TERMINAL)

	func show_seashell() -> void:
		_show_detail(SEASHELL_BOUNDS, SEASHELL_HOTEL)

	func _show_detail(bounds: Rect2, location: Vector2) -> void:
		center = location
		var projected_tile: Rect2 = _projection * _map_rect(bounds)
		var fit := minf(size.x / projected_tile.size.x, size.y / projected_tile.size.y)
		zoom = clampf(fit * 0.99, _fit_zoom(), AIRPORT_MAX_ZOOM)
		_center_on(bounds.get_center())
		queue_redraw()

	func _set_angled(enabled: bool) -> void:
		_angled = enabled
		_projection = Transform2D.IDENTITY
		if enabled:
			var angle := deg_to_rad(AIRPORT_HEADING)
			_projection.x = Vector2(cos(angle), sin(angle) * AIRPORT_PITCH_SCALE)
			_projection.y = Vector2(-sin(angle), cos(angle) * AIRPORT_PITCH_SCALE)

	func _center_on(game: Vector2) -> void:
		origin = _projection * AreaIndex.game_to_map(game.x, game.y) - size * 0.5 / zoom

	func _airport_poster_rect() -> Rect2:
		return _map_rect(AIRPORT_BOUNDS)

	func _map_rect(bounds: Rect2) -> Rect2:
		var nw := AreaIndex.game_to_map(bounds.position.x, bounds.end.y)
		var se := AreaIndex.game_to_map(bounds.end.x, bounds.position.y)
		return Rect2(nw, se - nw)

	func _poster_to_screen(poster: Vector2) -> Vector2:
		return (_projection * poster - origin) * zoom

	func _to_screen(game: Vector2) -> Vector2:
		return _poster_to_screen(AreaIndex.game_to_map(game.x, game.y))

	func _to_game(screen: Vector2) -> Vector2:
		return AreaIndex.map_to_game(_projection.affine_inverse() * (screen / zoom + origin))

	func _pick_game(screen: Vector2) -> Vector2:
		var game := _to_game(screen)
		if _detail_opacity() < 0.65:
			return game
		if AIRPORT_BOUNDS.has_point(game):
			return _pick_detail(game, AIRPORT_BOUNDS, _height_image, 8.0)
		if SEASHELL_BOUNDS.has_point(game):
			return _pick_detail(game, SEASHELL_BOUNDS, _seashell_heights, 4.0)
		return game

	func _pick_detail(game: Vector2, bounds: Rect2, heights: Image, codes_per_metre: float) -> Vector2:
		var uv := (game - bounds.position) / bounds.size
		var pixel := Vector2i(Vector2(uv.x, 1.0 - uv.y) * Vector2(heights.get_size()))
		pixel = pixel.clamp(Vector2i.ZERO, heights.get_size() - Vector2i.ONE)
		var height := heights.get_pixelv(pixel).r * 255.0 / codes_per_metre
		return game - AIRPORT_ROOF_SHIFT * height

	func _detail_opacity() -> float:
		return smoothstep(0.28, 0.50, AreaIndex.MAP_AX * zoom)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED and tex != null and zoom < _fit_zoom():
			fit()

	func _gui_input(e: InputEvent) -> void:
		if e is InputEventMouseButton:
			var mb := e as InputEventMouseButton
			if mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
				var before := _to_game(mb.position)
				var f := 1.2 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.2
				var max_zoom := 8.0
				if zoom > max_zoom or AIRPORT_BOUNDS.has_point(before) or SEASHELL_BOUNDS.has_point(before):
					max_zoom = AIRPORT_MAX_ZOOM
				zoom = clampf(zoom * f, _fit_zoom() * 0.8, max_zoom)
				origin = _projection * AreaIndex.game_to_map(before.x, before.y) - mb.position / zoom
				queue_redraw()
				accept_event()
			elif mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_drag = "place"
					center = _pick_game(mb.position)
					moved.emit(false)
				else:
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
				origin -= (mm.position - _last) / zoom
				_last = mm.position
				queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color("0b2a33"))
		if tex == null:
			return
		draw_set_transform_matrix(_canvas_projection())
		draw_texture_rect(tex, _map_rect(LEONIDA_BOUNDS), false)
		draw_set_transform_matrix(Transform2D.IDENTITY)
		_draw_detail(AIRPORT_MAP, AIRPORT_BOUNDS, "North Terminal", true)
		_draw_detail(SEASHELL_MAP, SEASHELL_BOUNDS, "Seashell Hotel", false)
		var c := _to_screen(center)
		var r := radius * AreaIndex.MAP_AX * zoom
		if _angled:
			var outline := PackedVector2Array()
			for step in 97:
				outline.append(_to_screen(center + Vector2.from_angle(TAU * step / 96.0) * radius))
			draw_colored_polygon(outline.slice(0, 96), Color(1.0, 0.24, 0.65, 0.13))
			draw_polyline(outline, UITheme.ACCENT, 2.0, true)
			_draw_compass()
		else:
			draw_circle(c, maxf(r, 1.0), Color(1.0, 0.24, 0.65, 0.22))
			draw_arc(c, maxf(r, 1.0), 0.0, TAU, 96, UITheme.ACCENT, 2.0, true)
		if r < 14.0:
			## Too small to see when zoomed out: a pin over the spot.
			draw_line(c, c + Vector2(0, -22), UITheme.ACCENT, 2.0, true)
			draw_circle(c + Vector2(0, -26), 6.0, UITheme.ACCENT)
			draw_circle(c + Vector2(0, -26), 2.5, Color.WHITE)
		draw_line(c + Vector2(-5, 0), c + Vector2(5, 0), Color.WHITE, 1.0)
		draw_line(c + Vector2(0, -5), c + Vector2(0, 5), Color.WHITE, 1.0)
		_draw_scale()

	func _canvas_projection() -> Transform2D:
		return Transform2D(_projection.x * zoom, _projection.y * zoom, -origin * zoom)

	func _draw_detail(texture: Texture2D, bounds: Rect2, label: String, dim_background: bool) -> void:
		var opacity := _detail_opacity()
		var viewport_rect := Rect2(Vector2.ZERO, size)
		var projection := _canvas_projection()
		var tile := _map_rect(bounds)
		var visible_tile := viewport_rect.intersection(projection * tile)
		if opacity <= 0.0 or not visible_tile.has_area():
			return
		var coverage := visible_tile.get_area() / viewport_rect.get_area()
		if dim_background:
			draw_rect(viewport_rect, Color(0.04, 0.10, 0.13, opacity * smoothstep(0.02, 0.30, coverage) * 0.94))
		draw_set_transform_matrix(projection)
		draw_texture_rect(texture, tile, false, Color(1, 1, 1, opacity))
		draw_set_transform_matrix(Transform2D.IDENTITY)
		if _angled and opacity > 0.8 and coverage > 0.1:
			draw_string(get_theme_default_font(), Vector2(19, 33), label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 19, Color("e6eded"))

	func _draw_compass() -> void:
		var at := Vector2(size.x - 29, size.y - 31)
		var north := (-_projection.y).normalized()
		draw_circle(at, 20, Color(0.04, 0.10, 0.13, 0.83), true, -1, true)
		draw_line(at - north * 8, at + north * 9, Color.WHITE, 1.5, true)
		var label := at + north * 14 + Vector2(-4, 4)
		draw_string(get_theme_default_font(), label, "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.WHITE)

	func _draw_scale() -> void:
		var axis := _projection.affine_inverse().x
		var px_per_m := zoom / Vector2(axis.x / AreaIndex.MAP_AX, axis.y / AreaIndex.MAP_AY).length()
		var metres := 10.0
		for m in [10.0, 25.0, 50.0, 100.0, 250.0, 500.0, 1000.0, 2000.0, 5000.0]:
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
