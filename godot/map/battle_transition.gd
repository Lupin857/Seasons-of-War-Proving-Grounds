extends RefCounted

# Own the table between Map renders. Never infer casualties from the animation.
const Motion = preload("res://game_motion.gd")
const L = preload("res://map_lab/layout.gd")
const COLUMN_GAP := 1.78
const ROW_GAP := 1.10
var rest: Transform3D
var rest_fov: float
var field: Vector3
var progress := 0.0
var _distance := 0.0
var _pitch := 0.0
var _span := 0.0
var _bias := 0.0
var _backdrop: Control
var shade_amount := 0.0
var _fade: Tween

func prepare(s) -> Dictionary:
	var sources := {}
	for army in s.rules.state.battle.armies:
		for unit in army:
			if not s.unit_visuals.has(unit.id): continue
			var entry: Dictionary = s.unit_visuals[unit.id]
			sources[unit.id] = entry.rect
			entry.mesh.hide()
	return sources

func backdrop(s) -> void:
	# Formation and combat replace their controls but share the same shade.
	var amount := shade_amount
	s.clear()
	_backdrop = Control.new()
	s.content = _backdrop
	s.add_child(_backdrop)
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var tuning = s.hover_preview.tuning
	var update := func(): _shade(shade_amount)
	tuning.battle_changed.connect(update)
	_backdrop.tree_exiting.connect(func():
		if _fade and _fade.is_valid(): _fade.kill()
		tuning.battle_changed.disconnect(update)
		_shade(0.)
		_backdrop = null
	)
	_shade(amount)
	_fade_to(1.0,tuning.battle.vignette_in_ms)

func _shade(amount: float) -> void:
	shade_amount = amount
	var screen = _backdrop.get_parent()
	screen.tabletop.set_battle_shade(amount * screen.hover_preview.tuning.battle.vignette)

func _fade_to(target: float, ms: float) -> void:
	if _fade and _fade.is_valid(): _fade.kill()
	if not is_instance_valid(_backdrop): return
	var start := shade_amount
	if Motion.skip_visuals() or ms <= 0.0 or is_equal_approx(start,target):
		_shade(target)
		return
	_fade = Motion.tween(_backdrop)
	_fade.tween_method(_shade,start,target,ms*0.001*absf(start-target)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

# Keep the camera at its existing distance, easing its aim and pitch
# together. Lens magnification alone changes how large the stock appears.
func focus(s, view) -> void:
	var cam: Camera3D = s.table.cam
	rest = cam.transform
	rest_fov = cam.fov
	field = s.field_cards[s.rules.state.battle.at].mesh.global_position
	_distance = (rest.origin.y - field.y) / rest.basis.z.y
	_frame(view)
	if not view.entrance_active:
		_zoom(1.0,s)
		view._fit()
		return
	# Use the replay clock so pause, speed and cancelled entrance stay in sync.
	var lens: Tween = view._motion_for(view)
	# Leave room for the lifted piles until they touch down.
	var seconds: float = (view.timing.gather_ms + view.timing.deck_drop_ms)*0.001
	lens.tween_method(_zoom.bind(s),0.0,1.0,seconds).set_delay(view.timing.deck_compress_ms*0.001).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

func _frame(view) -> void:
	var settings: Dictionary = view.timing
	_pitch = deg_to_rad(settings.battle_angle)
	var extra: float = view.rival_layers * settings.attachment_up * 0.01
	var playable: float = view.board.size.y / view.size.y
	# Leave room for a tilted defeat pile and the playback controls.
	var coverage: float = minf(0.82,playable - 0.09) * settings.zoom_percent * 0.01
	var vertical := (2.0 * ROW_GAP + 1.02 + extra) * L.WORLD_CARD.y * cos(_pitch)
	var horizontal := (2.0 * COLUMN_GAP + 1.5) * L.WORLD_CARD.x
	_span = maxf(vertical / coverage,horizontal / view.size.aspect())
	_bias = (playable - 1.0) * 0.5 * _span + extra * L.WORLD_CARD.y * cos(_pitch) * 0.5

func reframe(s, view) -> void:
	_frame(view)
	_zoom(1.0,s)

func _zoom(amount: float, s) -> void:
	progress = amount
	var cam: Camera3D = s.table.cam
	if amount == 0:
		cam.transform = rest
		cam.fov = rest_fov
	else:
		var origin := rest.origin - rest.basis.z * _distance
		var basis := rest.basis.slerp(Basis(Vector3.RIGHT,_pitch-PI*0.5),amount)
		cam.transform = Transform3D(basis,origin.lerp(field,amount) + basis.z * _distance + basis.y * _bias * amount)
		cam.fov = lerpf(rest_fov,rad_to_deg(2.0 * atan(_span/(2.0*_distance))),amount)
	if is_instance_valid(s.table_bell.button): s.table_bell._place(s)

func release(s, showdown = null) -> void:
	_fade_to(0.0,s.hover_preview.tuning.battle.vignette_out_ms)
	if progress <= 0.0: return
	if Motion.skip_visuals():
		_zoom(0.0,s)
		return
	var lens := Motion.tween(s.content)
	if showdown:
		showdown.lens = lens
		lens.set_speed_scale(showdown.speed)
	lens.tween_method(_zoom.bind(s),progress,0.0,0.38).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await lens.finished
	if is_instance_valid(showdown): showdown.set_process_input(false)

func capture(s, presenter) -> Dictionary:
	var previous: Dictionary = s.unit_visuals.duplicate()
	var positions: Dictionary = presenter.exit_sources()
	var poses: Dictionary = presenter.exit_poses()
	var fallen: Array = presenter.defeated_ids()
	for seat in 2:
		for unit in s.rules.state.battle.armies[seat]:
			var id: int = unit.id
			if id < 0 or not positions.has(id): continue
			var entry := {"at":-1,"rect":positions[id],"height":0.23,"ready":true,
				"battle_return":true,"seat":seat}
			if poses.has(id): entry.pose = poses[id]
			if id not in fallen: entry.turn_art = s.rules.state.cards[unit.name].art
			previous[id] = entry
	return previous
