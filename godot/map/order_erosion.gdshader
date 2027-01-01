shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;

#include "res://map/sand_edge.gdshaderinc"
uniform vec2 span;
uniform vec2 stock_size;
uniform float order_loss;
varying vec2 sheet;
varying float upper_face;

void vertex() {
	sheet = VERTEX.xz / stock_size;
	upper_face = NORMAL.y;
}

#define MAP_ORDER_EROSION
#include "res://stock_print.gdshaderinc"
