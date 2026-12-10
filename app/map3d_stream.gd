## Island tile stream, manifest format v3 (hybrid redo 2026-12-10).
##
## One payload (.t3) per tile per LOD: detail 256 m, parent LOD1 512 m,
## parent LOD0 1024 m, each with opaque/glass/road submesh surfaces and one
## palette at every level. The old blocks/clay/decks tiers and their dual
## palette are gone; a manifest that is not format_version 3 is refused in
## setup() (map3d.gd shows the error state) rather than streamed half-way.
##
## LOD choice is screen-space error, not a zoom tier: a node splits into its
## children when geometric_error_m * pixels_per_metre exceeds SSE_BUDGET_PX.
## With the baked errors (LOD0 24 m, LOD1 6 m, detail 0.14 m) and a 12 px
## budget that is: detail wanted above 2.0 px/m, LOD1 above 0.5 px/m, LOD0
## below. Hysteresis 1.25: a split node only merges back when its error
## falls under 12/1.25 = 9.6 px (detail merges below 1.6 px/m, LOD1 below
## 0.4 px/m), so hovering on a threshold does not flip tiers.
##
## Parent fallback: every wanted area draws the coarsest loaded ancestor
## (LOD0, then LOD1, then detail) and swaps to the children atomically, in
## one frame, only once ALL wanted children are loaded and uploaded. Ground
## is the same against the overview backdrop, which is always drawn beneath
## and only masked out where a detail ground tile is actually shown. A
## wanted area therefore never has nothing drawn once its coarsest ancestor
## has arrived; transitions have no holes by construction.
##
## Retention is LRU under RESIDENT_BUDGET: zooming out hides tiles, it does
## not drop them. Under budget pressure the farthest non-wanted payloads and
## grounds are evicted first. Failed loads retry with backoff instead of
## being marked bad forever; after MAX_FAILURES a tile is degraded (its
## ancestor keeps drawing, loading no longer waits on it) and still retried
## on a slow timer.
extends Node3D

const MeshData := preload("res://app/map3d_mesh.gd")
const Scenery := preload("res://app/map3d_scenery.gd")
const GroundShader := preload("res://app/map3d_ground.gdshader")

const LOD_DETAIL := 2
const LOD_PARENT1 := 1
const LOD_PARENT0 := 0
## Screen-space error budget and hysteresis; see the header for the px/m
## thresholds these produce with the baked geometric errors.
const SSE_BUDGET_PX := 12.0
const SSE_HYSTERESIS := 1.25
## Fallback geometric errors if a manifest entry omits one.
const LOD_ERROR_M := [24.0, 6.0, 0.14]
## Detail ground (texture + height + scenery) is wanted from this zoom,
## merging back to the overview backdrop below GROUND_PPM / SSE_HYSTERESIS.
const GROUND_PPM := 0.5
## Below this zoom the overview backdrop alone draws: LOD0 error is under
## 4 px there and streaming every parent on the island would buy nothing.
const PAYLOAD_MIN_PPM := 0.15
const MAX_GROUND_TILES := 144
const MAX_DETAIL_TILES := 48
const MAX_PAYLOAD_NODES := 160
## Retained (hidden) tiles kept for instant zoom-back before LRU eviction.
const MAX_RETAINED_PAYLOADS := 192
const MAX_RETAINED_GROUNDS := 192
const MAX_JOBS := 8
const UPLOAD_BUDGET_USEC := 5000
## Sized to a 16 GB card, as before.
const RESIDENT_BUDGET := 2560 * 1024 * 1024
## Staging is charged the real decompressed payload bytes (64 + 60/triangle),
## so one 900k-triangle detail tile charges ~54 MB while it decodes. The
## budget lets several of those decode at once without staging unbounded RAM.
const STAGING_BUDGET := 320 * 1024 * 1024
const GROUND_STAGING_BYTES := 4 * 1024 * 1024
## Measured on the RTX 5060 Ti: 707,863 uploaded triangles added 48.6 MiB of
## video memory (72 B each); decode arrays are freed after upload.
const BYTES_PER_TRIANGLE := 72
## Godot-layout payloads upload in big pieces, a few per frame at most.
const CHUNK_TRIANGLES := 262144
const MAX_FAILURES := 5
const RETRY_BASE_MSEC := 1000
const RETRY_DEGRADED_MSEC := 30000
const FOLIAGE_CLOSE_PPM := 4.0
const FOLIAGE_MID_PPM := 1.1
const FOLIAGE_HYSTERESIS := 1.12
const FOLIAGE_TRIANGLE_BUDGET := 3500000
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

