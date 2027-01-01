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
#ifdef MAP_INSPECTOR
	// A narrow contact band and a softer falloff on the receiving print.
	float contact = 1.0 - smoothstep(-0.008, 0.046, rim);
	float diffuse = 1.0 - smoothstep(-0.025, 0.116, rim);
	return mix(contact, diffuse, 0.54);
#else
	return 1.0 - smoothstep(-0.015, 0.068, rim);
#endif
}

float fan_transmission(vec2 uv) {
	if (dot(fan_shadow_strength, vec3(1.0)) > 0.0) {
		vec2 point = (uv - 0.5) * vec2(1.29, 1.784);
		float overlap = max(fan_shadow_strength.x * overlap_shade(point, fan_shadow_0),
			max(fan_shadow_strength.y * overlap_shade(point, fan_shadow_1),
				fan_shadow_strength.z * overlap_shade(point, fan_shadow_2)));
		return 1.0 - overlap;
	}
	return 1.0;
}
