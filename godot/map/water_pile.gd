extends RefCounted

## Kinematic disk contacts in bowl-local space. A world-space rigid body would
## depend on camera scaling, be lost on redraw, and could not rewind in F6.
## Integrate at fixed ticks only while coins are moving. The display cap does
## not affect the count held by the rules or printed on the lip.
const MAX_SHOWN := 28
const RADIUS := 0.102
const THICK := 0.044
const WELL_Y := 0.0675
const WELL_RADIUS := 0.292
const FLOOR := WELL_Y + THICK * 0.5
const MAX_REACH := .407 # Outer contact stays below the flared lip.
const STEP := 1.0 / 120.0

class Coin:
	var age := 0.0
	var pos := Vector2.ZERO
	var velocity := Vector2.ZERO
	var y := FLOOR
	var vy := 0.0
	var yaw := 0.0
	var spin := 0.0
	var tilt := 0.0
	var tumble := 0.0
	var tossed := false
	var touched := false
	var sleeping := false
	var landing_center := Vector3.ZERO

var coins: Array[Coin] = []
var landed: Array[Transform3D] = []
var coin_radius := RADIUS
var target := 0
var resting := true
var cfg: Dictionary
var _seed: int
var _random := RandomNumberGenerator.new()
var _delay := 0.0
var _remainder := 0.0
var _quiet := 0.0
var _age := 0.0
var _ordered: Array[Coin] = []

func _init(settings: Dictionary, seed_value: int) -> void:
	cfg = settings
	_seed = seed_value
	reset()

# Re-seat resting stacks immediately when F6 changes the diameter.
func resize_coins(factor: float) -> void:
	var next := RADIUS * clampf(factor,.7,1.25)
	if is_equal_approx(next,coin_radius): return
	landed.clear()
	coin_radius = next
	for c in coins: c.pos = c.pos.limit_length(MAX_REACH-coin_radius)
	if resting: _freeze()

func reset() -> void:
	landed.clear()
	coins.clear()
	_ordered.clear()
	target = 0
	_random.seed = _seed
	resting = true
	_delay = 0.0
	_remainder = 0.0

func _wake(keep_landing := false) -> void:
	if not keep_landing: landed.clear()
	_age = 0.0
	_quiet = 0.0
	# A pile placed instantly has age zero but was already drawn opaque.
	# Only genuinely new arrivals may fade in when motion resumes.
	if resting:
		for c in coins:
			c.age = maxf(c.age, cfg.get("coin_fade_ms",105.)*.001)
	resting = false
	for c in coins: c.sleeping = false

# Preserve the actual resting faces on redraw. A later payment or delivery
# resumes the flat-disk solver from supported contacts in landing order.
func accept_landing(poses: Array[Transform3D], interrupted := false) -> void:
	for i in poses.size():
		var c := coins[i]
		var t := poses[i]
		c.pos = Vector2(t.origin.x,t.origin.z).limit_length(MAX_REACH-coin_radius)
		c.y = t.origin.y
		c.yaw = atan2(-t.basis.x.z,t.basis.x.x)
		if t.basis.y.y<0.: c.yaw+=PI
	_ordered.sort_custom(_lower)
	_freeze()
	landed.assign(poses)
	for i in coins.size():
		var c := coins[i]
		c.landing_center = Vector3(c.pos.x,c.y,c.pos.y)
		if interrupted: _resume_fall(i)

func _resume_fall(i: int) -> void:
	# A removed support can itself have leaned. Include that extra clearance
	# in the fall without changing the first visible pose.
	var c := coins[i]
	var pose := landed_pose(i)
	var extra := maxf(0.,pose.origin.y-_lean_height(pose.basis)+THICK*.5-c.y)
	c.y += extra
	c.landing_center.y += extra

func _lean_height(frame: Basis) -> float:
	var normal := frame.y
	return Vector2(normal.x,normal.z).length()*coin_radius+absf(normal.y)*THICK*.5

