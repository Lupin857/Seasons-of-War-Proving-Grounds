extends SubViewport

# A private physics world per card. Distances and speeds are in cube widths
# and seconds, independent of presentation size and combat step duration.
const GRAVITY := 120.0
const CLEARANCE := 1.74 # Slightly more than the diagonal of a unit cube.
var blocks: Array[Marker] = []
var bounds: Vector2
var floor_offset: float
var steps := 0
var poses: Array[Transform3D] = []
var resting := false
var contacted := false
var first_incoming := 0

class Marker extends RigidBody3D:
	var limits: Vector2
	var edge_drag: float
	var touched := false
	var contacts := 0
	var fall_gravity: float

	# Only resist travel away from the card centre. No wall impact, inward
	# spring or correction to the sampled position. Look one tick ahead so a
	# fast rebound also feels the drag before clearing the illustration.
	func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
		if state.get_contact_count() > 0:
			touched = true
			contacts += 1
		else:
			contacts = 0
		# At sustained low-speed contact, strong fall gravity can make opposite
		# corners rock forever at 60 Hz. Reduce the load only while supported.
		if contacts >= 3 and absf(state.linear_velocity.y) < 2.5:
			gravity_scale = minf(fall_gravity,1.2)
		elif contacts == 0:
			gravity_scale = fall_gravity
		if edge_drag <= 0.0: return
		var v := state.linear_velocity
		var next := state.transform.origin + v * state.step
		var edge := Vector2(absf(next.x),absf(next.z)) - limits
		# Stop writing velocity at sleep-scale speeds. Even a tiny velocity
		# assignment can keep an otherwise stationary body awake.
		if absf(v.x) > 0.03 and v.x * next.x > 0.0:
			v.x *= exp(-edge_drag * state.step * smoothstep(-1.35,-0.45,edge.x))
		if absf(v.z) > 0.03 and v.z * next.z > 0.0:
			v.z *= exp(-edge_drag * state.step * smoothstep(-1.35,-0.45,edge.y))
		if v != state.linear_velocity:
			state.linear_velocity = v

func start(layer, existing: Array[Transform3D], total: int, settings: Dictionary, seed_value: int) -> void:
	own_world_3d = true
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	gui_disable_input = true
	size = Vector2i(2,2)
	layer.markers.get_parent().add_child(self)
	var card: Vector2 = layer.TileStock.Stock.FACE_SIZE
	card *= layer.face_size.x / (layer.side * card.x)
	bounds = card * Vector2(0.86,0.45) * 0.5
	floor_offset = -0.095 * card.y
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	var slab := BoxShape3D.new()
	slab.size = Vector3(128,4,128)
	floor_shape.position.y = -2.0
	floor_shape.shape = slab
	floor_body.add_child(floor_shape)
	add_child(floor_body)
	for pose in existing:
		var body := _marker(settings)
		body.transform = pose.translated(Vector3.BACK * -floor_offset)
		add_child(body)
	append_hit(layer,total,settings,seed_value)

func _marker(settings: Dictionary) -> Marker:
	var body := Marker.new()
	var finish := PhysicsMaterial.new()
	finish.bounce = settings.cube_bounce
	finish.friction = settings.cube_friction
	body.physics_material_override = finish
	body.fall_gravity = GRAVITY * settings.cube_gravity / float(ProjectSettings.get_setting("physics/3d/default_gravity"))
	body.gravity_scale = body.fall_gravity
	body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	body.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	body.linear_damp = settings.cube_linear_damp
	body.angular_damp = settings.cube_angular_damp
	body.limits = bounds
	body.edge_drag = settings.cube_edge_drag
	body.continuous_cd = true
	body.max_contacts_reported = 1
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	body.add_child(shape)
	blocks.append(body)
	return body

# Prefer open patches of illustration without requiring a rigid grid. When
# the face fills up, stagger release height enough to avoid overlapping spawns.
func _spawn(rng: RandomNumberGenerator, height: float) -> Vector3:
	var room := bounds - Vector2.ONE * 0.78
	var best := Vector2.ZERO
	var best_gap := -1.0
	for attempt in 12:
		var point := Vector2(rng.randf_range(-room.x,room.x),rng.randf_range(-room.y,room.y))
		var gap := CLEARANCE * CLEARANCE
		for body in blocks:
			gap = minf(gap,point.distance_squared_to(Vector2(body.position.x,body.position.z)))
		if gap > best_gap:
			best_gap = gap
			best = point
		if gap >= CLEARANCE * CLEARANCE: break
	for body in blocks:
		if best.distance_squared_to(Vector2(body.position.x,body.position.z)) < CLEARANCE * CLEARANCE:
			height = maxf(height,body.position.y + CLEARANCE)
	return Vector3(best.x,height,best.y)

# A second hit joins this world without restarting or repositioning its
# current bodies. Sleeping markers wake through ordinary collision impulses.
func append_hit(_layer, total: int, settings: Dictionary, seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	first_incoming = blocks.size()
	contacted = false
	for i in range(first_incoming,total):
		var point := _spawn(rng,settings.cube_height)
		var body := _marker(settings)
		body.position = point
		body.rotation = Vector3(rng.randf()*TAU,rng.randf()*TAU,rng.randf()*TAU)
		body.angular_velocity = Vector3(rng.randfn(),rng.randfn(),rng.randfn()).normalized() * rng.randf_range(7.0,14.0) * settings.cube_tumble
		body.linear_velocity = Vector3(rng.randfn(),0,rng.randfn()).limit_length(1.0) * settings.cube_drift
		add_child(body)
	steps = 0
	resting = false
	set_physics_process(true)
	_sample()

func _sample() -> void:
	poses.clear()
	for body in blocks:
		poses.append(body.transform.translated(Vector3.BACK * floor_offset))

func _physics_process(_delta: float) -> void:
	steps += 1
	_sample()
	resting = true
	for i in blocks.size():
		if i >= first_incoming and blocks[i].touched: contacted = true
		if not blocks[i].sleeping: resting = false
	if resting:
		contacted = true
		set_physics_process(false)
