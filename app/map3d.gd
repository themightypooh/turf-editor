## Standalone 3D map. Attach under a Viewport without the editor.
extends Node3D

## A click without a drag: the game-space point (x east, y north, z height) under it.
signal spot_clicked(game: Vector3)
## A right click without a drag.
signal spot_cleared

const ROOT := "res://map3d"

static var _root := ""

## Where the baked map3d data lives. In the editor that is res://map3d; the
## shipped exe leaves the data out of its PCK (gigabytes of it), so there it
## is read from the project folder on disk instead: the exe sits in build\,
## one level under the folder that holds map3d\.
static func data_root() -> String:
	if _root == "":
		_root = ROOT
		if not FileAccess.file_exists(ROOT.path_join("island/manifest.json")) and not FileAccess.file_exists(ROOT.path_join("manifest.json")):
			## A player's own build (TURF's map build) lands in map3d\ beside TURF.exe; a dev export in
			## build\ reads the repo's map3d\ one level up.
			for beside in [ModelLoad.base_dir().path_join("map3d"),
					OS.get_executable_path().get_base_dir().path_join("../map3d").simplify_path()]:
				if FileAccess.file_exists(beside.path_join("island/manifest.json")) or FileAccess.file_exists(beside.path_join("manifest.json")):
					_root = beside
					break
	return _root


## After a map build finishes: look for the data again.
static func forget_root() -> void:
	_root = ""

const TileStream := preload("res://app/map3d_quadtree.gd")
const BuildingShader := preload("res://app/map3d_blocks.gdshader")
const GlassShader := preload("res://app/map3d_glass.gdshader")
## Buildings are one grey clay (map3d_blocks paint_mode 0); the road/deck
## submesh keeps its baked paint (paint_mode 1). Glass is the one accent:
## three variants for Po to pick from (2026-12-10), rendered side by side
## in AIScratch step3. GLASS_DEFAULT is only a placeholder until Po picks.
const GLASS_VARIANTS := [
	{"name": "darker glossy grey", "color": Color(0.290, 0.318, 0.345, 1.0), "roughness": 0.18, "specular": 0.65},
	{"name": "pale blue see-through", "color": Color(0.659, 0.784, 0.847, 0.42), "roughness": 0.08, "specular": 0.70},
	{"name": "near-black", "color": Color(0.063, 0.071, 0.086, 1.0), "roughness": 0.32, "specular": 0.50},
]
const GLASS_DEFAULT := 0
const MAX_ZOOM := 8.0
const DETAIL_FOV := 28.0
const CLOSE_FOV := 17.0
const PERSPECTIVE_ZOOM := 0.66
## Zoom range over which sun shadows fade in on the island.
const SHADOW_ZOOM := Vector2(1.0, 2.0)
## Where the island map opens: downtown, close enough to read the streets.
## It opens straight there behind the loading cover; the zoomed-out island
## is never shown first.
const START_CENTER := Vector2(-475.27, -293.47)
const START_ZOOM := 2.0
## Farthest island zoom-out frames the land with this much room around it,
## so the whole island shows with some sea (Po, 2026-12-10).
const ISLAND_FRAME := 1.25
## Farthest the island map may zoom out (Po, 2026-12-11: "not let it zoom out
## so much"). At this zoom the view still spans a couple of kilometres of the
## island in perspective; the orthographic whole-island overview is no longer
## reachable.
const ISLAND_MIN_ZOOM := PERSPECTIVE_ZOOM

var min_zoom := 0.25
## Size in metres of the island's land (roots holding any baked geometry);
## zero until the island loads. Sets min_zoom for the window's size.
var _land_size := Vector2.ZERO
var island := false
var interactive := true
var ready_to_view := false
var terrain_triangles := 0
var roof_triangles := 0
var wall_triangles := 0

