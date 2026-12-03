shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;

#include "res://caravan_tab.gdshaderinc"
uniform float caravan_fold=0.0;
uniform sampler2D print_art : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
// Keep mip filtering while sampling the small lettering at table distance.
uniform float footprint_scale : hint_range(0.5, 1.0) = 0.96;
uniform float print_contrast : hint_range(0.0, 0.5) = 0.08;
uniform vec4 print_tint : source_color = vec4(1.0);
uniform float paper_value : hint_range(0.0, 1.0) = 0.81;

void fragment() {
	if (caravan_fold>0.0 && UV.y>caravan_tab_edge(UV.x,caravan_fold)) {discard;}
	vec2 dx = dFdx(UV);
	vec2 dy = dFdy(UV);
	vec2 gx = dx * footprint_scale;
	vec2 gy = dy * footprint_scale;
	vec3 ink = textureGrad(print_art, UV, gx, gy).rgb;
	vec3 surround = 0.25 * (
		textureGrad(print_art, UV + dx, gx, gy).rgb +
		textureGrad(print_art, UV - dx, gx, gy).rgb +
		textureGrad(print_art, UV + dy, gx, gy).rgb +
		textureGrad(print_art, UV - dy, gx, gy).rgb);
	vec3 print_color = clamp(ink + clamp((ink - surround) * print_contrast, vec3(-0.02), vec3(0.02)), vec3(0.0), vec3(1.0));

	ALBEDO = print_color * print_tint.rgb * (OUTPUT_IS_SRGB ? paper_value : pow(paper_value, 2.2));

	// Flat stock is matte. When it tilts, the shared sun catches the satin
	// surface as a broad, low-intensity reflection.
	vec3 world_normal = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	float satin = smoothstep(0.04, 0.23, length(world_normal.xz));
	ROUGHNESS = mix(0.86, 0.57, satin);
	SPECULAR = mix(0.06, 0.19, satin);
}
