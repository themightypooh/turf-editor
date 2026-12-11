## Island 3D map stream, manifest format 4: one quadtree of nodes.
##
## A node is ground (texture + 129x129 heights) plus payload (.t3: opaque,
## glass, road submeshes) and loads as one unit. Every root (1024 m) is
## loaded behind the loading screen and never evicted, so the view always
## has something to draw: a node that wants finer detail keeps drawing until
## all four children are in, and a node whose children are already in (zoom
## out) draws them until it is. Drawing never leaves a hole.
extends Node3D

const Mesh3 := preload("res://app/map3d_mesh.gd")
const GroundShader := preload("res://app/map3d_ground.gdshader")
const Scenery := preload("res://app/map3d_scenery.gd")
## Refine a node when its geometric error covers more pixels than this.
const SSE_PX := 6.0
const HYSTERESIS := 1.25
## Children start loading at this fraction of the refine threshold, so the
## detail is usually resident before the view asks for it.
const PREFETCH := 0.4
## Level swaps dither across this long instead of popping in one frame,
## slow and eased in and out, so a swap reads as detail
## settling in rather than a switch (Po: invisible transitions, detail may
## arrive a bit later).
const FADE_S := 1.2
const MAX_JOBS := 6
const UPLOAD_BUDGET_USEC := 6000
## Behind the loading cover the main thread can spend most of a frame uploading.
const LOADING_UPLOAD_USEC := 40000
## The loading screen makes this much of the island resident, coarse levels
## first, and keeps it: zooming then never waits on the disk. 39M triangles
## measured 4.7 GB of video memory; the rest streams as before.
const PRELOAD_TRIANGLES := 40_000_000
## And at most this much pinned ground texture (BC7 mip chains). The full
## island's level-2 tiles carry 2080 px ground (~5.8 MB each), so pinning by
## triangles alone pinned thousands of near-empty sea tiles and ran an 8 GB
## card out of memory.
const PRELOAD_GROUND_BYTES := 2_000_000_000
## Non-root nodes kept resident (drawn or cached) before LRU eviction.
const RESIDENT_TRIANGLES := 16_000_000
const RESIDENT_NODES := 360
## Curtains must outreach the worst height gap to a coarser neighbour
## (a 3 m level-2 skirt left a 9 px crack on a zoom-out).
const SKIRT_M := [40.0, 24.0, 16.0]
## Roots refine at 0.5 px/m; 2 m texels are enough for them.
const ROOT_TEXTURE := 520
const HEIGHT_SIDE := 129
## Trees and props (the detail nodes' .scenery): the same levels of detail
## and vegetation triangle budget the old tile stream used, measured in
## pixels per metre at the node.
const FOLIAGE_CLOSE_PPM := 4.0
const FOLIAGE_MID_PPM := 1.1
const FOLIAGE_HYSTERESIS := 1.12
const FOLIAGE_TRIANGLE_BUDGET := 3500000
## Far plants never thin below this share, and the share moves at most
## this much a second, so thinning reads as a slow fade, not a pop.
const FOLIAGE_MIN_DENSITY := 0.2
const FOLIAGE_EASE_PER_S := 0.5
## Every leaf card of a mid-detail plant is drawn from this zoom on.
const FULL_CANOPY_ZOOM := 3.0

class QNode:
	var id := ""
	var level := 0
	var corner := Vector2.ZERO   # local east/south metres of the NW corner
	var size := 0.0
	var error_m := 0.0
	var triangles := 0
	var parent: QNode
	var children: Array[QNode] = []
	var refined := false
	var wanted := false
	var prefetch := false
	var pinned := false
	var state := 0   # 0 absent, 1 decoding, 2 decoded, 3 resident
	var task := -1
	var decoded: Dictionary
	var heights: PackedFloat32Array
	var body: Node3D
	var ground: ShaderMaterial
	var drawn := false
	var fresh := false
	## Shown share, 0..1; a leaving node keeps it while it dithers out.
	var fade := 1.0
	var leaving := false
	var shown := 1.0
	var meshes: Array[GeometryInstance3D] = []
	var used := 0
	## Trees and props baked for this node (detail level only).
	var scenery_count := 0
	var scenery: Node3D
	var foliage_lod := 1
	var foliage_density := 1.0

