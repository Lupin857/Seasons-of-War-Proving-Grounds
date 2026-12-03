extends SceneTree
const Shop = preload("res://shop.tscn")
const Motion = preload("res://game_motion.gd")
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func check(value: bool, detail: String) -> void:
	if not value:
		failures += 1
		printerr("FAIL: " + detail)

func _run() -> void:
	var app = Shop.instantiate()
	root.add_child(app)
	await process_frame
	root.content_scale_size = Vector2i(1280, 720)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	app._start_map(10)
	var map = app.map_screen
	map.pending_ai = true
	Motion.preview["animations"] = false
	map.render()
	check(map.content.find_children("*", "Button", true, false).all(
		func(button): return button.accessibility_name != "Zoom"
	), "the three battlefields have no standalone zoom buttons")
	var card: Node3D = map.field_cards[1].mesh
	for target in map.card_hits:
		if target.card == card:
			target.pressed.emit()
			break
	check(is_instance_valid(map.inspect), "clicking the battlefield opens the card inspector")
	map._close_inspector()
	var wheel := InputEventMouseButton.new()
	wheel.position = map.field_cards[1].rect.get_center()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	map._input(wheel)
	check(map.focused_field == 1 and is_instance_valid(map.focus_panel), "scroll zoom still works")
	map._unfocus()
	check(map.focused_field < 0, "Full map still returns from zoom")
	Motion.preview.clear()
	app.queue_free()
	await process_frame
	if failures == 0: print("MAP battlefield zoom buttons removed, click inspection and scroll zoom passed")
	quit(failures)
