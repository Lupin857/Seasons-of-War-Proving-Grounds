extends RefCounted

# Keep bit 0 on the receivers for normal camera and sun visibility.
# Bit 19 belongs to the table reflection probe.
const BRASS := 1 << 17
const CARD := 1 << 18

static func make(parent: Node, label: String, mask: int) -> OmniLight3D:
	var lamp := OmniLight3D.new()
	lamp.name = label
	lamp.visible = false
	lamp.light_color = Color("#fff4dd")
	lamp.light_cull_mask = mask
	lamp.shadow_enabled = false
	lamp.light_bake_mode = Light3D.BAKE_DISABLED
	lamp.omni_attenuation = .5
	parent.add_child(lamp)
	return lamp

static func place(lamp: OmniLight3D, at: Vector3, reach: float) -> void:
	if lamp.global_position != at: lamp.global_position = at
	if not is_equal_approx(lamp.omni_range,reach): lamp.omni_range = reach