var _dir := ""
## Grounds baked as BC7 with their mips (manifest ground_format "bc7");
## older bakes ship WebP that is mipmapped here.
var _bc7 := false
var _roots: Array[QNode] = []
var _all: Array[QNode] = []
var _materials: Array[Material] = []
var _ocean := Color.BLACK
var _deep := Color.BLACK
var _night := 0.0
var _frame := 0
var _jobs := 0
var _ready_once := false
var _wanted_total := 0
var _wanted_loaded := 0
var _drawn: Array[QNode] = []
var _upload_queue: Array[QNode] = []
var _leaving: Array[QNode] = []
var _fade_ms := 0
var _pinned_total := 0
var _pinned_loaded := 0
var _pinned_triangles := 0
var _pinned_ground := 0
var _scenery := Scenery.new()
var _full_canopy := false
var _foliage_key := ""
var _far_density := 1.0
var _far_target := 1.0
var _foliage_ms := 0
## Per-frame proof numbers, read by the gate probe.
var holes := 0
var fallback_nodes := 0
var resident_nodes := 0
var resident_triangles := 0
## Nodes that appeared without a fade after the first cover (pop-in).
var pops := 0


## `materials`: [opaque, glass, road] building materials.
func setup(data_dir: String, manifest: Dictionary, origin: Vector2, materials: Array) -> bool:
	if int(manifest.get("format_version", -1)) != 4:
		return false
	_dir = data_dir
	_bc7 = str(manifest.get("ground_format", "")) == "bc7"
	_materials.assign(materials)
	var deep: Array = manifest.ocean_rgb
	_deep = Color8(deep[0], deep[1], deep[2])
	_ocean = _deep
	var by_id := {}
	for row in manifest.nodes:
		var n := QNode.new()
		n.id = row.id
		n.level = int(row.level)
		var b: Array = row.bounds
		n.corner = Vector2(float(b[0]) - origin.x, origin.y - float(b[3]))
		n.size = float(b[2]) - float(b[0])
		n.error_m = float(row.error_m)
		n.triangles = int(row.triangles)
		n.scenery_count = int(row.get("scenery", 0))
		by_id[n.id] = n
		_all.append(n)
	for n in _all:
		var xy: PackedStringArray = n.id.split("_")
		var x := int(xy[1])
		var y := int(xy[2])
		if n.level == 0:
			_roots.append(n)
		for c in [[0, 0], [1, 0], [0, 1], [1, 1]]:
			var child: QNode = by_id.get("%d_%d_%d" % [n.level + 1, 2 * x + c[0], 2 * y + c[1]])
			if child != null:
				child.parent = n
				n.children.append(child)
		if not n.children.is_empty() and n.children.size() != 4:
			push_error("Island node %s has %d children; the bake writes all four or none." % [n.id, n.children.size()])
			return false
	var sides: Array = manifest.get("ground_sides", [])
	var order := _all.duplicate()
	order.sort_custom(func(a: QNode, b: QNode) -> bool:
		return a.level < b.level if a.level != b.level else a.triangles < b.triangles)
	for n in order:
		var side := int(sides[mini(n.level, sides.size() - 1)]) if not sides.is_empty() else 0
		var ground := side * side * 4 / 3 if _bc7 else side * side * 16 / 3
		if n.level > 0 and (_pinned_triangles + n.triangles > PRELOAD_TRIANGLES or _pinned_ground + ground > PRELOAD_GROUND_BYTES):
			break
		_pinned_ground += ground
		n.pinned = true
		_pinned_total += 1
		_pinned_triangles += n.triangles
	# Plant meshes come from foliage.bin beside this map's nodes. Loading it
	# here (behind the loading screen) and warming the species table keeps
	# the worker threads' scenery decode free of lazy shared state.
	Scenery.Foliage.prefer_dir(data_dir)
	Scenery.Foliage.form(0, 0)
	_scenery.prepare()
	_scenery.capture_cards(self)
	return not _roots.is_empty()


func set_night(night: float, ocean: Color) -> void:
	_night = night
	_ocean = ocean
	_scenery.set_night(night)
	for n in _all:
		if n.ground != null:
			n.ground.set_shader_parameter("night", night)
			n.ground.set_shader_parameter("ocean", ocean)


## True until the first view and the whole preload set are resident.
func loading() -> bool:
	return not _ready_once or _pinned_loaded < _pinned_total


func load_progress() -> Vector2:
	return Vector2(_wanted_loaded + _pinned_loaded, maxi(1, _wanted_total + _pinned_total))


