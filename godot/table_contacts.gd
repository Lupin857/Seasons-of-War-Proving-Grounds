extends Node3D
## Adds close-range contact where the sun's shadow map cannot resolve thin stock.

const CONTACT = preload("res://card_contact.gdshader")
const Shape = preload("res://card_shape.gd")
const CONTACT_MARGIN := Vector2(0.72, 0.72)

var entries: Array[Dictionary] = []
var plane := PlaneMesh.new()
var strength := 1.0
var softness := 1.0

func _ready() -> void:
	plane.size = Shape.SIZE + CONTACT_MARGIN

func set_style(alpha: float, spread: float) -> void:
	strength = alpha
	softness = spread
	for entry in entries:
		entry.shadow.material_override.set_shader_parameter("strength",strength)
		entry.shadow.material_override.set_shader_parameter("softness",softness)

func set_casters(casters: Array) -> void:
	for entry in entries:
		entry.shadow.queue_free()
		entry.shadow.hide()
	entries.clear()
	for caster: Node3D in casters:
		var shadow := MeshInstance3D.new()
		shadow.mesh = plane
		shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := ShaderMaterial.new()
		mat.shader = CONTACT
		mat.set_shader_parameter("strength",strength)
		mat.set_shader_parameter("softness",softness)
		mat.set_shader_parameter("footprint", Shape.SIZE)
		mat.set_shader_parameter("radius", Shape.SIZE.x*Shape.CORNER_FRACTION)
		shadow.material_override = mat
		add_child(shadow)
		entries.append({"caster":caster,"shadow":shadow,"rest_height":caster.global_position.y,"last_lift":-1.0})

# A pile's root stays visible while its physical sheets are borrowed by the fan.
func set_pile_vacated(sheets: Array[Node3D], vacated: bool) -> void:
	for entry in entries:
		var caster: Node3D = entry.caster
		if not is_instance_valid(caster): continue
		for sheet in sheets:
			if not is_instance_valid(sheet): continue
			if caster!=sheet and not caster.is_ancestor_of(sheet): continue
			entry.vacated = vacated
			if vacated: entry.shadow.hide()
			break

func update_contacts(rug: MeshInstance3D, rug_size: Vector2, sun: DirectionalLight3D) -> void:
	var direction := -sun.global_basis.z
	var across := Vector3(direction.x, 0, direction.z)
	for entry in entries:
		var source: Node3D = entry.caster
		var shadow: MeshInstance3D = entry.shadow
		if entry.get("vacated",false) or not is_instance_valid(source) or not source.is_visible_in_tree():
			shadow.hide()
			continue
		var lift := maxf(0.0,source.global_position.y-float(entry.rest_height))
		if lift >= 0.64:
			shadow.hide()
			continue
		var pos := source.global_position + across*(0.073+lift*0.35)
		var offset := pos-rug.global_position
		var on_rug := rug.visible and absf(offset.x)<rug_size.x*0.5 and absf(offset.z)<rug_size.y*0.5
		# The curled textile already gets its own moving shadows from the sun.
		if on_rug and not rug.mesh is PlaneMesh:
			shadow.hide()
			continue
		pos.y = rug.global_position.y+0.004 if on_rug else -0.010
		shadow.global_position = pos
		shadow.global_rotation = Vector3(0,source.global_rotation.y,0)
		if not is_equal_approx(lift,entry.last_lift):
			shadow.material_override.set_shader_parameter("lift",lift)
			entry.last_lift = lift
		shadow.show()
