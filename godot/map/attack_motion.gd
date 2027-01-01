extends RefCounted

# One clock and contact plane for both fighters. All distances are relative to
# the card, so a changed camera or viewport cannot move the point of impact.
const L = preload("res://map_lab/layout.gd")
const FX = preload("res://map/attack_fx.gd")
const H := L.WORLD_CARD.y
const W := L.WORLD_CARD.x
var cfg: Dictionary
var view
var fighters := []
var fx := FX.new()
var strength := 0.0
var seam := Vector3.ZERO
var wind := 0.0
var contact := 0.0
var release := 0.0
var rebound := 0.0
var home := 0.0
var end := 0.0

static func impact_time(s: Dictionary) -> float:
	return (s.windup_ms * s.windup_on + s.lunge_ms) * 0.001

static func force(frame: Dictionary) -> float:
	var hits := [0.0,0.0]
	for seat in 2:
		var target = frame.snap[seat].charge
		var source = frame.snap[1-seat].charge
		if not target or not source: continue
		for event in frame.events:
			if event.kind in ["hit","shield"] and event.to_uid == target.uid and event.from_uid == source.uid:
				hits[seat] += float(event.value)
	return intensity(hits[0],hits[1])

static func pause_time(s: Dictionary, power: float) -> float:
	return (s.hold_ms + s.hold_bonus_ms * power)*0.001

static func duration(s: Dictionary, power := 0.0) -> float:
	return impact_time(s) + pause_time(s,power) + (s.recoil_ms*s.recoil_on + s.return_ms + s.settle_ms)*0.001

static func fraction(t: float, a: float, b: float) -> float:
	if b <= a: return 1.0 if t >= b else 0.0
	return clampf((t-a)/(b-a),0.0,1.0)

static func intensity(a: float,b: float) -> float:
	return 1.0-exp(-(maxf(a,b)+0.4*minf(a,b))/4.0)

func setup(owner, before: Dictionary, after: Dictionary, settings: Dictionary) -> void:
	view = owner
	cfg = settings.duplicate()
	wind = cfg.windup_ms * cfg.windup_on * 0.001
	contact = impact_time(cfg)
	strength = force(after)
	release = contact + pause_time(cfg,strength)
	rebound = release + cfg.recoil_ms * cfg.recoil_on * 0.001
	home = rebound + cfg.return_ms * 0.001
	end = duration(cfg,strength)
	for seat in 2:
		var unit: Dictionary = before.snap[seat].charge
		var uid: int = unit.uid
		var mesh: MeshInstance3D = view.meshes[uid]
		var start: Transform3D = view.poses[uid]
		var sheets := []
		var last := Vector3.ZERO
		for card in view.attached.values():
			if card.get_parent() == mesh and card.visible:
				if card.position.y < last.y: last = card.position
				sheets.append([card,card.position,card.cast_shadow,card.get_node("ContactShadow").visible])
		# The old packet still exists through recoil, even if the new snapshot
		# already removed a shield. Keep its lowest sheet above the field.
		start.origin.y = maxf(start.origin.y,L.CONTACT_Y+L.TileStock.FIELD_THICKNESS-last.y)
		var hurt := 0.0
		for event in after.events:
			if event.to_uid != uid or event.kind not in ["hit","shield"]: continue
			if event.kind == "hit": hurt += event.value
		var ratio := hurt / maxf(1.0,unit.pow-unit.dmg)
		var weight := clampf(1.0 + (hurt-2.0)*0.14*cfg.damage_scale,0.45,1.85)
		var tilt := clampf(1.0 + (ratio-0.5)*cfg.damage_scale,0.25,2.2)
		if hurt == 0.0:
			weight = 0.0
			tilt = 0.0
		var sign_turn := -1.0 if (uid + view.step + seat) % 2 == 0 else 1.0
		fighters.append({"mesh":mesh,"start":start,"last":start.basis*last,"sheets":sheets,"seat":seat,
			"weight":weight,"tilt":tilt,"turn":sign_turn,"shadow":mesh.get_node_or_null("ContactShadow")})
		seam += start.origin * 0.5
	seam.y = maxf(fighters[0].start.origin.y,fighters[1].start.origin.y) + H*cfg.lunge_lift*0.01 + L.TileStock.FIELD_THICKNESS
	fx.setup(view.pieces,view.host.table.cam if strength > 0.0 else null,cfg)

func compression(t: float) -> float:
	if cfg.compression_on == 0: return 0.0
	var begin := minf(contact,cfg.compress_start_ms*0.001)
	var full := minf(contact,begin+cfg.compress_ms*0.001)
	var amount: float = smoothstep(0,1,fraction(t,begin,full))
	var restored := minf(end,release+cfg.restore_ms*0.001)
	return amount*(1.0-smoothstep(0,1,fraction(t,release,restored)))