func update_view(_center: Vector2, zoom: float, view_size: Vector2) -> void:
	_frame += 1
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var planes := camera.get_frustum()
	_wanted_total = 0
	_wanted_loaded = 0
	_pinned_loaded = 0
	for n in _all:
		n.wanted = false
		n.prefetch = false
		_pinned_loaded += int(n.pinned and n.state == 3)
	for root in _roots:
		_select(root, camera, planes, view_size.y)
	_collect_jobs()
	_upload()
	# Draw: the finest resident cover of what is wanted.
	var draw: Array[QNode] = []
	holes = 0
	fallback_nodes = 0
	for root in _roots:
		if not _cover(root, draw):
			holes += 1
	# Swap levels by dithering: arrivals fade in over leavers, which keep
	# their full ground underneath until the fade ends, so no frame has a gap.
	var smooth := _ready_once and holes == 0
	for n in draw:
		n.fresh = not n.drawn
	for n in _drawn:
		n.drawn = false
	for n in draw:
		n.drawn = true
		n.used = _frame
		if not n.wanted:
			fallback_nodes += 1
		if n.fresh:
			if n.leaving:
				n.leaving = false
				_leaving.erase(n)
			elif smooth:
				n.fade = 0.0
			else:
				n.fade = 1.0
				if _ready_once:
					pops += 1
		n.body.visible = true
	for n in _drawn:
		if n.drawn or n.body == null or n.leaving:
			continue
		if smooth:
			n.leaving = true
			_leaving.append(n)
		else:
			n.body.visible = false
	var now := Time.get_ticks_msec()
	var step := clampf((now - _fade_ms) / (1000.0 * FADE_S), 0.0, 1.0)
	_fade_ms = now
	var arrived := true
	for n in draw:
		n.fade = minf(1.0, n.fade + step)
		_show(n, n.fade)
		arrived = arrived and n.fade >= 1.0
	# Leavers keep their ground until every arrival is whole: in a fast zoom
	# a newer level can still be fading when an older leaver's own fade ends.
	for n in _leaving.duplicate():
		n.fade = maxf(0.0, n.fade - step)
		if (arrived and n.fade <= 0.0) or not smooth:
			n.leaving = false
			n.fade = 1.0
			n.body.visible = false
			_leaving.erase(n)
		else:
			_show(n, -maxf(n.fade, 0.001))
	_drawn = draw
	_update_foliage(camera, view_size.y, zoom >= FULL_CANOPY_ZOOM)
	_dispatch()
	_evict()
	if not _ready_once and holes == 0 and fallback_nodes == 0 and _wanted_loaded == _wanted_total:
		var roots_in := true
		for root in _roots:
			roots_in = roots_in and root.state == 3
		_ready_once = roots_in


## Decide which nodes this view wants. Roots are always wanted.
func _select(n: QNode, camera: Camera3D, planes: Array[Plane], view_h: float) -> void:
	n.wanted = true
	_wanted_total += 1
	if n.state == 3:
		_wanted_loaded += 1
	if n.children.is_empty():
		n.refined = false
		return
	var pixels := n.error_m * _pixels_per_metre(n, camera, view_h)
	var threshold := SSE_PX / HYSTERESIS if n.refined else SSE_PX
	n.refined = pixels > threshold and _in_view(n, planes)
	if n.refined:
		for c in n.children:
			_select(c, camera, planes, view_h)
	elif pixels > SSE_PX * PREFETCH and _in_view(n, planes):
		for c in n.children:
			c.prefetch = true


## Swap one payload submesh material ([opaque, glass, road]) live: future
## uploads read _materials, resident nodes swap any surface still carrying
## the old material (empty submeshes were skipped at upload, so surfaces
## are matched by material identity, not by index).
func set_submesh_material(index: int, material: Material) -> void:
	if index < 0 or index >= _materials.size():
		return
	var old := _materials[index]
	_materials[index] = material
	if old == material:
		return
	for n in _all:
		if n.state != 3 or n.body == null:
			continue
		for m in n.meshes:
			var instance := m as MeshInstance3D
			if instance == null or instance.mesh == null:
				continue
			for surface in instance.mesh.get_surface_count():
				if instance.mesh.surface_get_material(surface) == old:
					instance.mesh.surface_set_material(surface, material)


