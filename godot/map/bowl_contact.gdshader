shader_type spatial;
render_mode unshaded, blend_mix, shadows_disabled, depth_draw_never;
instance uniform float elevation = 0.0;
global uniform vec4 oasis_contact;
void vertex() {
	// Level the contact patch as the bowl rocks. The bowl mesh casts its own shadow.
	vec3 center = MODEL_MATRIX[3].xyz;
	float diameter = length(MODEL_MATRIX[0].xyz);
	vec3 ground = center + vec3(VERTEX.x,0.0,VERTEX.z)*diameter;
	VERTEX = (inverse(MODEL_MATRIX)*vec4(ground,1.0)).xyz;
}
void fragment() {
	vec2 p = (UV - 0.5) * 1.5;
	float foot = 1.0 - smoothstep(0.24,0.395,length(p));
	float soft = 1.0 - smoothstep(0.335,0.49+min(.23,.1*oasis_contact.z),length(p));
	ALBEDO = vec3(.018,.008,.004);
	ALPHA = min(.9,(foot*.34+soft*.36)*oasis_contact.x)*exp(-elevation*6.0);
}
