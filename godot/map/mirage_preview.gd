extends Control
## Only one print stage redraws at a time. The caller owns hover delay and visibility
## decisions. Only the approved face material crosses into this viewport.
const Stock = preload("res://card_stock.gd")
const TileStock = preload("res://map/tile_stock.gd")
const WearFinish = preload("res://map/wear_finish.gd")
const StageLighting = preload("res://map/stage_lighting.gd")
const OVERSCAN := 1.20
const DISTANCE := 5.0
var timings := preload("res://map/mirage_tuning.gd").DEFAULTS.duplicate()
var wind := preload("res://map/sand_wind.gd").new()
var departing: GPUParticles2D
var exit_axis := Vector2.ZERO
var _older: Array[Dictionary] = []
var erosion_ms := float(timings.dismiss)
const SIDE_FADE_MS := 100.0
var _placement := preload("res://map/preview_position.gd").new()
var _stage := PrintStage.new()
var _spare: PrintStage
var _outgoing := TextureRect.new()
var _outgoing_origin := Vector2.ZERO
var _outgoing_opacity := 1.0
var _fade_ms := SIDE_FADE_MS
var _outgoing_erosion_ms := 0.0
var _source_frame := Transform3D.IDENTITY
var _light_match := 0.
var _brightness := 1.

class PrintStage extends SubViewport:
	var rig := Node3D.new()
	var camera := Camera3D.new()
	var key := DirectionalLight3D.new()
	var fill := DirectionalLight3D.new()
	var bounce := DirectionalLight3D.new()
	var stock := Stock.make("oasis-back")

	func setup() -> void:
		transparent_bg = true
		world_3d = World3D.new()
		render_target_update_mode = SubViewport.UPDATE_DISABLED
		gui_disable_input = true
		# The lens and print move together, preserving framing and local tilt.
		# Keep the three lights outside this rig in table space.
		add_child(rig)
		rig.add_child(stock)
		# Both the live and crossfade stages show a lifted card, even head-on.
		stock.set_instance_shader_parameter("held_satin", 1.0)
		add_child(key)
		add_child(fill)
		add_child(bounce)
		bounce.light_energy = 0.
		fill.rotation_degrees.x = -90.
		fill.light_energy = 0.
		fill.light_specular = 0.
		rig.add_child(camera)
		camera.attributes = CameraAttributesPractical.new()
		camera.position.y = DISTANCE + Stock.CARD_THICKNESS * 0.5
		camera.rotation.x = -PI * 0.5
		camera.current = true

	func clear_face() -> void:
		render_target_update_mode = SubViewport.UPDATE_DISABLED
		TileStock.flatten(stock)
		WearFinish.clear(stock)
		TileStock.apply(stock,false)
		stock.set_surface_override_material(0, null)
		stock.set_instance_shader_parameter("wear_seed",-1.)

	func copy_wear(source: MeshInstance3D) -> void:
		# Copy only the approved print's cosmetic parameter. Reusing a stage
		# for an unmarked back must explicitly clear the previous pattern.
		var wear = source.get_instance_shader_parameter("wear_seed")
		stock.set_instance_shader_parameter("wear_seed",float(wear) if wear != null else -1.)
		TileStock.flatten(stock)
		TileStock.apply(stock,false)
		if source.mesh == TileStock.meshes.get(true): TileStock.apply(stock,true)
		if wear != null and float(wear) >= 0. and source.is_in_group(TileStock.GROUP):
			stock.set_instance_shader_parameter("wear_fold",source.get_instance_shader_parameter("wear_fold"))
			# Reuse only the untextured shape. Track live F6 changes together
			# with the exposed card, including during a preview side switch.
			stock.mesh = source.mesh
			stock.set_meta(TileStock.GROUP,source.get_meta(TileStock.GROUP))
			stock.add_to_group(TileStock.GROUP)
		WearFinish.copy_wear(source,stock)

var _image := TextureRect.new()
var _effect := ShaderMaterial.new()
var _aim := Vector2.ZERO
var _target := Vector2.ZERO
var _tilt := Vector2.ZERO
var _elapsed := 0.0
var _amount := 0.0
var _departure := 0.0
var _leaving := false
var _switching := false
var _side_switch := false
var _settled := false
var _pose_dirty := false

func setup(table: Node3D = null) -> void:
	if not wind.get_parent(): add_child(wind)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_stage)
	_stage.setup()
	_outgoing.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_outgoing.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_outgoing.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_child(_outgoing)
	if table:
		_stage.camera.environment = table.cam.environment
		if not _stage.camera.environment:
			_stage.camera.environment = table.get_node("WorldEnvironment").environment
		StageLighting.copy(_stage.key,table.sun)
	else:
		# Support standalone animation tests without a loaded Map.
		_stage.key.rotation_degrees = Vector3(-54, -145, 0)
		_stage.key.light_energy = 2.0
	_image.texture = _stage.get_texture()
	_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_image.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_effect.shader = preload("res://map/mirage_preview.gdshader")
	_image.material = _effect
	add_child(_image)
	dismiss(true)

