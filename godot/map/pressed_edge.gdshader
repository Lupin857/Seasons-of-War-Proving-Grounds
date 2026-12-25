shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;

uniform float face_y;
uniform float thickness;
varying float depth;

void vertex() {
	depth = (face_y - VERTEX.y) / thickness;
}

void fragment() {
	// Cards and battlefields expose the same pressed brown stock at the cut.
	vec3 core = vec3(0.075, 0.043, 0.025);
	float shoulder = 1.0 - smoothstep(0.085, 0.20, depth);
	float base = smoothstep(0.69, 0.95, depth);
	ALBEDO = mix(core, core * 1.35, shoulder) * (1.0 - 0.62 * base);
	ROUGHNESS = 0.91;
	SPECULAR = 0.045;
}
