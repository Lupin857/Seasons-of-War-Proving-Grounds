extends MultiMeshInstance2D

# One batch behind HUD and reading overlays. SandWind and the board supply
# the same swept impulses as the sand and banners. The sand shader keeps
# velocity on the GPU. For 16-22 motes we can integrate in this batch instead.
const Motion = preload("res://game_motion.gd")
const CAP := 96

# A short trail of counter-rotating eddies. Each gust moves with the air
# after the source has moved on, so a second mote can enter the same wake.
class Wake:
	var start: Vector2
	var finish: Vector2
	var flow := Vector2.ZERO
	var radius: float
	var age := 0.

	func sample(p: Vector2) -> Vector2:
		var nearest := Geometry2D.get_closest_point_to_segment(p,start,finish)
		var q := (p-nearest)/radius
		var f := 1.-q.length_squared()
		if f <= 0.: return Vector2.ZERO
		# Curl of a compact stream function. Forward near the path, with
		# a gentle return current to either side and zero speed at the edge.
		return (flow*f + Vector2(-q.y,q.x)*(6.*flow.cross(q)))*f*f

class Air:
	var trail: Array[Wake] = []
	var start: Vector2
	var finish: Vector2
	var speed := Vector2.ZERO
	var radius: float

	func clear() -> void:
		trail.clear()
		speed = Vector2.ZERO

	func sweep(a: Vector2,b: Vector2,push: Vector2,reach: float) -> void:
		# Several cards can move together. Keep just the strongest pass.
		if speed.length_squared() >= push.length_squared(): return
		start = a
		finish = b
		speed = push
		radius = reach

	func advance(dt: float) -> void:
		var decay := exp(-5.*dt)
		for gust in trail:
			gust.age += dt
			var travel := gust.flow*dt*.45
			gust.start += travel
			gust.finish += travel
			gust.flow *= decay
		while not trail.is_empty() and trail[0].age > 1.:
			trail.pop_front()
		if speed == Vector2.ZERO: return
		var last: Wake = trail.back() if not trail.is_empty() else null
		if not last or last.age >= .08 or last.flow.dot(speed) <= 0. or last.finish.distance_to(start) > radius*.5:
			if trail.size() >= 8: trail.pop_front()
			last = Wake.new()
			last.start = start
			last.radius = radius
			trail.append(last)
		last.finish = finish
		last.flow += speed * (1.-decay)
		speed = Vector2.ZERO

var ink := ShaderMaterial.new()
var cfg: Dictionary
var enabled := false
var clock := 0.
var _cursor := Air.new()
var _cards := Air.new()
var _bounds := Vector2.ZERO
var positions := PackedVector2Array()
var velocities := PackedVector2Array()

func _init() -> void:
	name = "AmbientDust"
	z_index = -1
	hide()
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_2D
	multimesh.use_custom_data = true
	multimesh.mesh = QuadMesh.new()
	multimesh.instance_count = CAP
	for i in CAP:
		multimesh.set_instance_transform_2d(i,Transform2D.IDENTITY)
		positions.append((Vector2(.754877666,.569840296)*(i+1)+Vector2(.14,.38)).posmod(1.))
		velocities.append(Vector2.ZERO)
	ink.shader = preload("res://map/ambient_dust.gdshader")
	material = ink

func configure(settings: Dictionary, active: bool) -> void:
	cfg = settings
	enabled = active and cfg.light_dust_amount > 0. and cfg.light_dust_opacity > 0.
	set_process(enabled)
	ink.set_shader_parameter("opacity",cfg.light_dust_opacity)
	ink.set_shader_parameter("diameter",cfg.light_dust_size)
	_resize()
	_sync(true)

func _resize() -> void:
	var next := get_viewport_rect().size.max(Vector2.ONE)
	if next != _bounds:
		_cursor.clear()
		_cards.clear()
		velocities.fill(Vector2.ZERO)
	_bounds = next
	multimesh.custom_aabb = AABB(Vector3(0,0,-1),Vector3(_bounds.x,_bounds.y,2))
	multimesh.visible_instance_count = clampi(roundi(16.*cfg.light_dust_amount*_bounds.aspect()/(16./9.)),0,CAP)
	ink.set_shader_parameter("bounds",_bounds)

func _sync(refresh := false) -> void:
	var screen = get_parent()
	var active: bool = enabled and screen.on_map and screen.is_visible_in_tree() and not Motion.skip_visuals()
	if not refresh and active == visible: return
	if active != visible:
		visible = active
		velocities.fill(Vector2.ZERO)
	var board = screen.board
	var wind = screen.hover_preview.view.wind
	var cards: bool = active and cfg.light_dust_cards > 0.
	var cursor: bool = active and cfg.light_dust_cursor > 0.
	if not cards: _cards.clear()
	if not cursor: _cursor.clear()
	if cards != board.card_airflow.is_connected(card_pass):
		if cards: board.card_airflow.connect(card_pass)
		else: board.card_airflow.disconnect(card_pass)
	if cursor != wind.airflow.is_connected(_airflow):
		if cursor: wind.airflow.connect(_airflow)
		else: wind.airflow.disconnect(_airflow)

func _airflow(start: Vector2, finish: Vector2, speed: Vector2, radius: float) -> void:
	var unit := _bounds.y / 1080.
	_cursor.sweep(start,finish,speed.limit_length(1400.*unit)*(.20*cfg.light_dust_cursor),maxf(radius,1.))

func card_pass(start: Vector2, finish: Vector2, speed: Vector2, half_width: float) -> void:
	var unit := _bounds.y / 1080.
	_cards.sweep(start,finish,speed.limit_length(1400.*unit)*(.62*cfg.light_dust_cards),minf(half_width,200.*unit)+160.*unit)

func _process(delta: float) -> void:
	_sync()
	if not visible: return
	if _bounds != get_viewport_rect().size: _resize()
	var dt := minf(delta,.1)
	var rate: float = cfg.light_dust_speed
	var unit := _bounds.y/1080.
	clock += dt*rate
	ink.set_shader_parameter("clock",clock)
	_cursor.advance(dt)
	_cards.advance(dt)
	var follow := 1.-exp(-6.*dt)
	for i in multimesh.visible_instance_count:
		var p := positions[i]*_bounds
		# Like sand_flow, sample the moving cross currents at the *current*
		# position and relax velocity toward the air. No stored home path.
		var flow := Vector2(9.+7.*sin(15.*positions[i].y-.44*clock),-3.+6.*cos(17.*p.x/_bounds.y+.36*clock))*unit*rate
		for gust in _cursor.trail: flow += gust.sample(p)
		for gust in _cards.trail: flow += gust.sample(p)
		velocities[i] = velocities[i].lerp(flow,follow)
		positions[i] = (positions[i]+velocities[i]*dt/_bounds).posmod(1.)
		multimesh.set_instance_custom_data(i,Color(positions[i].x,positions[i].y,0.,1.))
