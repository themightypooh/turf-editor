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

const SHADER := """
shader_type spatial;
render_mode cull_disabled, specular_disabled;
uniform sampler2D mask : hint_default_white, filter_linear_mipmap, repeat_disable;
/// Level cross-fade from the island quadtree (see map3d_blocks.gdshader);
/// 1.0, the default, draws everything.
instance uniform float fade = 1.0;
float level_dither(vec2 frag) {
	return fract(52.9829189 * fract(dot(frag, vec2(0.06711056, 0.00583715))));
}
varying float leaf;
void vertex() {
	leaf = COLOR.a;
	COLOR.rgb *= INSTANCE_CUSTOM.rgb;
}
void fragment() {
	float level_d = level_dither(FRAGCOORD.xy);
	if (fade < 0.0 ? level_d < 1.0 + fade : level_d >= fade) {
		discard;
	}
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

static var _slots := {}
var _meshes: Array = []
var _material: ShaderMaterial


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


## Triangles in one instance of a form at a level of detail.
func triangles(slot: int, lod: int) -> int:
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
		return
	var at := 8
	for slot in FORMS:
		at += 8  # real width and height, used by the tile builder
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
		_meshes.append(levels)
	var side := raw.decode_u32(at)
	var image := Image.create_from_data(side, side, false, Image.FORMAT_L8, raw.slice(at + 4, at + 4 + side * side))
	image.generate_mipmaps()
	material().set_shader_parameter("mask", ImageTexture.create_from_image(image))
