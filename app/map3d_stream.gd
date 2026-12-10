## One coarse island mesh with a small, asynchronous cache of nearby tiles.
## Ground (texture + height) and roof/wall blocks stream separately: every
## nearby tile's ground is always wanted, and only the block geometry competes
## for the resident budget, so roads and terrain never wait on rooftops.
extends Node3D

const MeshData := preload("res://app/map3d_mesh.gd")
const Scenery := preload("res://app/map3d_scenery.gd")
const GroundShader := preload("res://app/map3d_ground.gdshader")
## Nearest tiles that may carry buildings, foliage and clay.
const MAX_TILES := 28
## Ground-only tiles reach further: at low zoom the camera sees far more than
## MAX_TILES, and a ring of sharp ground inside the 8 m overview looked ragged.
const MAX_GROUND_TILES := 144
const MAX_JOBS := 4
const UPLOAD_BUDGET_USEC := 5000
## Sized to a 16 GB card: every tile of a downtown street view keeps its
## buildings (downtown Tier 2 tiles are 0.3-2.4M triangles each).
const RESIDENT_BUDGET := 2560 * 1024 * 1024
const STAGING_BUDGET := 80 * 1024 * 1024
const TERRAIN_BYTES := 9200000
## Measured on the RTX 5060 Ti: 707,863 uploaded block triangles added 48.6 MiB
## of video memory (72 B each); decode arrays are freed after upload.
const BLOCK_BYTES_PER_TRIANGLE := 72
## Large roof meshes upload in pieces, one per frame, to avoid frame spikes.
const BLOCK_CHUNK_TRIANGLES := 32768
## Godot-layout meshes cost almost nothing to decode, so they upload in far
## bigger pieces.
const GODOT_CHUNK_TRIANGLES := 262144
const STREAM_ZOOM := 0.7
## Screen pixels per metre where a tile's vegetation switches to the close
## (layered sprig cards) and mid (jagged bough fans) levels; below the mid
## threshold it uses light cross-cards. 12% hysteresis stops flicker.
const FOLIAGE_CLOSE_PPM := 4.0
const FOLIAGE_MID_PPM := 1.1
const FOLIAGE_HYSTERESIS := 1.12
## All resident tiles together may draw at most this many vegetation
## triangles. Past it, the farthest tiles step down a level and then thin
## evenly (see _update_foliage_lods), so street-level views stay near the
## frame cost of the old proxies-only build while the plants nearest the
## camera keep their full leaf cards. Clay is not part of this budget.
const FOLIAGE_TRIANGLE_BUDGET := 3500000
## Close-range clay detail (the real building meshes from the local cache):
## tiles whose nearest point reaches this many screen pixels per metre swap
## their Tier 2 blocks for it, nearest first, within a triangle budget.
const CLAY_PPM := 2.6
const CLAY_HYSTERESIS := 1.15
## Clay is fetched ahead from this zoom, so zooming in further only flips
## what is drawn; nothing has to load on the way down to street level.
const CLAY_PREFETCH_ZOOM := 1.2
## Nothing appears piece by piece: finished parts wait hidden until the
## whole wanted area is in, then show on one frame. If loading drags on
## (the camera keeps moving), what is finished shows after this long.
const REVEAL_WAIT_USEC := 6000000
const CLAY_TRIANGLE_BUDGET := 16000000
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
const PART_CLAY := 4

var _path := ""
var _tiles := {}
var _wanted := {}
var _wanted_blocks := {}
var _ordered: Array[Vector2i] = []
var _loaded := {}
var _blocks_loaded := {}
var _wanted_clay := {}
var _clay_loaded := {}
## Tier 2 freeway deck mesh of each tile, hidden while clay (which carries
## the same decks) is drawn, or the two z-fight into confetti.
var _decks := {}
## Finished nodes (ground tiles, block and clay holders) not yet revealed.
var _staged: Array[Node] = []
var _shown := {}
var _staged_since := 0
var _clay_on := false
## The view changed and the wanted set has not been worked out for it yet.
var _stale := true
var _zoom := 0.0
var _deep_water := Color.BLACK
var _ocean := Color.BLACK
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
## Bakes from world version 19 write blocks, clay and decks Godot-ready.
var _godot_layout := false
var _terrain_triangles := 0
var _scenery := Scenery.new()
var _overview_material: ShaderMaterial
var _night := 0.0
var _full_canopy := false
var _next_update := 0
var _previous_center := Vector2.INF
var _previous_zoom := 0.0
## Vegetation level of detail of each resident tile.
var _tile_lod := {}
## Even-thinning fraction the budget assigned each tile (1 = everything shown).
var _tile_density := {}
## Signature of the last budget assignment, so it is only redone on change.
var _foliage_key := ""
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
	_godot_layout = String(manifest.get("mesh_layout", "")) == "godot-pn8c"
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
	_deep_water = deep_water
	_ocean = deep_water
	_overview_material = material
	_scenery.prepare()
	var instance := MeshData.instance(arrays, material)
	instance.position = Vector3(_corner.x, -0.16, _corner.y)
	add_child(instance)
	return true


