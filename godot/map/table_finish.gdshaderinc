// Linear technical data from tools/bake-table-relief.ps1. Relief is
// anchored to the unprinted artwork so ink never turns into a ridge.
uniform sampler2D relief_map : filter_linear_mipmap_anisotropic, repeat_enable;
global uniform vec4 oasis_finish;
uniform float relief_strength : hint_range(0.0,2.0) = 1.0;
uniform float height_strength : hint_range(0.0,2.0) = 1.0;
uniform float sheen_strength : hint_range(0.0,2.0) = 1.0;
uniform float stitch_height = 1.;
// Blend, weave, bound edge and variation in hand stitching.
global uniform vec4 oasis_rug_detail;

#include "res://map/walnut_finish.gdshaderinc"

#include "res://map/paper_depth.gdshaderinc"

// Coarse height is restrained below the contact gap underneath cards.
// The mapped normals carry finer detail than the roll mesh can resolve.
float sheet_height(vec2 uv) {
	float h = textureLod(relief_map,clamp(uv,vec2(.005),vec2(.995)),3.0).b;
	return (h-.5)*.0019*height_strength;
}

// Preserve subpixel coverage from the native mip chain. The print viewport
// includes the ink and stitch layers and is premultiplied, with no mips.
uniform sampler2D outline : source_color, filter_linear_mipmap_anisotropic, repeat_disable;

vec4 surface_print(sampler2D printed_art, vec2 uv, bool cloth) {
	vec4 edge = texture(outline,uv);
	if (!cloth) {
		vec4 paper = texture(printed_art,uv);
		return vec4(mix(edge.rgb,paper.rgb,smoothstep(.9,1.,paper.a)),edge.a);
	}
	// The dynamically stitched canvas has no mip chain. Integrate across
	// its projected footprint even on near-vertical stretches of a roll.
	vec2 s = dFdx(uv)/3.;
	vec2 t = dFdy(uv)/3.;
	vec2 margin = .5/vec2(textureSize(printed_art,0));
	vec4 result = vec4(0.);
	for (int y=-1; y<=1; y++) {
		for (int x=-1; x<=1; x++) {
			vec2 at = clamp(uv+float(x)*s+float(y)*t,margin,1.-margin);
			result += textureLod(printed_art,at,0.);
		}
	}
	// A transparent SubViewport stores premultiplied thread colours. Keep
	// coverage separate so half-covered fibres don't acquire a black rim.
	result /= 9.;
	result.rgb /= max(.1,result.a);
	return vec4(mix(edge.rgb,result.rgb,smoothstep(.82,1.,result.a)),edge.a);
}

