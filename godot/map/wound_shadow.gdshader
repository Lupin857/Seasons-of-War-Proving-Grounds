shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

#include "res://map/wound_release.gdshaderinc"
uniform float progress = 0.0;
uniform vec3 shed_axis = vec3(0.,1.,0.);
uniform float shed_phase = 0.0;
uniform vec2 dust = vec2(0.);
global uniform vec2 oasis_sun_slope;
uniform mat3 axes;
uniform float height;
uniform float fade;
uniform float strength;
uniform float softness;
global uniform vec4 oasis_contact;
uniform vec2 card_center;
uniform vec2 card_half;

// Each projected cube axis gives a pair of parallel supporting lines.
// Their intersection is the cube's silhouette, including mid-tumble.
float strip(vec2 p, vec2 a, vec2 b, vec2 c) {
	if (dot(a,a)<0.000001) { return -10.0; }
	vec2 n = normalize(vec2(-a.y,a.x));
	return abs(dot(p,n)) - 0.48*(abs(dot(b,n))+abs(dot(c,n)));
}

float footprint(vec2 p) {
	vec2 a = axes[0].xz;
	vec2 b = axes[1].xz;
	vec2 c = axes[2].xz;
	return max(strip(p,a,b,c),max(strip(p,b,c,a),strip(p,c,a,b)));
}

void fragment() {
	vec2 p = (UV-0.5)*3.8;
	if (any(greaterThan(abs(p-card_center),card_half))) { discard; }
	float extent = 0.5*(abs(axes[0].y)+abs(axes[1].y)+abs(axes[2].y));
	float gap = max(0.0,height-extent);
	float contact = footprint(p);
	float width = max(0.035,softness*(0.13+0.22*gap));
	float tight = (1.0-smoothstep(-0.045,width,contact))*exp(-7.0*gap);
	if (progress > 0.0 && tight > 0.0) {
		// The contact comes from the underside of the remaining wood.
		// Clamp the penumbra samples back to the bevel of the support face.
		vec3 local = transpose(axes) * vec3(p.x,-extent,p.y);
		float release = wound_release(clamp(local,vec3(-.48),vec3(.48)),shed_axis,shed_phase);
		tight *= smoothstep(progress-.035,progress+.035,release);
	}
	float shade = .44*tight;
	if (progress > 0. && dust.x > 0.) {
		// Project one diffuse lobe for the low grains onto the card local
		// plane. Lose it before the card flips, even if a cloud lives longer.
		vec3 sun = vec3(oasis_sun_slope.x,0.,oasis_sun_slope.y);
		vec2 projected = vec2(dot(sun,normalize(MODEL_MATRIX[0].xyz)),
			-dot(sun,normalize(MODEL_MATRIX[1].xyz)));
		vec2 drift = (axes*shed_axis).xz*dust.y*progress;
		vec2 center = drift + projected/max(1.,length(projected))*.30;
		float plume = smoothstep(.10,.55,progress)*(1.-smoothstep(.60,.98,progress));
		float radius = .82+.38*progress;
		shade += .085*dust.x*plume*(1.-smoothstep(.02,radius,length(p-center)))*exp(-2.*gap);
	}
	ALBEDO = vec3(0.003,0.001,0.0005);
	ALPHA = min(0.92,shade*strength*oasis_contact.x)*fade;
}
