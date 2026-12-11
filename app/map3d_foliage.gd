## Vegetation for the island view: the real plant models from the player's
## own game, baked by tools/map3d-foliage.gd into the local foliage.bin and
## drawn as an untextured clay model: flat wood, flat species green, leaf
## outlines cut by a mask. Three levels of detail: every real leaf card close
## up, then fewer, larger cards on coarser wood.
## Meshes sit in the unit plant footprint (|x|, |z| <= 0.5, 0 <= y <= 1);
## the tile builder scales each plant and trims it clear of the roads.
extends RefCounted

const PATH := "res://map3d/island/foliage.bin"

static var _bin := ""

## foliage.bin on disk: res:// in the editor; the shipped exe excludes it
## from its PCK, so there it is read from the project folder one level up
## from the exe's build\ folder (same rule as map3d.gd's data_root()).
## The island quadtree hands over its data folder: a foliage.bin there wins,
## so the plants always come from the same folder as the map they stand on.
static func prefer_dir(dir: String) -> void:
	var beside := dir.path_join("foliage.bin")
	if FileAccess.file_exists(beside):
		_bin = beside


static func bin_path() -> String:
	if _bin == "":
		_bin = PATH
		if not FileAccess.file_exists(PATH):
			var beside := OS.get_executable_path().get_base_dir().path_join("../map3d/island/foliage.bin").simplify_path()
			if FileAccess.file_exists(beside):
				_bin = beside
	return _bin

const CLOSE := 0
const MID := 1
const FAR := 2
const LODS := 3

const KIND_PALM := 0
const KIND_BROADLEAF := 1
const KIND_CONIFER := 2
const KIND_MANGROVE := 15
const KIND_SCRUB := 16

## [kind, species byte (see scenery3d.rs), source model, thinning spacing m].
## Order is the slot order in foliage.bin.
const SPECIES := [
	[KIND_PALM, 0, "veg_tree_palm_coconut_lrg_01", 2.7],
	[KIND_PALM, 1, "veg_tree_palm_royal_med_01", 2.7],
	[KIND_PALM, 2, "veg_tree_palm_sabal_med_01", 2.7],
	[KIND_PALM, 3, "veg_tree_palm_areca_grp_lrg_01", 2.7],
	[KIND_PALM, 4, "veg_tree_palm_date_med_01", 2.7],
	[KIND_PALM, 5, "veg_tree_palm_travellers_med_01", 2.7],
	[KIND_MANGROVE, 0, "veg_tree_red_mangrove_med_01", 4.0],
	[KIND_MANGROVE, 1, "veg_tree_black_mangrove_med_01", 4.0],
	[KIND_MANGROVE, 2, "veg_tree_button_mangrove_med_01", 4.0],
	[KIND_MANGROVE, 3, "veg_tree_seagrape_med_01", 4.0],
	[KIND_BROADLEAF, 0, "veg_tree_maple_med_01", 5.0],
	[KIND_BROADLEAF, 1, "veg_tree_live_oak_med_01", 5.0],
	[KIND_BROADLEAF, 2, "veg_tree_poinciana_med_01", 5.0],
	[KIND_BROADLEAF, 3, "veg_tree_orange_med_01", 5.0],
	[KIND_CONIFER, 0, "veg_tree_pine_slash_lrg_01", 5.0],
	[KIND_CONIFER, 1, "veg_tree_baldcypress_med_01", 5.0],
	[KIND_CONIFER, 2, "veg_tree_pine_australian_med_01", 5.0],
	[KIND_SCRUB, 0, "veg_bush_wax_myrtle_med_01", 3.0],
	[KIND_SCRUB, 1, "veg_tree_bamboo_med_01", 3.0],
	[KIND_SCRUB, 2, "veg_tree_dracaena_lrg_01", 3.0],
	[KIND_SCRUB, 3, "veg_tree_banana_lrg_01", 3.0],
]
const FORMS := 21