func sample(t: float) -> void:
	fx.impact(seam,t-contact,strength)
	for f in fighters:
		var side := 1.0 if f.seat == 0 else -1.0
		fx.skid(f.start.origin,t-lerpf(rebound,home,cfg.attack_skid_start*0.01),f.seat,strength,f.last)
		if not f.get("landed",false):
			_pose(f,end if t >= end or is_equal_approx(t,end) else t,side)

func _pose(f: Dictionary,t: float,side: float) -> void:
	var base: Transform3D = f.start
	var mesh: MeshInstance3D = f.mesh
	var press := compression(t)
	var overhang := 0.0
	var depth := 0.0
	var bottom := 0.0
	for pair in f.sheets:
		var at: Vector3 = pair[1]
		at.x *= 1.0-press*cfg.compress_x*0.01
		at.z *= 1.0-press*cfg.compress_y*0.01
		pair[0].position = at
		overhang = maxf(overhang,-side*at.z*base.basis.z.length())
		depth = maxf(depth,-at.y)
	var draw := smoothstep(0,1,fraction(t,0,wind)) if wind > 0.0 else 0.0
	var rush := pow(fraction(t,wind,contact),maxf(0.1,cfg.acceleration))
	var kick := 1.0-pow(1.0-fraction(t,release,rebound),2.0)
	var back := smoothstep(0,1,fraction(t,rebound,home))
	var land := smoothstep(0,1,fraction(t,home,end))
	var amount: float = minf(0.92,0.01*cfg.recoil_distance*f.weight)*cfg.recoil_on
	var separation := lerpf(kick*amount,1.0,back)
	var reach := rush*(1.0-separation)
	var grip := draw*(1.0-rush)
	var straighten := draw*(1.0-smoothstep(0,0.90,rush))
	var jolted: float = kick*(1.0-back)*cfg.recoil_on
	var turn := deg_to_rad(f.turn*(cfg.yaw*straighten+cfg.twist*jolted*f.tilt))
	var pitch := deg_to_rad(-side*cfg.pitch_on*(cfg.pitch*straighten+cfg.contact_pitch*reach+cfg.recoil_pitch*jolted*f.tilt))
	var roll := deg_to_rad(f.turn*cfg.roll*straighten)
	var rotation := Basis(Vector3.UP,turn)*Basis(Vector3.RIGHT,pitch)*Basis(Vector3.BACK,roll)
	var squeeze: float = smoothstep(0.65,1,rush)*(1.0-kick)*cfg.squash*0.01*cfg.squash_on
	var elongate: float = sin(PI*rush)*cfg.stretch*0.01*cfg.stretch_on
	var size_z: float = 1.0-squeeze+elongate
	var size_x: float = 1.0+squeeze*0.35
	var pose := base
	pose.basis = rotation*base.basis*Basis.from_scale(Vector3(size_x,1,size_z))
	# Leave room for any exposed attachment when compression is dialed down.
	var front: float = (H*0.5+overhang)*size_z*absf(rotation.z.z)+W*0.5*size_x*absf(rotation.x.z)
	var limit: float = front + H*cfg.clearance*0.005 + absf(rotation.y.z)*(depth+L.TileStock.CARD_THICKNESS)
	var gap := absf(base.origin.z-seam.z)
	var pull: float = H*cfg.pull*0.01*grip
	var extra: float = H*cfg.overshoot*0.01*f.weight*back*(1.0-land) if end>home else 0.0
	pose.origin.z = seam.z + side*(lerpf(gap,limit,reach)+pull+extra)
	var lift: float = H*cfg.lift*0.01*grip + H*0.035*jolted*f.weight
	var clearance: float = (H*0.5+overhang)*size_z*absf(rotation.z.y)+W*0.5*size_x*absf(rotation.x.y)
	pose.origin.y = lerpf(base.origin.y,seam.y,reach)+lift+clearance
	for pair in f.sheets:
		var centre: Vector3 = pose.basis*pair[0].position
		bottom = minf(bottom,centre.y)
	var card_drop := (absf(pose.basis.x.y)*L.Stock.FACE_SIZE.x+absf(pose.basis.z.y)*L.Stock.FACE_SIZE.y)*.5
	pose.origin.y = maxf(pose.origin.y,L.CONTACT_Y+L.TileStock.FIELD_THICKNESS-bottom+card_drop)
	if t >= end: pose = base
	mesh.transform = pose
	if t >= end:
		f.landed = true
	var face: Button = view.slot_faces[f.seat][1]
	face.position = view._projected(pose).get_center()-face.size*0.5

func clear() -> void:
	fx.dispose()
	for f in fighters:
		for pair in f.sheets:
			if is_instance_valid(pair[0]): pair[0].position = pair[1]
	fighters.clear()
