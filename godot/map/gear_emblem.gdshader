shader_type spatial;
render_mode shadows_disabled;

// Reuse the sword-and-shield stamp printed in the corner of Gear cards.
uniform sampler2D source : source_color, filter_linear_mipmap_anisotropic, repeat_disable;

void fragment() {
	vec2 offset = UV - vec2(0.5);
	vec2 pixel = vec2(67.0, 67.0) + offset * 134.0;
	ALBEDO = texture(source, pixel / vec2(textureSize(source, 0))).rgb;
	ALPHA = 1.0 - smoothstep(0.472,0.5,length(offset));
	ROUGHNESS = 0.72;
}
