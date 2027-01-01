shader_type spatial;
render_mode unshaded, depth_prepass_alpha;

// Wounds render in an isolated transparent viewport. Keep the key light
// fixed in view space, with the fibre directions rotating with the block.
#include "res://map/wound_grain.gdshaderinc"

void fragment() {
	vec4 sample_map = texture(relief,grain_uv);
	vec3 slope = sample_map.xyz * 2.0 - 1.0;
	vec3 n = normalize(normal_axis * slope.z + tangent_u * slope.x + tangent_v * slope.y);
	vec3 sun = normalize(vec3(-0.48,0.69,0.61));
	float lit = max(0.0,dot(n,sun));
	float height = sample_map.a;
	float spec = pow(max(dot(n,normalize(sun+vec3(0,0,1))),0.0),22.0);
	vec3 stain = vec3(0.73,0.105,0.052);
	ALBEDO = stain * height * (0.48+0.89*lit) + vec3(1.0,0.86,0.69)*spec*height*0.14;
	ALPHA = appearance;
}
