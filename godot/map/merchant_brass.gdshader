shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;

uniform sampler2D brass : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
// Read the etched band as data. The photograph's lighting and white matte
// never become the base color or the shape of the tray.
uniform sampler2D engraving : filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec2 dimensions;

float intensity(vec3 c) {
	return dot(c, vec3(0.3, 0.55, 0.15));
}

void fragment() {
	// UV is a planar position in the tray's own units; UV2 follows the sweep.
	float inset = UV2.x;
	float rim = smoothstep(0.10, 0.21, UV2.y);
	vec2 well = UV / (dimensions - 0.60);
	vec2 pixels = well * vec2(1308.0, 612.0) + vec2(769.0, 388.0);
	vec2 inner = min(pixels - vec2(182.0, 146.0), vec2(1354.0, 621.0) - pixels);
	float band = (1.0 - smoothstep(-2.0, 4.0, min(inner.x, inner.y)))
		* smoothstep(0.29, 0.32, inset);
	vec2 coords = pixels / vec2(1536.0, 768.0);
	float detail = intensity(texture(engraving, coords).rgb);
	float local = intensity(textureLod(engraving, coords, 3.0).rgb);
	float cut = band * smoothstep(0.012, 0.135, local - detail);
	float glint = band * smoothstep(0.025, 0.13, detail - local);

	vec3 metal = texture(brass, UV / 5.0 + 0.5).rgb;
	float wear = intensity(metal);
	float channel = 1.0 - smoothstep(0.008, 0.064, abs(inset - 0.226));
	float groove = 1.0 - smoothstep(0.002, 0.009, abs(inset - 0.105));
	vec3 base = mix(metal, vec3(0.50, 0.30, 0.13), 0.38) * vec3(0.35, 0.32, 0.29);
	base = mix(base, vec3(0.55, 0.32, 0.11) * (0.72 + wear), rim * 0.76);
	base *= 1.0 - 0.45 * channel - 0.37 * groove;
	base *= 1.0 + 0.62 * glint - 0.81 * cut;

	// Fine scratches and tooling alter the normal, with no silhouette noise.
	float height = 0.15 * wear + 0.08 * glint - 0.20 * cut;
	vec3 relief = vec3(dFdx(height), -dFdy(height), 0.0);
	NORMAL = normalize(NORMAL - relief);
	ALBEDO = base;
	METALLIC = clamp(0.57 + 0.18 * rim - 0.28 * cut, 0.0, 1.0);
	ROUGHNESS = clamp(0.64 - 0.15 * wear - 0.21 * rim + 0.14 * cut, 0.30, 0.76);
	AO = 0.57 + 0.43 * smoothstep(0.16, 0.46, inset) + 0.42 * rim;
}
