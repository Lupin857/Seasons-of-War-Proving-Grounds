shader_type particles;
render_mode disable_force, disable_velocity;
#include "res://map/wound_release.gdshaderinc"

uniform vec3 shed_axis;
uniform float shed_phase;
uniform float red_tint = 1.0;
uniform vec2 gust_seed;
uniform vec2 erosion_axis;

vec2 variation(vec3 p) {
	return vec2(wound_hash(p + 3.7),wound_hash(p + 5.1));
}

#include "res://map/battle_grains.gdshaderinc"

void start() {
	vec3 seed = vec3(float(INDEX), shed_phase, float(INDEX) * 0.27);
	vec3 p = vec3(wound_hash(seed + 1.7),wound_hash(seed + 4.3),wound_hash(seed + 7.8)) - 0.5;
	if (!wound_inside(p)) { ACTIVE = false; }
	// Until release, xyz is a point inside the original solid.
	CUSTOM = vec4(p,wound_release(p,shed_axis,shed_phase));
	COLOR = vec4(mix(vec3(0.20,0.043,0.012),vec3(0.59,0.015,0.008),red_tint),0.0);
	TRANSFORM[0].xyz = vec3(0.0);
	TRANSFORM[1].xyz = vec3(0.0);
	TRANSFORM[2].xyz = vec3(0.0);
}
