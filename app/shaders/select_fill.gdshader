// Selection / hover tint drawn over the object and through anything in front of it, so a selected
// wall or prop stays visible from any angle. Strongest at the silhouette, faint across the faces.
shader_type spatial;
render_mode unshaded, cull_back, blend_mix, depth_draw_never, depth_test_disabled, shadows_disabled, fog_disabled;

global uniform float cut_y;
uniform vec4 color : source_color = vec4(1.0, 0.243, 0.647, 0.2);
uniform float rim = 0.45;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (wpos.y > cut_y) {
		discard;
	}
	float f = 1.0 - clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	ALBEDO = color.rgb;
	ALPHA = clamp(color.a + rim * f * f, 0.0, 0.85);
}