## Glass submesh: same CUSTOM0 colour / CUSTOM1 normal layout as the opaque
## building shader, semi-transparent blue-grey, no depth write so panes sort
## against the opaque pass instead of punching holes in each other.
const GLASS_SHADER := """
shader_type spatial;
render_mode specular_disabled, blend_mix, depth_draw_never, cull_disabled;
uniform float night = 0.0;
uniform float fill = 0.0;
varying vec4 paint;
void vertex() {
	NORMAL = normalize(CUSTOM1.xyz);
	paint = CUSTOM0;
}
void fragment() {
	vec3 c = paint.rgb;
	vec3 albedo = mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
	ALBEDO = albedo;
	ALPHA = 0.62;
	ROUGHNESS = 0.35;
	EMISSION = albedo * fill + vec3(0.10, 0.14, 0.18) * night * 0.35;
}
"""

var _path := ""
var _origin := Vector2.ZERO
var _corner := Vector2.ZERO
var _side := 129
var _step := 2.0
var _tile_size := 256.0
var _ground_gutter := 0
var _terrain_triangles := 0
## Detail tiles by xy, and every payload node by id ("d:x,y" / "p1:x,y" /
## "p0:x,y"). Node entries carry lod, xy, bounds, file, triangles, submeshes,
## error, children ids, parent id, holder node, ready flag, last distance.
var _tiles := {}
var _nodes := {}
var _roots: Array[String] = []
## Wanted sets from the last prioritize: detail ground tiles, and payload
## nodes (desired leaves plus every ancestor that may have to cover for them).
var _wanted := {}
var _wanted_payload := {}
var _ordered_ground: Array[Vector2i] = []
var _ordered_payload: Array[String] = []
var _split := {}
var _drawn := {}
var _ground_on := false
## Resident detail ground: xy -> node (child 0 ground mesh, child 1 scenery).
var _loaded := {}
var _scenery_holders := {}
var _ground_shown := {}
var _ground_bytes := {}
var _stale := true
var _zoom := 0.0
var _center := Vector2.ZERO
var _deep_water := Color.BLACK
var _ocean := Color.BLACK
var _failures := {}
var _retry_at := {}
var _degraded := {}
var _jobs := {}
var _results: Array = []
var _result_lock := Mutex.new()
var _atlas: Image
var _mask: ImageTexture
var _blocks_material: Material
var _glass_material: ShaderMaterial
var _scenery := Scenery.new()
var _overview_material: ShaderMaterial
var _night := 0.0
var _full_canopy := false
var _next_update := 0
var _previous_center := Vector2.INF
var _previous_zoom := 0.0
var _previous_viewport := Vector2.ZERO
var _tile_lod := {}
var _tile_density := {}
var _foliage_key := ""
var _staging_bytes := 0
var _mask_dirty := false
## Payload uploads in flight: one dict per node, chunked per submesh.
var _pending: Array = []
var _overview_heights := PackedFloat32Array()
var _overview_cols := 0
var _overview_rows := 0
var _overview_step := 64.0
## Budget for resident payload + ground geometry; tests may lower it.
var resident_budget := RESIDENT_BUDGET
var tile_latency_usec: PackedInt64Array = []
var block_latency_usec: PackedInt64Array = []
var measure_loads := false


func setup(path: String, manifest: Dictionary, origin: Vector2, building_material: Material) -> bool:
	if int(manifest.get("format_version", -1)) != 3:
		push_error("Island map data is manifest format_version %s; this build needs format_version 3 (rebake the island)." % str(manifest.get("format_version", "missing")))
		return false
	_path = path
	_origin = origin
	_blocks_material = building_material
	_side = int(manifest.height_side)
	_step = float(manifest.height_step)
	_tile_size = float(manifest.tile_metres)
	_ground_gutter = int(manifest.get("ground_gutter", 0))
	_terrain_triangles = MeshData._compact_ground_indices(_side, _side).size() / 3
	var b: Array = manifest.bounds
	_corner = Vector2(float(b[0]) - origin.x, origin.y - float(b[3]))

	for tile: Dictionary in manifest.tiles:
		var xy := Vector2i(int(tile.xy[0]), int(tile.xy[1]))
		_tiles[xy] = tile
		_add_node("d", LOD_DETAIL, xy, tile)
	for parent: Dictionary in manifest.get("parents1", []):
		_add_node("p1", LOD_PARENT1, Vector2i(int(parent.xy[0]), int(parent.xy[1])), parent)
	for parent: Dictionary in manifest.get("parents0", []):
		_add_node("p0", LOD_PARENT0, Vector2i(int(parent.xy[0]), int(parent.xy[1])), parent)
	# Link children to parents; a node nobody claims is a root of its area.
	for id: String in _nodes:
		var entry: Dictionary = _nodes[id]
		for child_id: String in entry.children:
			if _nodes.has(child_id):
				_nodes[child_id].parent = id
	for id: String in _nodes:
		if String(_nodes[id].parent).is_empty():
			_roots.append(id)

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
	var deep_water := Color8(int(ocean[0]), int(ocean[1]), int(ocean[2]))
	material.set_shader_parameter("deep_water", deep_water)
	material.set_shader_parameter("ocean", deep_water)
	_deep_water = deep_water
	_ocean = deep_water
	_overview_material = material
	var glass_shader := Shader.new()
	glass_shader.code = GLASS_SHADER
	_glass_material = ShaderMaterial.new()
	_glass_material.shader = glass_shader
	_scenery.prepare()
	var instance := MeshData.instance(arrays, material)
	instance.position = Vector3(_corner.x, -0.16, _corner.y)
	add_child(instance)
	return true