func _match_source() -> void:
	_stage.rig.transform = Transform3D.IDENTITY.interpolate_with(_source_frame, _light_match)
	_stage.camera.attributes.exposure_multiplier = _brightness

func sync_lighting(sun: DirectionalLight3D, ceiling: DirectionalLight3D, bounce: DirectionalLight3D = null, cfg: Dictionary = {}) -> void:
	_light_match = cfg.get("light_preview_match", 0.)
	_brightness = cfg.get("light_preview_brightness", 1.)
	_match_source()
	for stage in [_stage,_spare]:
		if not is_instance_valid(stage): continue
		StageLighting.copy(stage.key,sun)
		StageLighting.copy(stage.fill,ceiling)
		StageLighting.copy(stage.bounce,bounce)
	if visible: _stage.render_target_update_mode = SubViewport.UPDATE_ONCE

func beside(area: Rect2, bounds: Vector2, ratio: float, gap: float) -> Rect2:
	return _placement.beside(area, bounds, ratio, gap)

func place(rect: Rect2) -> void:
	# This also runs as the source moves or a gap adjustment changes sides.
	if _placement.side != _placement.next_side:
		_transition_side()
	position = rect.position
	if _outgoing.visible: _outgoing.position = _outgoing_origin - position
	for old in _older: old.image.position = old.origin - position

func _retire(old: Dictionary) -> void:
	old.image.hide()
	old.image.queue_free()
	old.stage.queue_free()

func _preserve_exit() -> void:
	# An overlapping third hover needs a fresh render target. Keep the
	# previous texture frozen on the GPU until its own erosion finishes.
	if not _outgoing.visible or _outgoing_erosion_ms <= 0: return
	_older.append({"image":_outgoing, "stage":_spare, "origin":_outgoing_origin,
		"elapsed":_fade_ms, "duration":_outgoing_erosion_ms})
	if _older.size() >= wind.LIMIT: _retire(_older.pop_front())
	_spare = null
	_outgoing = TextureRect.new()
	_outgoing.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_outgoing.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_outgoing.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_child(_outgoing)
	move_child(_outgoing,_image.get_index())

func _transition_side(erode := false) -> void:
	var changed := _placement.side != 0 and _placement.side != _placement.next_side
	_placement.side = _placement.next_side
	if not (changed or erode) or not visible or _amount <= 0: return
	_preserve_exit()
	_outgoing_erosion_ms = 0.0
	if erode:
		# Continue a dismissal already started in the gap between two hits.
		if not _leaving: dismiss()
		_outgoing_erosion_ms = erosion_ms
		departing = null
	# Freeze the old GPU texture. Swapping two stages avoids reading pixels
	# back to the CPU, and only allocates a second stage on the first flip.
	if not _spare:
		_spare = PrintStage.new()
		add_child(_spare)
		_spare.setup()
		_spare.camera.environment = _stage.camera.environment
		StageLighting.copy(_spare.key,_stage.key)
		StageLighting.copy(_spare.fill,_stage.fill)
		StageLighting.copy(_spare.bounce,_stage.bounce)
	_outgoing_origin = position + _image.position
	_outgoing.position = _image.position
	_outgoing.size = _image.size
	_outgoing.pivot_offset = _image.pivot_offset
	_outgoing.scale = _image.scale
	_outgoing.material = _effect.duplicate()
	if erode:
		_outgoing.material.set_shader_parameter("dismissing", true)
		_outgoing.material.set_shader_parameter("sand", 1.0)
	_outgoing.texture = _stage.get_texture()
	_outgoing_opacity = _image.modulate.a
	_outgoing.modulate.a = _outgoing_opacity
	_outgoing.show()
	var old := _stage
	_stage = _spare
	_spare = old
	_stage.size = old.size
	_stage.camera.fov = old.camera.fov
	_stage.stock.transform = old.stock.transform
	_match_source()
	_pose_dirty = true
	_stage.stock.set_surface_override_material(0, old.stock.get_surface_override_material(0))
	_stage.copy_wear(old.stock)
	old.clear_face()
	_image.texture = _stage.get_texture()
	_image.modulate.a = 0.0
	_stage.render_target_update_mode = SubViewport.UPDATE_ONCE
	_fade_ms = _elapsed if erode else 0.0
	set_process(true)

func _clear_outgoing() -> void:
	_outgoing_erosion_ms = 0.0
	_outgoing.hide()
	_outgoing.texture = null
	_outgoing.material = null
	_fade_ms = SIDE_FADE_MS

