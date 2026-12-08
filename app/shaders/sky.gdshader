// Viewport sky: a dark studio gradient behind the scene (#1a1d24 at the top to #0b0c10 at the bottom),
// and a soft bright studio dome for the reflections and ambient light, so props stay readable.
shader_type sky;

uniform vec3 top_color : source_color = vec3(0.102, 0.114, 0.141);
uniform vec3 bottom_color : source_color = vec3(0.043, 0.047, 0.063);
uniform vec3 dome_top : source_color = vec3(0.70, 0.73, 0.80);
uniform vec3 dome_horizon : source_color = vec3(0.52, 0.53, 0.56);
uniform vec3 dome_ground : source_color = vec3(0.20, 0.19, 0.18);

void sky() {
	if (AT_CUBEMAP_PASS) {
		float y = EYEDIR.y;
		if (y > 0.0) {
			COLOR = mix(dome_horizon, dome_top, pow(y, 0.6));
		} else {
			COLOR = mix(dome_horizon, dome_ground, pow(-y, 0.45));
		}
	} else {
		float t = clamp(SCREEN_UV.y, 0.0, 1.0);
		vec3 c = mix(top_color, bottom_color, smoothstep(0.0, 1.0, t));
		// a faint vignette
		vec2 v = SCREEN_UV - 0.5;
		c *= 1.0 - dot(v, v) * 0.35;
		COLOR = c;
	}
}
