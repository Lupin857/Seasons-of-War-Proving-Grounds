extends GPUParticles2D

# A grain stays in the same GPU slot from its birth at the rim until it fades
# in screen space. Grow the pool only when F6 exceeds the ordinary preset.
const Feel = preload("res://map/feel.gd")
const RATE := 1020.0 # grains per second per density multiplier
var _ink := ShaderMaterial.new()
var _screen
var _previous := Vector2.INF
var _last_quad := PackedVector2Array()
var _cursor := Vector2.INF
var _clock := 0.0
var _released := -1.0
var _unit := 1.0
var _capacity := 3.0
var _dragged := false
var _guide := false
var _tail := 0.0
var _gain := 1.0
var _travel := Vector2.ZERO
var _wake_velocity := Vector2.ZERO
var _wake_center := Vector2.ZERO
var _wake_extent := Vector2.ONE
var _scale := 1.0
var _cover_edges := PackedVector4Array()
var _cover_count := -1
var _rate_limit := 0.0
var _slot_ratio := 1.0
var _swept := false
var _feel_hash := -1
var _timing_hash := -1

func _init(guide := false) -> void:
	emitting = false
	add_to_group(&"oasis_selection_wakes")
	_guide = guide
	lifetime = 2.05
	_reserve()
	fixed_fps = 0
	local_coords = true
	_ink.shader = preload("res://map/selection_wake.gdshader")
	process_material = _ink

func _reserve() -> void:
	# Allocate once at the current F6 preset. The birth probability in _follow
	# compensates for the reduced pool. Never shrink a live trail.
	var peak := 0.25 if _guide else clampf(0.40 + 0.2 * Feel.values.burst, 0.40, 1.0)
	if peak <= _rate_limit and Feel.values.density_fx <= _capacity and Feel.values.grain_life <= lifetime:
		return
	_rate_limit = maxf(_rate_limit, peak)
	if Feel.values.density_fx > _capacity: _capacity = 6.0 if Feel.values.density_fx <= 6.0 else 10.0
	if Feel.values.grain_life > lifetime: lifetime = 3.55 if Feel.values.grain_life <= 3.5 else 6.05
	var full_pool := ceili(RATE * lifetime * _capacity)
	amount = ceili(full_pool * _rate_limit)
	_slot_ratio = float(full_pool) / amount

func _set_cover_count(count: int) -> void:
	if _cover_count == count: return
	_cover_count = count
	_ink.set_shader_parameter("cover_count", count)

func _update_cover(face: PackedVector2Array, card: MeshInstance3D, height: float) -> void:
	var reach := Rect2(face[0], Vector2.ZERO)
	for point in face: reach = reach.expand(point)
	reach = reach.grow(reach.size.y * 0.4)
	# A fan or pile can contain several prints above the emitting card.
	# Use the same tilted poses as input picking, without sampling private art.
	if _cover_edges.is_empty(): _cover_edges.resize(16)
	var count := 0
	var changed := false
	var in_hand := card != null and card.has_meta("hand_slot")
	for hit in _screen.card_hits:
		if not is_instance_valid(hit) or not is_instance_valid(hit.card): continue
		var other: MeshInstance3D = hit.card
		if other == card or not other.is_visible_in_tree(): continue
		var top: Transform3D = _screen.hover_preview.visible_pose(other)
		# The resting fan reads as one surface. Keep sideways currents off
		# neighbouring text until the player lifts this card above the fan.
		var same_hand := in_hand and other.has_meta("hand_slot")
		if not same_hand and top.origin.y <= height: continue
		var quad: PackedVector2Array = _screen.table._cached_face_quad(other, top)
		var bounds := Rect2(quad[0], Vector2.ZERO)
		for point in quad: bounds = bounds.expand(point)
		if not reach.intersects(bounds): continue
		var ab := Vector4(quad[0].x,quad[0].y,quad[1].x,quad[1].y)
		var cd := Vector4(quad[2].x,quad[2].y,quad[3].x,quad[3].y)
		if _cover_edges[count*2] != ab or _cover_edges[count*2+1] != cd:
			_cover_edges[count*2] = ab
			_cover_edges[count*2+1] = cd
			changed = true
		count += 1
		if count == 8: break
	if changed: _ink.set_shader_parameter("cover_edges", _cover_edges)
	_set_cover_count(count)

