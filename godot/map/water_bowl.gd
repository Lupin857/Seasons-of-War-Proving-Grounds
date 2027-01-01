extends MeshInstance3D
## Reusable tabletop prop. The caller owns the exact count and the display label.
## All measurements are relative to the outer diameter, with +Y up.
const FINISH_KEYS := ["bowl_hammering","bowl_warmth","bowl_saturation","bowl_brightness","bowl_reflections","bowl_roughness"]
const Pile = preload("res://map/water_pile.gd")
const Coin = preload("res://map/water_coin.gd")
const Rigid = preload("res://map/bowl_rigid.gd")
const MAX_SHOWN = Pile.MAX_SHOWN
static var _bowl: Mesh
static var _finish: ShaderMaterial
static var _shadow: PlaneMesh

var pile: Pile
var tokens: Array[MeshInstance3D] = []
var manual := false
var _water_time := -1.0
var _settings := {}
var _start_count := 0
var _shade: MeshInstance3D
const SHAKE_TIME := 0.38
var _shake_left := 0.0
var _shake_home := Vector3.ZERO
var _press := Vector2.INF
var _dragged := false
var _spring := false
var _goal := Vector3.ZERO
var _offset := Vector3.ZERO
var _speed := Vector3.ZERO
var _elapsed := 0.
var _home_basis := Basis.IDENTITY
var _roll := 0.
var _pitch := 0.
var _rigid: Rigid

func rigid_active() -> bool:
	return is_instance_valid(_rigid)

func _frame() -> Transform3D:
	var local := _home_basis.inverse()
	return Transform3D(local*basis,local*(position-_shake_home))

func _begin_rigid() -> void:
	if rigid_active() or pile.cfg.get("bowl_rigid",0.)<.5 or not is_inside_tree(): return
	if not pile.resting or tokens.is_empty() or manual: return
	_rigid = Rigid.new()
	_rigid.setup(self,_frame())
	set_process(false)

func _stop_rigid(land := false) -> void:
	if not rigid_active(): return
	if land: _rigid.finish(pile)
	_rigid.set_physics_process(false)
	_rigid.queue_free()
	_rigid = null

func _rigid_tick(delta: float) -> void:
	if pile.cfg.get("bowl_rigid",0.)<.5 or manual or is_queued_for_deletion():
		cancel_drag()
		return
	_elapsed += delta
	while _elapsed >= Pile.STEP:
		if _spring: _spring_tick()
		_elapsed -= Pile.STEP
	var moving := _spring and (_offset!=_goal or _speed!=Vector3.ZERO)
	if _rigid.advance(_frame(),moving,delta): _stop_rigid(true)
	_paint()

func bind_drag(badge: Button) -> void:
	badge.gui_input.connect(_drag_input.bind(badge))
	badge.button_up.connect(_release_drag)
	if badge.is_inside_tree(): badge.get_window().focus_exited.connect(_release_drag)

func _release_drag() -> void:
	if _spring and _goal!=Vector3.ZERO: _begin_rigid()
	_press = Vector2.INF
	_goal = Vector3.ZERO
	if _spring: set_process(not rigid_active())
	# Button.pressed may arrive either side of button_up in the same event.
	if _dragged: set_deferred("_dragged",false)

# Opening records the resting pose, even when started mid-gesture.
func cancel_drag() -> void:
	var repaint := rigid_active()
	_goal = Vector3.ZERO
	_release_drag()
	_stop_rigid()
	if _spring: basis = _home_basis
	if _spring or _shake_left>0.: position = _shake_home
	_shake_left = 0.
	_spring = false
	_offset = Vector3.ZERO
	_speed = Vector3.ZERO
	_elapsed = 0.
	_roll = 0.
	_pitch = 0.
	_shade.transform = Transform3D(Basis.IDENTITY,Vector3.UP*.003)
	_shade.set_instance_shader_parameter("elevation",0.)
	set_process(not manual and not pile.resting)
	if repaint: _paint()

