shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx, depth_prepass_alpha;
#include "res://map/tent_light.gdshaderinc"
#include "res://map/table_relief.gdshaderinc"
#include "res://map/table_finish.gdshaderinc"
#include "res://map/roll_light.gdshaderinc"

// 0 walnut, 1 parchment, 2 woven rug
uniform int kind;
uniform sampler2D surface_art : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 tint : source_color;
uniform vec2 span;
uniform float grain_scale = .8;
uniform float wood_brightness = .7;
// The battle transition attenuates scenery only, even behind tilted stock.
uniform float surroundings_dim = 0.;
#ifdef OASIS_OILED_PLANKS
uniform vec2 oil_strip_offset;
uniform vec2 oil_edges;
#endif

vec2 surface_offset(vec2 uv) {
	if (kind == 1) { return vec2(0.,paper_curl(uv))+paper_furl(uv,span.x); }
	return vec2(0.,cloth_profile(uv));
}

void vertex() {
	if (kind != 0) {
		vec2 step_uv = vec2(0.012) / span;
		NORMAL = vec3(0.,1.,0.);
		if (has_surface_relief(UV, step_uv, kind == 1)) {
			vec2 dx = vec2(step_uv.x, 0.0);
			vec2 dy = vec2(0.0, step_uv.y);
			VERTEX.xy += surface_offset(UV);
			vec2 across = surface_offset(UV+dx)-surface_offset(UV-dx);
			vec2 along = surface_offset(UV+dy)-surface_offset(UV-dy);
			NORMAL = normalize(cross(vec3(along,.024),vec3(.024+across.x,across.y,0.)));
		}
		VERTEX += NORMAL * sheet_height(UV);
	}
	TANGENT = normalize(vec3(NORMAL.y,-NORMAL.x,0.0));
	BINORMAL = normalize(cross(NORMAL,TANGENT));
}

void fragment() {
	vec3 geometric = NORMAL;
	// Square walnut tiles in table units, shared by the color and relief.
	vec2 p = kind == 0 ? (UV-.5)*span/(11.2*grain_scale)+.5 : UV;
#ifdef OASIS_OILED_PLANKS
	p += oil_strip_offset;
	// The baked repeat overlaps the strip ends. Preserve square texels.
	vec2 pixels = vec2(textureSize(surface_art,0));
	p.y = .5 + (p.y-.5)*pixels.x/pixels.y;
#endif
	if (kind == 1) { p = paper_uv(p,span,VIEW,NORMAL,TANGENT,BINORMAL); }
	if (kind == 0 && oasis_wood_detail.x > 0. && oasis_wood_detail.w > 0.) {
		p = walnut_uv(p,VIEW,NORMAL,TANGENT,BINORMAL);
	}
	vec4 art = kind == 0 ? texture(surface_art,p) : surface_print(surface_art,p,kind == 2);
	if (kind == 0) { art.rgb *= wood_brightness; }
	table_finish(kind,p,span,art.rgb*tint.rgb,NORMAL,TANGENT,BINORMAL,
		ALBEDO,ROUGHNESS,SPECULAR,RIM);
	ALBEDO *= tent_light((INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz,1.) * (1.-.25*surroundings_dim);
	ANISOTROPY = kind == 0 ? .36*oasis_wood_detail.x : 0.;
	ANISOTROPY_FLOW = vec2(0.,1.);
	if (kind == 1) {
		NORMAL = paper_finish_normal(p,geometric,NORMAL,TANGENT,BINORMAL);
	}
	if (kind == 0) {
		float shade = roll_cover((INV_VIEW_MATRIX*vec4(VERTEX,1.)).xz);
#ifdef OASIS_OILED_PLANKS
		// Only the broad faces take the polish. Keep the sun out of the
		// narrow joint, including the backing visible through the deepest gap.
		vec3 table_up = mat3(VIEW_MATRIX)*vec3(0.,1.,0.);
		vec3 world = (INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz;
		float edge_distance = min(world.x-oil_edges.x,oil_edges.y-world.x);
		float exposed = 1.-smoothstep(.006,.023,-world.y);
		float polish = smoothstep(.008,.012,edge_distance)*exposed;
		NORMAL = normalize(mix(table_up,NORMAL,polish));
		ROUGHNESS = mix(.86,ROUGHNESS,polish);
		ANISOTROPY *= polish;
		vec3 shoulder = mix(vec3(.026,.016,.011),ALBEDO,.22);
		ALBEDO = mix(shoulder*mix(.09,.74,exposed),ALBEDO,polish);
#endif
		AO = 1.-.86*shade;
		AO_LIGHT_AFFECT = .39;
		vec3 sky_direction = mat3(INV_VIEW_MATRIX)*reflect(-VIEW,NORMAL);
		float spread = .32+.65*ROUGHNESS;
		float falloff = max(0.,1.-dot(sky_direction,normalize(vec3(-.38,.90,-.18))));
		float sky = exp(-falloff/(spread*spread));
		SPECULAR = mix(SPECULAR,.40,.72*oasis_furl.w/.94);
		RADIANCE = vec4(vec3(1.,.94,.87)*(.115+.215*sky)*(1.-.55*shade),oasis_furl.w);
#ifdef OASIS_OILED_PLANKS
		// Retain a directional glint without lifting the dark pores in shadow.
		float burnish = 1.-smoothstep(.25,.43,ROUGHNESS);
		SPECULAR *= polish*mix(.49,.87,burnish);
		RADIANCE.rgb *= polish*mix(.52,.84,sky);
#endif
	}
	RIM_TINT = .72;
	ALPHA = art.a;
	if (art.a < .003) { discard; }
}