## Both plant shaders: the level cross-fade dither (map3d_blocks.gdshader)
## and a second, offset one for the swap between a real plant and its card,
## so the two fades never share a pattern. Same sign rule for both.
const CARD_FADE := """
instance uniform float card_fade = 1.0;
float level_dither(vec2 frag) {
	return fract(52.9829189 * fract(dot(frag, vec2(0.06711056, 0.00583715))));
}
"""
const CARD_DISCARD := """
	float level_d = level_dither(FRAGCOORD.xy);
	if (fade < 0.0 ? level_d < 1.0 + fade : level_d >= fade) {
		discard;
	}
	float card_d = level_dither(FRAGCOORD.xy + vec2(37.0, 17.0));
	if (card_fade < 0.0 ? card_d < 1.0 + card_fade : card_d >= card_fade) {
		discard;
	}
"""

const SHADER := """
shader_type spatial;
render_mode cull_disabled, specular_disabled;
uniform sampler2D mask : hint_default_white, filter_linear_mipmap, repeat_disable;
/// Level cross-fade from the island quadtree (see map3d_blocks.gdshader);
/// 1.0, the default, draws everything.
instance uniform float fade = 1.0;
""" + CARD_FADE + """
varying float leaf;
void vertex() {
	leaf = COLOR.a;
	COLOR.rgb *= INSTANCE_CUSTOM.rgb;
}
void fragment() {
""" + CARD_DISCARD + """
	if (leaf > 0.5) {
		float a = texture(mask, UV).r;
		// Mips average the outline away: lift distant coverage a little.
		float lod = log2(max(1.0, length(fwidth(UV)) * 2048.0));
		ALPHA = a * (1.0 + 0.25 * lod);
		ALPHA_SCISSOR_THRESHOLD = 0.5;
		// Light passes through leaves, so the shaded side stays green.
		BACKLIGHT = vec3(0.12, 0.16, 0.08);
	}
	vec3 c = COLOR.rgb;
	ALBEDO = mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
	ROUGHNESS = 1.0;
}
"""

## Distant plants are cards: each species' real close model drawn once,
## at startup, into an atlas (colour and normals) from the map camera's
## default elevation, then shown as a camera-facing quad per plant, tinted
## per plant and lit by the scene like the real one (Po, 2026-12-11).
const CARD_PITCH_DEG := 55.0
const CARD_CELL := 256
const CARD_GRID := 5
const CARD_FILL := 0.84
const CARD_SHADER := """
shader_type spatial;
render_mode cull_disabled, specular_disabled, skip_vertex_transform;
uniform sampler2D albedo_atlas : hint_default_transparent, filter_linear_mipmap, repeat_disable;
uniform sampler2D normal_atlas : hint_default_transparent, filter_linear_mipmap, repeat_disable;
uniform float atlas_side = 1280.0;
instance uniform float fade = 1.0;
""" + CARD_FADE + """
varying vec3 tint;
varying float flip;
void vertex() {
	vec3 base = MODEL_MATRIX[3].xyz;
	float w = length(MODEL_MATRIX[0].xyz);
	float h = length(MODEL_MATRIX[1].xyz);
	// Half the plants show the mirrored drawing, so neighbours differ.
	flip = fract(sin(dot(base.xz, vec2(12.9898, 78.233))) * 43758.5453) < 0.5 ? -1.0 : 1.0;
	vec3 world = base + INV_VIEW_MATRIX[0].xyz * (VERTEX.x * w * flip)
		+ INV_VIEW_MATRIX[1].xyz * (VERTEX.y * h)
		// Toward the camera by about the crown's radius, so the card's
		// lower edge stays in front of the ground it stands on.
		+ INV_VIEW_MATRIX[2].xyz * (0.5 * w);
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
	tint = INSTANCE_CUSTOM.rgb;
}
void fragment() {
""" + CARD_DISCARD + """
	vec4 a = texture(albedo_atlas, UV);
	// Mips average coverage away; lift it a little, as the real leaves do.
	float lod = log2(max(1.0, length(fwidth(UV)) * atlas_side));
	ALPHA = a.a * (1.0 + 0.3 * lod);
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	// Empty atlas texels are black: dividing by coverage undoes the mips'
	// premultiplied average.
	float cover = max(a.a, 0.004);
	vec3 c = clamp(a.rgb / cover, 0.0, 1.0) * tint;
	vec4 n = texture(normal_atlas, UV);
	vec3 nv = clamp(n.rgb / max(n.a, 0.004), 0.0, 1.0) * 2.0 - 1.0;
	nv.x *= flip;
	NORMAL = normalize(nv + vec3(0.0, 0.0, 0.001));
	BACKLIGHT = vec3(0.12, 0.16, 0.08);
	ALBEDO = mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
	ROUGHNESS = 1.0;
}
"""
## The atlas pass: the real model unlit, colour or view-space normal, with
## hard leaf outlines so every texel is either plant or empty.
const CAPTURE_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform sampler2D mask : hint_default_white, filter_linear_mipmap, repeat_disable;
uniform bool normals = false;
varying float leaf;
void vertex() {
	leaf = COLOR.a;
}
void fragment() {
	ALPHA = leaf > 0.5 ? step(0.5, texture(mask, UV).r) : 1.0;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	vec3 c = normals ? NORMAL * 0.5 + 0.5 : COLOR.rgb;
	ALBEDO = mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}