func _add_node(prefix: String, lod: int, xy: Vector2i, source: Dictionary) -> void:
	var id := "%s:%d,%d" % [prefix, xy.x, xy.y]
	var children: Array[String] = []
	var child_prefix := "d" if lod == LOD_PARENT1 else "p1"
	for child: Array in source.get("children", []):
		children.append("%s:%d,%d" % [child_prefix, int(child[0]), int(child[1])])
	var bounds: Array = source.bounds
	_nodes[id] = {
		"id": id, "lod": lod, "xy": xy, "bounds": bounds,
		"file": String(source.get("payload", "")),
		"triangles": int(source.get("triangles", 0)),
		"submeshes": source.get("submeshes", [0, 0, 0]),
		"error": float(source.get("geometric_error_m", LOD_ERROR_M[lod])),
		"children": children, "parent": "", "holder": null,
		"ready": false, "dist": INF,
		"corner": Vector2(float(bounds[0]) - _origin.x, _origin.y - float(bounds[3])),
		"size": Vector2(float(bounds[2]) - float(bounds[0]), float(bounds[3]) - float(bounds[1])),
	}


func set_night(night: float, ocean: Color) -> void:
	_night = night
	if _overview_material != null:
		_overview_material.set_shader_parameter("ocean", ocean)
	if _glass_material != null:
		_glass_material.set_shader_parameter("night", night)
		_glass_material.set_shader_parameter("fill", 0.07 * (1.0 - night))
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
	_center = center
	_zoom = zoom
	var full := zoom >= 3.0
	var full_changed := full != _full_canopy
	_full_canopy = full
	_update_foliage_lods(full_changed)
	var now := Time.get_ticks_usec()
	var moved := center.distance_squared_to(_previous_center) >= 24.0 * 24.0
	var resized := viewport_size != _previous_viewport
	var zoomed := not is_equal_approx(zoom, _previous_zoom) and (
		absf(zoom - _previous_zoom) > 0.035 * zoom
		or (zoom >= GROUND_PPM) != (_previous_zoom >= GROUND_PPM))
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
		if not _upload_one():
			break
	_start_jobs()
	_refresh_draw()
	if _mask_dirty:
		_mask.update(_atlas)
		_mask_dirty = false


## Pixels per metre at the nearest point of a payload node's footprint.
func _node_ppm(entry: Dictionary) -> float:
	var viewport := get_viewport()
	var camera := viewport.get_camera_3d() if viewport != null else null
	if camera == null:
		return _zoom
	var height_px := maxf(1.0, viewport.get_visible_rect().size.y)
	if camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
		return height_px / maxf(0.001, camera.size)
	var eye := to_local(camera.global_position)
	var at: Vector2 = entry.corner
	var size: Vector2 = entry.size
	var ground := ground_height(at + size * 0.5)
	var nearest := Vector3(clampf(eye.x, at.x, at.x + size.x),
		clampf(eye.y, ground, ground + 18.0), clampf(eye.z, at.y, at.y + size.y))
	var distance := maxf(1.0, eye.distance_to(nearest))
	return height_px / (2.0 * distance * tan(deg_to_rad(camera.fov) * 0.5))


func _tile_ppm(xy: Vector2i) -> float:
	var id := "d:%d,%d" % [xy.x, xy.y]
	return _node_ppm(_nodes[id]) if _nodes.has(id) else _zoom


