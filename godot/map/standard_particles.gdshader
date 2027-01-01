shader_type particles;
render_mode disable_force, disable_velocity;
#include "res://map/standard_release.gdshaderinc"
#include "res://map/standard_panel.gdshaderinc"

uniform sampler2D metal_points : filter_nearest, repeat_disable;
uniform sampler2D weave : source_color, filter_linear, repeat_disable;
uniform vec3 hang;
uniform vec2 gust_seed;
uniform vec2 erosion_axis;

vec2 variation(vec3 p) {
	return vec2(wound_hash(p+2.8),wound_hash(p+6.3));
}

#include "res://map/battle_grains.gdshaderinc"

void start() {
	vec3 seed = vec3(float(INDEX),gust_seed);
	vec2 uv = variation(seed);
	vec3 p;
	if (INDEX % 2u == 0u) {
		p = texelFetch(metal_points,ivec2(int(INDEX)/2,0),0).xyz;
		COLOR = vec4(0.47,0.28,0.102,0.0);
	} else {
		// The same 17 by 9 surface drives the loose cloth and its grains.
		vec3 offset = sheet(uv);
		p = hang + offset;
		COLOR = vec4(textureLod(weave,vec2(.32+uv.x*.10,.11-offset.y),0.0).rgb*1.52,0.0);
	}
	CUSTOM = vec4(p,standard_release(p));
	TRANSFORM[0].xyz = vec3(0.0);
	TRANSFORM[1].xyz = vec3(0.0);
	TRANSFORM[2].xyz = vec3(0.0);
}
