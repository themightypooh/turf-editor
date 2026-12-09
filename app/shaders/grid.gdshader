// One floor grid: 0.5 m minor lines, 4 m major lines, the X (red) and Y (green) axes, fading with distance.
// The mesh lies in world XZ; the interior is turned so interior (x, y) = world (x, -z).
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float fade_far = 60.0;
uniform vec4 minor_color : source_color = vec4(0.55, 0.60, 0.70, 0.022);
uniform vec4 major_color : source_color = vec4(0.55, 0.60, 0.70, 0.055);
uniform vec4 x_color : source_color = vec4(1.0, 0.302, 0.369, 0.45);
uniform vec4 y_color : source_color = vec4(0.369, 0.878, 0.478, 0.45);

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float line(vec2 p, float step, float px) {
	vec2 c = p / step;
	vec2 d = max(fwidth(c), vec2(1e-5));
	vec2 g = abs(fract(c - 0.5) - 0.5) / d;
	return 1.0 - min(min(g.x, g.y) / px, 1.0);
}

void fragment() {
	vec2 p = vec2(wpos.x, -wpos.z);
	vec2 fw = max(fwidth(p), vec2(1e-5));
	float lod_minor = 1.0 - smoothstep(0.05, 0.16, max(fw.x, fw.y) / 0.5);
	float lod_major = 1.0 - smoothstep(0.10, 0.30, max(fw.x, fw.y) / 4.0);
	float minor = line(p, 0.5, 1.0) * lod_minor;
	float major = line(p, 4.0, 1.25) * lod_major;
	float d = length(wpos - CAMERA_POSITION_WORLD);
	float fade = 1.0 - smoothstep(fade_far * 0.35, fade_far, d);
	vec4 c = vec4(minor_color.rgb, minor_color.a * minor);
	c = mix(c, vec4(major_color.rgb, major_color.a), major);
	float ax = 1.0 - min(abs(p.y) / fw.y / 1.5, 1.0);   // the X axis: y = 0
	float ay = 1.0 - min(abs(p.x) / fw.x / 1.5, 1.0);   // the Y axis: x = 0
	c = mix(c, x_color, ax * x_color.a);
	c = mix(c, y_color, ay * y_color.a);
	ALBEDO = c.rgb;
	ALPHA = clamp(c.a, 0.0, 1.0) * fade;
}
