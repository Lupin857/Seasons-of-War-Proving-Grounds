extends SceneTree

const Hand = preload("res://map/hand_motion.gd")
const Feel = preload("res://map/feel.gd")
var table = preload("res://table.tscn").instantiate()
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, detail: String) -> void:
	if not ok:
		printerr("FAIL: ", detail)
		failures += 1

func run() -> void:
	root.add_child(table)
	var card := MeshInstance3D.new()
	root.add_child(card)
	var home := Transform3D(Basis(Vector3.UP, 0.12), Vector3(0, 2, 0))
	var right := home.translated(Vector3.RIGHT)
	card.global_transform = home
	Hand._spring(self, card, right, Hand._delay(2, 0))
	var tween: Tween = card.get_meta("table_motion")
	tween.custom_step(0.010)
	check(card.global_transform == home, "Far neighbor waits for cascade")
	tween.custom_step(0.046)
	var switching := card.global_position.x
	check(switching > 0 and switching < 1, "Neighbor moves toward target")
	Hand._spring(self, card, home, 0.0)
	check(not tween.is_valid(), "Retarget cancels old motion")
	tween = card.get_meta("table_motion")
	tween.custom_step(0.002)
	check(card.global_position.x > switching, "Changing direction preserves momentum")
	check(card.global_basis == home.basis and card.global_position.y == 2, "Card stays in its layer")
	table._stop_card_motion(card)
	check(not tween.is_valid() and not Hand.spring_active(card), "Pickup releases the spring")
	# Pin the frequency so 170 ms always samples the same oscillation phase.
	Feel.values.spring = 32.0
	for damping in [0.65, 0.82, 1.0, 1.15]:
		Feel.values.damping = damping
		card.global_transform = home
		Hand._spring(self, card, right, 0.0)
		tween = card.get_meta("table_motion")
		tween.custom_step(0.17)
		if damping == 0.82:
			check(card.global_position.x > 1.0 and card.global_position.x < 1.02, "Small underdamped overshoot")
		tween.custom_step(1.0)
		check(card.global_transform == right and not Hand.spring_active(card), "Lands exactly at damping %s" % damping)
	table.free()
	if not failures: print("PASS: Map fan cascade, momentum, handoff and settling")
	quit(1 if failures else 0)
