## Generates one small mesh per placement class and instances it by tile.
## Vegetation (palms, coastal thicket, broadleaf, conifers, scrub) comes from
## map3d_foliage.gd: stand-ins built from the real plants, three levels of detail.
extends RefCounted

const Foliage := preload("res://app/map3d_foliage.gd")
const STRIDE := 28
## Placement kinds the tile format knows; the low byte of each kind word.
const TYPES := 19
## Prop mesh slots (see prop_slot); vegetation forms follow them.
const PROPS := 17
## Kinds appended after the two vegetation kinds (15 coastal thicket, 16 scrub).
const KIND_HYDRANT := 17
const KIND_DEBRIS := 18
const SLOTS := PROPS + Foliage.FORMS
const FOLIAGE_META := "foliage_form"
const BARK := Color("#625c4c")
const LEAF := Color("#698857")
const FIR := Color("#55775b")
const PALM := Color("#789459")
const METAL := Color("#7d8b8b")
const WOOD := Color("#9b8061")
const HYDRANT := Color("#a4604f")
const DRIFTWOOD := Color("#a59c8a")

## Level cross-fade from the island quadtree, the same dither as its
## buildings and ground (map3d_blocks.gdshader): positive draws the arriving
## pattern, negative its complement. The default 1.0 draws everything, so the
## old tile stream, which never sets it, is unchanged.
const FADE := """
instance uniform float fade = 1.0;
float level_dither(vec2 frag) {
	return fract(52.9829189 * fract(dot(frag, vec2(0.06711056, 0.00583715))));
}
"""
const FADE_DISCARD := """
	float level_d = level_dither(FRAGCOORD.xy);
	if (fade < 0.0 ? level_d < 1.0 + fade : level_d >= fade) {
		discard;
	}
"""
## Props: vertex colour (times the instance shade) as sRGB albedo, as the
## StandardMaterial3D they used before, plus the cross-fade.
const PROP_SHADER := """
shader_type spatial;
render_mode specular_disabled;
""" + FADE + """
void fragment() {
""" + FADE_DISCARD + """
	vec3 c = COLOR.rgb;
	ALBEDO = mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
	ROUGHNESS = 1.0;
}
"""

const LAMP_SHADER := """
shader_type spatial;
render_mode specular_disabled;
uniform float night = 0.0;
""" + FADE + """
void fragment() {
""" + FADE_DISCARD + """
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 1.0;
	EMISSION = vec3(0.87, 0.84, 0.71) * (1.0 - COLOR.a) * night * 1.65;
}
"""

var _meshes: Array[ArrayMesh] = []
var _lamp: ShaderMaterial
var _night := 0.0
var _foliage := Foliage.new()


func set_night(night: float) -> void:
	_night = night
	if _lamp == null:
		return
	_lamp.set_shader_parameter("night", night)


## Builds the leaf atlas and foliage meshes ahead of the first tile.
func prepare() -> void:
	_foliage.mesh(0, Foliage.CLOSE)


## Renders the far plants' card atlas under `parent` (a few frames).
func capture_cards(parent: Node) -> void:
	_foliage.capture(parent)


## The buffer is built on the streaming worker. MultiMesh expects three
## rows of a 3x4 transform, followed by the instance's RGBA multiplier for
## props, or the species tint (custom data) for vegetation.
## Mesh slot of a prop kind; -1 for the vegetation kinds, which draw forms.
static func prop_slot(kind: int) -> int:
	if kind < 15:
		return kind
	if kind == KIND_HYDRANT or kind == KIND_DEBRIS:
		return kind - 2
	return -1


