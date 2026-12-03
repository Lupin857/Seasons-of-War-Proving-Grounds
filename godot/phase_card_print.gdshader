shader_type spatial;
render_mode unshaded;

#include "res://caravan_tab.gdshaderinc"
uniform float caravan_fold = 0.0;
uniform sampler2D print_art : source_color, filter_linear_mipmap_anisotropic, repeat_disable;

void fragment() {
	if (caravan_fold > 0.0 && UV.y > caravan_tab_edge(UV.x, caravan_fold)) { discard; }
	ALBEDO = texture(print_art, UV).rgb;
}
