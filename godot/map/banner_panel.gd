extends RefCounted

# Reduced hanging cloth. Integrate angular motion along each warp strip,
# then reconstruct its centreline at constant arc length. The lower rows
# follow the fork, so no invisible fabric pulls the two tails together.
const W := 17
const H := 9
const PINS := [1,6,10,15]
const LOOP_DROP := .082
const STEP := 1.0/90.0
const DX := .45/(W-1)
const MID := (W*H)/2
var points := PackedVector3Array()
var angles := PackedVector2Array()
var speeds := PackedVector2Array()
var folds := PackedVector2Array()
var carry := 0.0
var awake := false
var drape := -1.0
var load_x := .5
var sag := .021
var wrinkle := .013
var shear := 1.
var friction := 1.
var gravity := 1.
var tension := 1.
var seat := 0
var breeze_time := 0.
var airflow := FastNoiseLite.new()

# Keep the breeze clock on the panel across board redraws. Noise is local
# to presentation and never consumes a game or deck random number.
func breeze(delta: float, site_x: float) -> Vector2:
	breeze_time += minf(delta,.15)
	var t := breeze_time*44. + site_x*8. + seat*127.
	var envelope := smoothstep(-.28,.32,airflow.get_noise_1d(t*.44+483.))
	return Vector2(airflow.get_noise_1d(t),airflow.get_noise_1d(t*1.28+733.))*envelope*1.55

func configure(cfg: Dictionary, owner: int, replay: bool) -> void:
	shear = cfg.standard_shear
	friction = cfg.standard_friction
	gravity = cfg.standard_gravity
	tension = cfg.standard_tension
	if not replay and drape == cfg.standard_drape and sag == cfg.standard_slack and wrinkle == cfg.standard_wrinkle: return
	sag = cfg.standard_slack
	wrinkle = cfg.standard_wrinkle
	seat = owner
	reset(cfg.standard_drape)

func reset(depth: float) -> void:
	drape = depth
	points.resize(W*H)
	angles.resize(W*H)
	speeds.resize(W*H)
	angles.fill(Vector2.ZERO)
	speeds.fill(Vector2.ZERO)
	folds.clear()
	for i in W:
		var span := 0 if i<=6 else (1 if i<=10 else 2)
		var u: float = float(i-PINS[span])/(PINS[span+1]-PINS[span])
		var arc := 4.*u*(1.-u)
		if i==0 or i==W-1: arc = .45
		# Shallow scallops, slightly different on the two handmade standards.
		var gather := arc*(1.+.11*sin(4.*span+seat*2.))
		folds.append(Vector2(-sag*gather,wrinkle*gather))
	carry = 0.
	awake = false
	_rebuild()

func advance(delta: float, air: Vector2, damping: float, body: float) -> bool:
	if not awake and air.length_squared() < .0001: return false
	awake = true
	carry = minf(carry+delta,STEP*5)
	var changed := false
	while carry >= STEP:
		carry -= STEP
		changed = true
		_integrate(air.limit_length(22.),damping,body)
	if changed: _rebuild()
	return changed

func _integrate(air: Vector2, damping: float, body: float) -> void:
	var peak := 0.
	var decay := exp(-damping*STEP)
	for j in H:
		var t := float(j)/(H-1)
		for i in W:
			var k := j*W+i
			var a := angles[k]
			var x := float(i)/(W-1)
			var local := 1.-.58*absf(x-load_x)
			var lift := absf(air.x)*.76 + air.x*(x-.5)*.64
			var load_force := Vector2(air.x*.32,air.y+lift)*local*(.73+1.35*t)
			# Bending couples successive segments. Bias stiffness resists
			# twisting across the width while allowing independent tips.
			var bend := angles[maxi(0,j-1)*W+i]+angles[mini(j+1,H-1)*W+i]-2.*a
			var bias := angles[k-int(i>0)]+angles[k+int(i<W-1)]-2.*a
			var torque := bend*(body*4.) + bias*(500.*shear)
			torque += load_force - Vector2(sin(a.x)*tension,sin(a.y))*gravity*(54.-26.*t)
			var drag := decay
			if j==0:
				drag *= exp(-friction*STEP*16.)
				torque -= a*(125. if i in PINS else 45.)
			speeds[k] = speeds[k]*drag+torque*STEP
	for k in W*H:
		var a := (angles[k]+speeds[k]*STEP).limit_length(.32)
		angles[k] = a
		peak = maxf(peak,a.length_squared()+.02*speeds[k].length_squared())
	if peak < .000002 and air.length_squared()<.0001:
		awake = false
		angles.fill(Vector2.ZERO)
		speeds.fill(Vector2.ZERO)

func _rebuild() -> void:
	var pitch := asin(drape/.735)
	for i in W:
		var a := angles[i]
		var fold := folds[i]
		# The stitched tab can pivot around the rod. Its two ends follow
		# the same seam point on the render mesh.
		var offset := LOOP_DROP*sin(a.y)
		points[i] = Vector3((i-8)*DX+.018*a.x,fold.x+LOOP_DROP*(1.-cos(a.y)),fold.y+offset)
		var length_down := .735-.215*(1.-absf(i/8.-1.))
		var step := length_down/(H-1)
		for j in range(1,H):
			var k := j*W+i
			a = angles[k]
			var parent := points[k-W]
			var diff := exp(-.98*j)-exp(-.98*(j-1))
			var dz := step*sin(pitch+a.y)+fold.y*diff
			dz = maxf(dz,-.012-parent.z)
			var dx := step*sin(a.x)
			var dy := -sqrt(maxf(.00001,step*step-dx*dx-dz*dz))
			points[k] = parent+Vector3(dx,dy+fold.x*diff,dz)

