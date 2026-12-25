shader_type spatial;
render_mode unshaded, blend_mix, shadows_disabled, depth_draw_never;

uniform vec2 span;
uniform vec2 light_dir;

float distance_to_tray(vec2 p) {
	float radius = span.x * 0.036;
	vec2 q = abs(p) - span * 0.5 + radius;
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
}

void fragment() {
	vec2 p = (UV - 0.5) * (span + 1.6);
	float soft = 1.0 - smoothstep(-0.26, 0.35, distance_to_tray(p - light_dir * 0.21));
	float contact = 1.0 - smoothstep(-0.12, 0.13, distance_to_tray(p));
	ALBEDO = vec3(0.020, 0.009, 0.004);
	ALPHA = 0.34 * contact + 0.36 * soft;
}
