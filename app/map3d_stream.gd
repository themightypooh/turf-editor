## One coarse island mesh with a small, asynchronous cache of nearby tiles.
## Ground (texture + height) and roof/wall blocks stream separately: every
## nearby tile's ground is always wanted, and only the block geometry competes
## for the resident budget, so roads and terrain never wait on rooftops.
extends Node3D

const MeshData := preload("res://app/map3d_mesh.gd")
const Scenery := preload("res://app/map3d_scenery.gd")
const GroundShader := preload("res://app/map3d_ground.gdshader")
const MAX_TILES := 28
const MAX_JOBS := 4
const RESIDENT_BUDGET := 160 * 1024 * 1024
const STAGING_BUDGET := 80 * 1024 * 1024
const TERRAIN_BYTES := 2300000
## Measured on the RTX 5060 Ti: 707,863 uploaded block triangles added 48.6 MiB
## of video memory (72 B each); decode arrays are freed after upload.
const BLOCK_BYTES_PER_TRIANGLE := 72
## Large roof meshes upload in pieces, one per frame, to avoid frame spikes.
const BLOCK_CHUNK_TRIANGLES := 32768
const STREAM_ZOOM := 0.7
const UPDATE_USEC := 65000

const OVERVIEW_SHADER := """
shader_type spatial;
render_mode specular_disabled;
uniform sampler2D overview : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D resident : filter_nearest, repeat_disable;
uniform vec2 mask_size = vec2(1.0);
uniform vec4 ocean : source_color;
uniform vec4 deep_water : source_color;
// A detailed tile hides the coarse surface, except a 2 m lip along any edge
// whose neighbour is still coarse, which closes depth cracks at the seam.
const float LIP = 2.0 / 256.0;

bool is_resident(vec2 cell) {
	if (cell.x < 0.0 || cell.y < 0.0 || cell.x >= mask_size.x || cell.y >= mask_size.y) {
		return false;
	}
	return texture(resident, (cell + 0.5) / mask_size).r > 0.5;
}

void fragment() {
	vec2 scaled = UV * mask_size;
	vec2 cell = floor(scaled);
	vec2 local = fract(scaled);
	if (is_resident(cell)) {
		bool lip = false;
		if (local.x < LIP && cell.x > 0.0 && !is_resident(cell + vec2(-1.0, 0.0))) { lip = true; }
		if (local.x > 1.0 - LIP && cell.x < mask_size.x - 1.0 && !is_resident(cell + vec2(1.0, 0.0))) { lip = true; }
		if (local.y < LIP && cell.y > 0.0 && !is_resident(cell + vec2(0.0, -1.0))) { lip = true; }
		if (local.y > 1.0 - LIP && cell.y < mask_size.y - 1.0 && !is_resident(cell + vec2(0.0, 1.0))) { lip = true; }
		if (!lip) {
			discard;
		}
	}
	vec3 colour = texture(overview, UV).rgb;
	float deep = 1.0 - smoothstep(0.008, 0.038, distance(colour, deep_water.rgb));
	ALBEDO = colour * (1.0 - deep);
	EMISSION = ocean.rgb * deep;
	ROUGHNESS = 1.0;
}
"""

const PART_TERRAIN := 1
const PART_BLOCKS := 2

var _path := ""
var _tiles := {}
var _wanted := {}
var _wanted_blocks := {}
var _ordered: Array[Vector2i] = []
var _loaded := {}
var _blocks_loaded := {}
var _bad := {}
var _jobs := {}
var _results: Array = []
var _result_lock := Mutex.new()
var _atlas: Image
var _mask: ImageTexture
var _blocks_material: Material
var _corner := Vector2.ZERO
var _side := 129
var _step := 2.0
var _tile_size := 256.0
var _ground_gutter := 0
var _terrain_triangles := 0
var _scenery := Scenery.new()
var _overview_material: ShaderMaterial
var _night := 0.0
var _full_canopy := false
var _next_update := 0
var _previous_center := Vector2.INF
var _previous_zoom := 0.0
var _previous_viewport := Vector2.ZERO
var _staging_bytes := 0
var _mask_dirty := false
## Block meshes still uploading: [xy, holder, remaining chunk arrays, request usec].
var _pending: Array = []
## Coarse island heights, kept to find the ground the camera is looking at.
var _overview_heights := PackedFloat32Array()
var _overview_cols := 0
var _overview_rows := 0
var _overview_step := 64.0
## Budget for terrain reservations plus roof/wall geometry; tests may lower it.
var resident_budget := RESIDENT_BUDGET
## Request-to-visible time of each tile's ground, and of its block geometry.
var tile_latency_usec: PackedInt64Array = []
var block_latency_usec: PackedInt64Array = []
var measure_loads := false


