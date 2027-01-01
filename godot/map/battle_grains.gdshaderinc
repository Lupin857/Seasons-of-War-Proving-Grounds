uniform mat4 source_pose;
uniform float progress;
uniform float seconds;
uniform float lifetime_max;
uniform float wind;
uniform float pitch;
uniform bool under_card = false;
uniform float spread = 1.0;
uniform float opacity = 1.0;
uniform float color_time = 0.12;
uniform float fade_start = 0.25;
uniform vec3 pixel_x;
uniform vec3 pixel_y;
uniform vec2 face;
uniform vec2 center;
#include "res://map/sand_flow.gdshaderinc"

vec2 screen_offset(vec3 local_point) {
	return vec2(dot(local_point,pixel_x),dot(local_point,pixel_y))
		/ max(vec2(dot(pixel_x,pixel_x),dot(pixel_y,pixel_y)),vec2(1e-16));
}

void process() {
	if (CUSTOM.w <= progress) {
		float age;
		if (CUSTOM.w >= 0.0) {
			age = min(DELTA,(progress - CUSTOM.w) * seconds);
			vec3 p = CUSTOM.xyz;
			TRANSFORM[3] = source_pose * vec4(p,1.0);
			// Capture the departing grain's frame only once. Later card
			// movements must not drag the loose sand along with them.
			CUSTOM.xyz = vec3(variation(p),length(source_pose[0].xyz));
			// Flow is in viewport pixels per second. Preserve source depth
			// while following the same currents as the card sand.
			VELOCITY.xy = erosion_axis * gust_speed * (0.4 + CUSTOM.x * 1.35) * wind
				+ screen_offset(mat3(source_pose) * p) * 1.2 * spread;
		} else {
			age = -1.0 - CUSTOM.w + DELTA;
		}
		CUSTOM.w = -1.0 - age;
		float life = lifetime_max * (0.38 + 0.62 * CUSTOM.y);
		if (age >= life) {
			ACTIVE = false;
		} else {
			float dt = min(DELTA,age);
			float t = age / life;
			vec2 pos = center + screen_offset(TRANSFORM[3].xyz);
			VELOCITY.xy = drift(pos, VELOCITY.xy, CUSTOM.x, dt, clock, wind);
			vec3 motion = (pixel_x * VELOCITY.x + pixel_y * VELOCITY.y) * dt;
			// Screen-parallel drift climbs through a flat fighter under a tilted camera.
			// Keep token particles on their release plane and let depth testing hide them.
			if (under_card) { motion.y = 0.0; }
			TRANSFORM[3].xyz += motion;
			float separate = smoothstep(0.0, 0.19, age);
			float size = pitch * CUSTOM.z * mix(1.55, 0.42 + CUSTOM.y * 0.55, separate);
			TRANSFORM[0].xyz = vec3(size,0,0);
			TRANSFORM[1].xyz = vec3(0,size,0);
			TRANSFORM[2].xyz = vec3(0,0,size);
			float conversion = max(0.0001,color_time * (0.7 + 0.6 * CUSTOM.y));
			// Mirage's canvas palette is sRGB. Spatial grains blend in linear light.
			vec3 gold = pow((sand_gold(CUSTOM.x)+0.055)/1.055,vec3(2.4));
			COLOR.rgb = mix(COLOR.rgb,gold,min(1.0,dt / max(0.0001,conversion-age+dt)));
			COLOR.a = opacity * (1.0 - smoothstep(min(fade_start,0.999),1.0,t)) * (1.0 - 0.32 * separate);
		}
	}
}
