extends MeshInstance3D

# The effect rides the physical card, including its fan, tilt and flip.
# It never claims a pointer event or reads either side of the print.
const Stock = preload("res://card_stock.gd")
const Feel = preload("res://map/feel.gd")
const Sand = preload("res://map/order_guide.gdshader")
var _ink := ShaderMaterial.new()
var _screen
var _hit: Control
var _payload: Dictionary
var _strength := 0.0
var _execution := -1.0
var _settings := -1
static func tune(ink: ShaderMaterial, previous: int) -> int:
	var current := Feel.values.hash()
	if previous != current:
		for key in Feel.SELECTION:
			ink.set_shader_parameter(key, Feel.values[key])
	return current

func attach(screen, card: MeshInstance3D, hit: Control, payload := {}) -> void:
	_screen = screen
	_hit = hit
	_payload = payload
	name = "SelectionFX"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var plane := PlaneMesh.new()
	var half := Stock.FACE_SIZE * 56.0 / Stock.FACE_SIZE.x
	plane.size = Stock.FACE_SIZE * (half + Vector2.ONE * 25.0) / half
	_ink.shader = Sand
	_ink.set_shader_parameter("half_size",half)
	_ink.set_shader_parameter("phase",float(card.get_instance_id() % 997) * 0.061)
	_ink.set_shader_parameter("actionable",true)
	_settings = tune(_ink, _settings)
	plane.material = _ink
	mesh = plane
	card.add_child(self)
	if hit == null:
		_execution = 0.0

func release_sand() -> void:
	_execution = 0.3

func _process(delta: float) -> void:
	_settings = tune(_ink, _settings)
	if _execution >= 0.0:
		_execution += delta
		_ink.set_shader_parameter("execution",_execution)
		if _execution >= 0.94: queue_free()
		return
	if not is_instance_valid(_hit):
		queue_free()
		return
	var selected: bool = (_payload.get("kind") == "unit" and _payload.id in _screen.selected) or (
		_payload.get("kind") == "order" and _payload.hand_index == _screen.choice_index)
	visible = not is_instance_valid(_screen.drag_mesh) and not _screen.placing_order and not _screen.resolving_motion and _hit.is_visible_in_tree()
	if not visible: return
	var focused := get_viewport().gui_get_hovered_control() == _hit
	var level := 1.35 if selected else (1.0 if focused else 0.0)
	if level != _strength:
		_strength = move_toward(_strength, level, delta * 9.0)
		_ink.set_shader_parameter("strength", _strength)