func setup(path: String, manifest: Dictionary, origin: Vector2, building_material: Material) -> bool:
	_path = path
	_blocks_material = building_material
	_side = int(manifest.height_side)
	_step = float(manifest.height_step)
	_tile_size = float(manifest.tile_metres)
	_ground_gutter = int(manifest.get("ground_gutter", 0))
	_terrain_triangles = MeshData._compact_ground_indices(_side, _side).size() / 3
	var b: Array = manifest.bounds
	_corner = Vector2(float(b[0]) - origin.x, origin.y - float(b[3]))
	for tile: Dictionary in manifest.tiles:
		var xy := Vector2i(tile.xy[0], tile.xy[1])
		_tiles[xy] = tile

	var overview: Dictionary = manifest.overview
	var cols := int(overview.cols)
	var rows := int(overview.rows)
	var heights := MeshData.read_packed(path.path_join(overview.height), cols * rows * 4).to_float32_array()
	if heights.size() == cols * rows:
		_overview_heights = heights
		_overview_cols = cols
		_overview_rows = rows
		_overview_step = float(overview.step)
	var arrays := MeshData.terrain(heights, cols, rows, float(overview.step))
	var image := MeshData.webp(path.path_join(overview.ground))
	if arrays.is_empty() or image == null:
		return false
	image.generate_mipmaps()
	_atlas = Image.create_empty(int(manifest.cols), int(manifest.rows), false, Image.FORMAT_L8)
	_mask = ImageTexture.create_from_image(_atlas)
	var shader := Shader.new()
	shader.code = OVERVIEW_SHADER
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("overview", ImageTexture.create_from_image(image))
	material.set_shader_parameter("resident", _mask)
	material.set_shader_parameter("mask_size", Vector2(_atlas.get_width(), _atlas.get_height()))
	var ocean: Array = manifest.ocean_rgb
	var deep_water := Color8(ocean[0], ocean[1], ocean[2])
	material.set_shader_parameter("deep_water", deep_water)
	material.set_shader_parameter("ocean", deep_water)
	_overview_material = material
	var instance := MeshData.instance(arrays, material)
	instance.position = Vector3(_corner.x, -0.16, _corner.y)
	add_child(instance)
	return true


func set_night(night: float, ocean: Color) -> void:
	_night = night
	_overview_material.set_shader_parameter("ocean", ocean)
	_scenery.set_night(night)
	for node: Node3D in _loaded.values():
		var ground := node.get_child(0) as MeshInstance3D
		ground.material_override.set_shader_parameter("night", night)


## Coarse ground height in metres under a plane point; 0 without data.
func ground_height(point: Vector2) -> float:
	if _overview_heights.is_empty():
		return 0.0
	var grid := ((point - _corner) / _overview_step).clamp(Vector2.ZERO, Vector2(_overview_cols - 1, _overview_rows - 1))
	var x := floori(grid.x)
	var y := floori(grid.y)
	var nx := mini(x + 1, _overview_cols - 1)
	var ny := mini(y + 1, _overview_rows - 1)
	var top := lerpf(_overview_heights[y * _overview_cols + x], _overview_heights[y * _overview_cols + nx], grid.x - x)
	var bottom := lerpf(_overview_heights[ny * _overview_cols + x], _overview_heights[ny * _overview_cols + nx], grid.x - x)
	return lerpf(top, bottom, grid.y - y)


func update_view(center: Vector2, zoom: float, viewport_size: Vector2) -> void:
	var full := zoom >= 3.0
	if full != _full_canopy:
		_full_canopy = full
		Scenery.display_detail(get_tree(), full)
	var now := Time.get_ticks_usec()
	var moved := center.distance_squared_to(_previous_center) >= 24.0 * 24.0
	var resized := viewport_size != _previous_viewport
	var zoomed := not is_equal_approx(zoom, _previous_zoom) and (
		absf(zoom - _previous_zoom) > 0.035 * zoom or (zoom >= STREAM_ZOOM) != (_previous_zoom >= STREAM_ZOOM))
	if now >= _next_update and (moved or resized or zoomed):
		_next_update = now + UPDATE_USEC
		_previous_center = center
		_previous_zoom = zoom
		_previous_viewport = viewport_size
		_prioritize(center, zoom, viewport_size)
	_upload_one()
	# Ground first for every nearby tile, then roofs and walls.
	for xy in _ordered:
		if _jobs.size() >= MAX_JOBS:
			break
		if not _loaded.has(xy) and not _jobs.has(xy) and not _bad.has(xy):
			if not _start(xy, PART_TERRAIN, TERRAIN_BYTES):
				break
	for xy in _ordered:
		if _jobs.size() >= MAX_JOBS:
			break
		if _wanted_blocks.has(xy) and _loaded.has(xy) and not _blocks_loaded.has(xy) \
				and not _jobs.has(xy) and not _bad.has(xy):
			if not _start(xy, PART_BLOCKS, _block_bytes(xy)):
				break
	if _mask_dirty:
		_mask.update(_atlas)
		_mask_dirty = false