func landed_pose(i: int) -> Transform3D:
	# Old disks keep their lean, while the count solver can still move them
	# when a supporting disk disappears or a new arrival nudges the stack.
	var pose := landed[i]
	var c := coins[i]
	var delta := Vector3(c.pos.x,c.y,c.pos.y)-c.landing_center
	pose.origin += delta
	if delta.y<0.:
		var minimum := WELL_Y+_lean_height(pose.basis)
		pose.origin.y = maxf(pose.origin.y,minimum)
		# An airborne disk can start farther out than the contact solver.
		# Bring its visible edge inside the flared wall as it descends.
		var reach := WELL_RADIUS-coin_radius+sqrt(maxf(0.,pose.origin.y-minimum)/14.)
		var radial := Vector2(pose.origin.x,pose.origin.z).limit_length(reach)
		pose.origin.x = radial.x
		pose.origin.z = radial.y
	return pose

# A sideways impulse only affects the displayed pieces. Repeated clicks cannot
# accumulate unbounded speed or alter the stream of future coin drops.
func shake(strength: float) -> void:
	if strength <= 0.0 or coins.is_empty(): return
	_wake()
	for i in coins.size():
		var c := coins[i]
		if not c.touched: continue
		var lateral := Vector2(-1.0,0.0) + Vector2.from_angle(i*2.4+c.yaw)*0.45
		c.velocity = lateral * strength
		c.spin = (3.0 if i%2 == 0 else -3.0)*strength*cfg.coin_spin
		c.vy = 0.38*strength

# In the bowl's frame a change in its velocity produces the opposite impulse.
# Keep touched intact. The payment flow waits for newly minted coins only.
func jostle(change: Vector3, crossing := 0.) -> void:
	if coins.is_empty() or (change.length_squared() < .000025 and absf(crossing)<1.35): return
	# Only count undisturbed time towards the stuck-stack safety timeout.
	_age = 0.
	_quiet = 0.
	if resting: _wake()
	var lateral := Vector2(change.x,change.z)
	# A hard reversal redirects some sideways momentum up the curved wall.
	# Slow shifts, release to centre and ordinary shake stay separate.
	var flick: float = maxf(0.,absf(crossing)-1.35)*1.6*cfg.get("bowl_flick",1.)
	var launch_limit := sqrt(2.*cfg.coin_gravity*(.54 if flick>0. else .35))
	var top := -INF
	for c in coins: top = maxf(top,c.y)
	for c in coins:
		if not c.touched: continue
		c.velocity = (c.velocity - lateral*.68).limit_length(1.25)
		c.spin = clampf(c.spin+c.pos.cross(lateral)*18.*cfg.coin_spin,-8.,8.)
		var prior := c.vy
		var exposed := c.y >= top-THICK*.5
		# Pieces lower in the stack transfer some lift into the top layer.
		var kick := 0.
		if flick>0. and exposed and c.y-_support(c)<THICK:
			# The raised lip pushes harder on pieces nearer that side.
			var leverage := clampf(.92+signf(crossing)*c.pos.x*.1/WELL_RADIUS,.82,1.)
			kick = minf(flick,launch_limit)*leverage
			c.tossed = true
		# Cap the impulse, never truncate a previous takeoff mid-flight.
		var impulse := kick - change.y*(1. if exposed else .45)
		c.vy = clampf(prior+impulse,-3.,maxf(prior,launch_limit))
		# Off-centre contact supplies torque to exposed disks on takeoff.
		# A free-flying disk keeps its angular momentum until impact.
		if exposed and c.vy>0. and (prior>=0. or kick>0.) and impulse>0. and absf(c.tilt)<.45:
			var lever := c.pos.dot(Vector2.from_angle(c.yaw)) / WELL_RADIUS
			if kick>0.: lever = signf(crossing)*(.58+.25*lever)
			var torque: float = (c.vy-prior)*lever*cfg.coin_spin/coin_radius
			c.tumble = clampf(c.tumble+torque,-25.,25.)

# The moving local frame tilts around Z. Gravity's component along its
# floor points towards the low lip. A sleeping stack stays at rest there.
func slide(roll: float) -> void:
	if resting or absf(roll)<.0001: return
	var downhill: float = -cfg.coin_gravity*sin(roll)*STEP
	for c in coins:
		if c.touched: c.velocity.x = clampf(c.velocity.x+downhill,-1.25,1.25)

