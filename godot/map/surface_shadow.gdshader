shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled;

#include "res://map/table_relief.gdshaderinc"
uniform bool paper;
uniform sampler2D cutout : filter_linear, repeat_disable;
uniform vec2 direction;
uniform vec2 span;

float coverage(vec2 p) {
	vec2 q = p / span + 0.5;
	if (any(lessThan(q, vec2(0.0))) || any(greaterThan(q, vec2(1.0)))) { return 0.0; }
	return texture(cutout, q).a;
}

void fragment() {
	// Sample the torn outline and individual fringe threads, never a rectangle.
	vec2 p = (UV - 0.5) * (span + 0.48);
	vec2 uv = clamp(p / span + 0.5, vec2(0.0), vec2(1.0));
	float lift = paper ? paper_curl(uv) : cloth_profile(uv);
	float altitude = max(0.004, lift + (paper ? 0.025 : 0.022));
	vec2 offset = p - direction * altitude;
	float blur = 0.012 + 0.22 * altitude;
	float contact = coverage(p - direction * 0.025);
	float shade = 0.0;
	for (int i = 0; i < 12; i++) {
		float angle = float(i) * 2.39996;
		vec2 sample_pos = offset + vec2(cos(angle), sin(angle)) * sqrt(float(i) + 0.5) * blur;
		shade += coverage(sample_pos);
	}
	ALBEDO = vec3(0.012, 0.006, 0.003);
	ALPHA = 0.29 * contact * (1.0 - smoothstep(0.02, 0.14, altitude)) + 0.53 * shade / 12.0;
}