static func decode(raw: PackedByteArray) -> Array:
	var groups := []
	var surplus := []
	var seen := []
	for slot in SLOTS:
		groups.append(PackedFloat32Array())
		surplus.append(PackedFloat32Array())
		seen.append({})
	for at in range(0, raw.size(), STRIDE):
		var word := raw.decode_u32(at + 24)
		var kind := word & 0xFF
		var species := (word >> 8) & 0xFF
		if kind >= TYPES:
			return []
		var pos := Vector3(raw.decode_float(at), raw.decode_float(at + 4), raw.decode_float(at + 8))
		var width := raw.decode_float(at + 12)
		var height := raw.decode_float(at + 16)
		var yaw := raw.decode_float(at + 20)
		var transform := Basis(Vector3.UP, yaw).scaled(Vector3(width, height, width))
		var plant := Foliage.form(kind, species)
		var slot := prop_slot(kind) if plant < 0 else PROPS + plant
		if slot < 0:
			continue
		var color := Color.WHITE
		if plant >= 0:
			color = Foliage.tint(kind, species, pos)
		else:
			var shade := 0.88 + 0.12 * absf(sin(pos.x * 1.91 + pos.z * 5.73))
			color = Color(shade, shade, shade, 1.0)
		var record := PackedFloat32Array([
			transform.x.x, transform.y.x, transform.z.x, pos.x,
			transform.x.y, transform.y.y, transform.z.y, pos.y,
			transform.x.z, transform.y.z, transform.z.z, pos.z,
			color.r, color.g, color.b, color.a,
		])
		if plant >= 0:
			var spacing := Foliage.thin_spacing(plant)
			var cell := Vector2i(floori(pos.x / spacing), floori(pos.z / spacing))
			if seen[slot].has(cell):
				surplus[slot].append_array(record)
				continue
			seen[slot][cell] = true
		groups[slot].append_array(record)
	var counts := PackedInt32Array()
	for slot in SLOTS:
		counts.append(groups[slot].size() / 16)
		groups[slot] = _spread(groups[slot])
		groups[slot].append_array(surplus[slot])
	return [groups, counts]


## Joins decoded tiles into one tile's records, each moved by its offset
## (metres east/south), keeping every tile's own tint and thinning: a
## coarse node then draws exactly the plants its detail children will.
static func merge(parts: Array, offsets: Array) -> Array:
	var groups := []
	var surplus := []
	var counts := PackedInt32Array()
	for slot in SLOTS:
		groups.append(PackedFloat32Array())
		surplus.append(PackedFloat32Array())
		counts.append(0)
	for p in parts.size():
		var part: Array = parts[p]
		if part.is_empty():
			continue
		var offset: Vector2 = offsets[p]
		for slot in SLOTS:
			var buffer: PackedFloat32Array = part[0][slot]
			var thinned: int = part[1][slot]
			for i in buffer.size() / 16:
				buffer[i * 16 + 3] += offset.x
				buffer[i * 16 + 11] += offset.y
			groups[slot].append_array(buffer.slice(0, thinned * 16))
			surplus[slot].append_array(buffer.slice(thinned * 16))
			counts[slot] += thinned
	for slot in SLOTS:
		groups[slot] = _spread(groups[slot])
		groups[slot].append_array(surplus[slot])
	return [groups, counts]


## Reorders one slot's thinned (canopy) records by a position hash, so
## drawing only a prefix of them — the even thinning the stream applies
## under its vegetation triangle budget — removes plants evenly across the
## whole tile instead of clearing one corner of it.
static func _spread(buffer: PackedFloat32Array) -> PackedFloat32Array:
	var count := buffer.size() / 16
	if count < 2:
		return buffer
	var order: Array = []
	order.resize(count)
	for i in count:
		var key := (int(buffer[i * 16 + 3] * 4.0) * 73856093) ^ (int(buffer[i * 16 + 11] * 4.0) * 19349663) ^ (i * 83492791)
		order[i] = [key, i]
	order.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
	var shuffled := PackedFloat32Array()
	shuffled.resize(buffer.size())
	for at in count:
		var from: int = order[at][1]
		for f in 16:
			shuffled[at * 16 + f] = buffer[from * 16 + f]
	return shuffled


static func _visible(lod: int, detail: bool, thinned: int, total: int, density := 1.0) -> int:
	# Far plants are two-triangle cards, so a far tile shows every plant;
	# only the canopy subset of the real models is ever thinned.
	if lod == Foliage.FAR:
		return -1 if density >= 1.0 else clampi(int(float(total) * density), 0, total)
	if density < 1.0:
		return clampi(int(float(thinned) * density), 0, total)
	if lod == Foliage.CLOSE or (lod == Foliage.MID and detail) or thinned >= total:
		return -1
	return thinned


