uniform vec3 roll_center;
uniform vec3 roll_shape;
uniform float roll_weight = 0.;

// Shared by the moving and resting sheet so the fibers do not pop on landing.
vec3 paper_finish_normal(vec2 p, vec3 geometric, vec3 detailed, vec3 tangent, vec3 bitangent) {
	vec2 broad = textureLod(relief_map,p,2.).rg*2.-1.;
	vec3 fold = normalize(geometric+relief_strength*.76*(broad.x*tangent+broad.y*bitangent));
	return normalize(mix(detailed,fold,oasis_furl.z));
}

float roll_cover(vec2 pos) {
	vec2 gap = abs(pos - roll_center.xz) - roll_shape.xz;
	float d = length(vec2(gap.x,max(0.,gap.y))) / max(.001,roll_shape.y);
	return min(1.,roll_weight*(1.-smoothstep(.48,2.95,d))/(1.+.52*pow(max(d-.75,0.),2.)));
}