var _stream: Node3D
var _camera := Camera3D.new()
var _environment: Environment
var _sun: DirectionalLight3D
var _opaque_style: ShaderMaterial
var _road_style: ShaderMaterial
var _glass_styles: Array[ShaderMaterial] = []
var _glass_variant := GLASS_DEFAULT
var _ocean: Color
var _sun_vector: Vector3
var _clock_text: Label
var _plan := false
var _viewport_size := Vector2.ZERO
var _origin := Vector2.ZERO   # game metres, north positive
var _press_at := Vector2.ZERO
var _selection: Decal
var _default_heading := -23.0
var _pitch := 0.68
var _next_pitch := 0.68
var _heading := 0.0
var _next_heading := 0.0
var _zoom := 2.0
var _next_zoom := 2.0
var _center := Vector2.ZERO   # local east/south metres
var _next_center := Vector2.ZERO
var _load_panel: PanelContainer
var _load_bar: ProgressBar
var _load_text: Label
var _load_since := 0
var _load_shown := 0.0
## Frames in a row with nothing left to load; the cover lifts after a few.
var _clear_frames := 0
## View size the clear frames were counted at: a window still growing to its
## real size starts the count again, so a part-size view never shows.
var _cover_size := Vector2.ZERO


func _ready() -> void:
	var manifest = JSON.parse_string(FileAccess.get_file_as_string((data_root() + "/island" if island else data_root()).path_join("manifest.json")))
	if not manifest is Dictionary:
		push_error("Build the selected map3d assets first.")
		return
	if island and int(manifest.get("format_version", -1)) != 4:
		push_error("Island map data is manifest format_version %s; this build needs format_version 4 (rebake the island with --tree)." % str(manifest.get("format_version", "missing")))
		return
	if not island and int(manifest.get("version", -1)) != 1:
		push_error("Build the selected map3d assets first.")
		return
	var bounds: Array = manifest.grid_bounds if island else manifest.bounds
	_origin = Vector2((bounds[0] + bounds[2]) * 0.5, (bounds[1] + bounds[3]) * 0.5)
	_pitch = sin(deg_to_rad(55.0)) if island else float(manifest.pitch_scale)
	_next_pitch = _pitch
	_default_heading = 0.0 if island else float(manifest.heading_deg)

	var blocks_material := StandardMaterial3D.new()
	blocks_material.vertex_color_use_as_albedo = true
	blocks_material.vertex_color_is_srgb = true
	blocks_material.roughness = 1.0
	blocks_material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	if island:
		min_zoom = ISLAND_MIN_ZOOM
		_land_size = _island_land_size(manifest)
		_stream = TileStream.new()
		add_child(_stream)
		_opaque_style = _make_style(BuildingShader, {"paint_mode": 0})
		_road_style = _make_style(BuildingShader, {"paint_mode": 1})
		for variant in GLASS_VARIANTS:
			_glass_styles.append(_make_style(GlassShader, {
				"glass_color": variant.color,
				"glass_roughness": variant.roughness,
				"glass_specular": variant.specular,
			}))
		var data_dir := data_root().path_join("island")
		if not _stream.setup(data_dir, manifest, _origin, [_opaque_style, _glass_styles[_glass_variant], _road_style]):
			push_error("Could not load the 3D island map.")
			return
	elif not _load_airport(manifest, blocks_material):
		return

	_add_lighting(manifest)
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.near = 0.1
	_camera.far = 1750.0
	add_child(_camera)
	_camera.make_current()
	ready_to_view = true
	if island:
		show_view(_default_heading, START_ZOOM, START_CENTER)
	else:
		show_view(_default_heading, 2.0)
	if island:
		set_hour(13.0)
		if interactive:
			_add_time_control()
			_add_loading_bar()


func _add_time_control() -> void:
	var overlay := CanvasLayer.new()
	add_child(overlay)
	var panel := PanelContainer.new()
	overlay.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	panel.offset_left = -344.0
	panel.offset_top = -71.0
	panel.offset_right = -20.0
	panel.offset_bottom = -20.0
	var padding := MarginContainer.new()
	for side in ["left", "right"]:
		padding.add_theme_constant_override("margin_" + side, 13)
	panel.add_child(padding)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	padding.add_child(row)
	_clock_text = Label.new()
	_clock_text.custom_minimum_size.x = 55.0
	_clock_text.text = "13:00"
	row.add_child(_clock_text)
	var slider := HSlider.new()
	slider.accessibility_name = "Time of day"
	slider.tooltip_text = "Time of day"
	slider.max_value = 23.75
	slider.step = 0.25
	slider.value = 13.0
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(slider)
	slider.value_changed.connect(set_hour)
	var plan := Button.new()
	plan.text = "Plan"
	plan.tooltip_text = "Straight-down view"
	plan.toggle_mode = true
	plan.toggled.connect(set_plan_view)
	row.add_child(plan)


