shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx, depth_draw_always, shadows_disabled;

#define MAP_INSPECTOR
#include "res://fan_shadows.gdshaderinc"
#include "res://stock_print.gdshaderinc"
