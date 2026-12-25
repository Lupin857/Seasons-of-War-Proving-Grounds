shader_type spatial;
render_mode unshaded, blend_mix, shadows_disabled, depth_draw_never;
void fragment() {
	vec2 p = (UV - 0.5) * 1.5;
	float foot = 1.0 - smoothstep(0.24,0.395,length(p));
	float soft = 1.0 - smoothstep(0.335,0.57,length(p - vec2(.06,.055)));
	ALBEDO = vec3(.018,.008,.004);
	ALPHA = foot * .34 + soft * .43;
}
