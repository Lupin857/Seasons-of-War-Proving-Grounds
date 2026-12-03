shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_always;

uniform sampler2D print_art : source_color, filter_linear_mipmap_anisotropic, repeat_disable;

// The receiving card mesh clips the overlap shadow to its own print.
instance uniform vec4 fan_shadow_0;
instance uniform vec4 fan_shadow_1;
instance uniform vec4 fan_shadow_2;
instance uniform vec3 fan_shadow_strength;

float overlap_shade(vec2 point, vec4 caster) {
	vec2 relative = point - caster.xy;
	vec2 aligned = vec2(dot(relative, caster.zw), dot(relative, vec2(-caster.w, caster.z)));
	vec2 extent = abs(aligned) - vec2(0.5805, 0.8275);
	float rim = length(max(extent, vec2(0.0))) + min(max(extent.x, extent.y), 0.0) - 0.0645;
	return 1.0 - smoothstep(-0.015, 0.068, rim);
}

void fragment() {
	vec3 art = texture(print_art, UV).rgb;
	if (dot(fan_shadow_strength, vec3(1.0)) > 0.0) {
		vec2 point = (UV - 0.5) * vec2(1.29, 1.784);
		float overlap = max(fan_shadow_strength.x * overlap_shade(point, fan_shadow_0),
			max(fan_shadow_strength.y * overlap_shade(point, fan_shadow_1),
				fan_shadow_strength.z * overlap_shade(point, fan_shadow_2)));
		art *= 1.0 - overlap;
	}
	ALBEDO = art;
	// Draw after the dim layer while keeping 3D depth between fan cards.
	ALPHA = 1.0;
}
