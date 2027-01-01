shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

// Local coordinates keep the dust texture still when playback is paused.
float hash_cell(vec2 cell) {
	vec3 p = fract(cell.xyx * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float mist(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash_cell(i), hash_cell(i + vec2(1.0, 0.0)), f.x),
		mix(hash_cell(i + vec2(0.0, 1.0)), hash_cell(i + vec2(1.0)), f.x), f.y);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float billow = mist(p * 3.5) * 0.7 + mist(p * 11.0) * 0.3;
	float edge = length(p) + 0.24 * (0.5 - billow);
	ALBEDO = COLOR.rgb * (0.8 + 0.35 * billow);
	ALPHA = COLOR.a * (1.0 - smoothstep(0.0, 0.91, edge)) * (0.4 + billow);
}