## Like opening an area: the map stays hidden behind one loading screen
## until everything for the view is in, then shows complete. Input waits too.
func _add_loading_bar() -> void:
	var overlay := CanvasLayer.new()
	overlay.layer = 10
	add_child(overlay)
	_load_panel = PanelContainer.new()
	_load_panel.theme = UITheme.make()
	var cover := StyleBoxFlat.new()
	cover.bg_color = UITheme.BG0
	_load_panel.add_theme_stylebox_override("panel", cover)
	_load_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(_load_panel)
	_load_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Covered from the first frame: the map is never seen before it is ready.
	_load_panel.visible = true
	var center := CenterContainer.new()
	_load_panel.add_child(center)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 420.0
	column.add_theme_constant_override("separation", 10)
	center.add_child(column)
	_load_text = UITheme.label("Loading the map")
	_load_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_load_text)
	_load_bar = ProgressBar.new()
	_load_bar.show_percentage = false
	_load_bar.max_value = 1000
	_load_bar.custom_minimum_size.y = 10
	column.add_child(_load_bar)


func _update_loading_bar(delta: float) -> void:
	if _load_panel == null:
		return
	var view_size := get_viewport().get_visible_rect().size
	if view_size != _cover_size:
		_cover_size = view_size
		_clear_frames = 0
	if not _stream.loading():
		_clear_frames += 1
		if _clear_frames >= 3:
			_load_since = 0
			_load_panel.visible = false
		return
	_clear_frames = 0
	if _load_since == 0:
		_load_since = Time.get_ticks_msec()
		_load_shown = 0.0
	var progress: Vector2 = _stream.load_progress()
	var real := progress.x / maxf(1.0, progress.y)
	_load_shown = lerpf(_load_shown, real, 1.0 - exp(-8.0 * delta))
	_load_bar.value = _load_shown * 1000.0
	_load_text.text = "Loading the map  %d%%" % roundi(real * 100.0)
	_load_panel.visible = true


func is_loading() -> bool:
	return _load_panel != null and _load_panel.visible


func set_plan_view(enabled: bool) -> void:
	_plan = enabled
	_update_camera()


func set_hour(hour: float) -> void:
	var daylight := smoothstep(-0.16, 0.45, cos((hour - 13.0) * TAU / 24.0))
	var night := 1.0 - daylight
	var dusk := (1.0 - absf(2.0 * daylight - 1.0)) * 0.8
	var ocean := _ocean.lerp(Color("#172b42"), night)
	_environment.background_color = ocean
	_environment.ambient_light_color = Color.WHITE.lerp(Color("#8ba5d2"), night)
	_environment.ambient_light_energy = lerpf(0.115, 0.44, daylight)
	_environment.glow_enabled = night > 0.08
	_environment.glow_intensity = 0.68 * night
	_sun.light_energy = lerpf(0.22, 0.69, daylight)
	_sun.light_color = Color.WHITE.lerp(Color("#ffdbb0"), dusk).lerp(Color("#a3bded"), night)
	var bearing := _sun_vector.rotated(Vector3.UP, (hour - 13.0) * 0.12)
	bearing.y *= lerpf(0.44, 0.68, daylight)
	_sun.position = bearing * 50.0
	_sun.look_at(Vector3.ZERO, Vector3.UP)
	for style in [_opaque_style, _road_style] + _glass_styles:
		if style != null:
			style.set_shader_parameter("night", night)
			style.set_shader_parameter("sun_dir", _sun.global_transform.basis.z)
			style.set_shader_parameter("fill", 0.07 * daylight)
	_stream.set_night(night, ocean)
	if _clock_text != null:
		var minutes := roundi(hour * 60.0)
		_clock_text.text = "%02d:%02d" % [minutes / 60, minutes % 60]


func _make_style(shader: Shader, params: Dictionary) -> ShaderMaterial:
	var style := ShaderMaterial.new()
	style.shader = shader
	for key in params:
		style.set_shader_parameter(key, params[key])
	return style