func set_night(night: float, ocean: Color) -> void:
	_night = night
	_overview_material.set_shader_parameter("ocean", ocean)
	_ocean = ocean
	_scenery.set_night(night)
	for node: Node3D in _loaded.values():
		var ground := node.get_child(0) as MeshInstance3D
		ground.material_override.set_shader_parameter("night", night)
		ground.material_override.set_shader_parameter("ocean", ocean)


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
	var full_changed := full != _full_canopy
	_full_canopy = full
	_update_foliage_lods(full_changed)
	var now := Time.get_ticks_usec()
	var moved := center.distance_squared_to(_previous_center) >= 24.0 * 24.0
	var resized := viewport_size != _previous_viewport
	var zoomed := not is_equal_approx(zoom, _previous_zoom) and (
		absf(zoom - _previous_zoom) > 0.035 * zoom or (zoom >= STREAM_ZOOM) != (_previous_zoom >= STREAM_ZOOM))
	_zoom = zoom
	var clay_on := zoom >= (CLAY_PPM / CLAY_HYSTERESIS if _clay_on else CLAY_PPM)
	if clay_on != _clay_on:
		_clay_on = clay_on
		for xy: Vector2i in _loaded:
			_refresh(xy)
	if moved or resized or zoomed:
		_stale = true
	if now >= _next_update and (moved or resized or zoomed):
		_next_update = now + UPDATE_USEC
		_previous_center = center
		_previous_zoom = zoom
		_previous_viewport = viewport_size
		_prioritize(center, zoom, viewport_size)
		_stale = false
	var upload_until := Time.get_ticks_usec() + UPLOAD_BUDGET_USEC
	while Time.get_ticks_usec() < upload_until:
		var before := _results.size() + _pending.size()
		_upload_one()
		if _results.size() + _pending.size() == before and _pending.is_empty() and _results.is_empty():
			break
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
	for xy in _ordered:
		if _jobs.size() >= MAX_JOBS:
			break
		if _wanted_clay.has(xy) and _loaded.has(xy) and not _clay_loaded.has(xy) \
				and not _jobs.has(xy) and not _bad.has(xy):
			if not _start(xy, PART_CLAY, int(_tiles[xy].get("clay_triangles", 0)) * BLOCK_BYTES_PER_TRIANGLE):
				break
	_commit()
	if _mask_dirty:
		_mask.update(_atlas)
		_mask_dirty = false


## Pixels per metre at the nearest point of a tile, from the live camera.
func _tile_pixels_per_metre(xy: Vector2i) -> float:
	var viewport := get_viewport()
	var camera := viewport.get_camera_3d() if viewport != null else null
	if camera == null:
		return 1.0
	var height_px := maxf(1.0, viewport.get_visible_rect().size.y)
	if camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
		return height_px / maxf(0.001, camera.size)
	var eye := to_local(camera.global_position)
	var at := _corner + Vector2(xy) * _tile_size
	var ground := ground_height(at + Vector2.ONE * _tile_size * 0.5)
	var nearest := Vector3(clampf(eye.x, at.x, at.x + _tile_size), clampf(eye.y, ground, ground + 18.0),
		clampf(eye.z, at.y, at.y + _tile_size))
	var distance := maxf(1.0, eye.distance_to(nearest))
	return height_px / (2.0 * distance * tan(deg_to_rad(camera.fov) * 0.5))


func _foliage_lod(xy: Vector2i, current: int, sticky := true) -> int:
	var ppm := _tile_pixels_per_metre(xy)
	var up := FOLIAGE_HYSTERESIS if sticky else 1.0
	var close := FOLIAGE_CLOSE_PPM * (1.0 / up if current == Scenery.Foliage.CLOSE else up)
	var mid := FOLIAGE_MID_PPM * (1.0 / up if current <= Scenery.Foliage.MID else up)
	if ppm >= close:
		return Scenery.Foliage.CLOSE
	return Scenery.Foliage.MID if ppm >= mid else Scenery.Foliage.FAR


