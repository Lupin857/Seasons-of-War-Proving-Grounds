shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;
#include "res://map/brass.gdshaderinc"

uniform sampler2D coin_art : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D wave_mask : filter_linear_mipmap_anisotropic, repeat_disable;
// RG holds tangent slopes, B the height of the cut relative to the brass.
uniform sampler2D wave_relief : filter_linear_mipmap_anisotropic, repeat_disable;
instance uniform float wear_seed = 0.0;
varying float side;
varying float height_fraction;

void vertex() {
	side = VERTEX.y < 0.0 ? -1.0 : 1.0;
	height_fraction = VERTEX.y / .022;
}

void fragment() {
	vec2 face = vec2(UV.x*side,UV.y);
	float cap = smoothstep(.92,.99,abs(height_fraction));
	float rim = smoothstep(.42,.495,length(UV));
	vec2 stamp = .5 + .90*face;
	vec3 cut = texture(wave_relief,stamp).rgb;
	float lapis = texture(wave_mask,stamp).r*cap;
	vec2 grain_uv = UV*.71 + fract(vec2(.397,.791)*wear_seed) + .5;
	vec3 photo = texture(coin_art,stamp).rgb;
	vec3 detail = texture(brass_detail,grain_uv).rgb;
	float polish = detail.b;
	// Keep the photographed gold and lapis intact. Wear varies the finish only.
	vec2 slope = detail.rg*2.0-1.0;
	slope *= mix(.14,.74,rim)*(1.0-lapis);
	slope += (cut.rg*2.0-1.0)*cap*vec2(side,1.0);
	NORMAL = brushed_normal(NORMAL,VERTEX,UV,slope,0.0);
	ALBEDO = photo;
	// Polish the edge only. Preserve contrast behind the tiny price glyphs.
	float blend = oasis_brass_env.x*rim;
	METALLIC = mix(mix(.76,brass_alloy(0.),blend),.035,lapis);
	ROUGHNESS = mix(brass_satin(mix(.46,.37,blend),polish,.53*rim,0.0),.47+.08*polish,lapis);
	AO = 1.0-.22*cap*(1.0-cut.b);

	RADIANCE = vec4(brass_reflection(NORMAL,VIEW,ROUGHNESS,rim,blend*(1.-lapis)),1.0);
}