func present(card: Node3D, rect: Rect2, switching: bool, art := "") -> void:
	if not card is MeshInstance3D or rect.size.x <= 0 or rect.size.y <= 0:
		dismiss(true)
		return
	# Map battlefields are landscape and ordinary prints are portrait.
	var format_changed := (size.aspect() > 1.0) != (rect.size.aspect() > 1.0) if visible else false
	var complete := _departure >= 1.0 if _leaving else _amount >= 1.0
	var erode: bool = (format_changed or _leaving) and visible and complete and _amount > 0.0 and timings.dismiss > 0
	_transition_side(erode)
	exit_axis = Vector2.ZERO
	_stage.stock.set_surface_override_material(0, Stock._face_ink(art, false) if art != "" else card.get_active_material(0))
	_stage.copy_wear(card)
	if art != "" and card.has_meta("wear_owner_profile") and card.has_meta("unit_id"):
		TileStock.expose(_stage.stock,art,card.get_meta("unit_id"))
		WearFinish.apply(_stage.stock,card.get_meta("wear_owner_profile"))
	_stage.stock.scale.x = rect.size.aspect() / Stock.FACE_SIZE.aspect()
	# Sample the same canopy patch and inclination without retaining a card
	# reference or copying yaw, a hidden face or a pointer tilt animation.
	var source := card.global_transform if card.is_inside_tree() else card.transform
	var normal := source.basis.y.normalized()
	if normal.is_zero_approx(): normal = Vector3.UP
	if normal.y < 0.: normal = -normal
	var inclination := Basis(Quaternion(Vector3.UP, normal))
	var unit := clampf(source.basis.z.length(), .05, 4.)
	_source_frame = Transform3D(inclination.scaled(Vector3.ONE * unit), source.origin)
	_match_source()
	place(rect)
	size = rect.size
	_image.size = size * OVERSCAN
	_image.position = (size - _image.size) * 0.5
	_image.pivot_offset = _image.size * 0.5
	# Size the offscreen print in display pixels even when the UI is scaled.
	var display_scale := get_viewport().get_final_transform().get_scale().abs().max(Vector2.ONE)
	_stage.size = Vector2i((_image.size * display_scale * 2.0).ceil()).min(Vector2i(4096, 4096))
	_stage.camera.fov = rad_to_deg(2.0 * atan(Stock.FACE_SIZE.y * OVERSCAN / (2.0 * DISTANCE)))
	_effect.set_shader_parameter("face_size", size)
	_effect.set_shader_parameter("overscan", OVERSCAN)
	_pose_dirty = true
	_elapsed = 0.0
	_switching = switching and not erode and complete
	_side_switch = _outgoing.visible and _outgoing_erosion_ms == 0
	_leaving = false
	_settled = false
	if not _switching:
		_aim = Vector2.ZERO
		_tilt = Vector2.ZERO
		_target = Vector2.ZERO
	_stage.render_target_update_mode = SubViewport.UPDATE_ONCE
	_image.show()
	show()
	set_process(true)
	_process(0.0)

func _stop_erosion() -> void:
	# Keep released grains in flight, cancel any still attached to the print.
	if is_instance_valid(departing):
		departing.process_material.set_shader_parameter("cutoff", _progress(0, erosion_ms))
	departing = null

func dismiss(immediate: bool = false) -> void:
	# Replay the elapsed portion backwards. Only a complete face sheds sand.
	if not immediate and visible and _image.visible and timings.dismiss > 0 and _amount < 1.0:
		if not _leaving:
			_departure = _amount
			_leaving = true
			_settled = false
			set_process(true)
		return
	if immediate or _amount <= 0.0 or timings.dismiss <= 0:
		if not immediate and _amount <= 0.0 and (_outgoing_erosion_ms > 0 or not _older.is_empty()):
			_image.hide()
			_stage.clear_face()
			_settled = true
			_leaving = false
			set_process(true)
			return
		for old in _older: _retire(old)
		_older.clear()
		exit_axis = Vector2.ZERO
		_leaving = false
		_stop_erosion()
		hide()
		set_process(false)
		_placement.side = 0
		_placement.next_side = 0
		_clear_outgoing()
		_stage.clear_face()
		_amount = 0.0
	elif not _leaving:
		_elapsed = 0.0
		_departure = _amount
		erosion_ms = timings.dismiss
		departing = wind.release(self)
		_leaving = true
		_settled = false
		set_process(true)

func preview_angle(offset: Vector2) -> Vector2:
	return offset.clamp(-Vector2.ONE, Vector2.ONE) * deg_to_rad(3.0 * timings.get("parallax", 1.0))

