shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
uniform sampler2D nap : filter_linear_mipmap_anisotropic, repeat_disable;
uniform int kind = 0;
global uniform vec4 oasis_case_finish;
varying vec2 cloth;

// Vary the direction of the nap over soft patches in case coordinates.
float pile_seed(vec2 cell) {
	vec3 q = fract(cell.xyx*vec3(.1031,.1030,.0973));
	q += dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}

float nap_patch(vec2 p) {
	vec2 cell = floor(p);
	vec2 t = smoothstep(vec2(0.),vec2(1.),fract(p));
	return mix(mix(pile_seed(cell),pile_seed(cell+vec2(1.,0.)),t.x),
		mix(pile_seed(cell+vec2(0.,1.)),pile_seed(cell+vec2(1.)),t.x),t.y);
}

void vertex() {
	cloth = VERTEX.xz;
}

void fragment() {
	// Borrow only the unprinted relief data from the game's existing linen.
	// Change the grain direction and scale between the pile and its underlay.
	vec2 uv = .5 + cloth*vec2(.082,.154);
	vec3 grain = texture(nap,uv).rgb;
	vec3 under = texture(nap,.5+cloth.yx*vec2(.1,.082)).rgb;
	vec2 slope = (grain.rg-.5)+(under.gr-.5)*.52;
	vec3 xt = normalize((VIEW_MATRIX * MODEL_MATRIX[0]).xyz);
	vec3 zt = normalize((VIEW_MATRIX * MODEL_MATRIX[2]).xyz);
	NORMAL = normalize(NORMAL+(xt*slope.x+zt*slope.y)*(kind==1 ? .64 : .25));
	float pile = clamp(1.+(grain.b-.5)*1.23+(under.b-.5)*.72,.46,1.65);
	if (kind == 1) {
		float x = abs(abs(cloth.x)-3.53);
		float stitch = (1.-smoothstep(.003,.009,abs(x-.082))) *
			smoothstep(-.16,.35,cos(cloth.y*133.));
		float edge = smoothstep(.085,.111,x);
		ALBEDO = mix(vec3(.093,.032,.014)*pile,vec3(.40,.21,.073),stitch*.77)*(1.-.56*edge);
		ROUGHNESS = .59+.21*grain.b;
		SPECULAR = .22;
	} else {
		vec2 to_edge = vec2(4.04,2.20)-abs(cloth);
		float border = smoothstep(0.,.16,min(to_edge.x,to_edge.y));
		vec2 bias = mat2(vec2(.88,.47),vec2(-.47,.88))*cloth;
		float brushed = .56*nap_patch(bias*2.1)+.30*nap_patch(bias*5.7)+.14*nap_patch(bias*18.);
		float lay = clamp(.5+(brushed-.5)*oasis_case_finish.y+dot(VIEW,zt)*.11,0.,1.);
		vec3 thread = mix(vec3(.003,.014,.007),vec3(.008,.047,.024),lay);
		if (kind == 2) { thread *= .48; }
		ALBEDO = thread*mix(1.,pile,.27)*(.61+.39*border)*oasis_case_finish.x;
		ROUGHNESS = .91-.11*lay;
		SPECULAR = .06;
		RIM = .19;
		RIM_TINT = .87;
	}
}
