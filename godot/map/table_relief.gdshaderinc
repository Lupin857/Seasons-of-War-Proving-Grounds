global uniform vec4 oasis_depth_tests;
global uniform vec4 oasis_furl; // retained turn, width multiplier

// Return the horizontal contraction and rise of the last turn of each roll.
// The scanned sheet has a tapered transparent border outside its torn edge.
// Measure the strip in from that edge and reserve a flat seat for the bell.
vec2 paper_furl(vec2 uv, float sheet_width) {
	float edge = min(uv.x,1.-uv.x);
	if (oasis_furl.x <= 0. || edge >= .065) { return vec2(0.); }
	float side = sign(uv.x-.5);
	float trim = mix(side < 0. ? .025 : .021,.011,uv.y);
	float seat = side > 0. ? 1.-smoothstep(.075,.19,abs(uv.y-.5)) : 0.;
	float scale = clamp(oasis_furl.y,.5,2.);
	float width = mix(.028*min(scale,1.)+.012*max(scale-1.,0.),.014+.003*scale,seat);
	float run = max(0.,width+trim-edge)*sheet_width;
	if (run <= 0.) { return vec2(0.); }
	float turn = oasis_furl.x*(.94+.076*sin(uv.y*10.+side*1.8));
	float radius = width*sheet_width/max(.001,turn);
	// Continue tangent to the arc beyond the lip. Even the outermost mesh
	// vertices under the transparent fringe cannot curl back through the print.
	float angle = min(run/radius,1.30);
	float extra = run-radius*angle;
	vec2 cs = vec2(cos(angle),sin(angle));
	return vec2(side*(radius*cs.y+extra*cs.x-run),radius*(1.-cs.x)+extra*cs.y);
}
// Heights are in table units. Paper stays flat underneath the cards and
// their contact decals; the largest curls are on the two open side margins.
float paper_curl(vec2 uv) {
	vec2 edge = min(uv, 1.0 - uv);
	float side = 1.0 - smoothstep(0.017, 0.054, edge.x);
	float end = 1.0 - smoothstep(0.0, 0.052, edge.y);
	float free_end = smoothstep(0.26, 0.38, abs(uv.x - 0.5));
	float along = uv.y * 23.0 + uv.x * 5.0;
	float ripple = 0.072 + 0.034 * sin(along) + 0.021 * sin(along * 2.7);
	float paper_lift = side * ripple + end * free_end * (0.061 + 0.033 * cos(uv.x * 59.0) + 0.048 * side);
	return paper_lift*(1.+.30*oasis_depth_tests.z);
}

uniform float cloth_phase = 0.0;
uniform float cloth_thickness = 1.0;
uniform float cloth_corner = 1.0;
uniform float cloth_ripple = 1.0;

vec2 binding_distance(vec2 uv) {
	// Distance from the two measured bindings, in fractions of rug depth.
	vec4 trim = mix(vec4(31.,28.,46.,27.),vec4(19.,12.,12.,15.),cloth_phase)
		/ vec4(3072.,622.,3072.,622.);
	return min(uv-trim.xy,1.0-uv-trim.zw) * vec2(7.26,1.);
}

// Conservative bounds for the smoothstep falloffs below and in paper_curl.
// Include the normal stencil so its inner edge stays smooth at every scale.
bool has_surface_relief(vec2 uv, vec2 padding, bool is_paper) {
	if (is_paper) {
		vec2 margins = min(uv, 1.0-uv) - padding;
		return margins.x <= .065 || margins.y <= .053;
	}
	vec2 edge = binding_distance(uv) - padding * vec2(7.26,1.);
	return min(edge.x,edge.y) <= .076 || (edge.x <= .241 && edge.y <= .171);
}

float cloth_profile(vec2 uv) {
	vec2 edge = binding_distance(uv);
	float binding = min(edge.x,edge.y);
	float weave_offset = cloth_phase*3.91;
	float thread = sin(uv.x*199.0 + uv.y*16.0 + weave_offset);
	float seam = 1.0-smoothstep(.002,.027,abs(binding-.018));
	float hem = 1.0-smoothstep(.0,.024,binding);
	float loose = 1.0-smoothstep(.018,.075,binding);
	float weave_wave = sin(uv.x*59.0 + uv.y*7.0 + weave_offset) + .45*thread;
	float tip = (1.0-smoothstep(.0,.24,edge.x))*(1.0-smoothstep(.0,.17,edge.y));
	float high = .71+.26*cos(weave_offset+uv.x*3.+uv.y*5.);
	// Roll over to a darker rounded edge, leaving the central contact plane
	// invariant for cards. The outermost tassels drop back to the paper.
	float drape = 1.0-smoothstep(.01,.082,-edge.x);
	float rise = (.016+.002*thread)*seam*cloth_thickness
		+ cloth_ripple*loose*(.009+.007*weave_wave)+tip*.047*cloth_corner*high;
	return max(-.019, rise*drape-hem*.017);
}