func _drag_input(event: InputEvent, badge: Button) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and not manual and not badge.disabled and not preload("res://game_motion.gd").skip_visuals():
			_press = event.position
			_dragged = false
		else: _release_drag()
	elif event is InputEventMouseMotion and _press.is_finite():
		if (event.button_mask & MOUSE_BUTTON_MASK_LEFT)==0:
			_release_drag()
			return
		var travel: Vector2 = event.position - _press
		if manual or pile.cfg.bowl_shake<=0. or (not _dragged and travel.length()<4.): return
		_dragged = true
		if not _spring:
			if _shake_left<=0.: _shake_home = position
			_home_basis = basis
			_offset = basis.inverse()*(position-_shake_home)
			_shake_left = 0.
			_spring = true
		travel /= maxf(badge.size.x,1.)
		_goal = Vector3(.7*travel.x,maxf(0.,-travel.y),.4*travel.y).limit_length(pile.cfg.get("bowl_travel",.16))
		_begin_rigid()
		set_process(not rigid_active())

func _spring_tick() -> void:
	var before := _speed
	var prior_x := _offset.x
	var physical := rigid_active()
	var rate: float = 31.*pile.cfg.get("bowl_response",1.) if physical else 38.
	var drag := 56.
	if physical:
		drag = rate*(1.65 if _press.is_finite() else 1.9-1.05*pile.cfg.get("bowl_rock",.45))
	_speed += (rate*rate*(_goal-_offset)-drag*_speed)*Pile.STEP
	_offset += _speed*Pile.STEP
	if physical: _offset = _offset.limit_length(pile.cfg.get("bowl_travel",.16))
	if _offset.y < 0.:
		_offset.y = 0.
		_speed.y = 0.
	# Measure the actual swing once at centre. A mouse delivering many small
	# samples must have the same chance of tossing as a single fast move.
	var crossed := prior_x*_goal.x<0. and _offset.x*_goal.x>=0.
	if not physical: pile.jostle((_speed-before)*pile.cfg.bowl_shake,_speed.x*pile.cfg.bowl_shake if crossed else 0.)
	var held: float = pile.cfg.get("bowl_lean",.25)*_offset.x/pile.cfg.get("bowl_travel",.16)
	var target := -deg_to_rad(pile.cfg.get("bowl_tilt",11.))*clampf(held+.3*_speed.x,-1.,1.)
	_roll = lerpf(_roll,target,.33)
	var fore := 0.
	if physical:
		var held_z: float = pile.cfg.get("bowl_lean",.25)*_offset.z/pile.cfg.get("bowl_travel",.16)
		fore = deg_to_rad(pile.cfg.get("bowl_tilt",11.))*clampf(held_z+.6*_speed.z,-1.,1.)
		_pitch = lerpf(_pitch,fore,.33)
	if _goal.distance_squared_to(_offset)<.00000001 and _speed.length_squared()<.00001 and absf(target-_roll)<.0001 and absf(fore-_pitch)<.0001:
		_spring = _goal != Vector3.ZERO
		_speed = Vector3.ZERO
		_offset = _goal
		_roll = -deg_to_rad(pile.cfg.get("bowl_tilt",11.))*pile.cfg.get("bowl_lean",.25)*_offset.x/pile.cfg.get("bowl_travel",.16)
		_pitch = 0. if not _spring else fore
	# Project the three supporting rings of the turned foot onto the rug.
	# Their lower envelope is exact over the slider's 0–15 degree range.
	var rotation_vector := Vector3(_pitch,0.,_roll)
	var angle := minf(rotation_vector.length(),deg_to_rad(pile.cfg.get("bowl_tilt",11.)))
	var s := sin(angle)
	var c := cos(angle)
	var lift := maxf(.2*s,maxf(.231*s-.0008*c,.255*s-.004*c))
	var tilt := Basis(rotation_vector.normalized(),angle) if angle>0. else Basis.IDENTITY
	basis = _home_basis*tilt
	position = _shake_home + _home_basis*(_offset + Vector3.UP*lift)
	var elevation := _offset.y+lift
	var level := tilt.transposed()
	_shade.transform = Transform3D(level,level*Vector3.UP*(.003-elevation))
	_shade.set_instance_shader_parameter("elevation",elevation)
	if not physical: pile.slide(_roll)

