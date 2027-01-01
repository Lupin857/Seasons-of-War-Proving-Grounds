shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled;
#include "res://map/opening_spool.gdshaderinc"
#include "res://map/table_relief.gdshaderinc"
uniform float roll_weight;
uniform float shadow_strength = 1.;
global uniform vec4 oasis_contact;
varying vec2 p;

void vertex() {
	// Contact stays directly under the binding. The mesh casts the sunlight.
	p = VERTEX.xz;
}

void fragment() {
	float drop = drop_height();
	float remaining = length_of_sheet()-laid_length();
	float coil_radius = radius_at(remaining);
	vec2 q = p/span+.5;
	float edge_lift = cloth_profile(clamp(q,vec2(0.),vec2(1.)));
	float width = max(.001,(.026+drop*.26)*oasis_contact.z);
	float at = .5*span.x+roll_side*p.x;
	float seam = 1.-smoothstep(-width,width,at-laid_length());
	vec2 edge = (abs(q-.5)-.5)*span;
	float inside = 1.-smoothstep(-width,width,max(edge.x,edge.y));
	float sheet = texture(printed,q,1.+drop*2.).a*inside*seam;
	float bottom = max(abs(at-laid_length())-.14*coil_radius,abs(p.y)-.48*span.y);
	float line = 1.-smoothstep(-width,.12+width,bottom);
	float wound = smoothstep(0.,.55,remaining);
	float contact = max(sheet*(1.-smoothstep(.025,.09,edge_lift+.022)),line*wound*roll_weight);
	ALBEDO = vec3(.012,.006,.003);
	ALPHA = min(.94,shadow_strength*.29*contact*oasis_contact.x*exp(-drop*10.));
}