func _prioritize(center: Vector2, zoom: float, viewport_size: Vector2) -> void:
	# View footprint in plane metres, padded like the old stream so tiles
	# arrive before they scroll in.
	var half := viewport_size / maxf(zoom, 0.001) * 0.68 + Vector2.ONE * _tile_size
	var view := Rect2(center - half, half * 2.0)
	_ground_on = zoom >= (GROUND_PPM / SSE_HYSTERESIS if _ground_on else GROUND_PPM)

	# Decide splits and the wanted payload set: desired leaves plus every
	# ancestor that may have to cover for them while they load.
	_wanted_payload.clear()
	if zoom >= PAYLOAD_MIN_PPM:
		for id: String in _roots:
			_want_node(id, view, center)
	_trim_wanted(center)
	_ordered_payload.clear()
	for id: String in _wanted_payload:
		_ordered_payload.append(id)
	# Coarsest first (fallback lands fast), centre-first within a level.
	_ordered_payload.sort_custom(func(a: String, b: String) -> bool:
		var ea: Dictionary = _nodes[a]
		var eb: Dictionary = _nodes[b]
		if int(ea.lod) != int(eb.lod):
			return int(ea.lod) < int(eb.lod)
		return float(ea.dist) < float(eb.dist))

	_wanted.clear()
	_ordered_ground.clear()
	if _ground_on:
		for xy: Vector2i in _tiles:
			var at := _corner + Vector2(xy) * _tile_size
			if view.intersects(Rect2(at, Vector2.ONE * _tile_size)):
				_ordered_ground.append(xy)
		_ordered_ground.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
			return (_corner + (Vector2(a) + Vector2(0.5, 0.5)) * _tile_size).distance_squared_to(center) \
				< (_corner + (Vector2(b) + Vector2(0.5, 0.5)) * _tile_size).distance_squared_to(center))
		if _ordered_ground.size() > MAX_GROUND_TILES:
			_ordered_ground.resize(MAX_GROUND_TILES)
		for xy: Vector2i in _ordered_ground:
			_wanted[xy] = true

	# Jobs for areas no longer wanted are stale: their results are discarded
	# on arrival (WorkerThreadPool tasks cannot be cancelled mid-flight).
	for key: String in _jobs:
		if not _key_wanted(key):
			_jobs[key][3] = true
	_evict()


func _want_node(id: String, view: Rect2, center: Vector2) -> void:
	var entry: Dictionary = _nodes[id]
	var rect := Rect2(entry.corner, entry.size)
	if not view.intersects(rect):
		_split[id] = false
		return
	entry.dist = rect.get_center().distance_squared_to(center)
	_wanted_payload[id] = true
	var children: Array = entry.children
	if children.is_empty():
		_split[id] = false
		return
	var error_px := float(entry.error) * _node_ppm(entry)
	var threshold := SSE_BUDGET_PX / SSE_HYSTERESIS if bool(_split.get(id, false)) else SSE_BUDGET_PX
	_split[id] = error_px > threshold
	if _split[id]:
		for child_id: String in children:
			if _nodes.has(child_id):
				_want_node(child_id, view, center)


## Cap the wanted set centre-first. Trimming one detail child un-splits its
## parent, so the parent keeps drawing the whole area (atomicity preserved).
func _trim_wanted(center: Vector2) -> void:
	var detail: Array[String] = []
	for id: String in _wanted_payload:
		if int(_nodes[id].lod) == LOD_DETAIL:
			detail.append(id)
	if detail.size() > MAX_DETAIL_TILES:
		detail.sort_custom(func(a: String, b: String) -> bool:
			return float(_nodes[a].dist) > float(_nodes[b].dist))
		var trimmed_parents := {}
		for id: String in detail.slice(MAX_DETAIL_TILES):
			var parent := String(_nodes[id].parent)
			if not parent.is_empty():
				trimmed_parents[parent] = true
		for parent: String in trimmed_parents:
			_split[parent] = false
			for child_id: String in _nodes[parent].children:
				_wanted_payload.erase(child_id)
	if _wanted_payload.size() > MAX_PAYLOAD_NODES:
		var extra: Array[String] = []
		for id: String in _wanted_payload:
			extra.append(id)
		extra.sort_custom(func(a: String, b: String) -> bool:
			return float(_nodes[a].dist) > float(_nodes[b].dist))
		for id: String in extra:
			if _wanted_payload.size() <= MAX_PAYLOAD_NODES:
				break
			# Only un-want leaves of the wanted tree; ancestors stay as cover.
			var has_wanted_child := false
			for child_id: String in _nodes[id].children:
				if _wanted_payload.has(child_id):
					has_wanted_child = true
			if not has_wanted_child:
				_wanted_payload.erase(id)
				var parent := String(_nodes[id].parent)
				if not parent.is_empty():
					_split[parent] = false


func _key_wanted(key: String) -> bool:
	if key.begins_with("g:"):
		var parts := key.substr(2).split(",")
		return _wanted.has(Vector2i(int(parts[0]), int(parts[1])))
	return _wanted_payload.has(key)


func _resident_bytes() -> int:
	var total := 0
	for id: String in _nodes:
		if bool(_nodes[id].ready) or _nodes[id].holder != null:
			total += int(_nodes[id].triangles) * BYTES_PER_TRIANGLE
	for xy: Vector2i in _loaded:
		total += int(_ground_bytes.get(xy, GROUND_STAGING_BYTES))
	return total


