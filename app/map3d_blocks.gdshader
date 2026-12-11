shader_type spatial;
render_mode specular_disabled;

uniform float night = 0.0;
/// Direction toward the sun in world space, and how much sky fill to add.
uniform vec3 sun_dir = vec3(-0.42, 0.744, -0.52);
uniform float fill = 0.0;
/// 0 = opaque buildings: ONE grey clay for every face, payload vertex
/// colour ignored (Po, 2026-12-10: depth from lighting + shadows only).
/// 1 = road/deck submesh: keep the baked road paint so decks and ramps
/// stay readable against the clay and the coloured ground.
uniform int paint_mode = 0;
/// The clay grey, sRGB components (200, 196, 184) / 255: warm light grey
/// matched to the old downtown look target's rendered roofs (~203,203,197
/// at 13:00). Converted to linear below, same as payload paint.
uniform vec3 clay_color = vec3(0.784, 0.769, 0.722);
/// Payload colours ride in CUSTOM0 (RGBA8), flat normals in CUSTOM1
/// (RGBA8 snorm); one palette at every LOD since manifest format v3.
/// Level cross-fade from the stream: positive draws the arriving dither
/// pattern, negative its complement for a node on its way out.
instance uniform float fade = 1.0;

float level_dither(vec2 frag) {
	return fract(52.9829189 * fract(dot(frag, vec2(0.06711056, 0.00583715))));
}
varying vec3 world;
varying vec3 facing;
varying vec4 paint;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	NORMAL = normalize(CUSTOM1.xyz);
	facing = MODEL_NORMAL_MATRIX * NORMAL;
	paint = CUSTOM0;
}

void fragment() {
	float d = level_dither(FRAGCOORD.xy);
	if (fade < 0.0 ? d < 1.0 + fade : d >= fade) {
		discard;
	}
	// Harbour and marina water planes baked from model members lie on the
	// sea (about y 0.5) in tile-sized pieces, lit and shadowed, over the
	// ground's unlit ocean: a pale checkerboard. The ground already paints
	// the sea and ground-level pools, so only raised pools keep their plane.
	if (world.y < 2.0 && all(lessThan(abs(paint.rgb - vec3(128.0, 168.0, 172.0) / 255.0), vec3(0.006)))) {
		discard;
	}
	// Po pick 2026-12-10: real material colours (F) at 75% over light grey.
	vec3 c = paint_mode == 1 ? paint.rgb : mix(vec3(0.76, 0.75, 0.72), paint.rgb, 0.75);
	vec3 albedo = mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
	ALBEDO = albedo;
	ROUGHNESS = 1.0;
	// Sky fill by orientation: walls turned away from the sun still differ,
	// so shaded façades read as form instead of one flat grey.
	vec3 n = normalize(facing);
	vec2 sun_flat = normalize(sun_dir.xz + vec2(1e-4));
	float side = n.y > 0.7 ? 1.0 : 0.62 + 0.26 * dot(normalize(n.xz + vec2(1e-4)), sun_flat)
		+ 0.12 * dot(normalize(n.xz + vec2(1e-4)), vec2(-sun_flat.y, sun_flat.x));
	EMISSION = albedo * fill * side;
	// Procedural lit windows are a building cue; road decks never get them.
	if (paint_mode == 0 && night > 0.01 && abs(facing.y) < 0.15 && world.y > 8.0) {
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
