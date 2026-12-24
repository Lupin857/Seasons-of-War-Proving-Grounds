shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_always;

uniform sampler2D print_art : source_color, filter_linear_mipmap_anisotropic, repeat_disable;

#include "res://fan_shadows.gdshaderinc"

void fragment() {
	ALBEDO = texture(print_art, UV).rgb * fan_transmission(UV);
	ALPHA = 1.0;
}
