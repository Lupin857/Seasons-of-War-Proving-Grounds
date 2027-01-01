extends RefCounted

# The bell and Mirage are separate, transparent worlds. Copy light response
# in table space, without rendering an additional sun shadow atlas for each.
static func copy(target: DirectionalLight3D, source: DirectionalLight3D) -> void:
	if not is_instance_valid(source):
		target.light_energy = 0.
		return
	target.basis = source.global_basis
	target.light_energy = source.light_energy
	target.light_color = source.light_color
	target.light_specular = source.light_specular
	target.light_angular_distance = source.light_angular_distance
