shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;
#include "res://map/brass.gdshaderinc"

uniform vec4 tint : source_color;
uniform float satin;
uniform float texture_weight;

void fragment() {
	vec3 detail = texture(brass_detail,UV).rgb;
	vec3 metal = texture(brass,UV).rgb;
	NORMAL = brushed_normal(NORMAL,VERTEX,UV,detail.rg*2.0-1.0,0.0);
	ALBEDO = tint.rgb * mix(vec3(1.0),metal,texture_weight);
	// The dark base and patina rings keep their original finish.
	float burnished = .62*oasis_brass_env.x*(1.-smoothstep(.32,.44,satin));
	METALLIC = mix(.71+.15*detail.b,brass_alloy(0.),burnished);
	ROUGHNESS = brass_satin(satin,detail.b,0.0,0.0);

	RADIANCE = vec4(brass_reflection(NORMAL,VIEW,ROUGHNESS,smoothstep(.1,.7,NORMAL.y),burnished),1.0);
}