static func make(diameter: float, state: Pile) -> MeshInstance3D:
	assert(diameter > 0.0)
	if not _bowl:
		# Preserve UV for coin contacts and UV2 for the turned wall grain.
		var model := preload("res://art/map/table/water-bowl.glb").instantiate()
		var shell: MeshInstance3D = model.find_children("*","MeshInstance3D",true,false)[0]
		_bowl = shell.mesh
		model.free()
		_finish = preload("res://map/brass.gd").planished(preload("res://map/bowl_brass.gdshader"))
		_shadow = PlaneMesh.new()
		_shadow.size = Vector2.ONE * 1.5
		var contact := ShaderMaterial.new()
		contact.shader = preload("res://map/bowl_contact.gdshader")
		_shadow.material = contact
	var bowl := new()
	bowl.layers |= preload("res://map/cursor_lamp.gd").BRASS
	bowl.pile = state
	bowl.mesh = _bowl
	bowl.material_override = _finish.duplicate()
	bowl.name = "WaterBowl"
	bowl.scale = Vector3.ONE * diameter
	var shade := MeshInstance3D.new()
	shade.name = "ContactShadow"
	shade.mesh = _shadow
	shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shade.position.y = .003
	bowl._shade = shade
	bowl.add_child(shade)
	return bowl

func display(amount: int, animate: bool) -> void:
	if rigid_active() and clampi(amount,0,MAX_SHOWN)!=pile.target:
		pile.accept_landing(_rigid.poses,true)
		cancel_drag()
	pile.set_count(amount,animate)
	_paint()

func in_flight() -> bool:
	if pile.coins.size() < pile.target: return true
	for c in pile.coins:
		if not c.touched: return true
	return false

func shake() -> void:
	if _dragged or manual or preload("res://game_motion.gd").skip_visuals(): return
	# Only an unheld rigid spring can take another click while moving.
	if _spring and (not rigid_active() or _goal!=Vector3.ZERO): return
	var strength: float = pile.cfg.bowl_shake
	if strength <= 0.0: return
	if pile.cfg.get("bowl_rigid",0.)>=.5:
		var flick: float = strength*pile.cfg.get("bowl_click_flick",1.)
		var cap := clampf(pile.cfg.get("bowl_click_cap",9.),0.,12.)
		if flick<=0. or cap<=0. or not pile.resting or tokens.is_empty(): return
		if not rigid_active():
			_shake_home = position
			_home_basis = basis
			_begin_rigid()
			if not rigid_active(): return
		# Kick the vessel only. The wall contacts determine which disks turn.
		_press = Vector2.INF
		_goal = Vector3.ZERO
		var impulse := Vector3(-4.6,5.,-1.6)*sqrt(minf(2.,flick))
		_speed = (_speed+impulse).limit_length(cap)
		_spring = true
		return
	if rigid_active(): return
	if _shake_left <= 0.0: _shake_home = position
	_shake_left = SHAKE_TIME
	pile.shake(strength)
	set_process(true)

func _process(delta: float) -> void:
	if manual or rigid_active() or is_queued_for_deletion(): return
	if _spring:
		_elapsed += delta
		while _elapsed >= Pile.STEP and _spring:
			_spring_tick()
			pile.advance(Pile.STEP)
			_elapsed -= Pile.STEP
		if not _spring:
			pile.advance(_elapsed)
			_elapsed = 0.
		_paint()
		return
	if _shake_left > 0.0:
		_shake_left = maxf(0.0,_shake_left-delta)
		var t := 1.0-_shake_left/SHAKE_TIME
		var offset := Vector3(sin(t*TAU*2.5),0,sin(t*TAU*1.5)*0.35)
		position = _shake_home + basis * offset * (0.052*pile.cfg.bowl_shake*pow(1.0-t,2))
	pile.advance(delta)
	_paint()