func _update_foliage_lods(full_changed: bool) -> void:
	var desired := {}
	var ppm := {}
	var keys: Array = _loaded.keys()
	keys.sort()
	var key := str(_full_canopy)
	for xy: Vector2i in keys:
		var current: int = _tile_lod.get(xy, Scenery.Foliage.MID)
		desired[xy] = _foliage_lod(xy, current)
		ppm[xy] = _tile_pixels_per_metre(xy)
		key += "|" + str(xy) + ":" + str(desired[xy])
	if key == _foliage_key and not full_changed:
		return
	_foliage_key = key
	# Cost of every resident tile at its wanted level, nothing thinned away.
	var density := {}
	var total := 0
	for xy: Vector2i in keys:
		density[xy] = 1.0
		total += _scenery.foliage_triangles_for(_loaded[xy], int(desired[xy]), _full_canopy, 1.0)
	# Over budget: sacrifice the farthest tiles first — step them down a
	# level, then thin them evenly — until the resident set fits. The tiles
	# nearest the camera are never touched, so close-up plants stay whole.
	var farthest: Array = keys.duplicate()
	farthest.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return float(ppm[a]) < float(ppm[b]))
	var at := 0
	while total > FOLIAGE_TRIANGLE_BUDGET and at < farthest.size():
		var xy: Vector2i = farthest[at]
		var lod: int = desired[xy]
		if lod < Scenery.Foliage.FAR:
			desired[xy] = lod + 1
			total -= _scenery.foliage_triangles_for(_loaded[xy], lod, _full_canopy, 1.0) \
				- _scenery.foliage_triangles_for(_loaded[xy], lod + 1, _full_canopy, 1.0)
		elif float(density[xy]) > 0.0:
			var before := _scenery.foliage_triangles_for(_loaded[xy], lod, _full_canopy, float(density[xy]))
			density[xy] = float(density[xy]) * 0.5
			if float(density[xy]) < 0.06:
				density[xy] = 0.0
			total -= before - _scenery.foliage_triangles_for(_loaded[xy], lod, _full_canopy, float(density[xy]))
		else:
			at += 1
	for xy: Vector2i in keys:
		var lod: int = desired[xy]
		var den: float = density[xy]
		if lod != int(_tile_lod.get(xy, Scenery.Foliage.MID)) \
				or not is_equal_approx(den, float(_tile_density.get(xy, 1.0))) or full_changed:
			_tile_lod[xy] = lod
			_tile_density[xy] = den
			_scenery.apply_lod(_loaded[xy], lod, _full_canopy, den)


## Vegetation triangles drawn by resident tiles, and the tiles at each level.
func foliage_stats() -> Array:
	var triangles := 0
	var levels := [0, 0, 0]
	for xy: Vector2i in _loaded:
		triangles += _scenery.foliage_triangles(_loaded[xy])
		levels[int(_tile_lod.get(xy, 1))] += 1
	return [triangles, levels]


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
		if _ordered.size() > MAX_GROUND_TILES:
			_ordered.resize(MAX_GROUND_TILES)

	# Every nearby tile keeps its ground; blocks share what is left, nearest first.
	_wanted.clear()
	_wanted_blocks.clear()
	for xy in _ordered:
		_wanted[xy] = true
	var block_budget := resident_budget - TERRAIN_BYTES * _ordered.size()
	for xy in _ordered:
		block_budget -= int(_tiles[xy].get("deck_triangles", 0)) * BLOCK_BYTES_PER_TRIANGLE
	var block_bytes := 0
	var near := _ordered.slice(0, MAX_TILES)
	for xy in near:
		var bytes := _block_bytes(xy)
		if bytes == 0 or block_bytes + bytes > block_budget:
			continue
		_wanted_blocks[xy] = true
		block_bytes += bytes

	# Clay detail for the closest tiles, nearest first, within its own budget.
	var clay_left := CLAY_TRIANGLE_BUDGET
	_wanted_clay.clear()
	for xy in near:
		var triangles := int(_tiles[xy].get("clay_triangles", 0))
		if zoom < CLAY_PREFETCH_ZOOM or triangles == 0 or triangles > clay_left:
			continue
		_wanted_clay[xy] = true
		clay_left -= triangles

	for xy in _blocks_loaded.keys():
		if not _wanted_blocks.has(xy):
			_drop(_blocks_loaded[xy])
			_blocks_loaded.erase(xy)
			_refresh(xy)
	for xy in _clay_loaded.keys():
		if not _wanted_clay.has(xy):
			_drop(_clay_loaded[xy])
			_clay_loaded.erase(xy)
			_refresh(xy)
	for xy in _loaded.keys():
		if _wanted.has(xy):
			continue
		for part in [_blocks_loaded.get(xy), _clay_loaded.get(xy), _loaded[xy]]:
			if part != null:
				_drop(part)
		_loaded.erase(xy)
		_tile_lod.erase(xy)
		_tile_density.erase(xy)
		_blocks_loaded.erase(xy)
		_clay_loaded.erase(xy)
		_decks.erase(xy)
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
			decks = _mesh_chunks(tile.decks, deck_triangles, deck_triangles)[0]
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
		if block_triangles > 0:
			blocks = _mesh_chunks(tile.blocks, block_triangles)
		valid = valid and (block_triangles == 0 or (not blocks.is_empty() and not blocks.any(func(a: Array) -> bool: return a.is_empty())))
	if part & PART_CLAY:
		var clay_triangles := int(tile.get("clay_triangles", 0))
		blocks = _mesh_chunks(tile.clay, clay_triangles)
		valid = valid and not blocks.is_empty() and not blocks.any(func(a: Array) -> bool: return a.is_empty())

	_result_lock.lock()
	_results.append([xy, part, valid, image, terrain, blocks, scenery, decks])
	_result_lock.unlock()