## LRU eviction: only under budget/count pressure, farthest non-wanted
## first. Wanted nodes and the ancestors covering them are never evicted.
func _evict() -> void:
	var payloads: Array[String] = []
	for id: String in _nodes:
		if (_nodes[id].holder != null or bool(_nodes[id].ready)) and not _wanted_payload.has(id):
			payloads.append(id)
	payloads.sort_custom(func(a: String, b: String) -> bool:
		return float(_nodes[a].dist) > float(_nodes[b].dist))
	var grounds: Array[Vector2i] = []
	for xy: Vector2i in _loaded:
		if not _wanted.has(xy):
			grounds.append(xy)
	grounds.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return (_corner + (Vector2(a) + Vector2(0.5, 0.5)) * _tile_size).distance_squared_to(_center) \
			> (_corner + (Vector2(b) + Vector2(0.5, 0.5)) * _tile_size).distance_squared_to(_center))
	var resident := _resident_bytes()
	while resident > resident_budget and not payloads.is_empty():
		var id: String = payloads.pop_front()
		resident -= int(_nodes[id].triangles) * BYTES_PER_TRIANGLE
		_drop_payload(id)
	while resident > resident_budget and not grounds.is_empty():
		var xy: Vector2i = grounds.pop_front()
		resident -= int(_ground_bytes.get(xy, GROUND_STAGING_BYTES))
		_drop_ground(xy)
	var retained := 0
	for id: String in _nodes:
		if _nodes[id].holder != null and not _wanted_payload.has(id):
			retained += 1
	while retained > MAX_RETAINED_PAYLOADS and not payloads.is_empty():
		_drop_payload(payloads.pop_front())
		retained -= 1
	while grounds.size() > MAX_RETAINED_GROUNDS:
		_drop_ground(grounds.pop_front())


func _drop_payload(id: String) -> void:
	var entry: Dictionary = _nodes[id]
	if entry.holder != null and is_instance_valid(entry.holder):
		entry.holder.queue_free()
	entry.holder = null
	entry.ready = false
	_drawn.erase(id)
	for i in range(_pending.size() - 1, -1, -1):
		if String(_pending[i].id) == id:
			_pending.remove_at(i)


func _drop_ground(xy: Vector2i) -> void:
	if _loaded.has(xy):
		_loaded[xy].queue_free()
		_loaded.erase(xy)
	_scenery_holders.erase(xy)
	_ground_shown.erase(xy)
	_ground_bytes.erase(xy)
	_tile_lod.erase(xy)
	_tile_density.erase(xy)
	if xy.x >= 0 and xy.y >= 0 and xy.x < _atlas.get_width() and xy.y < _atlas.get_height():
		_atlas.set_pixel(xy.x, xy.y, Color.BLACK)
		_mask_dirty = true


func _start_jobs() -> void:
	var now := Time.get_ticks_msec()
	for xy: Vector2i in _ordered_ground:
		if _jobs.size() >= MAX_JOBS:
			return
		var key := "g:%d,%d" % [xy.x, xy.y]
		if not _loaded.has(xy) and not _jobs.has(key) and now >= int(_retry_at.get(key, 0)):
			_start(key, GROUND_STAGING_BYTES, _decode_ground.bind(xy, _tiles[xy]))
	for id: String in _ordered_payload:
		if _jobs.size() >= MAX_JOBS:
			return
		var entry: Dictionary = _nodes[id]
		if entry.ready or entry.holder != null or _jobs.has(id):
			continue
		if int(entry.triangles) == 0 or String(entry.file).is_empty():
			entry.ready = true  # An empty payload is a valid, drawn-nothing node.
			continue
		if now < int(_retry_at.get(id, 0)):
			continue
		_start(id, 64 + int(entry.triangles) * MeshData.GODOT_TRIANGLE_BYTES,
			_decode_payload.bind(id, String(entry.file), int(entry.triangles)))


func _start(key: String, bytes: int, task: Callable) -> void:
	if not _jobs.is_empty() and _staging_bytes + bytes > STAGING_BUDGET:
		return
	var id := WorkerThreadPool.add_task(task, false, "TURF 3D tile")
	_jobs[key] = [id, Time.get_ticks_usec(), bytes, false]
	_staging_bytes += bytes


func _decode_payload(id: String, file: String, triangles: int) -> void:
	var packed := FileAccess.get_file_as_bytes(_path.path_join(file))
	var raw := PackedByteArray()
	var ranges: Array = []
	if packed.size() >= 4:
		var length := packed.decode_u32(0)
		if length > 64:
			var body := packed.slice(4).decompress(length, FileAccess.COMPRESSION_ZSTD)
			ranges = MeshData.payload_ranges(body)
			if not ranges.is_empty() and int(ranges[0]) == triangles:
				raw = body.slice(MeshData.PAYLOAD_HEADER_BYTES)
	_result_lock.lock()
	_results.append({"key": id, "valid": not raw.is_empty() or triangles == 0,
		"raw": raw, "ranges": ranges})
	_result_lock.unlock()