## Dither share for the shaders: positive draws the arriving pattern, negative
## the complementary leaving one (and keeps a leaver's ground whole).
func _show(n: QNode, value: float) -> void:
	var eased := absf(value)
	eased = eased * eased * (3.0 - 2.0 * eased)
	value = eased if value >= 0.0 else -maxf(eased, 0.000001)
	if n.shown == value:
		return
	n.shown = value
	for m in n.meshes:
		m.set_instance_shader_parameter("fade", value)


func _pixels_per_metre(n: QNode, camera: Camera3D, view_h: float) -> float:
	if camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
		return view_h / camera.size
	var eye := camera.global_position
	var nearest := Vector3(clampf(eye.x, n.corner.x, n.corner.x + n.size), clampf(eye.y, -20.0, 300.0), clampf(eye.z, n.corner.y, n.corner.y + n.size))
	var distance := maxf(1.0, eye.distance_to(nearest))
	return view_h / (2.0 * tan(deg_to_rad(camera.fov * 0.5)) * distance)


func _in_view(n: QNode, planes: Array[Plane]) -> bool:
	var lo := Vector3(n.corner.x, -20.0, n.corner.y)
	var hi := Vector3(n.corner.x + n.size, 300.0, n.corner.y + n.size)
	for plane in planes:
		var far := Vector3(hi.x if plane.normal.x < 0.0 else lo.x, hi.y if plane.normal.y < 0.0 else lo.y, hi.z if plane.normal.z < 0.0 else lo.z)
		if plane.is_point_over(far):
			return false
	return true


## Append the nodes that draw `n`'s area; false if part of it has nothing.
func _cover(n: QNode, out: Array[QNode]) -> bool:
	if n.refined:
		var parts: Array[QNode] = []
		var complete := true
		for c in n.children:
			complete = _cover(c, parts) and complete
		if complete:
			out.append_array(parts)
			return true
	if n.state == 3:
		out.append(n)
		return true
	# Zooming out: the children are still in while this node loads.
	if n.children.is_empty():
		return false
	var parts: Array[QNode] = []
	for c in n.children:
		if not _resident_cover(c, parts):
			return false
	out.append_array(parts)
	return true


func _resident_cover(n: QNode, out: Array[QNode]) -> bool:
	if n.state == 3:
		out.append(n)
		return true
	if n.children.is_empty():
		return false
	var parts: Array[QNode] = []
	for c in n.children:
		if not _resident_cover(c, parts):
			return false
	out.append_array(parts)
	return true


## Start decoding wanted nodes: coarse first, then nearest the camera.
func _dispatch() -> void:
	if _jobs >= MAX_JOBS:
		return
	var camera := get_viewport().get_camera_3d()
	var eye := Vector2(camera.global_position.x, camera.global_position.z) if camera != null else Vector2.ZERO
	var queue: Array[QNode] = []
	for n in _all:
		if (n.wanted or n.prefetch or n.pinned) and n.state == 0:
			queue.append(n)
	queue.sort_custom(func(a: QNode, b: QNode) -> bool:
		if a.wanted != b.wanted:
			return a.wanted
		if a.pinned != b.pinned:
			return a.pinned
		if a.level != b.level:
			return a.level < b.level
		return (a.corner + Vector2.ONE * a.size * 0.5).distance_squared_to(eye) < (b.corner + Vector2.ONE * b.size * 0.5).distance_squared_to(eye))
	for n in queue:
		if _jobs >= MAX_JOBS:
			return
		n.state = 1
		n.task = WorkerThreadPool.add_task(_decode.bind(n), false, "map node " + n.id)
		_jobs += 1


func _collect_jobs() -> void:
	for n in _all:
		if n.state == 1 and WorkerThreadPool.is_task_completed(n.task):
			WorkerThreadPool.wait_for_task_completion(n.task)
			n.task = -1
			_jobs -= 1
			if n.decoded.is_empty():
				push_error("Island node %s failed to decode." % n.id)
				n.state = 0
			else:
				n.state = 2
				_upload_queue.append(n)


