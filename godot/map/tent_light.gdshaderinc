// A broad, continuous transmission field shared by table, opening and cards.
// xy = contrast and drift phase, z = rim strength, w = tent enabled.
global uniform vec4 oasis_tent;

float tent_light(vec3 world, float response) {
	if (oasis_tent.x <= 0.) { return 1.; }
	vec2 p = world.xz + world.y*vec2(.60,.86);
	float phase = oasis_tent.y;
	// Long soft patches, without hard canopy seams crossing the lettering.
	float warp = sin(dot(p,vec2(.17,.46)) + .4*sin(phase));
	float sky = .55*sin(dot(p,vec2(-.37,.24)) + .86 + .65*warp + .30*sin(phase))
		+ .32*cos(dot(p,vec2(.21,.81)) - .43 + .28*cos(phase*.7))
		+ .13*sin(dot(p,vec2(.92,-.51)) + warp);
	return 1. + oasis_tent.x * response * (sky-.14);
}