# Limit the visible lean against the local wall and any supporting stack.
# Keep the nearest half-turn so a descending upside-down coin stays inverted.
func visible_tilt(c: Coin) -> float:
	if c.tilt == 0.: return 0.
	var contact := _support(c) if c.touched else wall_height(c.pos.length()+coin_radius)+THICK*.5
	var clearance := maxf(0.,c.y-contact)
	if absf(sin(c.tilt))*coin_radius <= clearance: return c.tilt
	var flat := roundf(c.tilt/PI)*PI
	return flat + signf(c.tilt-flat)*asin(clampf(clearance/coin_radius,0.,1.))

func set_count(amount: int, animate := true) -> void:
	var total := clampi(amount,0,MAX_SHOWN)
	if total != target:
		target = total
		while coins.size() > target:
			_ordered.erase(coins.pop_back())
		if landed.size()>target:
			landed.resize(target)
			for i in landed.size():
				if coins[i].y>_support(coins[i])+.0001: _resume_fall(i)
		_wake(true)
		if target > coins.size() and (not animate or coins.is_empty() or _delay <= 0.0): _release()
		if target == 0: resting = true
	if not animate and not resting:
		# Instant fixture or reduced motion. Place directly on the current
		# supporting surface. No need to simulate invisible flights.
		for c in _ordered: c.y = _support(c)
		while coins.size() < target:
			_release()
			var latest := coins[-1]
			latest.y = _support(latest)
		_freeze()

func _release() -> void:
	_wake(true)
	var c := Coin.new()
	# Stagger around the bowl so a stream never spawns inside the last coin.
	var angle := _seed * 0.71 + coins.size() * 2.4 + _random.randf_range(-0.27,0.27)
	# Aim toward a low patch, then simulate just once. A crowded bowl
	# must not produce a single tall tower at its center.
	var best := INF
	var aim := Vector2.ZERO
	for i in 14:
		c.pos = Vector2.from_angle(angle+i*2.4) * _random.randf_range(0.196,0.233) if i < 13 else Vector2.ZERO
		var level := _support(c)
		if level < best:
			aim = c.pos
			best = level
		if best <= FLOOR: break
	c.pos = aim
	c.y = FLOOR + cfg.coin_height
	for other in coins:
		if c.pos.distance_squared_to(other.pos) < 0.048*pow(coin_radius/RADIUS,2):
			c.y = maxf(c.y, other.y + 0.23)
	c.velocity = c.pos.orthogonal() * _random.randf_range(-0.88,0.88)
	c.yaw = _random.randf_range(-PI,PI)
	c.spin = _random.randf_range(-8.5,8.5) * cfg.coin_spin
	c.tilt = _random.randf_range(-0.35,0.35) * cfg.coin_spin
	c.tumble = _random.randf_range(-7.5,7.5) * cfg.coin_spin
	coins.append(c)
	_ordered.append(c)
	_delay = cfg.coin_gap_ms * 0.001

func advance(seconds: float) -> void:
	if resting: return
	_remainder += seconds
	while _remainder+0.0000001 >= STEP and not resting:
		_remainder -= STEP
		_delay -= STEP
		if coins.size() < target and _delay <= 0.0: _release()
		_step()

static func wall_height(radius: float) -> float:
	# Shared by the lathe and the outermost contact of a horizontal token.
	var rise := maxf(0.0,radius-WELL_RADIUS)
	return WELL_Y + 14.0*rise*rise

func _support(c: Coin) -> float:
	var level := wall_height(c.pos.length()+coin_radius) + THICK*0.5
	for other in _ordered:
		if other == c: break
		if c.pos.distance_squared_to(other.pos) < 4.0*coin_radius*coin_radius:
			level = maxf(level,other.y+THICK)
	return level

