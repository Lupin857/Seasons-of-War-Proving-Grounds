shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled;

#include "res://map/table_relief.gdshaderinc"
global uniform vec4 oasis_contact;
uniform bool paper;
uniform sampler2D cutout : filter_linear, repeat_disable;
uniform vec2 direction;
uniform vec2 span;
uniform float shadow_strength = 1.;

// Golden-angle disk, radius sqrt(i+.5), angle i*2.39996. Retain all
// twelve taps in their original order without per-pixel trigonometry.
const vec2 SHADOW_TAPS[12] = {
	vec2(0.707106769, 0.000000000),
	vec2(-0.903086185, 0.827306211),
	vec2(0.138222158, -1.575085640),
	vec2(1.138299108, 1.484680295),
	vec2(-2.088897467, -0.369469047),
	vec2(1.978760958, -1.258771420),
	vec2(-0.661816597, 2.462112665),
	vec2(-1.262299061, -2.430350065),
	vec2(2.738594055, 1.000050902),
	vec2(-2.848989964, 1.176118851),
	vec2(1.373321652, -2.934959412),
	vec2(1.015032887, 3.235692978)
};

float coverage(vec2 p) {
	vec2 q = p / span + 0.5;
	if (any(lessThan(q, vec2(0.0))) || any(greaterThan(q, vec2(1.0)))) { return 0.0; }
	return texture(cutout, q).a;
}

void fragment() {
	// Sample the torn outline and individual fringe threads, never a rectangle.
	vec2 p = (UV - 0.5) * (span + 0.48);
	vec2 uv = clamp(p / span + 0.5, vec2(0.0), vec2(1.0));
	float lift = 0.;
	if (has_surface_relief(uv, vec2(0.), paper)) {
		lift = paper ? paper_curl(uv) : cloth_profile(uv);
		if (paper) { lift += paper_furl(uv,span.x).y; }
	}
	float altitude = max(0.004, lift + (paper ? 0.025 : 0.022));
	// The surface mesh casts the directional shadow. Only attenuate adjacent fill here.
	float blur = (paper ? .009 : .013)*oasis_contact.z;
	float contact = coverage(p - direction * mix(.025,.006,oasis_contact.w));
	if (paper && oasis_depth_tests.z>0. && (uv.x<.06 || uv.x>.94 || uv.y<.06 || uv.y>.94)) {
		vec2 radius = vec2(.032+.18*altitude,0.);
		float near_sheet = coverage(p+radius)+coverage(p-radius)+coverage(p+radius.yx)+coverage(p-radius.yx);
		contact += near_sheet*.48*oasis_depth_tests.z;
	}
	float shade = 0.0;
	for (int i = 0; i < 12; i++) {
		vec2 sample_pos = p + SHADOW_TAPS[i] * blur;
		shade += coverage(sample_pos);
	}
	ALBEDO = vec3(0.012, 0.006, 0.003);
	ALPHA = min(.94,shadow_strength*oasis_contact.x*(.12*contact+(paper ? .23 : .34)*shade/12.)*(1.-smoothstep(.025,.09,altitude)));
}
