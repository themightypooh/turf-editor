shader_type spatial;
render_mode specular_schlick_ggx;

uniform sampler2D ground : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float night = 0.0;
// Open water at the island's deep colour shows the unlit ocean, exactly as
// the coarse overview does, so the sea has one tone across both layers.
uniform vec4 ocean : source_color;
uniform vec4 deep_water : source_color;
/// Level cross-fade from the stream: positive draws the arriving dither
/// pattern, negative its complement for a node on its way out.
instance uniform float fade = 1.0;

float level_dither(vec2 frag) {
	return fract(52.9829189 * fract(dot(frag, vec2(0.06711056, 0.00583715))));
}
varying vec2 world_xz;

void vertex() {
	world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	// A leaving ground stays whole, just under the arriving one, so the
	// dither never shows through to the sky.
	if (fade < 0.0) {
		VERTEX.y -= 0.4;
	}
}

void fragment() {
	if (fade >= 0.0 && level_dither(FRAGCOORD.xy) >= fade) {
		discard;
	}
	vec3 colour = texture(ground, UV).rgb;
	// The generated ground palette reserves cool blue-green for water.
	// Its blue-to-red contrast falls as water shallows toward the shore.
	float blue = colour.b - colour.r;
	float sea = smoothstep(0.033, 0.088, blue);
	float shallow = sea * smoothstep(0.19, 0.34, colour.r)
		* (1.0 - smoothstep(0.52, 0.60, colour.r));
	if (shallow > 0.01) {
		float depth = colour.r * 31.0;
		float ripple = sin(depth - TIME * 1.08 + sin(dot(world_xz, vec2(0.032, 0.016))) * 0.46);
		float cross_ripple = sin(depth * 1.55 - TIME * 1.53 + dot(world_xz, vec2(0.019, -0.044)));
		float crest = smoothstep(0.71, 0.99, ripple * 0.80 + cross_ripple * 0.20);
		colour += vec3(0.031, 0.044, 0.044) * crest * shallow * (1.0 - 0.75 * night);
	}
	float deep = 1.0 - smoothstep(0.008, 0.038, distance(colour, deep_water.rgb));
	ALBEDO = colour * (1.0 - deep);
	float dark_pavement = (1.0 - sea) * (1.0 - smoothstep(0.19, 0.38, colour.g));
	SPECULAR = night * (0.20 * dark_pavement + 0.26 * sea);
	ROUGHNESS = 1.0 - night * (0.36 * dark_pavement + 0.50 * sea);
	EMISSION = vec3(0.011, 0.025, 0.032) * night * shallow + ocean.rgb * deep;
}