func _separate(a: Coin,b: Coin) -> void:
	var delta := b.pos-a.pos
	var d2 := delta.length_squared()
	if d2 >= 4.0*coin_radius*coin_radius: return
	var d: float = sqrt(d2)
	var normal := delta/d if d>0.00001 else Vector2.RIGHT
	var shift := normal * (2.0*coin_radius-d+0.00002)*0.5
	a.pos = (a.pos-shift).limit_length(MAX_REACH-coin_radius)
	b.pos = (b.pos+shift).limit_length(MAX_REACH-coin_radius)
	# A already had its vertical contact solved this tick. A sideways shove
	# can carry it up the curved wall before B's support is evaluated.
	a.y = maxf(a.y,wall_height(a.pos.length()+coin_radius)+THICK*.5)
	var closing := (a.velocity-b.velocity).dot(normal)
	if closing > 0.0:
		var impulse: Vector2 = normal * closing * (1.0+cfg.coin_bounce) * 0.5
		a.velocity -= impulse
		b.velocity += impulse

func _lower(a: Coin,b: Coin) -> bool:
	return a.y < b.y

func _step() -> void:
	_age += STEP
	# Keep the pre-step vertical order for support checks so a fast fall
	# cannot tunnel through the top of a stack.
	_ordered.sort_custom(_lower)
	var moving := false
	for i in _ordered.size():
		var c := _ordered[i]
		c.age += STEP
		c.pos += c.velocity*STEP
		var radius := c.pos.length()
		var flat_limit := WELL_RADIUS-coin_radius
		if radius > flat_limit:
			var outward := c.pos/radius
			c.velocity -= outward * (radius-flat_limit)*240.0*STEP
			if radius > MAX_REACH-coin_radius:
				c.pos = outward*(MAX_REACH-coin_radius)
				c.velocity -= outward * maxf(0,c.velocity.dot(outward))*(1.0+cfg.coin_bounce)
		for j in i:
			var other := _ordered[j]
			var gap := absf(c.y-other.y)
			if gap < THICK*0.85: _separate(other,c)
			elif gap<THICK*1.2 and coins.size()<=6 and (c.tossed or other.tossed):
				# Loose pieces slip apart while landing. Ease off while the
				# edges still overlap, before the pile comes to rest.
				var contact := c.pos-other.pos
				var slip := maxf(0.,coin_radius*1.32-contact.length())*6.
				if slip>0.:
					var axis := Vector2.from_angle(c.yaw) if contact.is_zero_approx() else contact.normalized()
					var push := axis*clampf((slip-(c.velocity-other.velocity).dot(axis))*.5,0.,.085)
					c.velocity += push
					other.velocity -= push
		var floor_y := _support(c)
		c.vy -= cfg.coin_gravity*STEP
		c.y += c.vy*STEP
		c.yaw += c.spin*STEP
		c.tilt += c.tumble*STEP
		if c.y <= floor_y:
			var impact := maxf(0.0,-c.vy)
			c.y = floor_y
			c.touched = true
			if impact > 0.45:
				c.vy = impact*cfg.coin_bounce
				if floor_y > FLOOR+0.035:
					for j in i:
						var below := _ordered[j]
						if absf(floor_y-below.y-THICK)<0.001 and c.pos.distance_to(below.pos)<2*coin_radius:
							var kick := (below.pos-c.pos).normalized()*minf(0.25,impact*0.04)
							below.velocity += kick
							c.velocity -= kick
							break
			else: c.vy = 0.0
			c.spin *= exp(-9.0*STEP)
			c.velocity *= exp(-8.0*STEP)
			c.tumble = 0.0
			c.tilt = lerpf(wrapf(c.tilt,-PI*.5,PI*.5),0,0.42)
		if not c.touched or absf(c.vy)>.015 or c.velocity.length_squared()>.0001 or absf(c.spin)>.035 or absf(c.tilt)>.003:
			moving = true
	_quiet = 0.0 if moving else _quiet+STEP
	if coins.size() == target and (_quiet >= 0.075 or _age > 2.5):
		_freeze()

func _freeze() -> void:
	for c in _ordered:
		c.tossed = false
		c.sleeping = true
		c.touched = true
		c.y = _support(c)
		c.velocity = Vector2.ZERO
		c.vy = 0
		c.spin = 0
		c.tumble = 0
		c.tilt = 0
	resting = true
	_delay = 0.0
	_remainder = 0.0
