shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx, depth_prepass_alpha;

#include "res://map/wound_grain.gdshaderinc"
#include "res://map/wound_release.gdshaderinc"
instance uniform vec3 shed_axis = vec3(0.0,1.0,0.0);
instance uniform float shed_phase = 0.0;
instance uniform float board_cut = 0.0;
uniform float finish = 0.65;
uniform float wood_grain = 1.0;
uniform float wear = 1.0;
uniform float progress = 0.0;

void fragment() {
	vec4 sample_map = texture(relief,grain_uv);
	vec3 slope = sample_map.xyz * 2.0 - 1.0;
	vec3 world_normal = normalize(normal_axis * slope.z + (tangent_u * slope.x + tangent_v * slope.y)*wood_grain*0.7);
	NORMAL = normalize(mat3(VIEW_MATRIX) * world_normal);
	// One off-centre growth axis through the whole block. Both end cuts
	// expose rings, while the same rings run lengthwise down the sides.
	vec3 p = block_point;
	vec2 core = vec2(-0.52,0.24) + vec2(0.38,-0.63)*board_cut;
	vec2 section = p.yz - core + vec2(0.025,0.042)*p.x;
	float radial = length(section*vec2(1.0,0.86));
	float phase = radial*37.0 + 1.1*sin(section.y*7.0+p.x*0.6)+board_cut*21.0;
	float rings = sin(phase)*(1.0-smoothstep(1.9,4.6,fwidth(phase)));
	float grain = smoothstep(0.42,0.91,sample_map.a);
	float fibre = clamp(0.5+wood_grain*(0.74*(grain-0.5)+0.18*rings),0.0,1.0);
	vec3 stained = mix(vec3(0.083,0.010,0.004),vec3(0.315,0.054,0.016),fibre);
	// The second largest coordinate reaches a bevel on any of twelve edges.
	vec3 q = abs(p);
	float edge_distance = max(min(q.x,q.y),min(q.z,max(q.x,q.y)));
	float rubbed = smoothstep(0.40,0.485,edge_distance)*wear*(0.21+0.45*grain);
	ALBEDO = mix(stained,vec3(0.46,0.142,0.044),min(rubbed,0.86))*(0.92+0.16*board_cut);
	ROUGHNESS = clamp(finish + 0.18*(0.5-fibre)-0.16*rubbed,0.12,1.0);
	SPECULAR = 0.32;
	ALPHA = appearance;
	DEPTH = FRAGCOORD.z;
	if (progress > 0.0 && wound_release(block_point,shed_axis,shed_phase) < progress) {
		// Search only pixels that have lost their original wood surface.
		// BattleWounds compensates for the parent's non-uniform card scale.
		float edge = length(MODEL_MATRIX[0].xyz);
		mat3 rotation = mat3(MODEL_MATRIX) * (1.0 / edge);
		vec3 ray = transpose(rotation) * (mat3(INV_VIEW_MATRIX) * -VIEW);
		vec3 hit = block_point;
		float travel = 0.0;
		bool found = false;
		for (int i = 0; i < 32; i++) {
			travel += 0.055;
			hit = block_point + ray * travel;
			if (!wound_inside(hit)) { break; }
			if (wound_release(hit,shed_axis,shed_phase) >= progress) {
				found = true;
				break;
			}
		}
		if (!found) { discard; }
		for (int i = 0; i < 3; i++) {
			float step_size = 0.0275 * exp2(-float(i));
			travel += wound_release(hit,shed_axis,shed_phase) >= progress ? -step_size : step_size;
			hit = block_point + ray * travel;
		}
		// Depth at the actual cut allows grains to travel through the cavity.
		vec4 clip = PROJECTION_MATRIX * vec4(VERTEX - VIEW * travel * edge,1.0);
		float ndc_z = clip.z / clip.w;
		DEPTH = (ndc_z - CLIP_SPACE_FAR) / (1.0 - CLIP_SPACE_FAR);
		float sand = wound_hash(floor(hit * 38.0));
		ALBEDO = mix(vec3(0.165,0.043,0.011),vec3(0.49,0.234,0.064),sand);
		ROUGHNESS = 0.94;
		SPECULAR = 0.08;
		vec3 rough = vec3(sand,wound_hash(floor(hit*26.0)),wound_hash(floor(hit*18.0))) - 0.5;
		NORMAL = normalize(mat3(VIEW_MATRIX) * rotation * (shed_axis + rough * 0.66));
	}
}
