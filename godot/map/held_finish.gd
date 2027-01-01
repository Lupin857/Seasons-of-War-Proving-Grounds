extends RefCounted

# A cancelled drag can be picked up before the release has finished.
# Resume from the current finish without disturbing the card's pose tween.
static func set_held(card: MeshInstance3D, held: bool, release_seconds := 0.14) -> void:
	if held: preload("res://map/wear_finish.gd").oil(card)
	if card.has_meta("finish_tween"):
		var previous: Tween = card.get_meta("finish_tween")
		if previous.is_valid(): previous.kill()
	var value = card.get_instance_shader_parameter("held_satin")
	var start := float(value) if value != null else 0.0
	var target := 1.0 if held else 0.0
	var motion := card.create_tween()
	card.set_meta("finish_tween", motion)
	motion.tween_method(func(amount: float):
		card.set_instance_shader_parameter("held_satin", amount)
	, start, target, 0.10 if held else release_seconds).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	motion.tween_callback(card.remove_meta.bind("finish_tween"))
