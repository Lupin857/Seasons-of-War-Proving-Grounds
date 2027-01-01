shader_type spatial;
render_mode unshaded, skip_vertex_transform, cull_disabled, depth_draw_never, shadows_disabled;
uniform float phase;
uniform float dust;
uniform float warmth;
uniform float side;
uniform float spread;
uniform float scale_factor;
uniform bool finish;
#include "res://map/opening_spool.gdshaderinc"
varying vec4 grain_color;
varying float wisp;

float roll_hash(float n) {
	vec3 q = fract(vec3(n)*vec3(0.1031,0.11369,0.13787));
	q += dot(q,q.yzx + 19.19);
	return fract((q.x + q.y)*q.z);
}

void vertex() {
	float id = float(INSTANCE_ID) + 0.14 + (side+1.0)*137.0;
	wisp = roll_hash(id+8.)*6.283;
	float row = roll_hash(id + 112.0) - 0.5;
	float power = roll_hash(id + 203.0);
	float dir = mod(float(INSTANCE_ID),2.0) == 0.0 ? -1.0 : 1.0;
	float t = clamp((phase-0.09*roll_hash(id))/0.91,0.0,1.0);
	float carry = t*(2.0-t);
	bool paper = side == 0.0;
	float base = (paper ? dir : side)*laid_length() - (paper ? 0. : side*span.x*.5);
	// Escape the footprint of the wound cloth before spreading slowly.
	float rim = radius_at(length_of_sheet()-laid_length())*smoothstep(0.,.16,t);
	// The cloth first touches at 3.5% of its unrolled length. Dust
	// remains there as the roll moves away, spreading along the paper.
	float travel = (paper ? 1.0 : 0.33)*spread*carry;
	float reach = paper ? 0.32+(0.22+power*1.2)*travel : rim + (.24+power*.74)*travel;
	vec3 pos = vec3(base+dir*reach,
		0.03 + (paper ? 0.14+power*0.35 : 0.03+power*.06)*sin(t*PI),
		row*span.y*0.91 + travel*0.18*sin(34.0*row + t*4.0));
	float mote = step(0.93,roll_hash(id+94.0));
	float size = mix(paper ? 0.48+0.75*carry : 0.14+0.20*carry,0.025,mote)*(power+0.55)*scale_factor;
	if (finish) {
		float outward = paper ? dir : side;
		pos.x = outward * (.49*span.x + carry*(.12+.48*power)*spread);
		pos.y = .045 + (.045+.15*power)*sin(t*PI);
		mote = step(.50,roll_hash(id+94.));
		size = mix(.095+.13*carry,.027,mote)*(power+.55)*scale_factor;
	}
	vec3 center = (MODELVIEW_MATRIX*vec4(pos,1.0)).xyz;
	VERTEX = center + vec3((UV-0.5)*size*vec2(1.,paper ? 1. : .68),0.0);
	float fade = smoothstep(0.0,0.12,t)*(1.0-smoothstep(0.2,1.0,t));
	vec3 tone = mix(vec3(0.84,0.75,0.63),vec3(0.85,0.46,0.18),warmth);
	grain_color = vec4(tone*(0.7+0.3*power),fade*mix(paper ? 0.16 : 0.54,0.52,mote)*dust);
}

void fragment() {
	ALBEDO = grain_color.rgb;
	vec2 p = UV-0.5;
	float lobes = sin(p.x*19.+wisp+phase*2.)*sin(p.y*16.-wisp);
	float detail = sin(37.*p.y+wisp)*cos(32.*p.x-wisp);
	float radius = length(p) + .058*lobes + .021*detail;
	ALPHA = min(1.0,grain_color.a)*(1.0-smoothstep(0.12,0.44,radius))*(.86+.14*detail);
}