func attach(data: Array, parent: Node3D, detail: bool, lod := Foliage.MID, density := 1.0) -> void:
	if data.is_empty():
		return
	var groups: Array = data[0]
	var counts: PackedInt32Array = data[1]
	for slot in groups.size():
		var buffer: PackedFloat32Array = groups[slot]
		if buffer.is_empty():
			continue
		var instances := MultiMesh.new()
		instances.transform_format = MultiMesh.TRANSFORM_3D
		var node := MultiMeshInstance3D.new()
		if slot >= PROPS:
			instances.use_custom_data = true
			instances.mesh = _foliage.mesh(slot - PROPS, Foliage.MID if lod == Foliage.FAR else lod)
			node.set_meta(FOLIAGE_META, slot - PROPS)
			node.set_meta("canopy_count", counts[slot])
			node.set_meta("lod", lod)
			node.set_meta("density", density)
		else:
			if _meshes.is_empty():
				_build_meshes()
			instances.use_colors = true
			instances.mesh = _meshes[slot]
		instances.instance_count = buffer.size() / 16
		instances.buffer = buffer
		node.multimesh = instances
		if slot != 5:
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(node)
		if slot >= PROPS:
			# The same plants as cards, drawn instead of the real ones far away.
			var cards := MultiMesh.new()
			cards.transform_format = MultiMesh.TRANSFORM_3D
			cards.use_custom_data = true
			cards.mesh = _foliage.card(slot - PROPS)
			cards.instance_count = instances.instance_count
			cards.buffer = buffer
			var card := MultiMeshInstance3D.new()
			card.multimesh = cards
			card.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.set_meta("card", card)
			parent.add_child(card)
			_show_level(node, lod, detail, density)
			node.visible = lod != Foliage.FAR
			card.visible = lod == Foliage.FAR


## Instance counts for a plant node pair at a level and density: the real
## plants at their level, the cards as many as the far level draws.
func _show_level(node: MultiMeshInstance3D, lod: int, detail: bool, density: float) -> void:
	var card: MultiMeshInstance3D = node.get_meta("card")
	var canopy := int(node.get_meta("canopy_count"))
	var total := node.multimesh.instance_count
	if lod != Foliage.FAR:
		node.multimesh.visible_instance_count = _visible(lod, detail, canopy, total, density)
	var far := _visible(Foliage.FAR, detail, canopy, total, density)
	card.multimesh.visible_instance_count = far


## Seconds a tile's plants take to dither between real models and cards.
const CARD_BLEND_S := 0.4
## Pairs mid-swap: [incoming, outgoing, progress 0..1].
var _blends := {}


## Advances the real <-> card swaps; outgoing nodes hide once fully faded.
func step(dt: float) -> void:
	for key in _blends.keys():
		var blend: Array = _blends[key]
		var incoming: MultiMeshInstance3D = blend[0]
		var outgoing: MultiMeshInstance3D = blend[1]
		if not is_instance_valid(incoming) or not is_instance_valid(outgoing):
			_blends.erase(key)
			continue
		var t := minf(1.0, float(blend[2]) + dt / CARD_BLEND_S)
		blend[2] = t
		if t >= 1.0:
			outgoing.visible = false
			outgoing.set_instance_shader_parameter("card_fade", 1.0)
			incoming.set_instance_shader_parameter("card_fade", 1.0)
			_blends.erase(key)
		else:
			# Complementary dithers: the incoming draws where the outgoing no longer does.
			incoming.set_instance_shader_parameter("card_fade", maxf(t, 0.000001))
			outgoing.set_instance_shader_parameter("card_fade", minf(t - 1.0, -0.000001))


