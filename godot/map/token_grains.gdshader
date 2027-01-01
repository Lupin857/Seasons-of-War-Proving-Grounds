shader_type spatial;
render_mode unshaded, skip_vertex_transform, cull_disabled, depth_draw_never, shadows_disabled;
#include "res://map/sand_edge.gdshaderinc"
uniform vec2 span;
uniform vec2 stock_size;
uniform float progress;
uniform float grain_size;
uniform float drift;
uniform float face_y;
varying vec4 sand;
void vertex(){
	float id = float(INSTANCE_ID);
	vec2 p = vec2(hash(vec2(id,13.17)),hash(vec2(id,49.86)))-0.5;
	float age = (progress-release_time(p,span))*3.8;
	float t = clamp(age,0.0,1.0);
	float v = hash(vec2(id,34.19));
	float phase = p.x*8.0 + p.y*5.0 + t*3.0;
	vec2 pos = p + vec2(0.08+0.12*cos(phase),-0.16-0.10*sin(phase+v))*t*drift;
	vec3 at = (MODELVIEW_MATRIX * vec4(pos.x*stock_size.x,face_y+0.008+t*0.08,pos.y*stock_size.y,1.0)).xyz;
	VERTEX = at+vec3((UV-0.5)*mix(0.010,0.021,v)*grain_size,0.0);
	sand = vec4(mix(vec3(0.48,0.24,0.08),vec3(1.0,0.83,0.51),v),smoothstep(-0.08,0.04,age)*(1.0-smoothstep(0.10,1.0,age)));
}
void fragment(){
	ALBEDO=sand.rgb;
	ALPHA=sand.a*(1.0-smoothstep(0.22,0.5,length(UV-0.5)));
}