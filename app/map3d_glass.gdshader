shader_type spatial;
// Glass submesh (payload submesh 1): the one accent against the grey clay
// (Po, 2026-12-10). Separate shader from map3d_blocks because glass needs
// alpha + specular and the opaque/road pipeline must stay opaque.
// depth_draw_always: glass writes depth in the transparent pass, so a
// nearer pane wins over a farther one regardless of triangle order; the
// see-through variant still blends over the opaque interior behind it.
render_mode depth_draw_always;

uniform float night = 0.0;
/// Direction toward the sun in world space, and how much sky fill to add.
uniform vec3 sun_dir = vec3(-0.42, 0.744, -0.52);
uniform float fill = 0.0;
/// Glass tint, sRGB rgb + alpha. Variants live in map3d.gd GLASS_VARIANTS;
/// Po picks one, the default there is only a placeholder until then.
/// source_color: engine converts rgb to linear (a Color uniform is
/// converted too, so manual sRGB conversion here would double-darken).
uniform vec4 glass_color : source_color = vec4(0.290, 0.318, 0.345, 1.0);
uniform float glass_roughness = 0.18;
uniform float glass_specular = 0.65;
/// Flat normals ride in CUSTOM1 (RGBA8 snorm), as in map3d_blocks.
/// Level cross-fade from the stream: positive draws the arriving dither
/// pattern, negative its complement for a node on its way out.
instance uniform float fade = 1.0;

float level_dither(vec2 frag) {
	return fract(52.9829189 * fract(dot(frag, vec2(0.06711056, 0.00583715))));
}
varying vec3 world;
varying vec3 facing;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	NORMAL = normalize(CUSTOM1.xyz);
	facing = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	float d = level_dither(FRAGCOORD.xy);
	if (fade < 0.0 ? d < 1.0 + fade : d >= fade) {
		discard;
	}
	vec3 albedo = glass_color.rgb;
	ALBEDO = albedo;
	ALPHA = glass_color.a;
	ROUGHNESS = glass_roughness;
	SPECULAR = glass_specular;
	// Same orientation sky fill as the clay, so glass sits in the same light.
	vec3 n = normalize(facing);
	vec2 sun_flat = normalize(sun_dir.xz + vec2(1e-4));
	float side = n.y > 0.7 ? 1.0 : 0.62 + 0.26 * dot(normalize(n.xz + vec2(1e-4)), sun_flat)
		+ 0.12 * dot(normalize(n.xz + vec2(1e-4)), vec2(-sun_flat.y, sun_flat.x));
	EMISSION = albedo * fill * side;
	if (night > 0.01 && abs(facing.y) < 0.15 && world.y > 8.0) {
		vec2 wall = vec2(dot(world.xz, normalize(vec2(facing.z, -facing.x))) / 3.7, world.y / 3.25);
		vec2 cell = floor(wall);
		vec2 in_window = abs(fract(wall) - vec2(0.50, 0.60));
		float edge = max(in_window.x * 1.0, in_window.y * 0.79);
		float width = max(fwidth(edge), 0.008);
		float opening = 1.0 - smoothstep(0.13 - width, 0.13 + width, edge);
		float occupied = fract(sin(dot(cell + floor(world.xz / 80.0), vec2(12.9898, 78.233))) * 43758.5453);
		float district = fract(sin(dot(floor(world.xz / 28.0), vec2(49.61, 25.27))) * 37845.2);
		vec3 lamp = mix(vec3(0.76, 0.48, 0.23), vec3(0.33, 0.57, 0.72), smoothstep(0.3, 0.8, district));
		EMISSION += lamp * opening * smoothstep(0.66, 0.96, occupied) * night;
	}
}