## Worker thread: files to mesh arrays and an image. No scene access.
func _decode(n: QNode) -> void:
	var base := _dir.path_join(n.id)
	var image := Mesh3.bc7(base + ".gbc7") if _bc7 else Mesh3.webp(base + ".webp")
	var height_bytes := Mesh3.read_packed(base + ".height", 4 * HEIGHT_SIDE * HEIGHT_SIDE)
	var raw := Mesh3.read_packed(base + ".t3", Mesh3.PAYLOAD_HEADER_BYTES + n.triangles * Mesh3.GODOT_TRIANGLE_BYTES)
	if image == null or height_bytes.size() != 4 * HEIGHT_SIDE * HEIGHT_SIDE:
		return
	var ranges := Mesh3.payload_ranges(raw)
	if ranges.is_empty():
		return
	# BC7 roots keep their full 1040 px: a quarter of RGBA8's bytes, so the
	# same memory as the old 520 px roots.
	if not _bc7:
		if n.level == 0:
			image.resize(ROOT_TEXTURE, ROOT_TEXTURE, Image.INTERPOLATE_BILINEAR)
		image.generate_mipmaps()
	var heights := height_bytes.to_float32_array()
	var surfaces := []
	var body := raw.slice(Mesh3.PAYLOAD_HEADER_BYTES)
	for i in 3:
		var r: Array = ranges[1][i]
		surfaces.append(Mesh3.blocks_godot(body, ranges[0], r[0], r[1]) if r[1] > 0 else [])
	var step := n.size / float(HEIGHT_SIDE - 1)
	# Trees and props are optional: a missing or unreadable .scenery costs
	# the node its plants, never its buildings or ground.
	var scenery := []
	if n.scenery_count > 0:
		var records := Mesh3.read_packed(base + ".scenery", n.scenery_count * Scenery.STRIDE)
		if records.size() == n.scenery_count * Scenery.STRIDE:
			scenery = Scenery.decode(records)
		if scenery.is_empty():
			push_warning("Could not read trees and props for island node %s." % n.id)
	elif n.level == 1:
		# Only detail nodes carry plants. A level-1 node draws its children's,
		# so trees no longer pop in all at once when the detail arrives.
		var parts := []
		var offsets := []
		for c in n.children:
			if c.scenery_count == 0:
				continue
			var records := Mesh3.read_packed(_dir.path_join(c.id) + ".scenery", c.scenery_count * Scenery.STRIDE)
			if records.size() == c.scenery_count * Scenery.STRIDE:
				parts.append(Scenery.decode(records))
				offsets.append(c.corner - n.corner)
		if not parts.is_empty():
			scenery = Scenery.merge(parts, offsets)
	n.heights = heights
	n.decoded = {
		"image": image,
		"ground": _with_skirt(Mesh3.terrain(heights, HEIGHT_SIDE, HEIGHT_SIDE, step, 8.0 / 1040.0), SKIRT_M[n.level]),
		"surfaces": surfaces,
		"scenery": scenery,
	}


## A curtain hanging from the ground's rim hides cracks against a coarser
## neighbour's terrain.
static func _with_skirt(arrays: Array, depth: float) -> Array:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var s := HEIGHT_SIDE
	var rim := PackedInt32Array()
	for x in s - 1:
		rim.append(x)
	for y in s - 1:
		rim.append(y * s + s - 1)
	for x in range(s - 1, 0, -1):
		rim.append((s - 1) * s + x)
	for y in range(s - 1, 0, -1):
		rim.append(y * s)
	var first := vertices.size()
	for i in rim:
		vertices.append(vertices[i] - Vector3(0.0, depth, 0.0))
		normals.append(normals[i])
		uv.append(uv[i])
	for k in rim.size():
		var a := rim[k]
		var b := rim[(k + 1) % rim.size()]
		var a2 := first + k
		var b2 := first + (k + 1) % rim.size()
		# Both windings: back-face culling hid a one-sided curtain whenever the
		# view looked at the crack from the coarser side.
		indices.append_array([a, b, a2, b, b2, a2, a, a2, b, b, a2, b2])
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays


## Main thread: decoded arrays to scene nodes, within a frame budget.
func _upload() -> void:
	var start := Time.get_ticks_usec()
	_upload_queue.sort_custom(func(a: QNode, b: QNode) -> bool: return a.level < b.level)
	var budget := LOADING_UPLOAD_USEC if loading() else UPLOAD_BUDGET_USEC
	while not _upload_queue.is_empty() and Time.get_ticks_usec() - start < budget:
		var n: QNode = _upload_queue.pop_front()
		if n.state != 2:
			continue
		n.body = Node3D.new()
		n.body.name = "node_" + n.id
		n.body.position = Vector3(n.corner.x, 0.0, n.corner.y)
		n.body.visible = false
		n.ground = ShaderMaterial.new()
		n.ground.shader = GroundShader
		n.ground.set_shader_parameter("ground", ImageTexture.create_from_image(n.decoded.image))
		n.ground.set_shader_parameter("deep_water", _deep)
		n.ground.set_shader_parameter("ocean", _ocean)
		n.ground.set_shader_parameter("night", _night)
		var ground_mesh := ArrayMesh.new()
		ground_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, n.decoded.ground)
		var ground := MeshInstance3D.new()
		ground.mesh = ground_mesh
		ground.material_override = n.ground
		n.body.add_child(ground)
		n.meshes = [ground]
		n.shown = 1.0
		var payload := ArrayMesh.new()
		for i in 3:
			var arrays: Array = n.decoded.surfaces[i]
			if arrays.is_empty():
				continue
			payload.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh3.GODOT_FLAGS)
			payload.surface_set_material(payload.get_surface_count() - 1, _materials[i])
		if payload.get_surface_count() > 0:
			var blocks := MeshInstance3D.new()
			blocks.mesh = payload
			n.body.add_child(blocks)
			n.meshes.append(blocks)
		var scenery: Array = n.decoded.get("scenery", [])
		if not scenery.is_empty():
			# A child of the body: it shows, hides and cross-fades with the node.
			n.scenery = Node3D.new()
			n.scenery.name = "scenery"
			n.body.add_child(n.scenery)
			n.foliage_lod = Scenery.Foliage.FAR
			n.foliage_density = 1.0
			_scenery.attach(scenery, n.scenery, _full_canopy, n.foliage_lod)
			for child in n.scenery.get_children():
				n.meshes.append(child as GeometryInstance3D)
			_foliage_key = ""
		add_child(n.body)
		n.decoded = {}
		n.state = 3
		n.used = _frame
		resident_nodes += 1
		resident_triangles += n.triangles


## Drop least recently drawn non-root nodes past the residency budget.
func _evict() -> void:
	var tri_cap := RESIDENT_TRIANGLES + _pinned_triangles
	var node_cap := RESIDENT_NODES + _pinned_total
	if resident_triangles <= tri_cap and resident_nodes <= node_cap:
		return
	var spare: Array[QNode] = []
	for n in _all:
		if n.state == 3 and n.level > 0 and not n.drawn and not n.wanted and not n.leaving and not n.prefetch and not n.pinned:
			spare.append(n)
	spare.sort_custom(func(a: QNode, b: QNode) -> bool: return a.used < b.used)
	for n in spare:
		if resident_triangles <= tri_cap and resident_nodes <= node_cap:
			return
		n.body.queue_free()
		n.body = null
		n.scenery = null
		n.meshes = []
		n.ground = null
		n.heights = PackedFloat32Array()
		n.state = 0
		resident_nodes -= 1
		resident_triangles -= n.triangles


## Terrain height under a local east/south point, from the finest resident node.
func ground_height(point: Vector2) -> float:
	var best: QNode
	for n in _all:
		if n.state == 3 and n.heights.size() == HEIGHT_SIDE * HEIGHT_SIDE and (best == null or n.level > best.level):
			var local := point - n.corner
			if local.x >= 0.0 and local.y >= 0.0 and local.x <= n.size and local.y <= n.size:
				best = n
	if best == null:
		return 0.0
	var f := (point - best.corner) / best.size * float(HEIGHT_SIDE - 1)
	var x := clampi(int(f.x), 0, HEIGHT_SIDE - 2)
	var y := clampi(int(f.y), 0, HEIGHT_SIDE - 2)
	var t := f - Vector2(x, y)
	var h := best.heights
	var top := lerpf(h[y * HEIGHT_SIDE + x], h[y * HEIGHT_SIDE + x + 1], t.x)
	var bottom := lerpf(h[(y + 1) * HEIGHT_SIDE + x], h[(y + 1) * HEIGHT_SIDE + x + 1], t.x)
	return lerpf(top, bottom, t.y)


## Plants' level of detail by the node's on-screen scale, as the old stream
## chose it per tile; sticky levels need a clear change to switch back.
func _foliage_lod(ppm: float, current: int, sticky := true) -> int:
	var up := FOLIAGE_HYSTERESIS if sticky else 1.0
	var close := FOLIAGE_CLOSE_PPM * (1.0 / up if current == Scenery.Foliage.CLOSE else up)
	var mid := FOLIAGE_MID_PPM * (1.0 / up if current <= Scenery.Foliage.MID else up)
	if ppm >= close:
		return Scenery.Foliage.CLOSE
	return Scenery.Foliage.MID if ppm >= mid else Scenery.Foliage.FAR