## Switch the glass submesh to one of GLASS_VARIANTS, live: nodes already
## resident swap surface material, nodes still streaming pick it up from
## the stream's material list.
func set_glass_variant(index: int) -> void:
	if index < 0 or index >= _glass_styles.size() or _stream == null:
		return
	_glass_variant = index
	_stream.set_submesh_material(1, _glass_styles[index])


func _load_airport(manifest: Dictionary, blocks_material: StandardMaterial3D) -> bool:
	var side := int(manifest.height_side)
	var step := float(manifest.height_step)
	var tiles: Array = manifest.tiles
	var height_grid := {}
	for tile in tiles:
		var height_bytes := _read_packed(tile.height, 4 * side * side)
		if height_bytes.size() != 4 * side * side:
			return false
		var corner := _tile_corner(tile)
		var start := Vector2i((corner / step).round())
		for y in side:
			for x in side:
				height_grid[start + Vector2i(x, y)] = height_bytes.decode_float(4 * (y * side + x))

	for tile in tiles:
		if not _add_ground(tile, height_grid, side, step):
			return false
		if not _add_blocks(tile, blocks_material):
			return false
	return true


## Extent of the roots that hold any baked geometry or placements.
static func _island_land_size(manifest: Dictionary) -> Vector2:
	var low := Vector2(INF, INF)
	var high := Vector2(-INF, -INF)
	for row in manifest.get("nodes", []):
		if int(row.get("level", -1)) != 0:
			continue
		if int(row.get("triangles", 0)) <= 0 and int(row.get("baked_placements", 0)) <= 0:
			continue
		var b: Array = row.bounds
		low = Vector2(minf(low.x, b[0]), minf(low.y, b[1]))
		high = Vector2(maxf(high.x, b[2]), maxf(high.y, b[3]))
	return high - low if high.x > low.x else Vector2.ZERO


## Zoom at which the land, plus ISLAND_FRAME room, fits the window at this
## pitch (the zoomed-out view is orthographic: one pixel is 1 / zoom metres),
## never below ISLAND_MIN_ZOOM.
func _island_min_zoom() -> float:
	var span := maxf(_land_size.x, _land_size.y) * ISLAND_FRAME
	var size := Vector2(maxf(1.0, _viewport_size.x), maxf(1.0, _viewport_size.y))
	return maxf(ISLAND_MIN_ZOOM, minf(size.x / span, size.y / (span * maxf(_pitch, 0.2))))


func show_view(heading: float, zoom: float, game_center := Vector2.INF) -> void:
	_heading = deg_to_rad(heading)
	_next_heading = _heading
	if island and _land_size.x > 0.0 and _viewport_size != Vector2.ZERO:
		min_zoom = _island_min_zoom()
	_zoom = clampf(zoom, min_zoom, MAX_ZOOM)
	_next_zoom = _zoom
	var location := _origin if game_center == Vector2.INF else game_center
	_center = Vector2(location.x - _origin.x, _origin.y - location.y)
	_next_center = _center
	_update_camera()


func _process(delta: float) -> void:
	if not ready_to_view:
		return
	if interactive and not _plan:
		var turn := float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q))
		_next_heading += turn * 1.9 * delta
	var view_size := get_viewport().get_visible_rect().size
	var changing := absf(_heading - _next_heading) > 0.0001 or absf(_zoom - _next_zoom) > 0.0001
	changing = changing or absf(_pitch - _next_pitch) > 0.0001 or _center.distance_squared_to(_next_center) > 0.0001
	if changing:
		var blend := 1.0 - exp(-13.0 * delta)
		_heading = lerpf(_heading, _next_heading, blend)
		_pitch = lerpf(_pitch, _next_pitch, blend)
		_zoom = lerpf(_zoom, _next_zoom, blend)
		_center = _center.lerp(_next_center, blend)
	if changing or view_size != _viewport_size:
		_update_camera()
	if _stream != null:
		_stream.update_view(_center, _zoom, view_size)
		_update_loading_bar(delta)


