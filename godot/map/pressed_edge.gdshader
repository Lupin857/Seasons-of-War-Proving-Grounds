shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;
#include "res://map/tent_light.gdshaderinc"

varying flat float wall;

void vertex() {
	// Bevels have separate sloped normals. A subpixel triangle's UV can
	// extrapolate past its cut at a multisampled pixel centre.
	wall = 1. - step(.5,abs(NORMAL.y));
}

void fragment() {
	float depth = UV.y;
	float shoulder = 1.0 - smoothstep(0.085, 0.20, depth);
	// The ink wraps both bevels. Only the straight wall exposes white fibre.
	// Depth runs from 0 to 1 on both thin cards and thick battlefield tiles.
	float paper = smoothstep(.135,.19,min(depth,1.-depth));
	float pixels = 1. / max(.001,fwidth(depth));
	float exposed = wall * paper * smoothstep(.22,1.15,pixels);
	vec2 cell = vec2(UV.x * 680., depth * 11.);
	float grain = fract(52.982 * fract(dot(floor(cell), vec2(.06711,.00584)))) - .5;
	float fade = 1. - smoothstep(.4, 1.5, max(fwidth(cell.x),fwidth(cell.y)));
	ALBEDO = mix(vec3(.075,.054,.038),vec3(.78,.735,.636)*(1.+.18*grain*fade),exposed);
	float cut = shoulder*oasis_tent.z;
	ALBEDO *= (1.+.32*cut)*tent_light((INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz,.35);
	ROUGHNESS = max(.46,.91-.28*cut);
	SPECULAR = .045+.18*cut;
}