## Levels of detail for the drawn nodes' plants under one triangle budget:
## over it, the farthest nodes step down first; then every far node thins
## by one shared fraction that eases over time, so arrivals and leavers
## never halve a single tile's trees at once or leave a tile bare.
func _update_foliage(camera: Camera3D, view_h: float, full: bool) -> void:
	var full_changed := full != _full_canopy
	_full_canopy = full
	var now := Time.get_ticks_msec()
	var dt := clampf(float(now - _foliage_ms) / 1000.0, 0.0, 0.25)
	_foliage_ms = now
	_scenery.step(dt)
	var nodes: Array[QNode] = []
	for n in _drawn:
		if n.scenery != null:
			nodes.append(n)
	for n in _leaving:
		if n.scenery != null and not nodes.has(n):
			nodes.append(n)
	if nodes.is_empty():
		return
	var desired := {}
	var ppm := {}
	var key := str(full)
	for n in nodes:
		ppm[n] = _pixels_per_metre(n, camera, view_h)
		desired[n] = _foliage_lod(float(ppm[n]), n.foliage_lod)
		key += "|%s:%d" % [n.id, int(desired[n])]
	var relevel := key != _foliage_key or full_changed
	if relevel:
		_foliage_key = key
		var total := 0
		for n in nodes:
			total += _scenery.foliage_triangles_for(n.scenery, int(desired[n]), full, 1.0)
		var farthest := nodes.duplicate()
		farthest.sort_custom(func(a: QNode, b: QNode) -> bool: return float(ppm[a]) < float(ppm[b]))
		for n: QNode in farthest:
			if total <= FOLIAGE_TRIANGLE_BUDGET:
				break
			var lod: int = desired[n]
			if lod < Scenery.Foliage.FAR:
				desired[n] = Scenery.Foliage.FAR
				total -= _scenery.foliage_triangles_for(n.scenery, lod, full, 1.0) \
					- _scenery.foliage_triangles_for(n.scenery, Scenery.Foliage.FAR, full, 1.0)
		var far := 0
		for n in nodes:
			if int(desired[n]) == Scenery.Foliage.FAR:
				far += _scenery.foliage_triangles_for(n.scenery, Scenery.Foliage.FAR, full, 1.0)
		_far_target = 1.0 if far == 0 else clampf(float(FOLIAGE_TRIANGLE_BUDGET - (total - far)) / float(far), FOLIAGE_MIN_DENSITY, 1.0)
	var eased := move_toward(_far_density, _far_target, FOLIAGE_EASE_PER_S * dt)
	var thin := absf(eased - _far_density) > 0.0
	_far_density = eased
	if not relevel and not thin:
		return
	for n in nodes:
		var lod: int = desired[n] if relevel else n.foliage_lod
		var den := _far_density if lod == Scenery.Foliage.FAR else 1.0
		if lod != n.foliage_lod or absf(den - n.foliage_density) > 0.004 or full_changed:
			n.foliage_lod = lod
			n.foliage_density = den
			_scenery.apply_lod(n.scenery, lod, full, den)


## Vegetation triangles the drawn nodes put on screen, and nodes per level
## of detail (close, mid, far); read by probes like the old stream's.
func foliage_stats() -> Array:
	var triangles := 0
	var levels := [0, 0, 0]
	for n in _drawn:
		if n.scenery == null:
			continue
		triangles += _scenery.foliage_triangles(n.scenery)
		levels[n.foliage_lod] += 1
	return [triangles, levels]


func drawn_levels() -> Array:
	var counts := [0, 0, 0]
	for n in _drawn:
		counts[n.level] += 1
	return counts


func busy() -> bool:
	if _jobs > 0 or not _upload_queue.is_empty() or not _leaving.is_empty():
		return true
	for n in _drawn:
		if n.fade < 1.0:
			return true
	for n in _all:
		if n.wanted and n.state != 3:
			return true
	return false


func _exit_tree() -> void:
	for n in _all:
		if n.task >= 0:
			WorkerThreadPool.wait_for_task_completion(n.task)
			n.task = -1