func _unhandled_input(event: InputEvent) -> void:
	if not interactive or not ready_to_view or is_loading():
		return
	if event is InputEventMouseMotion:
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT and not _plan:
			_next_heading += event.relative.x * 0.008
			if island:
				var elevation: float = asin(_next_pitch) + event.relative.y * 0.004
				_next_pitch = sin(clampf(elevation, deg_to_rad(35.0), deg_to_rad(81.0)))
		elif event.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE):
			_next_center -= _plane_offset(event.relative, _next_zoom)
	elif event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		# A click without a drag picks the spot under the cursor (left) or
		# clears the pick (right); a drag turns or pans as above.
		if event.pressed:
			_press_at = event.position
		elif event.position.distance_to(_press_at) < 4.0:
			if event.button_index == MOUSE_BUTTON_LEFT:
				spot_clicked.emit(ground_at(event.position))
			else:
				spot_cleared.emit()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var factor := 1.2 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.2
			var cursor: Vector2 = event.position - get_viewport().get_visible_rect().size * 0.5
			var before := _plane_offset(cursor, _next_zoom)
			_next_zoom = clampf(_next_zoom * factor, min_zoom, MAX_ZOOM)
			_next_center += before - _plane_offset(cursor, _next_zoom)


## The game-space point (x east, y north, z height) of the terrain under a
## screen position: the view ray is marched down to the streamed heights.
func ground_at(screen: Vector2) -> Vector3:
	var origin := _camera.project_ray_origin(screen)
	var direction := _camera.project_ray_normal(screen)
	var hit := origin + direction * (-origin.y / direction.y) if direction.y < -0.0001 else origin
	if island and _stream != null and direction.y < -0.0001:
		# Step along the ray until it is under the ground, then bisect.
		var top := -origin.y / direction.y
		var bottom := (2000.0 - origin.y) / direction.y if origin.y > 2000.0 else 0.0
		var step := maxf(2.0, (top - bottom) / 400.0)
		var t := bottom
		while t < top:
			var p := origin + direction * t
			if p.y <= _stream.ground_height(Vector2(p.x, p.z)):
				var low := t - step
				for i in 12:
					var mid := (low + t) * 0.5
					var q := origin + direction * mid
					if q.y <= _stream.ground_height(Vector2(q.x, q.z)):
						t = mid
					else:
						low = mid
				hit = origin + direction * t
				break
			t += step
	return Vector3(hit.x + _origin.x, _origin.y - hit.z, hit.y)


## A ring on the ground (and roofs) around a picked spot, radius in metres.
func show_selection(game: Vector3, radius: float) -> void:
	if _selection == null:
		_selection = Decal.new()
		_selection.texture_albedo = _ring_texture()
		_selection.upper_fade = 0.0
		_selection.lower_fade = 0.0
		# Ground and roofs only: no pink smear down tower walls.
		_selection.normal_fade = 0.5
		add_child(_selection)
	_selection.size = Vector3(radius * 2.0, 1200.0, radius * 2.0)
	_selection.position = Vector3(game.x - _origin.x, game.z, _origin.y - game.y)
	_selection.visible = true


func hide_selection() -> void:
	if _selection != null:
		_selection.visible = false


static func _ring_texture() -> ImageTexture:
	const SIDE := 256
	var image := Image.create(SIDE, SIDE, false, Image.FORMAT_RGBA8)
	var ring := UITheme.ACCENT
	for y in SIDE:
		for x in SIDE:
			# Square outline: Chebyshev distance from the centre, 1 at the edge.
			var r := maxf(absf(x + 0.5 - SIDE * 0.5), absf(y + 0.5 - SIDE * 0.5)) / (SIDE * 0.5)
			var edge := clampf((1.0 - r) * SIDE * 0.5, 0.0, 1.0) * clampf((r - 0.94) * SIDE * 0.5, 0.0, 1.0)
			var fill := 0.16 if r < 0.94 else 0.0
			image.set_pixel(x, y, Color(ring.r, ring.g, ring.b, maxf(edge, fill)))
	return ImageTexture.create_from_image(image)


func _detail_fov(zoom: float) -> float:
	var angle := lerpf(8.0, DETAIL_FOV, smoothstep(PERSPECTIVE_ZOOM, 1.55, zoom))
	return lerpf(angle, CLOSE_FOV, smoothstep(2.5, 6.0, zoom))


