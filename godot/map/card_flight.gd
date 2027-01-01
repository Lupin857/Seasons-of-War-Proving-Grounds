extends RefCounted

const Stock = preload("res://card_stock.gd")

static func turned(pose: Transform3D, turn: float, floor_y: float) -> Transform3D:
	pose.basis = pose.basis.orthonormalized() * Basis(Vector3.BACK, PI * turn) * Basis.from_scale(pose.basis.get_scale())
	var depth := (absf(pose.basis.x.y) * Stock.FACE_SIZE.x + absf(pose.basis.z.y) * Stock.FACE_SIZE.y) * 0.5
	pose.origin.y = maxf(pose.origin.y, floor_y + depth)
	return pose

# The opening timeline needs the same flip at an arbitrary point in time.
static func pose_at(from: Transform3D, to: Transform3D, clock: float, arc: float, flip: bool,
		dealing := false, seconds := 1.0, flip_start := 0.0, flip_duration := 0.0) -> Transform3D:
	var t := (1.0-cos(PI*clock))*0.5
	var pose := from.interpolate_with(to, t)
	pose.origin.y += sin(t * PI) * arc
	if flip:
		var turn := smoothstep(flip_start,flip_start+flip_duration,clock*seconds) if flip_duration > 0.0 else smoothstep(0.12,0.87,t)
		if dealing: turn = 1.0 - turn
		pose = turned(pose,turn,minf(from.origin.y, to.origin.y))
	return pose

# Keep yaw and size tied to the destination. Rotate around the card's local
# long axis separately so the turn finishes before the print touches down.
static func play(tween: Tween, mesh: MeshInstance3D, from: Transform3D, to: Transform3D,
		seconds: float, arc: float, flip: bool, dealing := false, delay := 0.0,
		flip_start := 0.0, flip_duration := 0.0) -> void:
	# A played order has a real-time flip window independent of travel easing.
	var timed := flip and flip_duration > 0.0
	if timed: seconds = maxf(seconds,flip_start+flip_duration)
	var update := func(clock: float):
		mesh.global_transform = pose_at(from,to,clock,arc,flip,dealing,seconds,flip_start,flip_duration)
	update.call(0.0)
	tween.tween_method(update, 0.0, 1.0, seconds).set_delay(delay)
