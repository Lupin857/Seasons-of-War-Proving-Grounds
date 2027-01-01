extends SubViewport
## Temporary collision-only sandbox. One diameter is three physics metres.
## The real coin meshes remain in the game viewport under their bowl.
const Pile = preload("res://map/water_pile.gd")
const SCALE := 3.
const SIDES := 14
var shell := AnimatableBody3D.new()
var disks: Array[RigidBody3D] = []
var poses: Array[Transform3D] = []
var quiet := 0.
var stationary := 0.
var rescues := 0
var _cfg: Dictionary
var _radius: float
var _contact_time := PackedFloat32Array()

func _shape(body: PhysicsBody3D, resource: Shape3D, frame := Transform3D.IDENTITY) -> void:
	var collision := CollisionShape3D.new()
	collision.shape = resource
	collision.transform = frame
	body.add_child(collision)

func _shell() -> void:
	var bottom := CylinderShape3D.new()
	bottom.radius = .30*SCALE
	bottom.height = Pile.WELL_Y*SCALE
	_shape(shell,bottom,Transform3D(Basis.IDENTITY,Vector3.UP*bottom.height*.5))
	# Overlapping bands follow the turned interior. Solid sections keep a
	# thin moving disk from crossing a one-sided triangular collision skin.
	var profile := PackedVector2Array([Vector2(.29,Pile.WELL_Y),Vector2(.35,.115),Vector2(.422,.24),Vector2(.478,.402)])
	for row in range(1,profile.size()):
		var middle := (profile[row-1]+profile[row])*.5
		var slope := profile[row]-profile[row-1]
		var box := BoxShape3D.new()
		box.size = Vector3(slope.length()+.014,.058,2.*profile[row].x*tan(PI/SIDES)+.006)*SCALE
		for i in SIDES:
			var turn := Basis(Vector3.UP,TAU*i/SIDES)
			var face := turn*Basis(Vector3.BACK,slope.angle())
			var center := turn*Vector3(middle.x,middle.y,0.)*SCALE-face.y*box.size.y*.5
			_shape(shell,box,Transform3D(face,center))

func setup(bowl, initial: Transform3D) -> void:
	size = Vector2i(2,2)
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	gui_disable_input = true
	world_3d = World3D.new()
	_cfg = bowl.pile.cfg
	_radius = bowl.pile.coin_radius
	var finish := PhysicsMaterial.new()
	finish.friction = _cfg.get("bowl_grip",.45)
	finish.bounce = _cfg.coin_bounce*.5
	shell.physics_material_override = finish
	_shell()
	shell.transform = _scaled(initial)
	add_child(shell)
	var disk := CylinderShape3D.new()
	disk.radius = _radius*SCALE
	disk.height = Pile.THICK*SCALE
	for token in bowl.tokens:
		var pose: Transform3D = token.transform.orthonormalized()
		var body := RigidBody3D.new()
		body.transform = _scaled(initial*pose)
		body.continuous_cd = true
		body.max_contacts_reported = 4
		_contact_time.append(0.)
		body.gravity_scale = _cfg.coin_gravity*SCALE/float(ProjectSettings.get_setting("physics/3d/default_gravity",9.8))
		body.physics_material_override = finish
		body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
		body.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
		body.linear_damp = _cfg.get("bowl_drag",.15)
		body.angular_damp = _cfg.get("bowl_damping",1.2)
		_shape(body,disk)
		poses.append(pose)
		disks.append(body)
		add_child(body)
	bowl.add_child(self)

func _scaled(frame: Transform3D) -> Transform3D:
	return Transform3D(frame.basis,frame.origin*SCALE)

func _physics_process(delta: float) -> void:
	get_parent()._rigid_tick(delta)

func _brake(i: int, speed: float, moving: bool, delta: float) -> void:
	var body := disks[i]
	var before := _contact_time[i]
	var cutoff: float = _cfg.get("bowl_settle_speed",.50)
	# Accumulate repeated taps as well as sustained contact. A rebound
	# loses braking immediately, but a short gap needn't start over.
	var touching := body.get_contact_count()>0
	if moving or speed>cutoff:
		_contact_time[i] = 0.
	elif touching:
		_contact_time[i] += delta
	else:
		_contact_time[i] = maxf(0.,before-delta*2.)
	if before==0. and _contact_time[i]==0.: return
	var delay: float = _cfg.get("bowl_settle_delay",.18)
	var ramp := smoothstep(delay,delay+.24,_contact_time[i]) if touching else 0.
	var drag: float = _cfg.get("bowl_settle_drag",26.)*ramp
	body.linear_damp = _cfg.get("bowl_drag",.15)+drag
	body.angular_damp = _cfg.get("bowl_damping",1.2)+drag
	# Collision impulses can renew a small oscillation every step despite
	# drag. After three damping time constants, accept the supported pose.
	if drag>0. and _contact_time[i]>delay+.24+3./drag:
		body.sleeping = true

func advance(frame: Transform3D, moving: bool, delta: float) -> bool:
	# Read disk contacts in the last solved frame before submitting the next
	# wall target. Otherwise a rising floor appears to tunnel through disks.
	var solved := shell.transform
	var inverse := solved.affine_inverse()
	var settled := not moving
	var airborne := false
	for i in disks.size():
		var body := disks[i]
		var pose := inverse*body.transform
		pose.origin /= SCALE
		var p := pose.origin
		var radial := Vector3(p.x,0.,p.z)
		var r := radial.length()
		var normal := solved.basis*radial.normalized()
		var velocity := body.linear_velocity/SCALE
		var outward := velocity.dot(normal)
		if p.y>.22 and r>.20 and outward>0. and not body.sleeping and body.get_contact_count()==0:
			# Airborne pieces retain world momentum. A soft inward force
			# grows near the rim, with extra braking on outward trajectories.
			var pull: float = _cfg.get("bowl_return",1.)*(70.*(r-.20)+12.*maxf(0.,outward))
			body.apply_central_force(-normal*pull*SCALE*body.mass)
		var rescued := p.y<Pile.WELL_Y or r>.52 or (r>.405 and p.y<.36)
		if rescued:
			# Rescue only a missed contact at extreme spring/size settings.
			pose.origin = radial.limit_length(.36-_radius)+Vector3.UP*maxf(p.y,.245)
			rescues += 1
			body.transform = solved*_scaled(pose)
			body.linear_velocity = (velocity-normal*maxf(outward,0.)).limit_length(1.)*SCALE
		if not body.sleeping:
			_brake(i,maxf(velocity.length(),body.angular_velocity.length()*_radius),moving or rescued,delta)
			if rescued or body.get_contact_count()==0: airborne = true
		# Filter only solver chatter late in a contact. Flight and new
		# clicks track the solved transform directly.
		if not moving and not rescued and _contact_time[i]>_cfg.get("bowl_settle_delay",.18) and _cfg.get("bowl_settle_drag",26.)>0.:
			pose = poses[i].interpolate_with(pose,1.-exp(-24.*delta))
		poses[i] = pose
		if not body.sleeping and (velocity.length_squared()>.0009 or body.angular_velocity.length_squared()>.0625):
			settled = false
	var target := _scaled(frame)
	if solved!=target: shell.transform = target
	stationary = 0. if moving else stationary+delta
	quiet = quiet+delta if settled else 0.
	var budget: float = _cfg.get("bowl_settle_timeout",3.)
	return (quiet>.24 or stationary>budget) and not airborne

func finish(pile: Pile) -> void:
	# Only commit once, after the throw. The rules and drop schedule never
	# consume the physics world or depend on its settlement time.
	pile.accept_landing(poses)
