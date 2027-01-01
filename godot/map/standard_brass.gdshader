shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://map/brass.gdshaderinc"
#include "res://map/standard_release.gdshaderinc"
instance uniform float sand_loss = 0.0;
varying vec3 holder_point;

void vertex() {
	holder_point = VERTEX;
}

uniform float normal_strength : hint_range(0.,3.) = 1.;
uniform float height_strength : hint_range(0.,3.) = 1.;

void fragment() {
	if (sand_loss > 0.0 && sand_loss >= standard_release(holder_point)) { discard; }
	vec3 grain = texture(brass_detail, UV).rgb;
	vec3 metal = texture(brass, UV).rgb;
	// Tarnish gathers in the recessed turns while the exposed shoulders
	// pick up narrow highlights from the same room lights as the bell.
	float groove = smoothstep(.06, .85, UV2.x);
	float shoulder = smoothstep(.1,.7,NORMAL.y) * (1.0-groove);
	// The normal bake stores polish in B. Reconstruct its source height
	// from the corresponding brass sample and add fine circumferential cuts.
	float h = dot(pow(max(metal,vec3(0.)),vec3(1./2.2)),vec3(.2126,.7152,.0722));
	float phase = UV.y*465.;
	float lathe = sin(phase)*(1.-smoothstep(1.4,3.,fwidth(phase)));
	float tooling = height_strength*(.0017*(h-.5) + .00032*lathe - .00095*groove);
	NORMAL = brushed_normal(NORMAL,VERTEX,UV,normal_strength*(grain.rg*2.-1.),tooling);
	float tarnish = groove*(1.-.5*grain.b);
	ALBEDO = mix(vec3(.47,.28,.102),metal,.5)*(1.-.68*tarnish);
	ROUGHNESS = brass_satin(.32+.035*lathe,grain.b,.38*shoulder,tarnish);
	METALLIC = brass_alloy(tarnish);
	AO = 1.-.54*groove;

	RADIANCE = vec4(brass_reflection(NORMAL,VIEW,ROUGHNESS,shoulder,1.),1.);
}
