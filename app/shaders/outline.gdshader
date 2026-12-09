// Selection / hover outline: the mesh grown by a fixed number of pixels, back faces only, so only the rim
// around the object shows. Cut like the props (the ceiling cut), so a cut-away roof shows no solid hull.
shader_type spatial;
render_mode unshaded, cull_front, blend_mix, depth_draw_never, shadows_disabled, fog_disabled;

global uniform float cut_y;
uniform vec4 color : source_color = vec4(1.0, 0.243, 0.647, 1.0);
uniform float width = 2.0;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec4 clip = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	vec3 vn = mat3(MODELVIEW_MATRIX) * NORMAL;
	vec2 dir = (PROJECTION_MATRIX * vec4(vn, 0.0)).xy;
	float l = length(dir);
	if (l > 1e-6) {
		dir /= l;
	}
	clip.xy += dir * width * 2.0 / VIEWPORT_SIZE * clip.w;
	POSITION = clip;
}

void fragment() {
	if (wpos.y > cut_y) {
		discard;
	}
	ALBEDO = color.rgb;
	ALPHA = color.a;
}
