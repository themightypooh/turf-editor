shader_type spatial;
render_mode specular_disabled;

uniform float night = 0.0;
/// Direction toward the sun in world space, and how much sky fill to add.
uniform vec3 sun_dir = vec3(-0.42, 0.744, -0.52);
uniform float fill = 0.0;
/// Bakes before world version 19 coloured the close-up clay roofs tan and
/// the far Tier 2 blocks white and blue-grey. Both tiers are meant to be one
/// neutral grey clay, so those colours are remapped until the rebake.
uniform bool legacy_clay = false;
/// World version 19+ bakes carry colours in CUSTOM0 (RGBA8) instead of COLOR,
/// and flat normals in CUSTOM1 (RGBA8 snorm) instead of NORMAL.
uniform bool godot_layout = false;
varying vec3 world;
varying vec3 facing;
varying vec4 paint;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (godot_layout) {
		NORMAL = normalize(CUSTOM1.xyz);
	}
	facing = MODEL_NORMAL_MATRIX * NORMAL;
	paint = godot_layout ? CUSTOM0 : COLOR;
}

vec3 palette(vec3 c) {
	if (!legacy_clay) {
		return c;
	}
	float warm = c.r - c.b;
	float shade = max(c.r, max(c.g, c.b));
	if (warm > 0.09 && c.r > 0.55) {
		// Tan roof [207,189,157] * shade -> the clay wall grey [186,189,189].
		return vec3(186.0, 189.0, 189.0) / 255.0 * clamp(shade / (207.0 / 255.0), 0.8, 1.0);
	}
	if (c.r > 0.8 && abs(warm) < 0.04) {
		// Near-white Tier 2 roof [218,218,211] -> clay grey.
		return vec3(186.0, 189.0, 189.0) / 255.0;
	}
	if (c.b - c.r > 0.04 && c.r > 0.5 && c.r < 0.6) {
		// Cool grey Tier 2 wall [143,153,157] -> the clay wall grey.
		return vec3(178.0, 181.0, 181.0) / 255.0;
	}
	return c;
}

void fragment() {
	vec3 c = palette(paint.rgb);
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