"""

static var _slots := {}
var _meshes: Array = []
var _cards: Array[ArrayMesh] = []
## Per slot: [real size (width, height), card bounds in metres on screen].
var _card_frames: Array = []
var _material: ShaderMaterial
var _card_material: ShaderMaterial
var _mask: ImageTexture


## Mesh slot for a vegetation record; -1 for anything that is not a plant.
static func form(kind: int, species: int) -> int:
	if _slots.is_empty():
		for i in SPECIES.size():
			_slots[SPECIES[i][0] << 8 | SPECIES[i][1]] = i
	return _slots.get(kind << 8 | species, _slots.get(kind << 8, -1))


static func thin_spacing(slot: int) -> float:
	return SPECIES[slot][3]


## A little per-plant variation in brightness and warmth; the species colour
## itself is in the mesh.
static func tint(_kind: int, _species: int, pos: Vector3) -> Color:
	var h1 := absf(sin(pos.x * 1.913 + pos.z * 5.731))
	var h2 := absf(sin(pos.x * 3.117 - pos.z * 2.293 + 1.7))
	var light := 0.9 + 0.18 * h1
	var warm := (h2 - 0.5) * 0.1
	return Color(light * (1.0 + warm), light, light * (1.0 - warm), 1.0)


func material() -> ShaderMaterial:
	if _material == null:
		var shader := Shader.new()
		shader.code = SHADER
		_material = ShaderMaterial.new()
		_material.shader = shader
	return _material


func mesh(slot: int, lod: int) -> ArrayMesh:
	if _meshes.is_empty():
		_load()
	return _meshes[slot][lod]


## The camera-facing card that stands in for a plant far away.
func card(slot: int) -> ArrayMesh:
	if _meshes.is_empty():
		_load()
	return _cards[slot]


func card_material() -> ShaderMaterial:
	if _card_material == null:
		var shader := Shader.new()
		shader.code = CARD_SHADER
		_card_material = ShaderMaterial.new()
		_card_material.shader = shader
		_card_material.set_shader_parameter("atlas_side", float(CARD_CELL * CARD_GRID))
	return _card_material


## Triangles in one instance of a form at a level of detail (FAR: the card).
func triangles(slot: int, lod: int) -> int:
	if lod == FAR:
		return 0 if card(slot).get_surface_count() == 0 else 2
	var m := mesh(slot, lod)
	# A missing foliage.bin leaves empty meshes; they draw nothing.
	return 0 if m.get_surface_count() == 0 else m.surface_get_array_index_len(0) / 3


func _load() -> void:
	var packed := FileAccess.get_file_as_bytes(bin_path())
	var raw := PackedByteArray()
	if packed.size() > 4:
		raw = packed.slice(4).decompress(packed.decode_u32(0), FileAccess.COMPRESSION_ZSTD)
	if raw.size() < 8 or raw.slice(0, 4).get_string_from_ascii() != "FLG2" or raw.decode_u32(4) != FORMS:
		push_error("Vegetation proxies missing or out of date: run tools/map3d-foliage.gd (" + bin_path() + ")")
		for slot in FORMS:
			_meshes.append([ArrayMesh.new(), ArrayMesh.new(), ArrayMesh.new()])
			_cards.append(ArrayMesh.new())
		return
	var at := 8
	for slot in FORMS:
		var real := Vector2(raw.decode_float(at), raw.decode_float(at + 4))
		at += 8
		var levels := []
		for lod in LODS:
			var vertices := raw.decode_u32(at)
			var count := raw.decode_u32(at + 4)
			at += 8
			var positions := PackedVector3Array()
			var normals := PackedVector3Array()
			var colors := PackedColorArray()
			var uvs := PackedVector2Array()
			positions.resize(vertices)
			normals.resize(vertices)
			colors.resize(vertices)
			uvs.resize(vertices)
			for i in vertices:
				var o := at + i * 28
				positions[i] = Vector3(raw.decode_float(o), raw.decode_float(o + 4), raw.decode_float(o + 8))
				normals[i] = Vector3(raw.decode_s8(o + 12), raw.decode_s8(o + 13), raw.decode_s8(o + 14)).normalized()
				var c := raw.decode_u32(o + 16)
				colors[i] = Color8(c & 0xFF, c >> 8 & 0xFF, c >> 16 & 0xFF, c >> 24 & 0xFF)
				uvs[i] = Vector2(raw.decode_float(o + 20), raw.decode_float(o + 24))
			at += vertices * 28
			var indices := PackedInt32Array()
			indices.resize(count)
			var wide := vertices > 65535
			for i in count:
				indices[i] = raw.decode_u32(at + i * 4) if wide else raw.decode_u16(at + i * 2)
			at += count * (4 if wide else 2)
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = positions
			arrays[Mesh.ARRAY_NORMAL] = normals
			arrays[Mesh.ARRAY_COLOR] = colors
			arrays[Mesh.ARRAY_TEX_UV] = uvs
			arrays[Mesh.ARRAY_INDEX] = indices
			var m := ArrayMesh.new()
			if count > 0:
				m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
				m.surface_set_material(0, material())
			levels.append(m)
			if lod == CLOSE:
				_add_card(slot, real, positions)
		_meshes.append(levels)
	var side := raw.decode_u32(at)
	var image := Image.create_from_data(side, side, false, Image.FORMAT_L8, raw.slice(at + 4, at + 4 + side * side))
	image.generate_mipmaps()
	_mask = ImageTexture.create_from_image(image)
	material().set_shader_parameter("mask", _mask)


## The plant as seen by the map camera at CARD_PITCH_DEG: real size, tipped
## toward the viewer. Screen x is right, y is up, in metres.
static func _card_basis(real: Vector2) -> Basis:
	return Basis(Vector3.RIGHT, deg_to_rad(CARD_PITCH_DEG)) * Basis.from_scale(Vector3(real.x, real.y, real.x))


## A quad over the plant's on-screen bounds, in units of its width (x) and
## height (y) so each instance's own size scales it, mapped to its atlas cell.
func _add_card(slot: int, real: Vector2, positions: PackedVector3Array) -> void:
	var basis := _card_basis(real)
	var bounds := Rect2()
	for i in positions.size():
		var q := basis * positions[i]
		bounds = Rect2(q.x, q.y, 0.0, 0.0) if i == 0 else bounds.expand(Vector2(q.x, q.y))
	_card_frames.append([real, bounds])
	var m := ArrayMesh.new()
	if positions.is_empty() or real.x <= 0.0 or real.y <= 0.0:
		_cards.append(m)
		return
	var corners := [bounds.position, Vector2(bounds.end.x, bounds.position.y), bounds.end, Vector2(bounds.position.x, bounds.end.y)]
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	for c: Vector2 in corners:
		vertices.append(Vector3(c.x / real.x, c.y / real.y, 0.0))
		var w := _atlas_point(slot, bounds, c)
		var side := float(CARD_CELL * CARD_GRID)
		uvs.append(Vector2(w.x + side * 0.5, side * 0.5 - w.y) / side)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 2, 1, 0, 3, 2])
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	m.surface_set_material(0, card_material())
	_cards.append(m)


## Where a screen point of a slot's plant lands in the capture world (one
## unit per atlas pixel, origin at the atlas centre, y up).
static func _cell_scale(bounds: Rect2) -> float:
	return CARD_CELL * CARD_FILL / maxf(0.001, maxf(bounds.size.x, bounds.size.y))


static func _cell_centre(slot: int) -> Vector2:
	var half := CARD_CELL * CARD_GRID * 0.5
	return Vector2(-half + (slot % CARD_GRID + 0.5) * CARD_CELL, half - (slot / CARD_GRID + 0.5) * CARD_CELL)


static func _atlas_point(slot: int, bounds: Rect2, point: Vector2) -> Vector2:
	return _cell_centre(slot) + (point - bounds.get_center()) * _cell_scale(bounds)


## Draws every species once into the card atlases (colour, then normals),
## off screen, under `parent`; the cards stay invisible until it is done.
func capture(parent: Node) -> void:
	if _meshes.is_empty():
		_load()
	if _card_frames.size() != FORMS:
		return
	var side := CARD_CELL * CARD_GRID
	var shader := Shader.new()
	shader.code = CAPTURE_SHADER
	var views: Array[SubViewport] = []
	for pass_normals in [false, true]:
		var view := SubViewport.new()
		view.size = Vector2i(side, side)
		view.own_world_3d = true
		view.transparent_bg = true
		view.msaa_3d = Viewport.MSAA_DISABLED
		view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var camera := Camera3D.new()
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		camera.size = side
		camera.near = 1.0
		camera.far = 4000.0
		camera.position = Vector3(0.0, 0.0, 2000.0)
		var environment := Environment.new()
		environment.background_mode = Environment.BG_CLEAR_COLOR
		environment.background_color = Color(0.0, 0.0, 0.0, 0.0)
		environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
		camera.environment = environment
		view.add_child(camera)
		var look := ShaderMaterial.new()
		look.shader = shader
		look.set_shader_parameter("mask", _mask)
		look.set_shader_parameter("normals", pass_normals)
		for slot in FORMS:
			var real: Vector2 = _card_frames[slot][0]
			var bounds: Rect2 = _card_frames[slot][1]
			if _meshes[slot][CLOSE].get_surface_count() == 0 or real.x <= 0.0:
				continue
			var k := _cell_scale(bounds)
			var centre := _cell_centre(slot) - bounds.get_center() * k
			var plant := MeshInstance3D.new()
			plant.mesh = _meshes[slot][CLOSE]
			plant.material_override = look
			plant.transform = Transform3D(_card_basis(real).scaled(Vector3(k, k, k)), Vector3(centre.x, centre.y, 0.0))
			view.add_child(plant)
		parent.add_child(view)
		views.append(view)
	while not views[0].is_inside_tree():
		await RenderingServer.frame_post_draw
	for i in 3:
		await RenderingServer.frame_post_draw
	var names := ["albedo_atlas", "normal_atlas"]
	for i in views.size():
		var image := views[i].get_texture().get_image()
		image.convert(Image.FORMAT_RGBA8)
		image.generate_mipmaps()
		card_material().set_shader_parameter(names[i], ImageTexture.create_from_image(image))
		if OS.has_environment("TURF_CARD_ATLAS"):
			image.save_png(OS.get_environment("TURF_CARD_ATLAS") + "_%d.png" % i)
		views[i].queue_free()
