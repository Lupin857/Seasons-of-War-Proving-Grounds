extends SceneTree
const Shop = preload("res://shop.tscn")
const Motion = preload("res://game_motion.gd")
var failures := 0
var map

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
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	app._start_map(10)
	map = app.map_screen
	while map.rules.phase == "draft": map.rules.draft_unit(0)
	map.rules.use_fields(["Pipe Spigot", "The Ribs", "Namak River"])
	map.pending_ai = true
	Motion.preview["animations"] = false
	map.rules.stacks[1] = [{"seat": 1, "action": "Mobilize", "at": 1}, {"seat": 0, "action": "Shop", "at": 1}]
	for copy in 5: map.rules.add_unit(0, "Slinger", 1)
	for extent in [Vector2i(1280, 720), Vector2i(390, 760)]:
		root.content_scale_size = extent
		await process_frame
		map.render()
		var your: Array = map.hand_meshes[0]
		var rival: Array = map.hand_meshes[1]
		check(your.size() == 6 and rival.size() == 6, "full hands remain modeled")
		check(your[0].rect.size.y > map.card_height * 1.08, "player cards are larger")
		for entry in your:
			check(entry.rect.end.y < map.rendered_size.y, "player hands fit above the bottom edge")
		for entry in rival:
			check(entry.rect.position.y < 0 and entry.rect.end.y > 0 and entry.rect.end.y < entry.rect.size.y * 0.52, "rival cards are cropped behind the top edge")
		var controls := []
		for item in map.content.find_children("*", "Label", true, false): controls.append(item.text)
		check(not controls.has("Slinger") and not controls.any(func(line): return "VP ·" in line or line == "1"), "no duplicate power, names or battlefield badges")
		check(map.order_tops.has(1) and map.rules.stacks[1].size() == 2, "stacked orders remain available")
		map._show_order_targets("Shop")
		map.pointer = map.field_cards[0].rect.get_center()
		map._update_order_hover()
		check(map.hovered_destination == 0, "highlight uses the legal battlefield drop geometry")
		map.pointer = map.field_cards[2].rect.get_center()
		map._update_order_hover()
		check(map.hovered_destination == -1, "invalid field cannot accept a Shop order")
		map._end_drag(false)
	Motion.preview.clear()
	app.queue_free()
	await process_frame
	if failures == 0: print("MAP desktop and phone HUD and hand layout passed")
	quit(failures)
