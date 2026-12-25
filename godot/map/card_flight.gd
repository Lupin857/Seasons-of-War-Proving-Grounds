extends RefCounted

const Stock = preload("res://card_stock.gd")

# Keep yaw and size tied to the destination. Rotate around the card's local
# long axis separately so the turn finishes before the print touches down.
static func play(tween: Tween, mesh: MeshInstance3D, from: Transform3D, to: Transform3D,
		seconds: float, arc: float, flip: bool, dealing := false, delay := 0.0) -> void:
	var update := func(t: float):
		var pose := from.interpolate_with(to, t)
		pose.origin.y += sin(t * PI) * arc
		if flip:
			var turn := smoothstep(0.12, 0.87, t)
			if dealing: turn = 1.0 - turn
			pose.basis = pose.basis.orthonormalized() * Basis(Vector3.BACK, PI * turn) * Basis.from_scale(pose.basis.get_scale())
			var depth := (absf(pose.basis.x.y) * Stock.FACE_SIZE.x + absf(pose.basis.z.y) * Stock.FACE_SIZE.y) * 0.5
			pose.origin.y = maxf(pose.origin.y, minf(from.origin.y, to.origin.y) + depth)
		mesh.global_transform = pose
	update.call(0.0)
	tween.tween_method(update, 0.0, 1.0, seconds).set_delay(delay).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
