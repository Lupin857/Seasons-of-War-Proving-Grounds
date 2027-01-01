shader_type canvas_item;
render_mode unshaded;

// Spent orders use screen-space Mirage grains behind the new physical hand.
// The hand may span two rows plus a rival deck and attached sheets.
uniform int card_count = 0;
uniform vec4 edges[64];
uniform vec2 viewport_size;

float side(vec2 a, vec2 b, vec2 p) {
	vec2 edge = b-a;
	return dot(vec2(-edge.y,edge.x),p-a);
}

void fragment() {
	vec2 p = SCREEN_UV * viewport_size;
	for (int i=0; i<card_count; i++) {
		vec4 ab = edges[i*2];
		vec4 cd = edges[i*2+1];
		vec4 bounds = vec4(side(ab.xy,ab.zw,p),side(ab.zw,cd.xy,p),
			side(cd.xy,cd.zw,p),side(cd.zw,ab.xy,p));
		if (all(greaterThanEqual(bounds,vec4(0.0))) || all(lessThanEqual(bounds,vec4(0.0)))) {
			discard;
		}
	}
	COLOR.a *= 1.0 - smoothstep(0.24,0.50,length(UV-0.5));
}
