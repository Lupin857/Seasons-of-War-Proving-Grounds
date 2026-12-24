shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;
#include "res://map/table_relief.gdshaderinc"

// 0 walnut, 1 parchment, 2 woven rug
uniform int kind;
uniform sampler2D surface_art : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 tint : source_color;
uniform vec2 span;

float elevation(vec2 uv) {
	return kind == 1 ? paper_curl(uv) : cloth_profile(uv);
}

void vertex() {
	if (kind != 0) {
		vec2 dx = vec2(0.012 / span.x, 0.0);
		vec2 dy = vec2(0.0, 0.012 / span.y);
		VERTEX.y += elevation(UV);
		NORMAL = normalize(vec3(elevation(UV - dx) - elevation(UV + dx), 0.024,
			elevation(UV - dy) - elevation(UV + dy)));
	}
}

float lumber(vec2 p) {
	return dot(texture(surface_art, p).rgb, vec3(0.30, 0.55, 0.15));
}

float grain(vec2 xy) {
	vec3 v = fract(vec3(xy.xyx) * vec3(0.1031, 0.1030, 0.0973));
	v += dot(v, v.yzx + 33.33);
	return fract((v.x + v.y) * v.z);
}

float pulp(vec2 q) {
	vec2 i = floor(q);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(q));
	return mix(mix(grain(i), grain(i+vec2(1,0)), f.x),
		mix(grain(i+vec2(0,1)), grain(i+vec2(1,1)), f.x), f.y) - 0.5;
}

void fragment() {
	vec2 p = kind == 0 ? UV * vec2(5.0, 3.0) : UV;
	vec4 art = texture(surface_art, p);
	// Runtime cloth prints have no mip chain. Filter the footprint across
	// the warp to keep distant stitches from shimmering at gameplay zoom.
	if (kind == 2) {
		vec2 s = dFdx(p) * 0.26;
		vec2 t = dFdy(p) * 0.26;
		art = 0.25 * (texture(surface_art, p - s - t) + texture(surface_art, p + s - t)
			+ texture(surface_art, p - s + t) + texture(surface_art, p + s + t));
	}
	ALBEDO = art.rgb * tint.rgb;
	ALPHA = art.a;
	ALPHA_SCISSOR_THRESHOLD = 0.4;
	vec2 gradient;
	if (kind == 0) {
		vec2 texel = 1.0 / vec2(textureSize(surface_art, 0));
		vec2 dx = vec2(texel.x, 0.0);
		vec2 dy = vec2(0.0, texel.y);
		gradient = 0.45 * vec2(lumber(p - dx) - lumber(p + dx), lumber(p + dy) - lumber(p - dy));
		ROUGHNESS = 0.53;
		SPECULAR = 0.27;
	} else if (kind == 1) {
		// Fibre relief is independent of the printed routes and artwork.
		vec2 q = p * span;
		vec2 pulp_grain = vec2(pulp(q * vec2(28.0, 73.0)), pulp(q * vec2(94.0, 39.0)));
		gradient = 0.21 * pulp_grain + 0.16 * vec2(pulp(q * 4.1), pulp(q * 3.7 + 5.7));
		ALBEDO *= 0.94 + 0.07 * pulp_grain.x;
		ROUGHNESS = 0.86;
		SPECULAR = 0.11;
	} else {
		// Interlaced warp and weft, filtered when a thread becomes subpixel.
		vec2 q = p * span;
		vec2 thread = q * vec2(165.0, 183.0);
		vec2 visible_thread = 1.0 - smoothstep(vec2(1.7), vec2(3.8), fwidth(thread));
		float nap = pulp(q * vec2(3.7, 7.2));
		vec2 weave = sin(thread) * visible_thread;
		gradient = 0.27 * weave + vec2(nap * 0.14, pulp(q*17.0) * 0.25);
		ALBEDO *= 1.08 + 0.17 * nap + 0.14 * weave.x * weave.y;
		ROUGHNESS = 0.87 + 0.08 * nap;
		SPECULAR = 0.12;
		RIM = 0.22;
		RIM_TINT = 0.72;
	}
	NORMAL = normalize(NORMAL + TANGENT * gradient.x + BINORMAL * gradient.y);
}