## Swaps every vegetation MultiMesh under a tile to another level of detail.
## Density below 1 draws only that fraction of the tile's thinned plants,
## spread evenly over the tile by decode's record order. Crossing to or
## from the far level dithers between the real plants and their cards.
func apply_lod(parent: Node3D, lod: int, detail: bool, density := 1.0) -> void:
	for child in parent.get_children():
		var node := child as MultiMeshInstance3D
		if node == null or not node.has_meta(FOLIAGE_META):
			continue
		var old := int(node.get_meta("lod"))
		if lod != Foliage.FAR and old != lod:
			node.multimesh.mesh = _foliage.mesh(int(node.get_meta(FOLIAGE_META)), lod)
		node.set_meta("lod", lod)
		node.set_meta("density", density)
		_show_level(node, lod, detail, density)
		if (old == Foliage.FAR) == (lod == Foliage.FAR):
			continue
		var card: MultiMeshInstance3D = node.get_meta("card")
		var incoming: MultiMeshInstance3D = card if lod == Foliage.FAR else node
		var outgoing: MultiMeshInstance3D = node if lod == Foliage.FAR else card
		var key := node.get_instance_id()
		var t := 0.0
		if _blends.has(key):
			t = 1.0 - float(_blends[key][2])
		_blends[key] = [incoming, outgoing, t]
		incoming.visible = true
		outgoing.visible = true
		step(0.0)


## Vegetation triangles drawn under a tile at its current level of detail.
func foliage_triangles(parent: Node3D) -> int:
	var total := 0
	for child in parent.get_children():
		var node := child as MultiMeshInstance3D
		if node == null or not node.has_meta(FOLIAGE_META):
			continue
		var slot := int(node.get_meta(FOLIAGE_META))
		# A real node keeps its mid model while it fades out to the cards.
		var real_lod := mini(int(node.get_meta("lod")), Foliage.MID)
		for pair in [[node, real_lod], [node.get_meta("card"), Foliage.FAR]]:
			var shown_node: MultiMeshInstance3D = pair[0]
			if not shown_node.visible:
				continue
			var instances := shown_node.multimesh
			var shown := instances.instance_count if instances.visible_instance_count < 0 else instances.visible_instance_count
			total += shown * _foliage.triangles(slot, pair[1])
	return total


## Vegetation triangles a tile would draw at a given level and density,
## without changing anything: the stream's budget works from this.
func foliage_triangles_for(parent: Node3D, lod: int, detail: bool, density: float) -> int:
	var total := 0
	for child in parent.get_children():
		var node := child as MultiMeshInstance3D
		if node == null or not node.has_meta(FOLIAGE_META):
			continue
		var instances := node.multimesh
		var shown := _visible(lod, detail, int(node.get_meta("canopy_count")), instances.instance_count, density)
		if shown < 0:
			shown = instances.instance_count
		total += shown * _foliage.triangles(int(node.get_meta(FOLIAGE_META)), lod)
	return total


func _build_meshes() -> void:
	var material := _shader_material(PROP_SHADER)
	_lamp = _shader_material(LAMP_SHADER)
	set_night(_night)
	for slot in PROPS:
		var mesh := SurfaceTool.new()
		mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
		mesh.set_material(_lamp if slot == 4 else material)
		match slot:
			0: _palm(mesh)
			1: _broadleaf(mesh)
			2: _conifer(mesh)
			3: _bench(mesh)
			4: _streetlight(mesh)
			5: _pylon(mesh)
			6: _sign(mesh, false)
			7: _sign(mesh, true)
			8: _bollard(mesh)
			9: _parasol(mesh)
			10: _cabinet(mesh)
			11: _container(mesh)
			12: _lifeguard(mesh)
			13: _planter(mesh)
			14: _signal(mesh)
			15: _hydrant(mesh)
			16: _debris(mesh)
		mesh.generate_normals()
		mesh.index()
		_meshes.append(mesh.commit())


static func _shader_material(code: String) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = code
	var material := ShaderMaterial.new()
	material.shader = shader
	return material


static func _piece(mesh: SurfaceTool, primitive: PrimitiveMesh, transform: Transform3D, tint: Color) -> void:
	var arrays := primitive.get_mesh_arrays()
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for index in indices:
		mesh.set_color(tint)
		mesh.set_smooth_group(-1)
		mesh.add_vertex(transform * points[index])