func _start(xy: Vector2i, part: int, bytes: int) -> bool:
	if not _jobs.is_empty() and _staging_bytes + bytes > STAGING_BUDGET:
		return false
	var id := WorkerThreadPool.add_task(_decode.bind(xy, _tiles[xy], part), false, "TURF 3D tile")
	_jobs[xy] = [id, Time.get_ticks_usec(), bytes, part]
	_staging_bytes += bytes
	return true


func _prioritize(center: Vector2, zoom: float, viewport_size: Vector2) -> void:
	_ordered.clear()
	if zoom >= STREAM_ZOOM:
		var local := (center - _corner) / _tile_size
		var radius := ceilf(viewport_size.length() / (zoom * _tile_size * 1.36)) + 1.0
		for y in range(maxi(0, floori(local.y - radius)), mini(_atlas.get_height(), ceili(local.y + radius))):
			for x in range(maxi(0, floori(local.x - radius)), mini(_atlas.get_width(), ceili(local.x + radius))):
				var xy := Vector2i(x, y)
				if _tiles.has(xy):
					_ordered.append(xy)
		_ordered.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
			return (Vector2(a) + Vector2(0.5, 0.5)).distance_squared_to(local) \
				< (Vector2(b) + Vector2(0.5, 0.5)).distance_squared_to(local))
		if _ordered.size() > MAX_TILES:
			_ordered.resize(MAX_TILES)

	# Every nearby tile keeps its ground; blocks share what is left, nearest first.
	_wanted.clear()
	_wanted_blocks.clear()
	for xy in _ordered:
		_wanted[xy] = true
	var block_budget := resident_budget - TERRAIN_BYTES * _ordered.size()
	for xy in _ordered:
		block_budget -= int(_tiles[xy].get("deck_triangles", 0)) * BLOCK_BYTES_PER_TRIANGLE
	var block_bytes := 0
	for xy in _ordered:
		var bytes := _block_bytes(xy)
		if bytes == 0 or block_bytes + bytes > block_budget:
			continue
		_wanted_blocks[xy] = true
		block_bytes += bytes

	for xy in _blocks_loaded.keys():
		if not _wanted_blocks.has(xy):
			_blocks_loaded[xy].queue_free()
			_blocks_loaded.erase(xy)
	for xy in _loaded.keys():
		if _wanted.has(xy):
			continue
		_loaded[xy].queue_free()
		_loaded.erase(xy)
		_blocks_loaded.erase(xy)
		_atlas.set_pixel(xy.x, xy.y, Color.BLACK)
		_mask_dirty = true


func _block_bytes(xy: Vector2i) -> int:
	var tile: Dictionary = _tiles[xy]
	if String(tile.get("blocks", "")).is_empty():
		return 0
	return BLOCK_BYTES_PER_TRIANGLE * (int(tile.roof_triangles) + int(tile.wall_triangles))


func _decode(xy: Vector2i, tile: Dictionary, part: int) -> void:
	var valid := true
	var image: Image = null
	var terrain := []
	var blocks := []
	var scenery := []
	var decks := []
	if part & PART_TERRAIN:
		var heights := MeshData.read_packed(_path.path_join(tile.height), 4 * _side * _side).to_float32_array()
		image = MeshData.webp(_path.path_join(tile.ground))
		if image != null:
			image.generate_mipmaps()
		var pad := 0.0 if image == null else float(_ground_gutter) / image.get_width()
		terrain = MeshData.terrain(heights, _side, _side, _step, pad, true)
		valid = image != null and not terrain.is_empty()
		var deck_triangles := int(tile.get("deck_triangles", 0))
		if deck_triangles > 0:
			var length := deck_triangles * 48
			var raw := MeshData.read_packed(_path.path_join(tile.decks), length)
			decks = MeshData.blocks(raw)
			valid = valid and not decks.is_empty()
		var count := int(tile.get("scenery_count", 0))
		if count > 0:
			var length := count * Scenery.STRIDE
			var raw := MeshData.read_packed(_path.path_join(tile.scenery), length)
			if raw.size() == length:
				scenery = Scenery.decode(raw)
			if scenery.is_empty():
				push_warning("Could not read scenery for 3D tile %s" % str(xy))
	if part & PART_BLOCKS:
		var block_triangles := int(tile.roof_triangles) + int(tile.wall_triangles)
		var raw := MeshData.read_packed(_path.path_join(tile.blocks), block_triangles * 48)
		if raw.size() == block_triangles * 48:
			for first in range(0, block_triangles, BLOCK_CHUNK_TRIANGLES):
				blocks.append(MeshData.blocks(raw, first, mini(BLOCK_CHUNK_TRIANGLES, block_triangles - first)))
		valid = valid and (block_triangles == 0 or (not blocks.is_empty() and not blocks.any(func(a: Array) -> bool: return a.is_empty())))

	_result_lock.lock()
	_results.append([xy, part, valid, image, terrain, blocks, scenery, decks])
	_result_lock.unlock()


