shader_type canvas_item;
render_mode unshaded;

global uniform vec4 oasis_contact;
global uniform vec2 oasis_sun_slope;
uniform bool dismissing = false;
uniform float drift = 0.0;
uniform float amount = 0.0;
uniform float haze = 0.0;
uniform float sand = 1.0;
uniform float overscan = 1.2;
uniform vec2 face_size = vec2(256.0, 354.0);
uniform vec2 shadow_slope = vec2(0.);

#include "res://map/sand_edge.gdshaderinc"

float edge(vec2 p) {
	float r = face_size.x * 0.05;
	vec2 d = abs(p) - face_size * 0.5 + r;
	return length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0) - r;
}

varying float opacity;
void vertex() { opacity = COLOR.a; }

void fragment() {
	vec2 p = (UV - 0.5) * face_size * overscan;
	vec2 uv = UV;
	float mask = 1.0;
	float spark = 0.0;
	float dust = 0.0;
	if (amount < 1.0) {
		// A ghost of the print wavers first. The center clears before the edges.
		uv.x += haze * 0.012 * sin(p.y * 0.23 + TIME * 52.0);
		float field = 0.51 * noise(p * 0.071) + 0.18 * hash(floor(p * 0.72))
			+ 0.31 * clamp(1.0 + edge(p) * 4.0 / face_size.x, 0.0, 1.0);
		float front = amount * 1.25 - 0.12 - field;
		mask = smoothstep(-0.11, 0.11, front);
		spark = 1.0 - smoothstep(0.0, 0.085, abs(front));
		mask = max(mask, haze * 0.22);
	}
	if (sand < 1.0 && amount > 0.45) {
		vec2 trail = vec2(sand * 8.0, -sand * 15.0);
		vec2 grain = (p - trail) / 9.0;
		vec2 cell = floor(grain);
		float seed = hash(cell);
		vec2 center = 0.16 + 0.68 * vec2(seed, hash(cell + 98.0));
		float distance_to_edge = abs(edge((cell + center) * 9.0));
		dust = step(0.79, seed) * (1.0 - smoothstep(2.0, 11.0, distance_to_edge))
			* (1.0 - smoothstep(0.045, 0.18, length(fract(grain) - center)))
			* smoothstep(0.45, 0.9, amount) * (1.0 - sand);
	}
	vec4 print_color = texture(TEXTURE, clamp(uv, vec2(0.0), vec2(1.0)));
	// Project the tilted sheet along the table sun. Invert the projection
	// at this shadow pixel so the higher edge travels farther and softens.
	vec2 direction = oasis_sun_slope / max(1.0,length(oasis_sun_slope));
	float margin = max(.01, .5 * (overscan - 1.) * min(face_size.x,face_size.y));
	vec2 slope = .38 * shadow_slope;
	float lift = (.30 * margin + dot(slope,p)) / (1. + dot(slope,direction));
	// Offset plus penumbra stays below one margin in either orientation.
	lift = clamp(lift,.05 * margin,.55 * margin);
	float blur = .24 * margin + .35 * lift;
	float shadow = (1. - smoothstep(-.30 * blur, blur, edge(p - direction * lift))) * .53 * amount * oasis_contact.y;
	vec3 gold = vec3(1.0, 0.79, 0.40);
	float alpha = print_color.a * mask;
	vec3 rgb = mix(print_color.rgb, gold, spark * 0.65 + haze * 0.08) * alpha;
	if (dismissing) {
		float loss = smoothstep(-0.025, 0.025, drift - release_time(p / face_size, face_size));
		alpha *= 1.0 - loss;
		rgb *= 1.0 - loss;
		shadow *= (1.0 - loss) * (1.0 - smoothstep(0.0, 0.8, drift));
	}
	alpha += shadow * (1.0 - alpha);
	rgb = mix(rgb, gold, dust);
	alpha = mix(alpha, 1.0, dust);
	COLOR = vec4(rgb / max(alpha, 0.0001), alpha * opacity);
}
