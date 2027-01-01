extends MeshInstance3D

# The effect rides the physical card, including its fan, tilt and flip.
# It never claims a pointer event or reads either side of the print.
const Stock = preload("res://card_stock.gd")
const TileStock = preload("res://map/tile_stock.gd")
const Feel = preload("res://map/feel.gd")
const Sand = preload("res://map/order_guide.gdshader")
const Wake = preload("res://map/selection_wake.gd")
const PRINT_SCALE := 112.0 / Stock.FACE_SIZE.x
const HALF_PRINT := Stock.FACE_SIZE * (PRINT_SCALE * 0.5)
const CORNER := Stock.CARD_RADIUS * PRINT_SCALE
const RIM_Y := Stock.CARD_THICKNESS * 0.5 + 0.001
var _ink := ShaderMaterial.new()
var _screen
var _hit: Control
var _payload: Dictionary
var _strength := 0.0
var _execution := -1.0
var _settings := -1
var _fade := 0.0
var _leaving := false
var _wake: Wake

# Move the same envelope in either direction, including quick reversals.
static func advance_fade(level: float, lit: bool, delta: float) -> float:
	var ms: float = Feel.values.fade_in_ms if lit else Feel.values.fade_out_ms
	var target := 1.0 if lit else 0.0
	return target if ms <= 0.0 else move_toward(level, target, delta * 1000.0 / ms)

static func tune(ink: ShaderMaterial, previous: int) -> int:
	var current := Feel.values.hash()
	if previous != current:
		for key in ["rim_px", "glow", "glint_speed", "hover_gain", "burst"]:
			ink.set_shader_parameter(key, Feel.values[key])
	return current

static func fit_print(ink: ShaderMaterial, card: MeshInstance3D) -> void:
	var bevel := Stock.CARD_BEVEL
	if card.mesh == TileStock.meshes.get(false) or card.is_in_group(TileStock.GROUP): bevel = TileStock.CARD_BEVEL
	elif card.mesh == TileStock.meshes.get(true): bevel = TileStock.FIELD_BEVEL
	ink.set_shader_parameter("corner", CORNER)
	ink.set_shader_parameter("print_inset", bevel * PRINT_SCALE)

func attach(screen, card: MeshInstance3D, hit: Control, payload := {}) -> void:
	_screen = screen
	_hit = hit
	_payload = payload
	name = "SelectionFX"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var plane := PlaneMesh.new()
	# Fit the physical print, including the bevel. The card's own transform
	# then scales the rim and corners in both directions with its stock.
	position.y = RIM_Y + TileStock.rim_lift(card)
	plane.size = Stock.FACE_SIZE * (HALF_PRINT + Vector2.ONE * 25.0) / HALF_PRINT
	_ink.shader = Sand
	_ink.set_shader_parameter("half_size",HALF_PRINT)
	fit_print(_ink, card)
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
	if _execution < 0.0 and not _leaving: position.y = RIM_Y + TileStock.rim_lift(get_parent())
	_settings = tune(_ink, _settings)
	var held: bool = is_instance_valid(_screen.drag_mesh) and get_parent() == _screen.drag_mesh
	var lit: bool = not _leaving and (_execution >= 0.0 or held or (is_instance_valid(_hit) and _action_visible()))
	_fade = advance_fade(_fade, lit, delta)
	_ink.set_shader_parameter("opacity", smoothstep(0.0, 1.0, _fade))
	visible = _fade > 0.0
	# Keep the same live grains through pickup. The screen owns the emitter
	# so detached grains can outlive a placement or a hand rebuild.
	if lit and is_visible_in_tree() and Feel.values.density_fx > 0.0 and Feel.values.card_sand > 0.0:
		if not is_instance_valid(_wake):
			_wake = Wake.new()
			_screen.add_child(_wake)
		var burst := 0.0
		if _execution >= 0.0:
			burst = Feel.values.burst * smoothstep(0.22,0.34,_execution) * (1.0 - smoothstep(0.38,0.85,_execution))
		_wake.follow_card(_screen, get_parent(), _strength, _fade, burst, _execution >= 0.0)
	elif is_instance_valid(_wake):
		_wake.finish()
		_wake = null
	if not visible:
		if _leaving or not is_instance_valid(_hit): queue_free()
		return
	if _leaving:
		# Stay on the visible side when a unit or gear card turns face down.
		var thickness := preload("res://map/tile_stock.gd").CARD_THICKNESS
		position.y = Stock.CARD_THICKNESS - RIM_Y - thickness if global_basis.y.y < 0.0 else RIM_Y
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
	if is_instance_valid(_screen.drag_mesh): return false
	if is_instance_valid(_screen.modal):
		if not _screen.modal.is_ancestor_of(_hit) or not is_instance_valid(_screen.board_fan): return false
		if not _screen.board_fan.ready_for_input or _screen.board_fan.retracted: return false
	if _screen.placing_order or _screen.resolving_motion: return false
	# Click selection keeps the chosen card lit alongside its legal destinations.
	# Cancelling restores the existing fan in place without rebuilding the screen.
	if _payload.get("kind") == "order" and _screen.choice_index >= 0:
		return _payload.hand_index == _screen.choice_index
	if _payload.get("kind") == "unit" and _screen.rules.state.phase == "produce_move" and not _screen.selected.is_empty():
		return _payload.id in _screen.selected
	return true