func _plane_offset(screen_delta: Vector2, zoom: float) -> Vector2:
	var delta := screen_delta / zoom
	if _plan:
		return delta
	var point := Vector2(delta.x, delta.y / _next_pitch)
	if island and zoom >= PERSPECTIVE_ZOOM:
		# Intersect the perspective pointer ray with the plane through the
		# focus. Pan and wheel zoom keep the same point under the cursor.
		var distance := maxf(1.0, _viewport_size.y) / (2.0 * zoom * tan(deg_to_rad(_detail_fov(zoom) * 0.5)))
		var down := sqrt(1.0 - _next_pitch * _next_pitch)
		var dy := distance * _next_pitch
		point *= dy / maxf(dy * 0.2, dy + delta.y * down)
	return point.rotated(-_next_heading)


func _update_camera() -> void:
	_viewport_size = get_viewport().get_visible_rect().size
	if island and _land_size.x > 0.0:
		min_zoom = _island_min_zoom()
		_next_zoom = maxf(_next_zoom, min_zoom)
	var horizontal := sqrt(1.0 - _pitch * _pitch)
	var back := Vector3(sin(_heading) * horizontal, _pitch, cos(_heading) * horizontal)
	var target := Vector3(_center.x, 0.0, _center.y)
	var height := maxf(1.0, _viewport_size.y) / _zoom
	var distance := 700.0
	if _plan:
		_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		target.y = _stream.ground_height(_center)
		back = Vector3.UP
		distance = maxf(700.0, _viewport_size.length() / _zoom * 0.6)
		_environment.ssao_enabled = false
		if island:
			_sun.shadow_enabled = false
	elif island and _zoom >= PERSPECTIVE_ZOOM:
		_camera.projection = Camera3D.PROJECTION_PERSPECTIVE
		_camera.fov = _detail_fov(_zoom)
		distance = height / (2.0 * tan(deg_to_rad(_camera.fov * 0.5)))
		target.y = _stream.ground_height(_center)
		# Split shadows over what is on screen: the far edge of the view lies
		# about distance + 1.5 view heights away at this pitch.
		_sun.directional_shadow_max_distance = clampf(distance + height * 1.5, 150.0, 2600.0)
		_environment.ssao_enabled = _zoom >= 3.0
		# Shadows only once buildings read as buildings, faded in with zoom so
		# they never switch on or off in one frame.
		var shade := smoothstep(SHADOW_ZOOM.x, SHADOW_ZOOM.y, _zoom)
		_sun.shadow_enabled = shade > 0.0
		_sun.shadow_opacity = 0.92 * shade
	else:
		_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		if island:
			distance = maxf(distance, _viewport_size.length() / _zoom * 0.6)
			_environment.ssao_enabled = false
			_sun.shadow_enabled = false
	_camera.size = height
	_camera.far = maxf(1750.0, distance * 2.0)
	_camera.position = target + back * distance
	_camera.look_at(target, Vector3.FORWARD if _plan else Vector3.UP)


func _tile_corner(tile: Dictionary) -> Vector2:
	return Vector2(float(tile.bounds[0]) - _origin.x, _origin.y - float(tile.bounds[3]))


func _add_ground(tile: Dictionary, grid: Dictionary, side: int, step: float) -> bool:
	var image := Image.new()
	if image.load_webp_from_buffer(FileAccess.get_file_as_bytes(data_root().path_join(tile.ground))) != OK:
		push_error("Cannot read ground texture " + str(tile.ground))
		return false
	var material := StandardMaterial3D.new()
	material.albedo_texture = ImageTexture.create_from_image(image)
	material.roughness = 1.0
	material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED

	var corner := _tile_corner(tile)
	var start := Vector2i((corner / step).round())
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uv := PackedVector2Array()
	var indices := PackedInt32Array()
	for y in side:
		for x in side:
			var key := start + Vector2i(x, y)
			var height := float(grid[key])
			var dx := float(grid.get(key + Vector2i.RIGHT, height)) - float(grid.get(key + Vector2i.LEFT, height))
			var dz := float(grid.get(key + Vector2i.DOWN, height)) - float(grid.get(key + Vector2i.UP, height))
			vertices.append(Vector3(x * step, height, y * step))
			normals.append(Vector3(-dx, 2.0 * step, -dz).normalized())
			uv.append(Vector2(x, y) / float(side - 1))
			if x == side - 1 or y == side - 1:
				continue
			var i := y * side + x
			indices.append_array([i, i + 1, i + side, i + 1, i + side + 1, i + side])
	terrain_triangles += indices.size() / 3
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = indices
	_add_mesh(arrays, corner, material)
	return true


