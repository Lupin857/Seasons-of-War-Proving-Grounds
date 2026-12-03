shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_schlick_ggx;

uniform sampler2D cloth_art : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D cloth_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float color_strength : hint_range(0.0, 1.0) = 0.72;
uniform float dye_value : hint_range(0.0, 1.0) = 0.83;
uniform float weave_depth : hint_range(0.0, 2.0) = 0.82;

varying float roll_turn;

void vertex() {
	roll_turn = clamp(1.0 - NORMAL.y, 0.0, 1.0);
}

void fragment() {
	// Crop inside the binding so the original black surround stays outside the mat.
	vec2 print_uv = (vec2(32.0, 67.0) + UV * vec2(1615.0, 593.0)) / vec2(1680.0, 720.0);
	// Soften filigree at table distance without flattening the large motifs.
	vec2 texel = 1.0 / vec2(textureSize(cloth_art,0));
	vec2 dx = vec2(texel.x*3.0,0.0);
	vec2 dy = vec2(0.0,texel.y*3.0);
	vec3 dye = texture(cloth_art,print_uv).rgb * 0.64
		+ 0.09 * (texture(cloth_art,print_uv+dx).rgb + texture(cloth_art,print_uv-dx).rgb
		+ texture(cloth_art,print_uv+dy).rgb + texture(cloth_art,print_uv-dy).rgb);
	float value = dot(dye, vec3(0.2126, 0.7152, 0.0722));
	ALBEDO = mix(vec3(value), dye, color_strength) * (OUTPUT_IS_SRGB ? dye_value : pow(dye_value, 2.2));
	// Soft bounced light keeps the curved weave readable. The flat cloth
	// has zero fill, so the roll still settles into the same material.
	EMISSION = ALBEDO * (OUTPUT_IS_SRGB ? 0.24 : 0.10) * smoothstep(0.0, 0.65, roll_turn);
	NORMAL_MAP = textureGrad(cloth_normal, print_uv, dFdx(print_uv)*1.45, dFdy(print_uv)*1.45).rgb;
	NORMAL_MAP_DEPTH = weave_depth;
	ROUGHNESS = 0.94;
	SPECULAR = 0.12;
}
