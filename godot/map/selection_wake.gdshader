shader_type particles;
render_mode disable_force, disable_velocity;
#include "res://map/sand_edge.gdshaderinc"

uniform vec2 center;
uniform vec2 face;
#include "res://map/sand_flow.gdshaderinc"

// Two trailing edges meet at one corner. Each segment spans the last frame.
uniform vec2 corner;
uniform vec2 edge_a;
uniform vec2 edge_b;
uniform vec2 travel;
uniform float emission;
uniform float grain_size;
uniform float grain_speed;
uniform float grain_life;
uniform bool held;

void start() {
	vec2 id = vec2(float(NUMBER), float(INDEX)) + gust_seed;
	ACTIVE = hash(id) < emission;
	float r = hash(id + 18.0);
	float speed = hash(id + 41.0);
	float a = abs(dot(vec2(-edge_a.y, edge_a.x), travel));
	float b = abs(dot(vec2(-edge_b.y, edge_b.x), travel));
	vec2 edge = hash(id + 86.0) * (a + b) < a ? edge_a : edge_b;
	float u = hash(id + 72.0);
	vec2 p = corner + edge * u - travel * hash(id + 57.0);
	TRANSFORM[3].xy = p;
	VELOCITY.xy = -travel / max(0.001, length(travel)) * face.y * (0.09 + r * 0.31) +
		vec2(speed - 0.5, -0.25) * face.y * 0.32;
	CUSTOM = vec4(clock, r, speed, 0.0);
	COLOR = vec4(1.0, 0.92, 0.65, 0.0);
}

void process() {
	float age = max(0.0, clock - CUSTOM.x);
	float t = age / (grain_life * (0.38 + CUSTOM.y * 0.62));
	if (t > 1.0) { ACTIVE = false; }
	vec2 p = TRANSFORM[3].xy;
	float dt = min(DELTA, age) * grain_speed;
	VELOCITY.xy = drift(p, VELOCITY.xy, CUSTOM.z, dt, clock);
	TRANSFORM[3].xy += VELOCITY.xy * dt;
	float size = grain_size * (1.0 + CUSTOM.z) * (1.0 - t * 0.45);
	TRANSFORM[0].x = size;
	TRANSFORM[1].y = size;
	COLOR.rgb = mix(vec3(1.0, 0.95, 0.73), mix(vec3(0.73,0.39,0.09), vec3(1.0,0.82,0.41),CUSTOM.z), smoothstep(0.0,0.45,age));
	COLOR.a = (1.0 - smoothstep(0.12, 1.0, t)) * 0.91;
	// The trail lives in screen space. Mask the print when reversing direction.
	if (held) {
		vec2 uv = inverse(mat2(edge_a,edge_b)) * (TRANSFORM[3].xy - corner);
		if (all(greaterThan(uv, vec2(0.0))) && all(lessThan(uv, vec2(1.0)))) { COLOR.a = 0.0; }
	}
}