func _add_blocks(tile: Dictionary, material: StandardMaterial3D) -> bool:
	var roofs := int(tile.roof_triangles)
	var walls := int(tile.wall_triangles)
	var length := (roofs + walls) * 48
	var raw := _read_packed(tile.blocks, length)
	if raw.size() != length:
		return false
	if length == 0:
		return true
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colours := PackedColorArray()
	for i in range(0, raw.size(), 48):
		for j in range(i, i + 48, 16):
			vertices.append(Vector3(raw.decode_float(j), raw.decode_float(j + 8), raw.decode_float(j + 4)))
			colours.append(Color8(raw[j + 12], raw[j + 13], raw[j + 14], raw[j + 15]))
		var a := vertices[vertices.size() - 3]
		var b := vertices[vertices.size() - 2]
		var c := vertices[vertices.size() - 1]
		var normal := (c - a).cross(b - a).normalized()
		normals.append_array([normal, normal, normal])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colours
	_add_mesh(arrays, _tile_corner(tile), material)
	roof_triangles += roofs
	wall_triangles += walls
	return true


func _read_packed(file: String, length: int) -> PackedByteArray:
	var packed := FileAccess.get_file_as_bytes(data_root().path_join(file))
	if packed.size() < 4 or packed.decode_u32(0) != length:
		push_error("Invalid airport tile data in " + file)
		return PackedByteArray()
	if length == 0:
		return PackedByteArray()
	var raw := packed.slice(4).decompress(length, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != length:
		push_error("Could not decompress airport tile " + file)
	return raw


func _add_mesh(arrays: Array, corner: Vector2, material: StandardMaterial3D) -> void:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = Vector3(corner.x, 0.0, corner.y)
	add_child(instance)


func _add_lighting(manifest: Dictionary) -> void:
	var ocean: Array = manifest.ocean_rgb
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	_ocean = Color8(ocean[0], ocean[1], ocean[2])
	env.background_color = _ocean
	_environment = env
	env.glow_hdr_threshold = 0.85
	env.glow_hdr_scale = 1.55
	env.glow_strength = 0.74
	env.glow_bloom = 0.08
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.set_glow_level(1, 0.24)
	env.set_glow_level(2, 0.40)
	env.set_glow_level(3, 0.17)
	env.set_glow_level(4, 0.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 0.44 if island else 0.68
	if island:
		# Full-size, medium-quality SSAO: the half-size low setting left a
		# regular dot stipple over lawns and hillsides at close zoom.
		RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_MEDIUM, false, 0.5, 2, 1400.0, 2050.0)
		env.ssao_radius = 3.1
		env.ssao_intensity = 1.65
		env.ssao_power = 1.45
		env.ssao_detail = 0.40
		env.ssao_light_affect = 0.18
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)

	var direction: Array = manifest.sun
	var sun := DirectionalLight3D.new()
	sun.light_energy = 0.49 if island else 0.42
	sun.shadow_enabled = true
	sun.shadow_blur = 1.1 if island else 2.5
	sun.shadow_opacity = 0.92 if island else 0.72
	if island:
		sun.shadow_bias = 0.02
		sun.shadow_normal_bias = 0.5
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		sun.directional_shadow_split_1 = 0.08
		sun.directional_shadow_split_2 = 0.22
		sun.directional_shadow_split_3 = 0.5
		sun.directional_shadow_blend_splits = true
		RenderingServer.directional_shadow_atlas_set_size(8192, true)
	else:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 1250.0
	_sun_vector = Vector3(direction[0], direction[2], -direction[1])
	sun.position = _sun_vector * 50.0
	_sun = sun
	add_child(sun)
	sun.look_at(Vector3.ZERO, Vector3.UP)
