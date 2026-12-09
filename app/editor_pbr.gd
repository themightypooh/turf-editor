## The editor's material: the glTF PBR inputs plus the ceiling cut (a world-height plane, per pixel, like the
## browser editor's clipping plane). Four shader variants: opaque/blend x one-/two-sided.
class_name EditorPBR
extends RefCounted

const CODE := """
shader_type spatial;
render_mode %s;
global uniform float cut_y;
uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_albedo = false;
uniform bool use_vertex_color = false;
uniform bool vertex_alpha = false;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_normal = false;
uniform float normal_scale = 1.0;
uniform sampler2D mr_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform bool has_mr = false;
uniform float roughness = 1.0;
uniform float metallic = 0.0;
uniform vec3 emission = vec3(0.0);
uniform sampler2D emission_tex : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform bool has_emission_tex = false;
uniform float emission_energy = 1.0;
uniform float alpha_scissor = -1.0;
uniform float alpha_mul = 1.0;
uniform vec3 uv_scale = vec3(1.0);
uniform vec3 uv_offset = vec3(0.0);
uniform vec4 tint = vec4(1.0);
varying vec3 wpos;

void vertex() {
	UV = UV * uv_scale.xy + uv_offset.xy;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (wpos.y > cut_y) {
		discard;
	}
	vec4 a = albedo;
	if (has_albedo) {
		a *= texture(albedo_tex, UV);
	}
	if (use_vertex_color) {
		a *= COLOR;
	} else if (vertex_alpha) {
		// game overlays: faded by the painted alpha
		a.a *= COLOR.a;
	}
	a *= tint;
	ALBEDO = a.rgb;
	float r = roughness;
	float m = metallic;
	if (has_mr) {
		vec4 mr = texture(mr_tex, UV);
		r *= mr.g;
		m *= mr.b;
	}
	ROUGHNESS = r;
	METALLIC = m;
	if (has_normal) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
		NORMAL_MAP_DEPTH = normal_scale;
	}
	vec3 e = emission;
	if (has_emission_tex) {
		e *= texture(emission_tex, UV).rgb;
	}
	EMISSION = e * emission_energy;
	%s
}
"""

static var _shaders := {}


static func shader(blend: bool, two_sided: bool) -> Shader:
	var key := "%s%s" % [blend, two_sided]
	if not _shaders.has(key):
		var modes := ["cull_disabled" if two_sided else "cull_back"]
		var alpha := ""
		if blend:
			modes += ["blend_mix", "depth_draw_never"]
			alpha = "ALPHA = a.a * alpha_mul;"
		else:
			modes += ["depth_draw_opaque"]
			alpha = "if (alpha_scissor >= 0.0) { ALPHA = a.a; ALPHA_SCISSOR_THRESHOLD = alpha_scissor; }"
		var s := Shader.new()
		s.code = CODE % [", ".join(modes), alpha]
		_shaders[key] = s
	return _shaders[key]


## A glTF material (as Godot built it) -> the editor's material. `cls` is the export's classification
## (extras.classification.class): decal, glass, emissive, cutout, ...
static var _mip_cache := {}
static var _mip_lock := Mutex.new()


## Textures read from a .glb at run time come without mipmaps, and the shader's mipmapped filtering then
## samples the full image at every distance: roads and ground turn to sparkling grain. Give each one mipmaps
## once (shared between the materials that use it).
static func mipped(tex: Texture2D) -> Texture2D:
	if tex == null:
		return null
	_mip_lock.lock()
	var done = _mip_cache.get(tex)
	_mip_lock.unlock()
	if done != null:
		return done
	var out: Texture2D = tex
	var img := tex.get_image()
	if img != null and not img.is_empty() and not img.has_mipmaps():
		if img.is_compressed():
			img.decompress()
		if img.generate_mipmaps() == OK:
			out = ImageTexture.create_from_image(img)
	_mip_lock.lock()
	_mip_cache[tex] = out
	_mip_lock.unlock()
	return out


static func convert(src: Material, cls: String) -> ShaderMaterial:
	var out := ShaderMaterial.new()
	var sm := src as BaseMaterial3D
	var blend := false
	var two := false
	if sm:
		blend = sm.transparency in [BaseMaterial3D.TRANSPARENCY_ALPHA, BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS]
		two = sm.cull_mode == BaseMaterial3D.CULL_DISABLED
	if cls in ["decal", "glass", "hidden"]:
		blend = true
	out.shader = shader(blend, two)
	if sm == null:
		return out
	out.set_shader_parameter("albedo", sm.albedo_color)
	if sm.albedo_texture:
		out.set_shader_parameter("albedo_tex", mipped(sm.albedo_texture))
		out.set_shader_parameter("has_albedo", true)
	out.set_shader_parameter("use_vertex_color", sm.vertex_color_use_as_albedo)
	## See-through overlays fade by the game's vertex alpha (ModelCache._decal_fade). Their vertex RGB is a
	## tint-palette lookup the game blends in its own way: taken raw it paints neon strands, so it is left out.
	## A mesh without colours reads white, so this is harmless where there are none.
	out.set_shader_parameter("vertex_alpha", blend)
	if sm.normal_enabled and sm.normal_texture:
		out.set_shader_parameter("normal_tex", mipped(sm.normal_texture))
		out.set_shader_parameter("has_normal", true)
		out.set_shader_parameter("normal_scale", sm.normal_scale)
	out.set_shader_parameter("roughness", sm.roughness)
	out.set_shader_parameter("metallic", minf(sm.metallic, 0.6) if sm.metallic_texture else sm.metallic)
	if sm.roughness_texture or sm.metallic_texture:
		out.set_shader_parameter("mr_tex", mipped(sm.roughness_texture if sm.roughness_texture else sm.metallic_texture))
		out.set_shader_parameter("has_mr", true)
	if sm.emission_enabled:
		out.set_shader_parameter("emission", Vector3(sm.emission.r, sm.emission.g, sm.emission.b))
		out.set_shader_parameter("emission_energy", sm.emission_energy_multiplier)
		if sm.emission_texture:
			out.set_shader_parameter("emission_tex", mipped(sm.emission_texture))
			out.set_shader_parameter("has_emission_tex", true)
	elif cls == "emissive" and sm.albedo_texture:
		out.set_shader_parameter("emission", Vector3.ONE)
		out.set_shader_parameter("emission_tex", mipped(sm.albedo_texture))
		out.set_shader_parameter("has_emission_tex", true)
		out.set_shader_parameter("emission_energy", 0.8)
	if sm.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
		out.set_shader_parameter("alpha_scissor", sm.alpha_scissor_threshold)
	elif cls == "cutout" and not blend:
		out.set_shader_parameter("alpha_scissor", 0.5)
	if cls == "hidden":
		out.set_shader_parameter("alpha_mul", 0.0)
	if cls == "glass":
		out.set_shader_parameter("alpha_mul", 0.35)
		out.set_shader_parameter("roughness", 0.05)
	if cls == "decal":
		out.render_priority = 1
	out.set_shader_parameter("uv_scale", sm.uv1_scale)
	out.set_shader_parameter("uv_offset", sm.uv1_offset)
	return out
