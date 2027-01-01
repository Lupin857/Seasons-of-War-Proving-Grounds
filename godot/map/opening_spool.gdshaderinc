// The map rolls out from the middle. Rugs roll from opposite ends.
uniform vec2 span;
uniform float roll_side;
uniform float unroll_phase;
uniform float lift;
uniform float curl;
uniform float wave;
uniform sampler2D printed : source_color, filter_linear_mipmap_anisotropic, repeat_disable;

float length_of_sheet() {
	return span.x * (roll_side == 0.0 ? 0.5 : 1.0);
}

float laid_length() {
	// Keep the wound halves just clear of each other while airborne.
	float start = roll_side == 0.0 ? 0.058 : 0.035;
	return length_of_sheet() * mix(start,1.0,smoothstep(0.0,0.89,unroll_phase));
}

float drop_height() {
	return lift;
}

// A turn consumes 2*pi*r of the remaining sheet and one layer of radius.
// Deriving radius from remaining length also keeps the rim speed continuous.
float radius_at(float remaining) {
	float core = (roll_side == 0.0 ? 0.14 : 0.115) * (0.72 + 0.28 * curl);
	float pitch = (roll_side == 0.0 ? 0.007 : 0.006) * (0.58 + 0.42 * curl);
	return sqrt(core * core + 2.0 * pitch * max(0.0,remaining));
}
