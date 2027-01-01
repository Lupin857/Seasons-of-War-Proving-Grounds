global uniform vec4 oasis_brass_window;
uniform samplerCube tent_room : filter_linear_mipmap;
// Blend, brightness, mip bias, contrast. Finish controls adjust the physical
// surface separately from the environment and the existing adjustable key.
global uniform vec4 oasis_brass_env;
global uniform vec4 oasis_brass_finish; // grain, polish, recesses, tray reflection
global uniform vec2 oasis_brass_turn;
uniform sampler2D brass : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D brass_detail : filter_linear_mipmap_anisotropic, repeat_enable;

// Recover the UV frame in view space. The lathed bowls and swept tray have
// planar UVs and no stored tangents. Attenuate relief where UVs collapse.
vec3 brushed_normal(vec3 n, vec3 p, vec2 uv, vec2 slope, float tooling) {
	vec3 px = dFdx(p), py = dFdy(p);
	vec3 x = cross(py,n), y = cross(n,px);
	vec2 ux = dFdx(uv), uy = dFdy(uv);
	vec3 u = x * ux.x + y * uy.x;
	vec3 v = x * ux.y + y * uy.y;
	float facing = sign(dot(px,x));
	vec3 grain = (u*slope.x + v*slope.y) * inversesqrt(max(max(dot(u,u),dot(v,v)),1e-20));
	vec3 marks = (x*dFdx(tooling) + y*dFdy(tooling)) / max(max(length(x),length(y)),1e-9);
	float brush = mix(1.,oasis_brass_finish.x,oasis_brass_env.x);
	return normalize(n + facing * (grain * (.72*brush) - marks));
}

float brass_satin(float satin, float polish, float rim, float cut) {
	float patina = mix(1.,oasis_brass_finish.z,oasis_brass_env.x);
	return clamp(satin + .28*(.5-polish) - .18*rim + .18*cut*patina
		- oasis_brass_env.x*oasis_brass_finish.y*(1.-clamp(cut,0.,1.)),.22,.78);
}

// Two broad room lights in reflection space. The bell's transparent viewport
// and the board share the same virtual surroundings without reflection probes.
vec3 brass_room(vec3 n, vec3 eye, float satin) {
	vec3 r = reflect(-eye,n);
	float spread = satin*satin;
	float window = pow(max(dot(r,normalize(vec3(-.62,.58,.54))),0.0), 32.0/(1.0+9.0*spread));
	float bounce = pow(max(dot(r,normalize(vec3(.92,-.18,.33))),0.0), 12.0/(1.0+5.0*spread));
	// A broad reflected opening in the same view space as the room lights.
	// xyz encodes the centre divided by angular variance, w is peak radiance.
	vec3 axis = oasis_brass_window.xyz;
	float opening = exp(min(0.0, dot(r,axis)-length(axis))/(1.0+2.0*spread));
	vec3 original = vec3(.125,.115,.105) + (1.0-spread) * (
		vec3(1.0,.94,.83)*opening*oasis_brass_window.w +
		vec3(.92,.89,.84)*window + vec3(.58,.43,.32)*bounce);
	if (oasis_brass_env.x<=0.) { return original; }
	vec2 turn = oasis_brass_turn;
	vec3 dir = vec3(mat2(turn,vec2(-turn.y,turn.x))*r.xy,r.z);
	// One lookup into the pre-baked room. Broader reflections use lower mips.
	vec3 tent = textureLod(tent_room,dir,clamp(3.2+5.8*satin+oasis_brass_env.z,0.,8.)).rgb;
	tent = max(vec3(.014),mix(vec3(.24),tent,oasis_brass_env.w));
	vec3 hybrid = original + (1.-spread)*(tent-vec3(.10,.075,.05))*oasis_brass_env.y;
	return mix(original,max(vec3(.01),hybrid),oasis_brass_env.x);
}

// The standard's exposed alloy and dark reflected tabletop band. Other
// pieces blend into this finish only on metal, leaving inlays untouched.
float brass_alloy(float tarnish) {
	return .97-.32*tarnish;
}

vec3 brass_reflection(vec3 n, vec3 eye, float satin, float shoulder, float weight) {
	vec3 room = brass_room(n,eye,satin);
	float horizon = smoothstep(-.28,.18,reflect(-eye,n).y);
	return room * mix(1.,.68+.65*horizon+.36*shoulder,weight);
}