// 0 walnut, 1 paper, 2 cloth. Shared by the flat board and both roll faces.
void table_finish(int surface_type, vec2 p, vec2 size, vec3 color, inout vec3 n,
		vec3 tangent, vec3 bitangent, out vec3 albedo, out float roughness,
		out float specular, out float rim) {
	vec4 relief = texture(relief_map,p);
	vec3 detail = relief.rgb;
	vec2 xy = detail.rg * 2.0 - 1.0;
	vec2 slope = xy * inversesqrt(max(.05,1.0-dot(xy,xy)));
	float h = (detail.b-.5)*height_strength;
	rim = 0.0;
	if (surface_type == 0) {
		// Recessed wood pores carry less polish than the worn surface.
		albedo = color * (1.0+.15*h);
		roughness = clamp(.52-.42*h,.32,.80);
		specular = .28*sheen_strength;
		// Reduce the broad specular veil while retaining the pores on both sides.
		float satin = oasis_depth_tests.w;
		roughness = mix(roughness,clamp(.66-.15*h,.54,.78),min(satin,1.));
		specular /= 1.+2.6*satin;
		albedo *= 1.-.08*h*min(satin,1.);
		slope *= .64;
		if (oasis_wood_detail.x > 0.) {
			walnut_finish(p, detail, satin, slope, albedo, roughness, specular);
		}
#ifdef OASIS_OILED_PLANKS
		// Hand-rubbed high spots catch a tighter glint. Leave the grain readable.
		float oil_rough = clamp(.25+1.6*(relief.a-.39),.21,.59);
		roughness = mix(roughness,oil_rough,.91);
		slope *= .88;
#endif
	} else if (surface_type == 1) {
		albedo = color * (.96+.10*h);
		roughness = clamp(.87-.13*h,.74,.98);
		specular = .11*sheen_strength;
		slope *= .69;
		if (oasis_depth_tests.z > 0.) {
			// Sample broader unprinted creases independently of paper fibres.
			vec2 folds = textureLod(relief_map,p,3.).rg*2.-1.;
			slope += folds*.84*oasis_depth_tests.z;
		}
		if (oasis_paper_detail.w > 0.) {
			// Broad valleys lose a little fill. Don't turn ink or individual
			// fibres into engraved lines, or brighten the whole sheet.
			vec3 fold = textureLod(relief_map,p,2.).rgb;
			float valley = smoothstep(.035,.20,.5-fold.b);
			float crease = oasis_paper_detail.w * height_strength;
			slope += (fold.rg*2.-1.) * (.52*crease);
			albedo *= 1.-.085*crease*valley;
		}
	} else {
		// Attenuate interlacing before sub-pixel threads can alias.
		vec2 thread = p*size*vec2(165.0,183.0);
		vec2 weave = sin(thread)*(1.0-smoothstep(vec2(1.7),vec2(3.8),fwidth(thread)));
		vec2 footprint = fwidth(p)*size;
		float visible_fibres = 1.-smoothstep(.012,.030,max(footprint.x,footprint.y));
		float cloth_mix = oasis_rug_detail.x;
		float hand = 0.;
		float cord = 0.;
		if (cloth_mix > 0.) {
			// Warp and weft bunch together in the source relief. Filter both
			// directions before multiplying them, including on a turning roll.
			vec2 loom = p*size*vec2(126.,102.) + vec2(h*.8,-h*.6);
			vec2 fibre = sin(loom)*(1.-smoothstep(vec2(1.25),vec2(2.85),fwidth(loom)));
			weave = mix(weave,fibre*oasis_rug_detail.y,cloth_mix);
			vec2 edge = binding_distance(p);
			float dist = min(edge.x,edge.y);
			float end_zone = 1.-smoothstep(.016,.059,abs(dist));
			// Match the existing hem mesh. Vary tension along the binding
			// without moving the embroidery or changing alpha coverage.
			float tension = sin(p.x*199.+p.y*16.+cloth_phase*3.91);
			hand = end_zone*oasis_rug_detail.w*visible_fibres*cloth_mix
				*(.16*tension+.12*clamp(h*4.,-1.,1.));
			cord = (1.-smoothstep(.001,.018,abs(dist-.018+hand*.012)))
				*visible_fibres*cloth_mix*oasis_rug_detail.z;
		}
		// Both sets of stitches are warmer and brighter in green than
		// the dyed cloth. Derive a narrow relief from the printed yarn,
		// using its screen footprint so distant strands cannot sparkle.
		float yarn = smoothstep(.025,.22,color.g);
		float grain = dot(weave,vec2(.08,.13));
		float protrusion = yarn*(.85+grain)*stitch_height*(1.+hand);
		vec2 dx = normalize(dFdx(p)*size+vec2(1e-7,0.));
		vec2 dy = normalize(dFdy(p)*size+vec2(0.,1e-7));
		vec2 gradient = dx*dFdx(protrusion) + dy*dFdy(protrusion);
		slope = slope*.92+weave*.17+vec2(-1.,1.)*gradient*.42;
		albedo = color * (1.08+.18*h+.09*weave.x*weave.y+protrusion*.085);
		roughness = clamp(.87-.20*h-.09*yarn,.66,.99);
		specular = .12*sheen_strength;
		rim = .22*sheen_strength;
		if (cloth_mix > 0.) {
			vec2 ridge = dx*dFdx(cord) + dy*dFdy(cord);
			slope += vec2(-1.,1.)*ridge*.34 + .035*cloth_mix*weave;
			albedo *= 1.+.028*cord+.09*hand+.028*cloth_mix*weave.x*weave.y;
			roughness -= .035*cord;
		}
		// Use the same filtered thread silhouette through the roll and at rest.
		// Fade the extra relief on grazing faces where a pixel spans many fibres.
		float raised = oasis_depth_tests.y*visible_fibres;
		if (raised > 0.) {
			// The ridge faces the actual light. Only the base where the thread
			// meets the cloth receives a small, nondirectional contact darkening.
			float edge_rate = length(gradient);
			float foot = (1.-yarn)*min(1.,edge_rate*1.8);
			float crown = yarn*clamp(stitch_height,0.,1.);
			slope += vec2(-1.,1.)*gradient*(.62*raised/(1.+edge_rate));
			albedo *= 1.-.19*raised*foot;
			roughness -= .095*raised*crown;
			specular += .085*raised*crown*sheen_strength;
		}
	}
	roughness = clamp(roughness*oasis_finish[surface_type],.18,1.);
	n = normalize(n + relief_strength*(tangent*slope.x + bitangent*slope.y));
}
