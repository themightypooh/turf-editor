shader_type spatial;
render_mode specular_disabled;

uniform float night = 0.0;
varying vec3 world;
varying vec3 facing;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	facing = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	vec3 c = COLOR.rgb;
	ALBEDO = mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
	ROUGHNESS = 1.0;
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
		EMISSION = lamp * opening * smoothstep(0.66, 0.96, occupied) * night;
	}
}