static func _box(mesh: SurfaceTool, center: Vector3, size: Vector3, tint: Color) -> void:
	var box := BoxMesh.new()
	box.size = size
	_piece(mesh, box, Transform3D(Basis.IDENTITY, center), tint)


static func _beam(mesh: SurfaceTool, a: Vector3, b: Vector3, radius: float, tint: Color, top_ratio := 1.0) -> void:
	var axis := (b - a).normalized()
	var tangent := (Vector3.RIGHT if absf(axis.x) < 0.8 else Vector3.FORWARD).cross(axis).normalized()
	var cylinder := CylinderMesh.new()
	cylinder.radial_segments = 5
	cylinder.rings = 0
	cylinder.height = a.distance_to(b)
	cylinder.top_radius = radius * top_ratio
	cylinder.bottom_radius = radius
	_piece(mesh, cylinder, Transform3D(Basis(tangent, axis, tangent.cross(axis)), (a + b) * 0.5), tint)


static func _crown(mesh: SurfaceTool, center: Vector3, scale: Vector3, tint: Color) -> void:
	var crown := SphereMesh.new()
	crown.radial_segments = 6
	crown.rings = 1
	_piece(mesh, crown, Transform3D(Basis.IDENTITY.scaled(scale), center), tint)


static func _palm(mesh: SurfaceTool) -> void:
	var knee := Vector3(-0.055, 0.54, 0.015)
	var top := Vector3(0.04, 0.94, 0.0)
	_beam(mesh, Vector3.ZERO, knee, 0.039, BARK, 0.83)
	_beam(mesh, knee, top, 0.032, BARK.lightened(0.10), 0.64)
	for i in 8:
		var direction := Vector3(cos(i * TAU / 8.0), 0.0, sin(i * TAU / 8.0))
		var side := direction.cross(Vector3.UP) * 0.094
		var bend := top + direction * 0.25 + Vector3.UP * (0.03 + 0.025 * sin(float(i)))
		var tip := top + direction * (0.44 + 0.05 * cos(i * 2.2)) - Vector3.UP * (0.10 + 0.035 * cos(float(i)))
		_frond(mesh, [top, bend + side, bend, bend - side, tip], PALM.darkened(0.14 * absf(sin(float(i)))))


static func _frond(mesh: SurfaceTool, points: Array[Vector3], tint: Color) -> void:
	for f in [[0, 2, 1], [0, 3, 2], [2, 4, 1], [3, 4, 2]]:
		for index in f:
			mesh.set_color(tint)
			mesh.set_smooth_group(-1)
			mesh.add_vertex(points[index])


static func _broadleaf(mesh: SurfaceTool) -> void:
	_beam(mesh, Vector3.ZERO, Vector3(0.0, 0.66, 0.0), 0.029, BARK, 0.65)
	_crown(mesh, Vector3(-0.08, 0.74, -0.045), Vector3(0.89, 0.38, 0.83), LEAF)
	_crown(mesh, Vector3(0.21, 0.66, 0.08), Vector3(0.55, 0.24, 0.59), LEAF.darkened(0.08))


static func _conifer(mesh: SurfaceTool) -> void:
	_beam(mesh, Vector3.ZERO, Vector3(0.0, 0.74, 0.0), 0.028, BARK, 0.65)
	for i in 3:
		var cone := CylinderMesh.new()
		cone.radial_segments = 7
		cone.rings = 0
		cone.top_radius = 0.058 - 0.021 * i
		cone.bottom_radius = 0.47 - 0.105 * i
		cone.height = 0.37
		_piece(mesh, cone, Transform3D(Basis(Vector3.UP, float(i)), Vector3(0.0, 0.44 + 0.175 * i, 0.0)), FIR.lightened(0.06 * i))


static func _bench(mesh: SurfaceTool) -> void:
	for x in [-0.33, 0.33]:
		_box(mesh, Vector3(x, 0.25, 0.0), Vector3(0.07, 0.5, 0.20), METAL)
		_box(mesh, Vector3(x, 0.68, -0.095), Vector3(0.045, 0.55, 0.045), METAL)
	_box(mesh, Vector3(0.0, 0.52, 0.0), Vector3(0.94, 0.10, 0.23), WOOD)
	_box(mesh, Vector3(0.0, 0.83, -0.10), Vector3(0.94, 0.20, 0.055), WOOD)