func _decode_ground(xy: Vector2i, tile: Dictionary) -> void:
	var heights := MeshData.read_packed(_path.path_join(String(tile.height)), 4 * _side * _side).to_float32_array()
	var image := MeshData.webp(_path.path_join(String(tile.ground)))
	if image != null:
		image.generate_mipmaps()
	var pad := 0.0 if image == null else float(_ground_gutter) / image.get_width()
	var terrain := MeshData.terrain(heights, _side, _side, _step, pad, true)
	var scenery := []
	var count := int(tile.get("scenery_count", 0))
	if count > 0 and not String(tile.get("scenery", "")).is_empty():
		var raw := MeshData.read_packed(_path.path_join(String(tile.scenery)), count * Scenery.STRIDE)
		if raw.size() == count * Scenery.STRIDE:
			scenery = Scenery.decode(raw)
		if scenery.is_empty():
			push_warning("Could not read scenery for 3D tile %s" % str(xy))
	_result_lock.lock()
	_results.append({"key": "g:%d,%d" % [xy.x, xy.y], "xy": xy,
		"valid": image != null and not terrain.is_empty(),
		"image": image, "terrain": terrain, "scenery": scenery})
	_result_lock.unlock()


func _fail(key: String) -> void:
	var count := int(_failures.get(key, 0)) + 1
	_failures[key] = count
	if count >= MAX_FAILURES:
		_degraded[key] = true
		_retry_at[key] = Time.get_ticks_msec() + RETRY_DEGRADED_MSEC
		push_warning("Could not stream %s after %d tries; ancestor/overview keeps covering, retrying slowly" % [key, count])
	else:
		_retry_at[key] = Time.get_ticks_msec() + RETRY_BASE_MSEC * (1 << (count - 1))
		push_warning("Could not stream %s (try %d); retrying with backoff" % [key, count])


func _succeed(key: String) -> void:
	_failures.erase(key)
	_retry_at.erase(key)
	_degraded.erase(key)


## Processes one finished decode or one upload chunk. True if work was done.
func _upload_one() -> bool:
	if _upload_chunk():
		return true
	_result_lock.lock()
	var result: Dictionary = {} if _results.is_empty() else _results.pop_front()
	_result_lock.unlock()
	if result.is_empty():
		return false
	var key := String(result.key)
	if not _jobs.has(key):
		return true
	var job: Array = _jobs[key]
	WorkerThreadPool.wait_for_task_completion(int(job[0]))
	_jobs.erase(key)
	_staging_bytes -= int(job[2])
	if bool(job[3]) or not _key_wanted(key):
		return true  # Stale: the view moved on while this decoded.
	if not bool(result.valid):
		_fail(key)
		return true
	_succeed(key)
	var elapsed := Time.get_ticks_usec() - int(job[1])
	if key.begins_with("g:"):
		_install_ground(result)
		if measure_loads:
			tile_latency_usec.append(elapsed)
	else:
		_install_payload(key, result, int(job[1]))
	return true


func _install_ground(result: Dictionary) -> void:
	var xy: Vector2i = result.xy
	if _loaded.has(xy):
		return
	var node := Node3D.new()
	var at := _corner + Vector2(xy) * _tile_size
	node.position = Vector3(at.x, 0.0, at.y)
	var image: Image = result.image
	var material := ShaderMaterial.new()
	material.shader = GroundShader
	material.set_shader_parameter("ground", ImageTexture.create_from_image(image))
	material.set_shader_parameter("night", _night)
	material.set_shader_parameter("ocean", _ocean)
	material.set_shader_parameter("deep_water", _deep_water)
	node.add_child(MeshData.instance(result.terrain, material))
	var holder := Node3D.new()
	node.add_child(holder)
	var lod := _foliage_lod(xy, Scenery.Foliage.MID, false)
	_tile_lod[xy] = lod
	_tile_density[xy] = 1.0
	_scenery.attach(result.scenery, holder, _full_canopy, lod)
	node.visible = false
	add_child(node)
	_loaded[xy] = node
	_scenery_holders[xy] = holder
	# Texture with mips plus the compact terrain mesh, charged honestly.
	_ground_bytes[xy] = int(image.get_width() * image.get_height() * 4 * 1.34) \
		+ _side * _side * 32 + _terrain_triangles * 12
	_foliage_key = ""


func _install_payload(id: String, result: Dictionary, started_usec: int) -> void:
	var entry: Dictionary = _nodes[id]
	if entry.holder != null:
		return
	var holder := Node3D.new()
	var at: Vector2 = entry.corner
	holder.position = Vector3(at.x, 0.0, at.y)
	holder.visible = false
	add_child(holder)
	entry.holder = holder
	entry.ready = false
	_pending.append({"id": id, "holder": holder, "raw": result.raw,
		"total": int(result.ranges[0]), "ranges": result.ranges[1],
		"submesh": 0, "first": 0, "started": started_usec})


