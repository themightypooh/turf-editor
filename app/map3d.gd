## Standalone 3D map. Attach under a Viewport without the editor.
extends Node3D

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
			var beside := OS.get_executable_path().get_base_dir().path_join("../map3d").simplify_path()
			if FileAccess.file_exists(beside.path_join("island/manifest.json")) or FileAccess.file_exists(beside.path_join("manifest.json")):
				_root = beside
	return _root

const TileStream := preload("res://app/map3d_stream.gd")
const BuildingShader := preload("res://app/map3d_blocks.gdshader")
const NightLights := preload("res://app/map3d_night.gd")
const MAX_ZOOM := 8.0
const DETAIL_FOV := 28.0
const CLOSE_FOV := 17.0
const PERSPECTIVE_ZOOM := 0.66

var min_zoom := 0.25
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
var _building_style: ShaderMaterial
var _ocean: Color
var _sun_vector: Vector3
var _clock_text: Label
var _plan := false
var _night_lights: Node3D
var _viewport_size := Vector2.ZERO
var _origin := Vector2.ZERO   # game metres, north positive
var _default_heading := -23.0
var _pitch := 0.68
var _next_pitch := 0.68
var _heading := 0.0
var _next_heading := 0.0
var _zoom := 2.0
var _next_zoom := 2.0
var _center := Vector2.ZERO   # local east/south metres
var _next_center := Vector2.ZERO


func _ready() -> void:
	var manifest = JSON.parse_string(FileAccess.get_file_as_string((data_root() + "/island" if island else data_root()).path_join("manifest.json")))
	if not manifest is Dictionary or int(manifest.get("version", -1)) != (2 if island else 1):
		push_error("Build the selected map3d assets first.")
		return
	var bounds: Array = manifest.bounds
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
		min_zoom = 0.018
		_stream = TileStream.new()
		add_child(_stream)
		_building_style = ShaderMaterial.new()
		_building_style.shader = BuildingShader
		var data_dir := data_root().path_join("island")
		if not _stream.setup(data_dir, manifest, _origin, _building_style):
			push_error("Could not load the 3D island overview.")
			return
		_night_lights = NightLights.new()
		add_child(_night_lights)
		_night_lights.setup(data_dir.path_join("night-lights.json"), Vector2(float(bounds[0]) - _origin.x, _origin.y - float(bounds[3])))
	elif not _load_airport(manifest, blocks_material):
		return

	_add_lighting(manifest)
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.near = 0.1
	_camera.far = 1750.0
	add_child(_camera)
	_camera.make_current()
	ready_to_view = true
	show_view(_default_heading, 0.043 if island else 2.0)
	if island:
		set_hour(13.0)
		if interactive:
			_add_time_control()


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
	_building_style.set_shader_parameter("night", night)
	_stream.set_night(night, ocean)
	_night_lights.set_amount(night)
	if _clock_text != null:
		var minutes := roundi(hour * 60.0)
		_clock_text.text = "%02d:%02d" % [minutes / 60, minutes % 60]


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


func show_view(heading: float, zoom: float, game_center := Vector2.INF) -> void:
	_heading = deg_to_rad(heading)
	_next_heading = _heading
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
		_night_lights.update_view(_center, _zoom, view_size)


func _unhandled_input(event: InputEvent) -> void:
	if not interactive or not ready_to_view:
		return
	if event is InputEventMouseMotion:
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT and not _plan:
			_next_heading += event.relative.x * 0.008
			if island:
				var elevation: float = asin(_next_pitch) + event.relative.y * 0.004
				_next_pitch = sin(clampf(elevation, deg_to_rad(35.0), deg_to_rad(81.0)))
		elif event.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE):
			_next_center -= _plane_offset(event.relative, _next_zoom)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var factor := 1.2 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.2
			var cursor: Vector2 = event.position - get_viewport().get_visible_rect().size * 0.5
			var before := _plane_offset(cursor, _next_zoom)
			_next_zoom = clampf(_next_zoom * factor, min_zoom, MAX_ZOOM)
			_next_center += before - _plane_offset(cursor, _next_zoom)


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
	elif island and _zoom >= PERSPECTIVE_ZOOM:
		_camera.projection = Camera3D.PROJECTION_PERSPECTIVE
		_camera.fov = _detail_fov(_zoom)
		distance = height / (2.0 * tan(deg_to_rad(_camera.fov * 0.5)))
		target.y = _stream.ground_height(_center)
		_sun.directional_shadow_max_distance = maxf(1250.0, distance + height * 0.62)
		_environment.ssao_enabled = _zoom >= 3.0
	else:
		_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		if island:
			distance = maxf(distance, _viewport_size.length() / _zoom * 0.6)
			_environment.ssao_enabled = false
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
		RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_LOW, true, 0.35, 2, 1400.0, 2050.0)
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
	sun.shadow_blur = 3.2 if island else 2.5
	sun.shadow_opacity = 0.92 if island else 0.72
	if island:
		sun.shadow_bias = 0.035
		sun.shadow_normal_bias = 0.32
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 1250.0
	_sun_vector = Vector3(direction[0], direction[2], -direction[1])
	sun.position = _sun_vector * 50.0
	_sun = sun
	add_child(sun)
	sun.look_at(Vector3.ZERO, Vector3.UP)