func _upload_one() -> void:
	if _upload_chunk():
		return
	_result_lock.lock()
	var result: Array = [] if _results.is_empty() else _results.pop_front()
	_result_lock.unlock()
	if result.is_empty():
		return
	var xy: Vector2i = result[0]
	var part: int = result[1]
	var job: Array = _jobs[xy]
	WorkerThreadPool.wait_for_task_completion(int(job[0]))
	_jobs.erase(xy)
	_staging_bytes -= int(job[2])
	if not result[2]:
		_bad[xy] = true
		push_warning("Could not stream 3D tile %s; using the coarse surface" % str(xy))
		return
	var elapsed := Time.get_ticks_usec() - int(job[1])
	if part & PART_TERRAIN:
		if not _wanted.has(xy) or _loaded.has(xy):
			return
		var node := Node3D.new()
		var at := _corner + Vector2(xy) * _tile_size
		node.position = Vector3(at.x, 0.0, at.y)
		var material := ShaderMaterial.new()
		material.shader = GroundShader
		material.set_shader_parameter("ground", ImageTexture.create_from_image(result[3]))
		material.set_shader_parameter("night", _night)
		node.add_child(MeshData.instance(result[4], material))
		_scenery.attach(result[6], node, _full_canopy)
		if not result[7].is_empty():
			node.add_child(MeshData.instance(result[7], _blocks_material))
		add_child(node)
		_loaded[xy] = node
		_atlas.set_pixel(xy.x, xy.y, Color.WHITE)
		_mask_dirty = true
		if measure_loads:
			tile_latency_usec.append(elapsed)
	if part & PART_BLOCKS:
		if not _wanted_blocks.has(xy) or not _loaded.has(xy) or _blocks_loaded.has(xy):
			return
		var holder := Node3D.new()
		_loaded[xy].add_child(holder)
		_blocks_loaded[xy] = holder
		_pending.append([xy, holder, result[5], int(job[1])])


## Adds one piece of a block mesh; true when a frame's upload was spent.
func _upload_chunk() -> bool:
	while not _pending.is_empty():
		var entry: Array = _pending[0]
		var xy: Vector2i = entry[0]
		if not is_instance_valid(entry[1]) or _blocks_loaded.get(xy) != entry[1]:
			_pending.pop_front()
			continue
		var chunks: Array = entry[2]
		entry[1].add_child(MeshData.instance(chunks.pop_front(), _blocks_material))
		if chunks.is_empty():
			_pending.pop_front()
			if measure_loads:
				block_latency_usec.append(Time.get_ticks_usec() - int(entry[3]))
		return true
	return false


func _uploading(xy: Vector2i) -> bool:
	for entry: Array in _pending:
		if entry[0] == xy:
			return true
	return false


## Ground tiles wanted, ground tiles resident, block sets wanted, block sets resident.
func residency() -> Array:
	var resident := 0
	for xy in _wanted:
		resident += int(_loaded.has(xy))
	var blocks := 0
	for xy in _wanted_blocks:
		blocks += int(_blocks_loaded.has(xy) and not _uploading(xy))
	return [_wanted.size(), resident, _wanted_blocks.size(), blocks]


func resident_triangles() -> Array:
	var terrain := _loaded.size() * _terrain_triangles
	var roofs := 0
	var walls := 0
	var decks := 0
	for xy in _loaded:
		decks += int(_tiles[xy].get("deck_triangles", 0))
	for xy in _blocks_loaded:
		roofs += int(_tiles[xy].roof_triangles)
		walls += int(_tiles[xy].wall_triangles)
	return [terrain, roofs, walls, decks]


func _exit_tree() -> void:
	for job: Array in _jobs.values():
		WorkerThreadPool.wait_for_task_completion(int(job[0]))
	_jobs.clear()
