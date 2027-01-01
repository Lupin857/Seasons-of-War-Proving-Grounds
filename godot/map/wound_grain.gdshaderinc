uniform sampler2D relief : filter_linear_mipmap, repeat_disable;
instance uniform float appearance : hint_range(0.0, 1.0) = 1.0;
varying vec3 normal_axis;
varying vec3 tangent_u;
varying vec3 tangent_v;
varying vec2 grain_uv;
varying vec3 block_point;

void vertex() {
	block_point = VERTEX;
	vec3 a = abs(NORMAL);
	bool x_face = a.x >= a.y && a.x >= a.z;
	bool y_face = !x_face && a.y >= a.z;
	float face = x_face ? (NORMAL.x > 0.0 ? 0.0 : 1.0)
		: y_face ? (NORMAL.y > 0.0 ? 2.0 : 3.0) : (NORMAL.z > 0.0 ? 4.0 : 5.0);
	vec3 u = x_face ? vec3(0,0,1) : vec3(1,0,0);
	vec3 v = y_face ? vec3(0,0,1) : vec3(0,1,0);
	vec2 local = vec2(dot(VERTEX,u),dot(VERTEX,v));
	grain_uv = (vec2(mod(face,3.0),floor(face/3.0)) + local * 0.9 + 0.5) / vec2(3.0,2.0);
	normal_axis = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	tangent_u = normalize(MODEL_NORMAL_MATRIX * u);
	tangent_v = normalize(MODEL_NORMAL_MATRIX * v);
}

