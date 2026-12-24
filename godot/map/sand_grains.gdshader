shader_type particles;
render_mode disable_force, disable_velocity;
#include "res://map/sand_edge.gdshaderinc"

uniform sampler2D source_print : filter_linear, repeat_disable;
uniform vec2 face;
uniform vec2 center;
uniform vec2 grid;
uniform float overscan;
uniform float amount;
uniform float erosion;
uniform float lifetime_max;
uniform float color_time;
uniform float pitch;
uniform float cutoff = 1.0;
#include "res://map/sand_flow.gdshaderinc"

void start() {
	vec2 cell = vec2(mod(float(INDEX), grid.x), floor(float(INDEX) / grid.x));
	vec2 jitter = vec2(hash(cell + gust_seed), hash(cell.yx + gust_seed + 39.0));
	vec2 q = ((cell + 0.1 + jitter * 0.8) / grid - 0.5) * 1.08;
	vec4 ink = textureLod(source_print, q / overscan + 0.5, 0.0);
	float coverage = ink.a * revealed(q * face, face, amount);
	if (coverage < 0.02) { ACTIVE = false; }
	float r = hash(cell + gust_seed + 21.0);
	float speed = hash(cell + gust_seed + 93.0);
	CUSTOM = vec4(release_time(q), r, speed, coverage);
	COLOR = vec4(ink.rgb, 0.0);
	TRANSFORM[3].xy = center + q * face;
	VELOCITY.xy = erosion_axis * gust_speed * (0.4 + speed * 1.35) + (jitter - 0.5) * face.y * 0.18;
}

void process() {
	float age = clock - CUSTOM.x * erosion;
	float life = lifetime_max * (0.38 + 0.62 * CUSTOM.y);
	if (CUSTOM.x > cutoff || age >= life) {
		ACTIVE = false;
	} else if (age >= 0.0) {
		float dt = min(DELTA, age);
		float t = age / life;
		vec2 p = TRANSFORM[3].xy;
		VELOCITY.xy = drift(p, VELOCITY.xy, CUSTOM.z, dt, clock);
		TRANSFORM[3].xy += VELOCITY.xy * dt;
		vec3 sand = mix(vec3(0.65, 0.39, 0.15), vec3(1.0, 0.88, 0.61), CUSTOM.z);
		float conversion = color_time * (0.7 + 0.6 * CUSTOM.y);
		COLOR.rgb = mix(COLOR.rgb, sand, min(1.0, dt / max(0.0001, conversion - age + dt)));
		float separate = smoothstep(0.0, 0.19, age);
		float size = pitch * mix(1.55, 0.42 + CUSTOM.y * 0.55, separate);
		TRANSFORM[0].x = size;
		TRANSFORM[1].y = size;
		COLOR.a = CUSTOM.w * (1.0 - smoothstep(0.25, 1.0, t)) * (1.0 - 0.32 * separate);
	}
}