func resize_coins(factor: float) -> void:
	var previous := pile.coin_radius
	if rigid_active() and not is_equal_approx(factor*Pile.RADIUS,previous): cancel_drag()
	pile.resize_coins(factor)
	if previous != pile.coin_radius: _paint()

func _paint() -> void:
	var chasing := _spring and (_goal != _offset or _speed != Vector3.ZERO)
	set_process(not manual and not rigid_active() and (chasing or _shake_left > 0.0 or not pile.resting))
	while tokens.size() > pile.coins.size():
		var last: MeshInstance3D = tokens.pop_back()
		last.free()
	while tokens.size() < pile.coins.size():
		var token := Coin.make(tokens.size())
		token.name = "Water%d" % (tokens.size()+1)
		add_child(token)
		tokens.append(token)
	var slots := PackedVector2Array()
	slots.resize(7)
	slots.fill(Vector2(3,3))
	var factor := pile.coin_radius/Pile.RADIUS
	material_override.set_shader_parameter("coin_scale",factor)
	var occupancy := 0
	var fade_seconds: float = pile.cfg.get("coin_fade_ms",105.0)*0.001
	for i in tokens.size():
		var c := pile.coins[i]
		tokens[i].transparency = 0.0 if pile.resting or fade_seconds <= 0.0 else 1.0-smoothstep(0.0,fade_seconds,c.age)
		var pose: Transform3D
		if rigid_active():
			pose = _rigid.poses[i]
		elif i<pile.landed.size():
			pose = pile.landed_pose(i)
		else:
			pose = Transform3D(Basis(Vector3.UP,c.yaw)*Basis(Vector3.RIGHT,pile.visible_tilt(c)),Vector3(c.pos.x,c.y,c.pos.y))
		pose.basis = pose.basis.scaled_local(Vector3(factor,1.,factor))
		tokens[i].transform = pose
		if pose.origin.y < Pile.FLOOR + Pile.THICK and occupancy < slots.size():
			slots[occupancy] = Vector2(pose.origin.x,pose.origin.z)
			occupancy += 1
	material_override.set_shader_parameter("slots",slots)
	material_override.set_shader_parameter("occupied",mini(tokens.size(),slots.size()))

# The opening owns the clock during preview. Seek forward by the difference
# only, replay from the same seed on rewind or a physics slider change.
func start_opening() -> void:
	if rigid_active(): cancel_drag()
	manual = true
	_water_time = -1.0
	_start_count = pile.target
	pile.reset()
	_paint()

func sample_water(at: float) -> void:
	var replay := at < _water_time or _settings != pile.cfg
	var moving := not pile.resting
	if replay:
		_settings = pile.cfg.duplicate()
		pile.reset()
		_water_time = -1
	if at >= 0.0:
		pile.set_count(_start_count)
		pile.advance(at - maxf(_water_time,0.0))
	if replay or moving or not pile.resting or tokens.size() != pile.coins.size(): _paint()
	_water_time = at

func end_opening() -> void:
	manual = false
	visible = true
	_shade.position.y = .003
	_shade.set_instance_shader_parameter("elevation",0.0)
	if not pile.resting or pile.target != _start_count:
		pile.set_count(_start_count)
		pile.advance(4.0)
	_paint()

func place(home: Transform3D, lift: float) -> void:
	transform = home
	position.y += lift
	_shade.position.y = .003 - lift/scale.y
	_shade.set_instance_shader_parameter("elevation",lift/scale.y)

func apply_finish(values: Dictionary) -> void:
	for key in FINISH_KEYS:
		material_override.set_shader_parameter(key,values[key])
	resize_coins(values.coin_diameter)
