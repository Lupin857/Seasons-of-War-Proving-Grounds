shader_type particles;
render_mode disable_force, disable_velocity;
#include "res://map/sand_edge.gdshaderinc"

uniform vec2 stock_size;
uniform vec2 span;
uniform vec2 grid;
uniform float face_y;
uniform sampler2D source_print : source_color, filter_linear, repeat_disable;

vec2 variation(vec3 p) {
	return vec2(hash(p.xz + 3.7),hash(p.xz + 5.1));
}

#include "res://map/battle_grains.gdshaderinc"

void start() {
	float id = float(INDEX);
	vec2 cell = vec2(mod(id,grid.x),floor(id/grid.x));
	vec2 jitter = vec2(hash(cell+gust_seed),hash(cell.yx+gust_seed+39.0));
	vec2 uv = (cell+0.1+jitter*0.8)/grid;
	vec2 sheet = uv - 0.5;
	vec2 p = sheet * stock_size;
	CUSTOM = vec4(p.x,face_y+0.001,p.y,release_time(sheet,span));
	COLOR = vec4(textureLod(source_print,uv,0.0).rgb,0.0);
	TRANSFORM[0].xyz = vec3(0.0);
	TRANSFORM[1].xyz = vec3(0.0);
	TRANSFORM[2].xyz = vec3(0.0);
}