func follow_card(screen, card: MeshInstance3D, strength: float, fade: float, burst: float, executing: bool) -> void:
	var pose: Transform3D = screen.hover_preview.visible_pose(card)
	var quad: PackedVector2Array = screen.table._cached_face_quad(card, pose)
	var held: bool = screen.drag_mesh == card
	_follow(screen, quad, strength, fade, held, burst, false)
	if held or executing:
		_set_cover_count(0)
	else:
		_update_cover(quad, card, pose.origin.y)

func follow_guide(screen, quad: PackedVector2Array, height: float, strength: float, fade: float) -> void:
	_follow(screen, quad, strength, fade, false, 0.0, true)
	_update_cover(quad, null, height)

func _follow(screen, quad: PackedVector2Array, strength: float, fade: float, held: bool, burst: float, guide: bool) -> void:
	_dragged = _dragged or held
	# Preserve a quiet edge around every eligible choice. Only the lifted
	# print leaves long wisps, even over a highlighted destination.
	var focus := clampf(strength, 0.0, 1.0)
	var intensity: float = Feel.values.field_sand if guide else Feel.values.card_sand
	var gain := maxf(0.0, 1.0 + focus * (Feel.values.hover_gain - 1.0))
	_gain = (0.64 + burst * 0.35) * gain * fade * intensity
	var rate := (0.40 if held else lerpf(0.12, 0.23, focus)) + burst * 0.2
	var duration := 1.0 if held else lerpf(0.25, 0.40, focus)
	_ink.set_shader_parameter("life_fraction", duration)
	var center := (quad[0] + quad[1] + quad[2] + quad[3]) * 0.25
	if not _screen:
		_screen = screen
		_previous = center
		_cursor = screen.pointer
		var wind = screen.hover_preview.view.wind
		_unit = maxf(0.1, screen.get_viewport_rect().size.y / 1080.0)
		visibility_rect = screen.get_viewport_rect().grow(300)
		material = wind.grain
		var spin := -1.0 if randf() < 0.5 else 1.0
		_ink.set_shader_parameter("swirl_a", wind._swirl(-1.0,spin))
		_ink.set_shader_parameter("swirl_b", wind._swirl(1.0,-spin))
		_ink.set_shader_parameter("flow_rate", randf_range(0.55,1.65))
		_scale = randf_range(0.65,1.5)
		_ink.set_shader_parameter("gust_seed", Vector2(randf(),randf()) * 60.0)
		_ink.set_shader_parameter("erosion_axis", Vector2(randf_range(-0.35,0.35),-1))
		_ink.set_shader_parameter("face",Vector2(210,290)*_unit)
		_ink.set_shader_parameter("tabletop_flow",true)
		# Anchor Mirage's ambient eddies to the table, not the moving print.
		_ink.set_shader_parameter("center",center)
		_ink.set_shader_parameter("mask_print",true)
		emitting = true
	_travel = center - _previous if held else Vector2.ZERO
	_previous = center
	if _travel.length_squared() > 0.0001:
		_wake_center = center
		# Project the actual tilted footprint onto the motion and crosswind axes.
		var axis := _travel.normalized()
		var side := axis.orthogonal()
		_wake_extent = Vector2.ONE
		for point in quad:
			var offset := point - center
			_wake_extent = _wake_extent.max(Vector2(offset.dot(axis), offset.dot(side)).abs())
	_reserve()
	# Upload one final stationary rim after a sweep to stop interpolating.
	if _swept or quad != _last_quad:
		_ink.set_shader_parameter("print_center",center)
		var prior := quad if _last_quad.is_empty() or not held else _last_quad
		_swept = prior != quad
		_ink.set_shader_parameter("prior_top",Vector4(prior[0].x,prior[0].y,prior[1].x,prior[1].y))
		_ink.set_shader_parameter("prior_bottom",Vector4(prior[3].x,prior[3].y,prior[2].x,prior[2].y))
		_last_quad = quad
		_ink.set_shader_parameter("top_edge",Vector4(quad[0].x,quad[0].y,quad[1].x,quad[1].y))
		_ink.set_shader_parameter("bottom_edge",Vector4(quad[3].x,quad[3].y,quad[2].x,quad[2].y))
	_ink.set_shader_parameter("travel",_travel)
	_ink.set_shader_parameter("gain",_gain)
	_ink.set_shader_parameter("emission",minf(1.0, rate * Feel.values.density_fx / _capacity) * _slot_ratio)

