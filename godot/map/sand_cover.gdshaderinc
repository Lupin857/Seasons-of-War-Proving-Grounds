// Canvas grains have no 3D depth buffer. Reject births and mask drift behind
// the projected prints above this emitter, including a moving hand fan.
uniform int cover_count = 0;
uniform vec4 cover_edges[16];

float side_of(vec2 a, vec2 b, vec2 p) {
	vec2 e = b - a;
	return dot(vec2(-e.y, e.x), p - a);
}

bool covered(vec2 p) {
	for (int i = 0; i < cover_count; ++i) {
		vec4 ab = cover_edges[2*i];
		vec4 cd = cover_edges[2*i+1];
		vec4 d = vec4(side_of(ab.xy, ab.zw, p), side_of(ab.zw, cd.xy, p),
			side_of(cd.xy, cd.zw, p), side_of(cd.zw, ab.xy, p));
		if (all(greaterThanEqual(d, vec4(0.0))) || all(lessThanEqual(d, vec4(0.0)))) {
			return true;
		}
	}
	return false;
}
