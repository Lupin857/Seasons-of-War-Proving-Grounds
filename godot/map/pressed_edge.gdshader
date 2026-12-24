shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;

uniform float face_y;
uniform float thickness;
uniform bool board;
varying float depth;

void vertex() {
	depth = (face_y - VERTEX.y) / thickness;
}

void fragment() {
	// The battlefield print runs to a neutral cut edge without a raised rim.
	vec3 core = board ? vec3(0.26, 0.255, 0.24) : vec3(0.075, 0.043, 0.025);
	float shoulder = 1.0 - smoothstep(0.085, 0.20, depth);
	float base = smoothstep(0.69, 0.95, depth);
	ALBEDO = (board ? core : mix(core, core * 1.35, shoulder)) * (1.0 - 0.62 * base);
	ROUGHNESS = 0.91;
	SPECULAR = 0.045;
}