func finish() -> void:
	if _released >= 0.0: return
	_released = _clock
	# Stationary destinations remain under the dust after the rim fades.
	# Retain the print mask there so the hidden side never flashes into view.
	_tail = Feel.values.grain_life if _dragged or _guide else 0.12
	_travel = Vector2.ZERO
	_ink.set_shader_parameter("mask_print",_guide)
	_ink.set_shader_parameter("travel",Vector2.ZERO)
	_ink.set_shader_parameter("emission",0.0)
	emitting = false

func _process(delta: float) -> void:
	# Retracting neighbours should not leave ghost outlines across the board.
	if not is_instance_valid(_screen) or (_released >= 0.0 and _clock - _released > _tail):
		queue_free()
		return
	_clock += delta
	if _released >= 0.0 and not _dragged and not _guide:
		_ink.set_shader_parameter("gain", _gain * (1.0 - smoothstep(0.0, _tail, _clock - _released)))
	var preview = _screen.hover_preview
	var cfg: Dictionary = preview.tuning.timings
	# Attack immediately on reversal, then retain a decaying current when the
	# card stops. Detached particles also retain their own linear momentum.
	var motion := (_travel / maxf(delta,0.001)).limit_length(1500.0 * _unit)
	var decay := exp(-3.5 * delta / maxf(0.001, Feel.values.wake_ms * 0.001))
	var speed := maxf(motion.length(), _wake_velocity.length() * decay)
	if motion.length() > 3.0 * _unit:
		_wake_velocity = motion.normalized() * speed
	else:
		_wake_velocity *= decay
	_ink.set_shader_parameter("wake_center", _wake_center)
	_ink.set_shader_parameter("wake_extent", _wake_extent)
	_ink.set_shader_parameter("wake_velocity", _wake_velocity)
	_ink.set_shader_parameter("clock",_clock)
	_ink.set_shader_parameter("previous",_cursor)
	_cursor = _screen.pointer
	_ink.set_shader_parameter("cursor",_cursor)
	_ink.set_shader_parameter("breeze",preview.view.wind.velocity * cfg.cursor_force)
	var feel_hash := Feel.values.hash()
	var timing_hash := cfg.hash()
	if _feel_hash == feel_hash and _timing_hash == timing_hash: return
	_feel_hash = feel_hash
	_timing_hash = timing_hash
	_ink.set_shader_parameter("wake_force", Feel.values.wake_force)
	_ink.set_shader_parameter("wake_curl", Feel.values.wake_curl)
	_ink.set_shader_parameter("swirl_pulse", Feel.values.swirl_pulse)
	_ink.set_shader_parameter("swirl_drift", Feel.values.swirl_drift)
	_ink.set_shader_parameter("flow_scale", _scale / maxf(0.1, Feel.values.wake_scale))
	_ink.set_shader_parameter("color_time",cfg.gold_time * 0.001)
	_ink.set_shader_parameter("turbulence",cfg.turbulence * Feel.values.grain_turbulence)
	_ink.set_shader_parameter("gust_speed",165.0 * _unit * cfg.wind)
	_ink.set_shader_parameter("radius",maxf(1.0,cfg.cursor_radius * _unit))
	_ink.set_shader_parameter("grain_size",maxf(1.0,2.1 * _unit * Feel.values.grain_size))
	_ink.set_shader_parameter("grain_life",Feel.values.grain_life)
	_ink.set_shader_parameter("grain_speed",Feel.values.grain_speed)
	_ink.set_shader_parameter("randomness",Feel.values.grain_randomness * 0.01)
	_ink.set_shader_parameter("wind_gain",Feel.values.grain_wind)
