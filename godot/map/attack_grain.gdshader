shader_type spatial;
render_mode unshaded, skip_vertex_transform, cull_disabled, depth_draw_never, shadows_disabled;

uniform float age;
uniform float lifetime;
uniform float power;
uniform float grain_size;
uniform float speed;
uniform float spread;
uniform float wind;
uniform float curl;
uniform float gravity;
uniform vec2 card;
uniform bool slam;

varying vec4 sand;

float random_value(float seed) {
	vec3 u = fract(vec3(seed) * vec3(0.1031, 0.11369, 0.13787));
	u += dot(u, u.yzx + 19.19);
	return fract((u.x + u.y) * u.z);
}

void vertex() {
	// A seek should redraw exactly the same gust. Use the attack clock
	// and a stable sample per speck, including when F6 steps backwards.
	float id = float(INSTANCE_ID) + 0.67;
	float along = random_value(id) * 2.0 - 1.0;
	float across = random_value(id + 1531.0) * 2.0 - 1.0;
	float variation = random_value(id + 2721.0);
	float scatter = random_value(id + 3491.0);
	float delay = 0.095 * pow(random_value(id + 4291.0), 2.5);
	float elapsed = max(0.0, age - delay * lifetime);
	float t = elapsed / (lifetime * mix(0.56, 1.0 - delay, scatter));
	float side = along < 0.0 ? -1.0 : 1.0;
	vec2 origin = vec2(along * card.x * 0.48, across * 0.023);
	vec2 launch = vec2(side * mix(0.54, 3.0, scatter), across * 1.17);
	if (slam) {
		// For a casualty dust comes off all four edges.
		origin = vec2(along,across) / max(max(abs(along),abs(across)),0.001) * card * 0.5;
		launch = normalize(origin + vec2(0.0001)) * (0.6 + scatter * 1.4);
	}
	float drift = (1.0 - exp(-5.4 * elapsed)) / 5.4;
	float impulse = speed * sqrt(power);
	vec2 p = origin + launch * drift * impulse * spread;
	// Nearby particles turn together. A brief sideways kick gives way to
	// smaller curls carried by the same crosswind, as in the Mirage effect.
	float phase = along * 5.0 + across * 0.6;
	float beat = elapsed * 8.0;
	vec2 eddy = vec2(cos(phase - beat), sin(phase * 1.3 + beat));
	eddy += 0.32 * vec2(sin(phase * 3.5 + beat), cos(phase * 3.1 - beat));
	p += eddy * (curl * drift * 0.56) + vec2(wind * 0.44, -0.10) * (elapsed - drift);
	// The same drag that slows horizontal travel limits vertical fall.
	float y = 0.041 + drift * impulse * (0.45 + 1.18 * variation) - 0.048 * gravity * (elapsed - drift);
	vec3 world = MODEL_MATRIX[3].xyz + vec3(p.x, y, p.y);
	vec3 center = (VIEW_MATRIX * vec4(world,1.0)).xyz;
	float diameter = mix(0.009,0.015,random_value(id + 5131.0)) * grain_size;
	VERTEX = center + vec3((UV - 0.5) * diameter, 0.0);
	float fade = smoothstep(0.0,0.013,elapsed) * (1.0 - smoothstep(0.21,1.0,t));
	vec3 gold = mix(vec3(0.44,0.20,0.056), vec3(1.0,0.84,0.53),variation);
	sand = vec4(gold, fade * (0.55 + variation * 0.4));
}

void fragment() {
	ALBEDO = sand.rgb;
	ALPHA = sand.a * (1.0 - smoothstep(0.24,0.5,length(UV - 0.5)));
}