## Adds one chunk of one submesh surface; true when a frame's upload was spent.
func _upload_chunk() -> bool:
	while not _pending.is_empty():
		var entry: Dictionary = _pending[0]
		var id := String(entry.id)
		if not is_instance_valid(entry.holder) or _nodes[id].holder != entry.holder:
			_pending.pop_front()
			continue
		var ranges: Array = entry.ranges
		var submesh := int(entry.submesh)
		while submesh < ranges.size() and int(entry.first) >= int(ranges[submesh][1]):
			submesh += 1
			entry.first = 0
		entry.submesh = submesh
		if submesh >= ranges.size():
			_pending.pop_front()
			_nodes[id].ready = true
			if measure_loads:
				block_latency_usec.append(Time.get_ticks_usec() - int(entry.started))
			continue
		var range_first := int(ranges[submesh][0])
		var range_count := int(ranges[submesh][1])
		var count := mini(CHUNK_TRIANGLES, range_count - int(entry.first))
		var arrays := MeshData.blocks_godot(entry.raw, int(entry.total),
			range_first + int(entry.first), count)
		if arrays.is_empty():
			_pending.pop_front()
			_drop_payload(id)
			_fail(id)
			return true
		var material: Material = _glass_material if submesh == 1 else _blocks_material
		entry.holder.add_child(MeshData.instance(arrays, material))
		entry.first = int(entry.first) + count
		return true
	return false


## The atomic swap: recompute which payload nodes draw, flip visibility in
## one pass. A split node draws its children only when every wanted child
## subtree can draw; otherwise the node itself draws if ready, else its own
## ancestor (handled by the caller) does.
func _refresh_draw() -> void:
	var drawn := {}
	for id: String in _roots:
		_draw_node(id, drawn)
	for id: String in _nodes:
		var holder = _nodes[id].holder
		if holder != null and is_instance_valid(holder):
			holder.visible = drawn.has(id)
	_drawn = drawn
	# Ground swaps in over the always-drawn overview; scenery only shows
	# where the detail payload itself is drawn.
	for xy: Vector2i in _loaded:
		var show: bool = _wanted.has(xy)
		_loaded[xy].visible = show
		if show != _ground_shown.has(xy):
			if show:
				_ground_shown[xy] = true
			else:
				_ground_shown.erase(xy)
			if xy.x >= 0 and xy.y >= 0 and xy.x < _atlas.get_width() and xy.y < _atlas.get_height():
				_atlas.set_pixel(xy.x, xy.y, Color.WHITE if show else Color.BLACK)
				_mask_dirty = true
		var detail_id := "d:%d,%d" % [xy.x, xy.y]
		_scenery_holders[xy].visible = show and drawn.has(detail_id)


func _draw_node(id: String, drawn: Dictionary) -> bool:
	if not _wanted_payload.has(id):
		return false
	var entry: Dictionary = _nodes[id]
	if bool(_split.get(id, false)):
		var child_drawn := {}
		var complete := true
		for child_id: String in entry.children:
			if _wanted_payload.has(child_id) and not _draw_node(child_id, child_drawn):
				complete = false
		if complete and not child_drawn.is_empty():
			for child_id: String in child_drawn:
				drawn[child_id] = true
			return true
	if bool(entry.ready):
		drawn[id] = true
		return true
	return false


func _foliage_lod(xy: Vector2i, current: int, sticky := true) -> int:
	var ppm := _tile_ppm(xy)
	var up := FOLIAGE_HYSTERESIS if sticky else 1.0
	var close := FOLIAGE_CLOSE_PPM * (1.0 / up if current == Scenery.Foliage.CLOSE else up)
	var mid := FOLIAGE_MID_PPM * (1.0 / up if current <= Scenery.Foliage.MID else up)
	if ppm >= close:
		return Scenery.Foliage.CLOSE
	return Scenery.Foliage.MID if ppm >= mid else Scenery.Foliage.FAR


