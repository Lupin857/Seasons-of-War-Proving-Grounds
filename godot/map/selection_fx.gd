extends MeshInstance3D

# The effect rides the physical card, including its fan, tilt and flip.
# It never claims a pointer event or reads either side of the print.
const Stock = preload("res://card_stock.gd")
const Feel = preload("res://map/feel.gd")
const Sand = preload("res://map/order_guide.gdshader")
const Wake = preload("res://map/selection_wake.gd")
var _ink := ShaderMaterial.new()
var _screen
var _hit: Control
var _payload: Dictionary
var _strength := 0.0
var _execution := -1.0
var _settings := -1
var _breeze := Vector2.ZERO
var _fade := 0.0
var _leaving := false
var _wake: Wake

# Share the preview's filtered pointer velocity. Retain a short wake after
# a flick, even when no preview is open. Keep input in viewport coordinates.
static func wind(screen, ink: ShaderMaterial, breeze: Vector2, delta: float) -> Vector2:
	var preview = screen.hover_preview
	var cfg: Dictionary = preview.tuning.timings
	var bounds: Vector2 = screen.get_viewport_rect().size
	var unit := maxf(bounds.y / 1080.0, 0.01)
	var motion: Vector2 = preview.view.wind.velocity * cfg.cursor_force / (unit * 900.0)
	breeze = breeze.lerp(motion.limit_length(), 1.0 - exp(-delta * 9.0))
	ink.set_shader_parameter("air",Vector4(cfg.wind,cfg.turbulence,cfg.gold_time * 0.001,cfg.cursor_radius * unit))
	ink.set_shader_parameter("pointer_flow",Vector4(screen.pointer.x,screen.pointer.y,breeze.x,breeze.y))
	ink.set_shader_parameter("view_size",bounds)
	return breeze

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
		# The exposed top is replaced with the execution mesh in a single frame.
		_fade = 1.0
		_ink.set_shader_parameter("opacity", _fade)
	elif payload.get("kind") == "order" and screen.choice_index >= 0:
		# Click selection reconstructs the hand. Carry its previous glow across
		# the rebuild so the other orders dim as they retract.
		_fade = 1.0
		_ink.set_shader_parameter("opacity", _fade)
	else:
		visible = _action_visible()

func release_sand() -> void:
	_execution = 0.3

func fade_out() -> void:
	_leaving = true

func _process(delta: float) -> void:
	_settings = tune(_ink, _settings)
	_breeze = wind(_screen, _ink, _breeze, delta)
	var held: bool = is_instance_valid(_screen.drag_mesh) and get_parent() == _screen.drag_mesh
	if held and not is_instance_valid(_wake):
		_wake = Wake.new()
		_screen.add_child(_wake)
	if is_instance_valid(_wake):
		if held:
			_wake.follow(_screen, get_parent(), _breeze)
		else:
			_wake.finish()
			_wake = null
	var lit: bool = not _leaving and (_execution >= 0.0 or held or (is_instance_valid(_hit) and _action_visible()))
	_fade = move_toward(_fade, 1.0 if lit else 0.0, delta / 0.12)
	_ink.set_shader_parameter("opacity", smoothstep(0.0, 1.0, _fade))
	visible = _fade > 0.0
	if not visible:
		if _leaving or not is_instance_valid(_hit): queue_free()
		return
	if _execution >= 0.0:
		_execution += delta
		_ink.set_shader_parameter("execution",_execution)
		_ink.set_shader_parameter("strength",1.0)
		return
	var selected: bool = (_payload.get("kind") == "unit" and _payload.id in _screen.selected) or (
		_payload.get("kind") == "order" and _payload.hand_index == _screen.choice_index)
	var focused := get_viewport().gui_get_hovered_control() == _hit
	var level := 1.35 if selected or held else (1.0 if focused else 0.0)
	if level != _strength:
		_strength = move_toward(_strength, level, delta * 9.0)
		_ink.set_shader_parameter("strength", _strength)

func _exit_tree() -> void:
	if is_instance_valid(_wake): _wake.finish()

func _action_visible() -> bool:
	if not _hit.is_visible_in_tree() or _screen.rules.state.active != 0: return false
	if is_instance_valid(_screen.drag_mesh) or is_instance_valid(_screen.modal): return false
	if _screen.placing_order or _screen.resolving_motion: return false
	# Click selection keeps the chosen card lit alongside its legal destinations.
	# Cancelling restores the existing fan in place without rebuilding the screen.
	if _payload.get("kind") == "order" and _screen.choice_index >= 0:
		return _payload.hand_index == _screen.choice_index
	if _payload.get("kind") == "unit" and _screen.rules.state.phase == "produce_move" and not _screen.selected.is_empty():
		return _payload.id in _screen.selected
	return true