static func _streetlight(mesh: SurfaceTool) -> void:
	_beam(mesh, Vector3.ZERO, Vector3(0.0, 0.91, 0.0), 0.048, METAL, 0.7)
	_beam(mesh, Vector3(0.0, 0.90, 0.0), Vector3(0.41, 0.99, 0.0), 0.025, METAL)
	var lens := METAL.lightened(0.21)
	lens.a = 0.16
	_box(mesh, Vector3(0.44, 0.98, 0.0), Vector3(0.16, 0.035, 0.10), lens)


static func _pylon(mesh: SurfaceTool) -> void:
	for x in [-1.0, 1.0]:
		for z in [-1.0, 1.0]:
			var base := Vector3(x * 0.24, 0.0, z * 0.24)
			var knee := Vector3(x * 0.075, 0.41, z * 0.075)
			_beam(mesh, base, knee, 0.011, METAL)
			_beam(mesh, knee, Vector3(x * 0.06, 0.96, z * 0.06), 0.009, METAL)
			_beam(mesh, base, Vector3(-knee.x, knee.y, knee.z), 0.007, METAL)
			for i in 3:
				var y := 0.42 + i * 0.177
				_beam(mesh, Vector3(x * 0.07, y, z * 0.07), Vector3(-x * 0.07, y + 0.17, z * 0.07), 0.007, METAL)
		for y in [0.56, 0.73, 0.90]:
			var end := Vector3(x * 0.49, y, 0.0)
			_beam(mesh, Vector3(0.0, y, 0.0), end, 0.009, METAL)
			_beam(mesh, Vector3(0.0, y + 0.075, 0.0), end, 0.008, METAL)


static func _sign(mesh: SurfaceTool, stop: bool) -> void:
	_beam(mesh, Vector3.ZERO, Vector3(0.0, 0.94, 0.0), 0.035, METAL)
	if stop:
		var plate := CylinderMesh.new()
		plate.radial_segments = 8
		plate.rings = 0
		plate.top_radius = 0.43
		plate.bottom_radius = 0.43
		plate.height = 0.06
		var scale := Basis.IDENTITY.scaled(Vector3(1.0, 1.0, 0.32))
		_piece(mesh, plate, Transform3D(Basis(Vector3.RIGHT, PI * 0.5) * scale, Vector3(0.0, 0.83, 0.045)), Color("#b74c45"))
	else:
		_box(mesh, Vector3(0.0, 0.82, 0.045), Vector3(0.8, 0.27, 0.05), Color("#dedfd0"))
		for x in [-0.19, 0.045]:
			_box(mesh, Vector3(x, 0.82, 0.075), Vector3(0.15, 0.027, 0.013), Color("#6c7977"))


static func _bollard(mesh: SurfaceTool) -> void:
	_beam(mesh, Vector3.ZERO, Vector3(0.0, 0.93, 0.0), 0.42, METAL.darkened(0.17), 0.86)
	_beam(mesh, Vector3(0.0, 0.68, 0.0), Vector3(0.0, 0.78, 0.0), 0.40, Color("#cebea0"))


static func _parasol(mesh: SurfaceTool) -> void:
	_beam(mesh, Vector3.ZERO, Vector3(0.0, 0.92, 0.0), 0.016, WOOD)
	var canvas := CylinderMesh.new()
	canvas.radial_segments = 8
	canvas.rings = 0
	canvas.top_radius = 0.029
	canvas.bottom_radius = 0.47
	canvas.height = 0.19
	_piece(mesh, canvas, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.87, 0.0)), Color("#c6a792"))
	var scallop := CylinderMesh.new()
	scallop.radial_segments = 8
	scallop.rings = 0
	scallop.top_radius = 0.47
	scallop.bottom_radius = 0.44
	scallop.height = 0.063
	_piece(mesh, scallop, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.745, 0.0)), Color("#e0cfc0"))