func _update_foliage_lods(full_changed: bool) -> void:
	var desired := {}
	var ppm := {}
	var keys: Array = _scenery_holders.keys()
	keys.sort()
	var key := str(_full_canopy)
	for xy: Vector2i in keys:
		var current: int = _tile_lod.get(xy, Scenery.Foliage.MID)
		desired[xy] = _foliage_lod(xy, current)
		ppm[xy] = _tile_ppm(xy)
		key += "|" + str(xy) + ":" + str(desired[xy])
	if key == _foliage_key and not full_changed:
		return
	_foliage_key = key
	var density := {}
	var total := 0
	for xy: Vector2i in keys:
		density[xy] = 1.0
		total += _scenery.foliage_triangles_for(_scenery_holders[xy], int(desired[xy]), _full_canopy, 1.0)
	# Over budget: farthest tiles step down, then thin evenly; nearest whole.
	var farthest: Array = keys.duplicate()
	farthest.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return float(ppm[a]) < float(ppm[b]))
	var at := 0
	while total > FOLIAGE_TRIANGLE_BUDGET and at < farthest.size():
		var xy: Vector2i = farthest[at]
		var lod: int = desired[xy]
		if lod < Scenery.Foliage.FAR:
			desired[xy] = lod + 1
			total -= _scenery.foliage_triangles_for(_scenery_holders[xy], lod, _full_canopy, 1.0) \
				- _scenery.foliage_triangles_for(_scenery_holders[xy], lod + 1, _full_canopy, 1.0)
		elif float(density[xy]) > 0.0:
			var before := _scenery.foliage_triangles_for(_scenery_holders[xy], lod, _full_canopy, float(density[xy]))
			density[xy] = float(density[xy]) * 0.5
			if float(density[xy]) < 0.06:
				density[xy] = 0.0
			total -= before - _scenery.foliage_triangles_for(_scenery_holders[xy], lod, _full_canopy, float(density[xy]))
		else:
			at += 1
	for xy: Vector2i in keys:
		var lod: int = desired[xy]
		var den: float = density[xy]
		if lod != int(_tile_lod.get(xy, Scenery.Foliage.MID)) \
				or not is_equal_approx(den, float(_tile_density.get(xy, 1.0))) or full_changed:
			_tile_lod[xy] = lod
			_tile_density[xy] = den
			_scenery.apply_lod(_scenery_holders[xy], lod, _full_canopy, den)


## Vegetation triangles drawn by resident tiles, and the tiles at each level.
func foliage_stats() -> Array:
	var triangles := 0
	var levels := [0, 0, 0]
	for xy: Vector2i in _scenery_holders:
		if not _ground_shown.has(xy):
			continue
		triangles += _scenery.foliage_triangles(_scenery_holders[xy])
		levels[int(_tile_lod.get(xy, 1))] += 1
	return [triangles, levels]


## True while anything wanted is still decoding, uploading or missing.
## Degraded tiles do not block: their ancestor is already covering them.
func loading() -> bool:
	if _stale or not _pending.is_empty():
		return true
	for key: String in _jobs:
		if not bool(_jobs[key][3]):
			return true
	for xy: Vector2i in _wanted:
		if not _loaded.has(xy) and not _degraded.has("g:%d,%d" % [xy.x, xy.y]):
			return true
	for id: String in _wanted_payload:
		if not bool(_nodes[id].ready) and not _degraded.has(id):
			return true
	return false


## Loading done and total, weighted by bytes, over everything wanted now.
func load_progress() -> Vector2:
	var done := 0.0
	var total := 0.0
	for xy: Vector2i in _wanted:
		total += GROUND_STAGING_BYTES
		done += GROUND_STAGING_BYTES if _loaded.has(xy) else 0.0
	for id: String in _wanted_payload:
		var bytes := float(64 + int(_nodes[id].triangles) * MeshData.GODOT_TRIANGLE_BYTES)
		total += bytes
		done += bytes if bool(_nodes[id].ready) else 0.0
	return Vector2(done, total)


## Ground wanted/shown, payload nodes wanted/ready, detail wanted/ready.
## Degraded nodes count as ready: loading has settled on their ancestor.
func residency() -> Array:
	var ground := 0
	for xy: Vector2i in _wanted:
		ground += int(_ground_shown.has(xy) or _degraded.has("g:%d,%d" % [xy.x, xy.y]))
	var payload := 0
	var detail_wanted := 0
	var detail := 0
	for id: String in _wanted_payload:
		var ready := bool(_nodes[id].ready) or _degraded.has(id)
		payload += int(ready)
		if int(_nodes[id].lod) == LOD_DETAIL:
			detail_wanted += 1
			detail += int(ready)
	return [_wanted.size(), ground, _wanted_payload.size(), payload, detail_wanted, detail]


## Triangles drawn now: terrain, opaque, glass, road, payload total.
func resident_triangles() -> Array:
	var terrain := _ground_shown.size() * _terrain_triangles
	var submeshes := [0, 0, 0]
	for id: String in _drawn:
		var counts: Array = _nodes[id].submeshes
		for i in mini(3, counts.size()):
			submeshes[i] += int(counts[i])
	return [terrain, submeshes[0], submeshes[1], submeshes[2],
		submeshes[0] + submeshes[1] + submeshes[2]]


func _exit_tree() -> void:
	for job: Array in _jobs.values():
		WorkerThreadPool.wait_for_task_completion(int(job[0]))
	_jobs.clear()