## A block-format mesh file as upload pieces; an empty piece marks a bad file.
func _mesh_chunks(file: String, triangles: int, chunk := -1) -> Array:
	var pieces := []
	if triangles <= 0:
		return pieces
	var size := MeshData.GODOT_TRIANGLE_BYTES if _godot_layout else 48
	var raw := MeshData.read_packed(_path.path_join(file), triangles * size)
	if raw.size() != triangles * size:
		return [[]]
	if chunk < 0:
		chunk = GODOT_CHUNK_TRIANGLES if _godot_layout else BLOCK_CHUNK_TRIANGLES
	for first in range(0, triangles, chunk):
		var count := mini(chunk, triangles - first)
		pieces.append(MeshData.blocks_godot(raw, triangles, first, count) if _godot_layout \
			else MeshData.blocks(raw, first, count))
	return pieces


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
		if part & PART_CLAY:
			# The Tier 2 blocks stay; only the close detail is unavailable.
			_tiles[xy]["clay_triangles"] = 0
			push_warning("Could not stream clay detail for 3D tile %s" % str(xy))
			return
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
		material.set_shader_parameter("ocean", _ocean)
		material.set_shader_parameter("deep_water", _deep_water)
		node.add_child(MeshData.instance(result[4], material))
		var lod := _foliage_lod(xy, Scenery.Foliage.MID, false)
		_tile_lod[xy] = lod
		_tile_density[xy] = 1.0
		_scenery.attach(result[6], node, _full_canopy, lod)
		if not result[7].is_empty():
			var decks := MeshData.instance(result[7], _blocks_material)
			node.add_child(decks)
			_decks[xy] = decks
		node.visible = false
		add_child(node)
		_loaded[xy] = node
		_stage(node)
		if measure_loads:
			tile_latency_usec.append(elapsed)
	if part & PART_BLOCKS:
		if not _wanted_blocks.has(xy) or not _loaded.has(xy) or _blocks_loaded.has(xy):
			return
		var holder := Node3D.new()
		holder.visible = false
		_loaded[xy].add_child(holder)
		_blocks_loaded[xy] = holder
		_pending.append([xy, holder, result[5], int(job[1]), false])
	if part & PART_CLAY:
		if not _wanted_clay.has(xy) or not _loaded.has(xy) or _clay_loaded.has(xy):
			return
		var clay := Node3D.new()
		clay.visible = false
		_loaded[xy].add_child(clay)
		_clay_loaded[xy] = clay
		_pending.append([xy, clay, result[5], int(job[1]), true])


## What a tile draws: its ground once revealed; clay when the view is close
## enough and the tile's clay is revealed, else its Tier 2 blocks and decks.
func _refresh(xy: Vector2i) -> void:
	var ground: Node3D = _loaded.get(xy)
	if ground == null:
		return
	ground.visible = _shown.has(ground)
	var clay: Node3D = _clay_loaded.get(xy)
	var blocks: Node3D = _blocks_loaded.get(xy)
	var use_clay := _clay_on and clay != null and _shown.has(clay)
	if clay != null:
		clay.visible = use_clay
	if blocks != null:
		blocks.visible = not use_clay and _shown.has(blocks)
	if _decks.has(xy) and is_instance_valid(_decks[xy]):
		_decks[xy].visible = not use_clay


