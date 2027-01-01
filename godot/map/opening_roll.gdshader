shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx, cull_disabled, depth_prepass_alpha;
#include "res://map/tent_light.gdshaderinc"
#include "res://map/opening_spool.gdshaderinc"
#include "res://map/table_relief.gdshaderinc"
#include "res://map/table_finish.gdshaderinc"
#include "res://map/roll_light.gdshaderinc"
uniform sampler2D reverse_art : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 tint : source_color;
varying float occlusion;

vec3 bend(vec2 uv) {
	bool paper = roll_side == 0.0;
	float x = (uv.x - 0.5) * span.x;
	float z = (uv.y - 0.5) * span.y;
	float dir = paper ? (x < 0.0 ? -1.0 : 1.0) : roll_side;
	float origin = paper ? 0.0 : -0.5 * span.x;
	float at = dir * x - origin;
	float extent = length_of_sheet();
	float front = laid_length();
	float arc = max(0.0,at-front);
	float outer = radius_at(extent-front);
	float inner = radius_at(extent-at);
	float angle = 2.0 * arc / (inner + outer);
	float y = drop_height();
	if (arc > 0.0) {
		x = dir * (origin + front + inner * sin(angle));
		y += outer - inner * cos(angle);
	}
	// One low travelling fold follows the departing rolls. Only loose
	// corners and unbound tassels keep fluttering once the body is down.
	float edge = 1.0 - smoothstep(0.0,0.115,min(uv.y,1.0-uv.y));
	float free_end = smoothstep(0.83,1.0,at/extent);
	float lag = front - at;
	float gust = exp(-2.0 * (lag-0.87)*(lag-0.87)) * smoothstep(0.0,0.46,lag);
	float settle = smoothstep(0.14,0.3,unroll_phase) * (1.0-smoothstep(0.76,1.0,unroll_phase));
	float beat = sin(unroll_phase * 44.0 + z * 2.4 + x * 1.7);
	float corner = paper ? free_end * (0.32 + edge) : max(free_end,edge);
	float flutter = (0.54+0.46*beat) * corner * smoothstep(0.0,0.28,lag);
	y += wave * settle * (paper ? 0.19 : 0.074) * (gust * (0.92 + 0.2*beat) + flutter);
	y += (paper ? paper_curl(uv) : cloth_profile(uv)) * (1.0-smoothstep(0.0,0.32,arc));
	// Retain the final turn as the loose edge settles. The resting mesh
	// samples this same offset and normal stencil when the animation ends.
	if (paper && unroll_phase > .81) {
		vec2 residual = paper_furl(uv,span.x)*smoothstep(.81,.92,unroll_phase);
		x += residual.x;
		y += residual.y;
	}
	return vec3(x,y,z);
}

void vertex() {
	vec2 dx = vec2(0.012 / span.x,0.0);
	vec2 dz = vec2(0.0,0.012 / span.y);
	VERTEX = bend(UV);
	vec3 width_dir = bend(UV+dx) - bend(UV-dx);
	vec3 depth_dir = bend(UV+dz) - bend(UV-dz);
	NORMAL = normalize(cross(depth_dir,width_dir));
	VERTEX += NORMAL * sheet_height(UV);
	TANGENT = normalize(width_dir);
	BINORMAL = normalize(cross(NORMAL,TANGENT));
	float at = roll_side == 0.0 ? abs(UV.x-0.5) : 0.5+(UV.x-0.5)*roll_side;
	occlusion = 1.0 - 0.35 * smoothstep(0.15,2.8,at*span.x-laid_length());
}

void fragment() {
	vec3 geometric = NORMAL;
	bool paper = roll_side == 0.0;
	vec2 p = paper ? paper_uv(UV,span,VIEW,NORMAL,TANGENT,BINORMAL) : UV;
	vec4 art = surface_print(printed,p,!paper);
	// The reverse is the unprinted source. Keep the same outline on both
	// faces, including torn paper, stitching and loose threads at the ends.
	if (!FRONT_FACING) {
		art.rgb = texture(reverse_art,p).rgb * (paper ? 0.91 : 0.84);
	}
	table_finish(paper ? 1 : 2,p,span,art.rgb*tint.rgb*occlusion,NORMAL,TANGENT,BINORMAL,
		ALBEDO,ROUGHNESS,SPECULAR,RIM);
	ALBEDO *= tent_light((INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz,1.);
	if (paper) { NORMAL = paper_finish_normal(p,geometric,NORMAL,TANGENT,BINORMAL); }
	vec3 world = (INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz;
	float at = paper ? abs(UV.x-.5) : .5+(UV.x-.5)*roll_side;
	float flat_part = smoothstep(0.,.15,laid_length()-at*span.x);
	AO = 1.-.87*roll_cover(world.xz)*flat_part;
	AO_LIGHT_AFFECT = .45;
	vec3 wall = mat3(INV_VIEW_MATRIX)*NORMAL;
	float inward = max(0.,-(paper ? sign(world.x-roll_center.x) : roll_side)*wall.x);
	float bounce = inward*(1.-flat_part)*smoothstep(.05,.95,(world.y-roll_center.y)/max(.001,roll_shape.y));
	EMISSION = ALBEDO*vec3(.074,.052,.029)*bounce*roll_weight;
	RIM_TINT = .72;
	ALPHA = art.a;
	if (art.a < .003) { discard; }
}
