#include "res://caravan_tab.gdshaderinc"
uniform sampler2D linen : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
global uniform float oasis_satin;
// The cloth and ink are shared by identical cards. Only the lifted copy
// sees the wider overhead softbox.
instance uniform float held_satin = 0.0;
uniform float caravan_fold=0.0;
uniform sampler2D print_art : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
// Keep mip filtering while sampling the small lettering at table distance.
uniform float footprint_scale : hint_range(0.5, 1.0) = 0.96;
uniform float print_contrast : hint_range(0.0, 0.5) = 0.08;
uniform vec4 print_tint : source_color = vec4(1.0);
uniform float paper_value : hint_range(0.0, 1.0) = 0.81;

void fragment() {
	// Eighty thread crossings across a portrait card. Maintain the pitch on
	// wide battlefields and fade out below two pixels per thread.
	float aspect = 0.723 * length(MODEL_MATRIX[0].xyz) / max(length(MODEL_MATRIX[2].xyz), 0.001);
	vec2 weave_uv = UV * vec2(aspect, 1.0) * 7.0;
	float density = max(length(dFdx(weave_uv)), length(dFdy(weave_uv))) * 16.0;
	float relief = 0.043 * (1.0 - smoothstep(0.31, 0.57, density));
	vec2 slopes = texture(linen, weave_uv).rg * 2.0 - 1.0;
	NORMAL = normalize(NORMAL + relief * (TANGENT * slopes.x + BINORMAL * slopes.y));
	vec3 reflected = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.0)).xyz;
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

#ifdef MAP_INSPECTOR
	// Render above the dim layer, with the same paper and light as the board.
	// Treat the camera-facing fan as flat stock at rest. Preserve tilt deltas.
	vec3 table_normal = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	NORMAL = normalize(NORMAL + (table_normal - vec3(0.0, 0.0, 1.0)) * smoothstep(0.9, 0.99, NORMAL.z));
	ALBEDO *= fan_transmission(UV);
	ALPHA = 1.0;
#endif

	// Flat stock is matte. When it tilts, the shared sun catches the satin
	// surface as a broad, low-intensity reflection.
	vec3 world_normal = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	float satin = smoothstep(0.04, 0.23, length(world_normal.xz));
	ROUGHNESS = mix(0.86, 0.57, satin);
	SPECULAR = mix(0.06, 0.19, satin);

	// A broad strip of window light in the room. The reflected view ray
	// naturally shifts across either side of the stock during tilt and travel.
	float across = dot(reflected, normalize(vec3(1.0, 0.0, -0.32))) - 0.067;
	float sheen = exp(-145.0 * across * across) * smoothstep(0.4, 0.85, reflected.y);
	if (held_satin > 0.0) {
		// Bound the reflected light's travel to keep a satin band visible at
		// both tilt extremes. The local linen normal breaks up its edges.
		float travel = across * 3.4;
		float center = 0.47 * travel * inversesqrt(1.0 + travel * travel);
		float band = dot(UV - 0.5, vec2(1.0, 0.43)) - center;
		float softbox = 0.12 + 1.04 * exp(-26.0 * band * band);
		sheen = mix(sheen, softbox, held_satin);
	}
	EMISSION = vec3(1.0, 0.94, 0.83) * oasis_satin * sheen * (OUTPUT_IS_SRGB ? 0.042 : 0.014);
}