func _stage(node: Node) -> void:
	if _staged.is_empty():
		_staged_since = Time.get_ticks_usec()
	_staged.append(node)


func _drop(node: Node) -> void:
	_shown.erase(node)
	_staged.erase(node)
	node.queue_free()


## True while anything wanted is still decoding, uploading or waiting hidden.
func loading() -> bool:
	return _stale or not _staged.is_empty() or not _jobs.is_empty() or not _pending.is_empty() or not _complete()


func _complete() -> bool:
	for xy in _wanted:
		if not _loaded.has(xy) and not _bad.has(xy):
			return false
	for xy in _wanted_blocks:
		if not _bad.has(xy) and (not _blocks_loaded.has(xy) or _uploading(xy)):
			return false
	for xy in _wanted_clay:
		if not _bad.has(xy) and int(_tiles[xy].get("clay_triangles", 0)) > 0 \
				and (not _clay_loaded.has(xy) or _uploading(xy)):
			return false
	return true


## Loading done and total, weighted by bytes, over everything wanted now.
func load_progress() -> Vector2:
	var done := 0.0
	var total := 0.0
	for xy in _wanted:
		total += TERRAIN_BYTES
		done += TERRAIN_BYTES if _loaded.has(xy) else 0.0
	for xy in _wanted_blocks:
		var bytes := float(_block_bytes(xy))
		total += bytes
		done += bytes if _blocks_loaded.has(xy) and not _uploading(xy) else 0.0
	for xy in _wanted_clay:
		var bytes := float(_tiles[xy].get("clay_triangles", 0)) * BLOCK_BYTES_PER_TRIANGLE
		total += bytes
		done += bytes if _clay_loaded.has(xy) and not _uploading(xy) else 0.0
	return Vector2(done, total)


## Reveals every finished node at once when the wanted area is complete.
func _commit() -> void:
	if _staged.is_empty():
		return
	if not (_complete() and _pending.is_empty()) and Time.get_ticks_usec() - _staged_since < REVEAL_WAIT_USEC:
		return
	var tiles := {}
	for node in _staged:
		if not is_instance_valid(node):
			continue
		_shown[node] = true
		for xy: Vector2i in _loaded:
			if _loaded[xy] == node:
				_atlas.set_pixel(xy.x, xy.y, Color.WHITE)
				_mask_dirty = true
	_staged.clear()
	for xy: Vector2i in _loaded:
		_refresh(xy)


## Adds one piece of a block mesh; true when a frame's upload was spent.
func _upload_chunk() -> bool:
	while not _pending.is_empty():
		var entry: Array = _pending[0]
		var xy: Vector2i = entry[0]
		var clay: bool = entry[4]
		if not is_instance_valid(entry[1]) or (_clay_loaded if clay else _blocks_loaded).get(xy) != entry[1]:
			_pending.pop_front()
			continue
		var chunks: Array = entry[2]
		entry[1].add_child(MeshData.instance(chunks.pop_front(), _blocks_material))
		if chunks.is_empty():
			_pending.pop_front()
			_stage(entry[1])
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
		resident += int(_loaded.has(xy) and _shown.has(_loaded[xy]))
	var blocks := 0
	for xy in _wanted_blocks:
		blocks += int(_blocks_loaded.has(xy) and _shown.has(_blocks_loaded[xy]))
	var clay := 0
	for xy in _wanted_clay:
		clay += int(_clay_loaded.has(xy) and _shown.has(_clay_loaded[xy]))
	return [_wanted.size(), resident, _wanted_blocks.size(), blocks, _wanted_clay.size(), clay]


func resident_triangles() -> Array:
	var terrain := _loaded.size() * _terrain_triangles
	var roofs := 0
	var walls := 0
	var decks := 0
	for xy in _loaded:
		decks += int(_tiles[xy].get("deck_triangles", 0))
	var clay := 0
	for xy in _blocks_loaded:
		if _clay_loaded.has(xy) and not _uploading(xy):
			continue
		roofs += int(_tiles[xy].roof_triangles)
		walls += int(_tiles[xy].wall_triangles)
	for xy in _clay_loaded:
		clay += int(_tiles[xy].get("clay_triangles", 0))
	return [terrain, roofs, walls, decks, clay]


func _exit_tree() -> void:
	for job: Array in _jobs.values():
		WorkerThreadPool.wait_for_task_completion(int(job[0]))
	_jobs.clear()
