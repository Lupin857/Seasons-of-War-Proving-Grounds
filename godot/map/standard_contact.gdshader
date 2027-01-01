shader_type spatial;
render_mode unshaded, depth_draw_never, shadows_disabled;
global uniform vec4 oasis_contact;

// The staff and fabric cast their own sun shadows. Only the foot touches the card.
void fragment() {
	float radius = length(UV - .5);
	ALBEDO = vec3(.022,.011,.004);
	ALPHA = min(.82,.56*(1.-smoothstep(.25,.5,radius))*oasis_contact.x);
}
