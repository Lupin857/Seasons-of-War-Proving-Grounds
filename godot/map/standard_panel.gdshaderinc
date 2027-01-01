uniform vec3 panel[153];

vec3 sheet(vec2 q) {
	vec2 g = clamp(q,vec2(0.),vec2(1.))*vec2(16.,8.);
	ivec2 ij = min(ivec2(floor(g)),ivec2(15,7));
	int k = ij.y*17+ij.x;
	vec2 f = g-vec2(ij);
	return mix(mix(panel[k],panel[k+1],f.x),mix(panel[k+17],panel[k+18],f.x),f.y);
}
