shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_always;

uniform sampler2D print_art : source_color, filter_linear_mipmap_anisotropic, repeat_disable;

#include "res://fan_shadows.gdshaderinc"

#include "res://map/water_cost.gdshaderinc"

void fragment() {
	ALBEDO = stamp_price(texture(print_art, UV).rgb, UV) * fan_transmission(UV);
	ALPHA = 1.0;
}
