## The game's layered ground (four_layer: standard_uber_4lyr_*), as the export describes it in each
## material's extras.multilayer: four colour layers, each repeated at its own scale on its own UV set,
## mixed by a weight lookup map (r, g, b = layers 0-2, the remainder = layer 3) and/or the per-vertex
## weights (_COLOR1 rgb, its alpha = how much they replace the lookup). Taking one layer stretched once
## over a 30-60 m tile, as a plain glTF reader does, smears the grass.
class_name EditorTerrain
extends RefCounted

const CODE := """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;
global uniform float cut_y;
uniform sampler2D c0 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D c1 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D c2 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D c3 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D n0 : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D n1 : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D n2 : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D n3 : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 has_n = vec4(0.0);
uniform vec4 sc0 = vec4(1.0, 1.0, 0.0, 0.0);   // xy scale, zw offset
uniform vec4 sc1 = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 sc2 = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 sc3 = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 set2 = vec4(0.0);                  // 1: the layer uses the second UV set
uniform sampler2D lookup : filter_linear_mipmap, repeat_enable;
uniform bool has_lookup = false;
uniform bool lookup_uv2 = false;
uniform bool vweights = false;
uniform vec3 fallback_w = vec3(1.0, 0.0, 0.0);
varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec2 luv(vec2 a, vec2 b, float second, vec4 sc) {
	return mix(a, b, second) * sc.xy + sc.zw;
}

void fragment() {
	if (wpos.y > cut_y) {
		discard;
	}
	vec3 w = fallback_w;
	if (has_lookup) {
		w = texture(lookup, lookup_uv2 ? UV2 : UV).rgb;
		if (vweights) {
			w = mix(w, COLOR.rgb, COLOR.a);
		}
	} else if (vweights) {
		w = COLOR.rgb;
	}
	w = clamp(w, 0.0, 1.0);
	float s = w.r + w.g + w.b;
	if (s > 1.0) {
		w /= s;
		s = 1.0;
	}
	vec4 W = vec4(w, 1.0 - s);
	vec2 u0 = luv(UV, UV2, set2.x, sc0);
	vec2 u1 = luv(UV, UV2, set2.y, sc1);
	vec2 u2 = luv(UV, UV2, set2.z, sc2);
	vec2 u3 = luv(UV, UV2, set2.w, sc3);
	vec3 col = vec3(0.0);
	vec3 nm = vec3(0.0);
	if (W.x > 0.002) { col += texture(c0, u0).rgb * W.x; nm += (has_n.x > 0.5 ? texture(n0, u0).rgb : vec3(0.5, 0.5, 1.0)) * W.x; }
	if (W.y > 0.002) { col += texture(c1, u1).rgb * W.y; nm += (has_n.y > 0.5 ? texture(n1, u1).rgb : vec3(0.5, 0.5, 1.0)) * W.y; }
	if (W.z > 0.002) { col += texture(c2, u2).rgb * W.z; nm += (has_n.z > 0.5 ? texture(n2, u2).rgb : vec3(0.5, 0.5, 1.0)) * W.z; }
	if (W.w > 0.002) { col += texture(c3, u3).rgb * W.w; nm += (has_n.w > 0.5 ? texture(n3, u3).rgb : vec3(0.5, 0.5, 1.0)) * W.w; }
	float tw = max(W.x + W.y + W.z + W.w, 0.001);
	ALBEDO = col / tw;
	vec3 n = nm / tw;
	n.g = 1.0 - n.g;   // DirectX green
	NORMAL_MAP = n;
	NORMAL_MAP_DEPTH = 1.0;
	ROUGHNESS = 0.85;
	METALLIC = 0.0;
}
"""

static var _shader: Shader
static var _tex := {}
static var _lock := Mutex.new()


static func is_layered(ml) -> bool:
	return typeof(ml) == TYPE_DICTIONARY and str(ml.get("family", "")) == "four_layer"


## root: the export folder holding textures\ and textures_web\. vweights: the mesh's COLOR carries _COLOR1.
static func make(ml: Dictionary, root: String, vweights: bool) -> ShaderMaterial:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = CODE
	var m := ShaderMaterial.new()
	m.shader = _shader
	var layers: Array = ml.get("layers", [])
	var has_n := Vector4.ZERO
	var set2 := Vector4.ZERO
	for k in mini(4, layers.size()):
		var l: Dictionary = layers[k]
		var c := _load(root, str(l.get("colour", {}).get("png", "")))
		if c:
			m.set_shader_parameter("c%d" % k, c)
		var n := _load(root, str(l.get("normal", {}).get("png", "")))
		if n:
			m.set_shader_parameter("n%d" % k, n)
			has_n[k] = 1.0
		var sc = l.get("uv_scale", 1.0)
		var sv := Vector2(float(sc[0]), float(sc[1])) if typeof(sc) == TYPE_ARRAY else Vector2(float(sc), float(sc))
		var of = l.get("uv_offset", [0.0, 0.0])
		var ov := Vector2(float(of[0]), float(of[1])) if typeof(of) == TYPE_ARRAY else Vector2.ZERO
		m.set_shader_parameter("sc%d" % k, Vector4(sv.x, sv.y, ov.x, ov.y))
		set2[k] = 1.0 if str(l.get("uv_set", "")).begins_with("TEXCOORD_1") else 0.0
	m.set_shader_parameter("has_n", has_n)
	m.set_shader_parameter("set2", set2)
	var wt: Dictionary = ml.get("weights", {})
	var lk := _load(root, str(wt.get("texture", {}).get("png", "")))
	if lk:
		m.set_shader_parameter("lookup", lk)
		m.set_shader_parameter("has_lookup", true)
		m.set_shader_parameter("lookup_uv2", str(wt.get("uv_set", "")).begins_with("TEXCOORD_1"))
	m.set_shader_parameter("vweights", vweights)
	return m


## A texture by its export path (textures/ttpf/x.png): the editor-size WebP copy if there is one, else the
## full-size PNG. Mipmapped, shared between materials.
static func _load(root: String, rel: String) -> Texture2D:
	if rel == "" or rel == "<null>":
		return null
	var key := root.path_join(rel)
	_lock.lock()
	var hit = _tex.get(key)
	_lock.unlock()
	if hit != null:
		return hit
	var img: Image = null
	var web := root.path_join(ModelCache.web_uri(rel))
	if FileAccess.file_exists(web):
		img = Image.load_from_file(web)
	elif FileAccess.file_exists(key) and FileAccess.get_size(key) > 0:
		img = Image.load_from_file(key)
	if img == null or img.is_empty():
		return null
	if img.is_compressed():
		img.decompress()
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	_lock.lock()
	_tex[key] = t
	_lock.unlock()
	return t
