shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
#include "res://map/brass.gdshaderinc"

uniform float polish = .5;
uniform bool engraved = false;
global uniform vec4 oasis_case_finish;
varying vec3 local;

void vertex() {
	local = VERTEX;
}

void fragment() {
	vec2 uv = (local.xz + local.y * vec2(.4,.6)) / 3.3 + .5;
	vec3 alloy = texture(brass,uv).rgb;
	vec3 grain = texture(brass_detail,uv,1.2).rgb;
	float cut = 0.;
	if (engraved) {
		// The continuous diamond chain follows the centre of each recessed rail.
		vec2 mm = local.xz * vec2(100.,100./1.10975);
		vec2 edge = vec2(427.,221.) - abs(mm);
		float across = min(edge.x,edge.y)-11.5;
		float along = edge.x < edge.y ? mm.y : mm.x;
		float motif = abs(fract(along/12.+.5)-.5)*2. + abs(across)/2.8;
		float aa = clamp(.48*fwidth(motif),.08,.47);
		cut = clamp((1.-smoothstep(.13,.13+aa,abs(motif-.88)))*oasis_case_finish.w,0.,1.);
	}
	float oxidation = (1.-polish)*(.35+.6*(1.-grain.b));
	float tarnish = clamp(oxidation+.78*cut,0.,1.);
	vec3 base = mix(alloy,vec3(.54,.29,.095),.55);
	base *= mix(.18,.93,polish);
	ALBEDO = mix(base,base*vec3(.08,.11,.12),tarnish);
	NORMAL = brushed_normal(NORMAL,VERTEX,uv,(grain.rg*2.-1.)*.42,-.11*cut);
	ROUGHNESS = brass_satin(.55,mix(.5,grain.b,.48),polish,tarnish);
	METALLIC = .92-.34*tarnish;
	float tray_light = mix(1.,oasis_brass_finish.w,oasis_brass_env.x);
	RADIANCE = vec4(brass_room(NORMAL,VIEW,ROUGHNESS)*mix(.37,.84,polish)*tray_light*oasis_case_finish.z,1.);
	AO = 1.-.35*tarnish;
}