static func _cabinet(mesh: SurfaceTool) -> void:
	_box(mesh, Vector3(0.0, 0.43, 0.0), Vector3(0.8, 0.82, 0.56), Color("#78837c"))
	_box(mesh, Vector3(0.0, 0.86, 0.0), Vector3(0.87, 0.09, 0.61), Color("#a1aaa0"))


static func _container(mesh: SurfaceTool) -> void:
	_box(mesh, Vector3(0.0, 0.48, 0.0), Vector3(1.0, 0.94, 0.23), Color("#8e6758"))
	_box(mesh, Vector3(0.0, 0.94, 0.0), Vector3(1.0, 0.08, 0.25), Color("#a27c69"))
	for i in 9:
		for z in [-0.116, 0.116]:
			_box(mesh, Vector3(-0.45 + 0.1125 * i, 0.48, z), Vector3(0.020, 0.84, 0.013), Color("#a78170"))


static func _lifeguard(mesh: SurfaceTool) -> void:
	for x in [-0.30, 0.30]:
		for z in [-0.23, 0.23]:
			_box(mesh, Vector3(x, 0.25, z), Vector3(0.032, 0.50, 0.032), WOOD)
	_box(mesh, Vector3(0.0, 0.52, 0.0), Vector3(0.81, 0.08, 0.68), Color("#ceba9d"))
	_box(mesh, Vector3(-0.04, 0.72, -0.10), Vector3(0.55, 0.36, 0.45), Color("#9cb3ad"))
	_box(mesh, Vector3(-0.04, 0.94, -0.10), Vector3(0.67, 0.10, 0.56), Color("#d9c7ad"))
	_box(mesh, Vector3(-0.04, 0.75, 0.136), Vector3(0.38, 0.13, 0.03), Color("#556969"))
	for i in 5:
		_box(mesh, Vector3(0.24, 0.1 + i * 0.081, 0.47 - i * 0.067), Vector3(0.16, 0.057, 0.091), WOOD)


static func _planter(mesh: SurfaceTool) -> void:
	_beam(mesh, Vector3.ZERO, Vector3(0.0, 0.33, 0.0), 0.29, Color("#b08d77"), 1.30)
	_crown(mesh, Vector3(0.0, 0.65, 0.0), Vector3(0.86, 0.62, 0.81), LEAF)


static func _hydrant(mesh: SurfaceTool) -> void:
	_beam(mesh, Vector3.ZERO, Vector3(0.0, 0.78, 0.0), 0.32, HYDRANT, 0.92)
	_beam(mesh, Vector3(0.0, 0.78, 0.0), Vector3(0.0, 0.96, 0.0), 0.30, HYDRANT.darkened(0.12), 0.45)
	_beam(mesh, Vector3(-0.5, 0.55, 0.0), Vector3(0.5, 0.55, 0.0), 0.12, METAL)


## A log lying along x: driftwood or a fallen palm trunk. Its length is the
## record's width and its girth the record's height; it is thin across.
static func _debris(mesh: SurfaceTool) -> void:
	var trunk := CylinderMesh.new()
	trunk.radial_segments = 6
	trunk.rings = 0
	trunk.height = 1.0
	trunk.top_radius = 0.42
	trunk.bottom_radius = 0.5
	var lying := Basis(Vector3(0.0, -1.0, 0.0), Vector3(1.0, 0.0, 0.0), Vector3(0.0, 0.0, 0.04))
	_piece(mesh, trunk, Transform3D(lying, Vector3(0.0, 0.5, 0.0)), DRIFTWOOD)


static func _signal(mesh: SurfaceTool) -> void:
	_beam(mesh, Vector3.ZERO, Vector3(0.0, 0.98, 0.0), 0.019, METAL)
	_beam(mesh, Vector3(0.0, 0.96, 0.0), Vector3(0.57, 0.96, 0.0), 0.014, METAL)
	_box(mesh, Vector3(0.49, 0.88, 0.0), Vector3(0.051, 0.19, 0.051), METAL.darkened(0.55))
	_box(mesh, Vector3(0.49, 0.94, 0.028), Vector3(0.021, 0.036, 0.008), Color("#d46e53"))
