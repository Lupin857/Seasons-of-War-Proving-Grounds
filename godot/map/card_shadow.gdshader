shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled, cull_disabled, world_vertex_coords;

uniform float paper_y;
uniform float rest_y;
uniform float back_offset;
uniform float mat_thickness;
uniform float corner;
uniform bool stacked = false;
uniform bool unit_fan = false;
// Contact, diffuse strength, penumbra width and comparison switch.
global uniform vec4 oasis_contact;
instance uniform vec3 stock_bow = vec3(0.);
#include "res://map/sand_edge.gdshaderinc"
instance uniform vec4 erosion_front = vec4(0.);
instance uniform float order_loss = 0.;
bool use_depth() {
	return stacked && (!unit_fan || oasis_contact.w > .5);
}
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;

varying vec2 local_point;
varying flat vec2 half_size;
varying flat float clearance;
varying vec2 floor_point;
varying flat vec2 slope;
varying flat vec4 world_to_card;

void vertex() {
	// The shared plane matches the card face before padding. Measure in world
	// units so landscape fields and narrow orders have the same soft edge.
	vec3 center = MODEL_MATRIX[3].xyz;
	// The print pivot sits below the stock when upright. When flipped the
	// pivot rises above it. Undo that lift for contact as the sheet turns.
	clearance = center.y - rest_y - back_offset * max(0., -MODEL_MATRIX[1].y);
	float lift = max(clearance, 0.0);
	// Only local occlusion. The mesh casts the entire sun shadow.
	vec3 across = normalize(MODEL_MATRIX[0].xyz);
	vec3 along = normalize(MODEL_MATRIX[2].xyz);
	slope = vec2(across.y, along.y);
	// Invert the projected axes once per vertex. A nearly vertical print
	// projects to a sliver and must not produce an infinite coordinate.
	float det = across.x * along.z - across.z * along.x;
	world_to_card = vec4(along.z,-across.z,-along.x,across.x) * (sign(det)/max(.001,abs(det)));
	vec3 delta = VERTEX - center;
	vec2 xy = vec2(dot(delta, across), dot(delta, along));
	half_size = abs(xy);
	// The depth lookup can shift by the full camera parallax over a tall pile.
	float padding = max(.13,.13*oasis_contact.z) + (use_depth() ? 1.1 : 0.32) * min(lift, 1.5);
	local_point = xy + sign(xy) * padding;
	vec3 projected = center + across * local_point.x + along * local_point.y;
	floor_point = projected.xz;
	// Raised pieces can cross the hem. Keep their shadow visible on both surfaces.
	// Cover every surface up to the underside of a stacked order. Its own
	// opaque face (or any higher card) still occludes this projection.
	// Keep this plane below the *local* face. A level quad at the center
	// height would cut through the lower half of a leaning print.
	float height = max(0., clearance + dot(slope, local_point));
	float receiver = paper_y + (use_depth() ? height : min(height, mat_thickness));
	VERTEX = vec3(projected.x, receiver + 0.003, projected.z);
}

float rounded_edge(vec2 point, vec2 extent, float radius) {
	vec2 q = abs(point) - extent + radius;
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
}

void fragment() {
	if (clearance < -.025) discard;
	vec2 contact_point = local_point;
	float gap;
	if (use_depth()) {
		// Reconstruct the printed face, bevel, rug or paper visible here.
		// A single pass follows the fanned silhouettes, even as orders slide.
		float depth = textureLod(scene_depth, SCREEN_UV, 0.0).r;
		vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, mix(CLIP_SPACE_FAR, 1.0, depth));
		vec4 view = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
		vec3 hit = (INV_VIEW_MATRIX * vec4(view.xyz / view.w, 1.0)).xyz;
		// Match the receiver directly under the card, including fanned stacks.
		mat2 to_order = mat2(world_to_card.xy, world_to_card.zw);
		contact_point += to_order * (hit.xz - floor_point);
		gap = clearance + dot(slope,contact_point) - max(hit.y - paper_y,0.);
		if (gap < -.003) discard;
		gap = max(0.,gap);
	} else {
		gap = max(clearance + dot(slope,contact_point)-mat_thickness,0.);
	}
	if (oasis_contact.w > .5) {
		float u = clamp(dot(contact_point / half_size,stock_bow.xy),-1.,1.);
		gap += stock_bow.z*u*u - min(0.,stock_bow.z);
	}
	float radius = min(half_size.x, half_size.y) * 2.0 * corner;
	float edge = rounded_edge(contact_point, half_size, radius);
	float tight = 1.0 - smoothstep(-.018,.042,edge);
	float soft = 1.0 - smoothstep(-.03,max(.001,.112*oasis_contact.z),edge);
	ALBEDO = vec3(.001);
	float shade = min(.92, .30*oasis_contact.x*tight*exp(-gap*13.) + .27*oasis_contact.x*soft*exp(-gap*9.));
	if (order_loss > 0.) {
		vec2 sheet = clamp(contact_point / (2. * half_size),vec2(-.5),vec2(.5));
		float cut = release_front(sheet,erosion_front.xy,erosion_front.zw);
		shade *= 1. - smoothstep(cut-.025,cut+.025,order_loss);
	}
	ALPHA = shade;
}
