## Standalone 3D map. Attach under a Viewport without the editor.
extends Node3D

const ROOT := "res://map3d"
const TileStream := preload("res://app/map3d_stream.gd")
const MAX_ZOOM := 8.0

var min_zoom := 0.25
var island := false
var interactive := true
var ready_to_view := false
var terrain_triangles := 0
var roof_triangles := 0
var wall_triangles := 0

var _stream: Node3D
var _camera := Camera3D.new()
var _viewport_size := Vector2.ZERO
var _origin := Vector2.ZERO   # game metres, north positive
var _default_heading := -23.0
var _pitch := 0.68
var _heading := 0.0
var _next_heading := 0.0
var _zoom := 2.0
var _next_zoom := 2.0
var _center := Vector2.ZERO   # local east/south metres
var _next_center := Vector2.ZERO


func _ready() -> void:
	var manifest = JSON.parse_string(FileAccess.get_file_as_string((ROOT + "/island" if island else ROOT).path_join("manifest.json")))
	if not manifest is Dictionary or int(manifest.get("version", -1)) != (2 if island else 1):
		push_error("Build the selected map3d assets first.")
		return
	var bounds: Array = manifest.bounds
	_origin = Vector2((bounds[0] + bounds[2]) * 0.5, (bounds[1] + bounds[3]) * 0.5)
	_pitch = float(manifest.pitch_scale)
	_default_heading = float(manifest.heading_deg)

	var blocks_material := StandardMaterial3D.new()
	blocks_material.vertex_color_use_as_albedo = true
	blocks_material.vertex_color_is_srgb = true
	blocks_material.roughness = 1.0
	blocks_material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	if island:
		min_zoom = 0.018
		_stream = TileStream.new()
		add_child(_stream)
		if not _stream.setup(ROOT.path_join("island"), manifest, _origin, blocks_material):
			push_error("Could not load the 3D island overview.")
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
	show_view(_default_heading, 0.043 if island else 2.0)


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
	if interactive:
		var turn := float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q))
		_next_heading += turn * 1.9 * delta
	var view_size := get_viewport().get_visible_rect().size
	var changing := absf(_heading - _next_heading) > 0.0001 or absf(_zoom - _next_zoom) > 0.0001
	changing = changing or _center.distance_squared_to(_next_center) > 0.0001
	if changing:
		var blend := 1.0 - exp(-13.0 * delta)
		_heading = lerpf(_heading, _next_heading, blend)
		_zoom = lerpf(_zoom, _next_zoom, blend)
		_center = _center.lerp(_next_center, blend)
	if changing or view_size != _viewport_size:
		_update_camera()
	if _stream != null:
		_stream.update_view(_view_ground(), _zoom, view_size)


func _unhandled_input(event: InputEvent) -> void:
	if not interactive or not ready_to_view:
		return
	if event is InputEventMouseMotion:
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_next_heading += event.relative.x * 0.008
		elif event.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE):
			_next_center -= _plane_offset(event.relative, _next_zoom)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var factor := 1.2 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.2
			var cursor: Vector2 = event.position - get_viewport().get_visible_rect().size * 0.5
			var before := _plane_offset(cursor, _next_zoom)
			_next_zoom = clampf(_next_zoom * factor, min_zoom, MAX_ZOOM)
			_next_center += before - _plane_offset(cursor, _next_zoom)


## Ground at the screen centre. The camera aims at sea level, so raised
## terrain shown there lies toward the camera by height / tan(pitch); streaming
## around the sea-level target left hills at the screen edge on coarse ground.
func _view_ground() -> Vector2:
	var toward := Vector2(sin(_heading), cos(_heading)) * sqrt(1.0 - _pitch * _pitch) / _pitch
	var point := _center
	for i in 2:
		point = _center + toward * _stream.ground_height(point)
	return point


func _plane_offset(screen_delta: Vector2, zoom: float) -> Vector2:
	return Vector2(screen_delta.x, screen_delta.y / _pitch).rotated(-_next_heading) / zoom


func _update_camera() -> void:
	_viewport_size = get_viewport().get_visible_rect().size
	var horizontal := sqrt(1.0 - _pitch * _pitch)
	var back := Vector3(sin(_heading) * horizontal, _pitch, cos(_heading) * horizontal)
	var target := Vector3(_center.x, 0.0, _center.y)
	var distance := 700.0
	if island:
		distance = maxf(distance, _viewport_size.length() / _zoom * 0.6)
		_camera.far = maxf(1750.0, distance * 2.0)
	_camera.position = target + back * distance
	_camera.look_at(target, Vector3.UP)
	_camera.size = maxf(1.0, _viewport_size.y) / _zoom


func _tile_corner(tile: Dictionary) -> Vector2:
	return Vector2(float(tile.bounds[0]) - _origin.x, _origin.y - float(tile.bounds[3]))


func _add_ground(tile: Dictionary, grid: Dictionary, side: int, step: float) -> bool:
	var image := Image.new()
	if image.load_webp_from_buffer(FileAccess.get_file_as_bytes(ROOT.path_join(tile.ground))) != OK:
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
	var packed := FileAccess.get_file_as_bytes(ROOT.path_join(file))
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
	env.background_color = Color8(ocean[0], ocean[1], ocean[2])
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 0.68
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)

	var direction: Array = manifest.sun
	var sun := DirectionalLight3D.new()
	sun.light_energy = 0.42
	sun.shadow_enabled = true
	sun.shadow_blur = 2.5
	sun.shadow_opacity = 0.72
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 1250.0
	sun.position = Vector3(direction[0], direction[2], -direction[1]) * 50.0
	add_child(sun)
	sun.look_at(Vector3.ZERO, Vector3.UP)
