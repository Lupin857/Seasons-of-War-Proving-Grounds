shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
#include "res://map/sand_cover.gdshaderinc"

void vertex() {
	// Keep the particle's view-space center and scale, facing the camera.
	float size = length(MODELVIEW_MATRIX[0].xyz);
	POSITION = PROJECTION_MATRIX * (MODELVIEW_MATRIX[3] + vec4(VERTEX.xy * size,0.0,0.0));
}

void fragment() {
	if (cover_count > 0 && covered(SCREEN_UV)) { discard; }
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a * (1.0 - smoothstep(0.24,0.50,length(UV - 0.5)));
}