func set_pointer(offset: Vector2) -> void:
	_target = preview_angle(offset)
	if visible and not _tilt.is_equal_approx(_target):
		set_process(true)

func _progress(start: float, duration: float) -> float:
	if duration <= 0.0: return float(_elapsed >= start)
	return clampf((_elapsed - start) / duration, 0.0, 1.0)

func _process(delta: float) -> void:
	var reversing := _leaving and _departure < 1.0
	_elapsed = maxf(0.,_elapsed - delta * 1000.) if reversing else _elapsed + delta * 1000.
	for i in range(_older.size()-1,-1,-1):
		var old := _older[i]
		old.elapsed += delta * 1000.0
		old.image.material.set_shader_parameter("drift",old.elapsed / old.duration)
		if old.elapsed >= old.duration:
			_retire(old)
			_older.remove_at(i)
	if not _settled:
		_animate(reversing)
		if not visible: return
	if _outgoing.visible:
		_fade_ms += delta * 1000.0
		if _outgoing_erosion_ms > 0:
			_outgoing.material.set_shader_parameter("drift", _fade_ms / _outgoing_erosion_ms)
			if _fade_ms >= _outgoing_erosion_ms: _clear_outgoing()
		else:
			var blend := smoothstep(0.0, SIDE_FADE_MS, _fade_ms)
			_outgoing.modulate.a = _outgoing_opacity * (1.0 - blend)
			if not _leaving: _image.modulate.a = blend
			if _fade_ms >= SIDE_FADE_MS: _clear_outgoing()
	if not reversing:
		var weight := 1.0 - exp(-delta * 34.0)
		_aim = _aim.lerp(_target, weight)
		_tilt = _tilt.lerp(_aim, weight)
		if _tilt.distance_squared_to(_target) < 0.0000001:
			_tilt = _target
	var pose := Vector3(-_tilt.y, 0.0, -_tilt.x)
	if not _switching and (not _leaving or reversing):
		pose.x += deg_to_rad(4.0) * (1.0 - _amount)
	if _image.visible and (not _leaving or reversing) and (_pose_dirty or not _stage.stock.rotation.is_equal_approx(pose)):
		_pose_dirty = false
		_stage.stock.rotation = pose
		# Use the eased pointer angle, excluding the reveal's initial kick.
		var limit := preview_angle(Vector2.ONE).x
		var travel := (_tilt / limit).clamp(-Vector2.ONE, Vector2.ONE) if limit > 0.0 else Vector2.ZERO
		_stage.stock.set_instance_shader_parameter("preview_satin", Vector3(travel.x, travel.y, 1.0))
		# Across the print, local X is screen right and Z is screen down.
		var frame := Basis.from_euler(pose)
		_effect.set_shader_parameter("shadow_slope", Vector2(frame.x.y, frame.z.y))
		_stage.render_target_update_mode = SubViewport.UPDATE_ONCE
	if _older.is_empty() and not _outgoing.visible and not _image.visible:
		dismiss(true)
	elif _settled and _tilt == _target and not _outgoing.visible and _older.is_empty():
		set_process(false)

func _animate(reversing: bool) -> void:
	var haze := 0.0
	var sand := 1.0
	var opacity := 1.0
	var drift := 0.0
	var eroding := _leaving and not reversing
	if reversing and _elapsed <= 0.:
		_image.hide()
		_stage.clear_face()
		_amount = 0.
		_settled = true
		_leaving = false
		return
	if eroding:
		drift = _progress(0, erosion_ms)
		_amount = _departure * (1.0 - drift)
		if _amount <= 0:
			_image.hide()
			dismiss()
			return
	elif _switching:
		var blend := 1.0 if _side_switch else _progress(0, timings.get("switch", 80))
		_amount = 1.0
		opacity = lerpf(0.65, 1.0, blend)
		_settled = blend >= 1.0
	else:
		var shimmer: float = timings.get("shimmer", 40)
		var reveal: float = timings.get("reveal", 110)
		_amount = _progress(shimmer, reveal)
		if shimmer > 0.0:
			haze = _progress(0, shimmer) * (1.0 - _amount)
		if timings.get("sand", 150) > 0:
			sand = _progress(shimmer + reveal, timings.get("sand", 150))
		_settled = not reversing and _amount >= 1.0 and sand >= 1.0
	_effect.set_shader_parameter("dismissing", eroding)
	_effect.set_shader_parameter("drift", drift)
	_effect.set_shader_parameter("amount", _departure if eroding else _amount)
	_effect.set_shader_parameter("haze", haze)
	_effect.set_shader_parameter("sand", sand)
	if not reversing: _image.modulate.a = opacity
	if not eroding: _image.scale = Vector2.ONE * (1.0 - 0.06 * pow(1.0 - _amount, 2))
