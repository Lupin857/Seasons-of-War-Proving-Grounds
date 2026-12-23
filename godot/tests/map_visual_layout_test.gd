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
	map.pending_ai = true
	Motion.preview["animations"] = false
	map.rules.state.board.stacks[1] = [{"seat": 1, "action": "Mobilize", "at": 1}, {"seat": 0, "action": "Shop", "at": 1}]
	for copy in 5: map.rules.add_unit(0, "Slinger", 1)
	map.rules.state.players[0].support = ["Smithy", "Wind Farm", "Drifter Camp", "Training Yard", "Pack Beasts"]
	var recovering: Dictionary = map.rules.add_unit(0, "Field Medic", 0)
	map.rules.state.board.remove_unit(0, recovering, preload("res://map/board_state.gd").Removal.BATTLE)
	for extent in [Vector2i(1280, 720), Vector2i(1920, 1000), Vector2i(1024, 768), Vector2i(390, 760)]:
		# Resize the window too so Shop's deferred scale refresh uses the same dimensions.
		root.size = extent
		await process_frame
		await process_frame
		root.content_scale_size = extent
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		map.render()
		check(map.rendered_size.is_equal_approx(Vector2(extent)), "Testing the requested viewport %s at %s" % [extent, map.rendered_size])
		var your: Array = map.hand_meshes[0]
		var rival: Array = map.hand_meshes[1]
		check(your.size() == 6 and rival.size() == 6, "full hands remain modeled")
		if extent.x >= 900:
			var size: Vector2 = map.tabletop.card_size
			var stock = preload("res://card_stock.gd")
			var stock_scale: Vector3 = your[0].mesh.scale
			check(is_equal_approx(stock_scale.x, stock_scale.z), "Prints keep their physical aspect ratio")
			for hit in map.card_hits:
				var mesh: MeshInstance3D = hit.card
				if map.field_cards.values().any(func(field): return field.mesh == mesh): continue
				check(mesh.scale.is_equal_approx(stock_scale), "Stock size for %s at %s was %s instead of %s" % [hit.accessibility_name,extent,mesh.scale,stock_scale])
			for site in map.order_tops:
				var entry: Dictionary = map.order_tops[site]
				var depth: int = map.rules.state.board.stacks[site].size()
				var expected: float = map.tabletop.origin.y + (depth - 0.5) * stock.CARD_THICKNESS + depth * 0.001
				check(is_equal_approx(entry.mesh.position.y, expected), "Orders sit on the paper one card thickness apart")
			for item in map.content.find_children("*", "Button", true, false):
				check(not item.text.begins_with("Rival ·") and not item.text.begins_with("You ·"), "Order cards have no label plates")
			check(map.on_map and map.tabletop.point(Vector2(800, 24)).y < 1 and map.tabletop.point(Vector2(800, 876)).y > extent.y - 1, "Parchment reaches the top and bottom")
			for entry in your + rival:
				check(entry.rect.size.is_equal_approx(size), "Hand orders share the unit size")
			for entry in map.unit_visuals.values():
				check(entry.rect.size.is_equal_approx(size), "Deck and battlefield units share a size")
			for location in 5:
				check(map._order_slot(location, 3).size.is_equal_approx(size), "Placed orders keep the hand size")
			for entry in map._unit_slots(map._field_unit_area(0), 5):
				check(entry.size.is_equal_approx(size), "Staged units keep their size")
		for entry in your:
			check(entry.rect.end.y < map.rendered_size.y, "player hands fit above the bottom edge")
		for entry in rival:
			check(entry.rect.position.y < 0 and entry.rect.end.y > 0 and entry.rect.end.y < entry.rect.size.y * 0.52, "rival cards are cropped behind the top edge")
		var controls := []
		for item in map.content.find_children("*", "Label", true, false): controls.append(item.text)
		check(not controls.has("Slinger") and not controls.any(func(line): return "VP ·" in line or line == "1"), "no duplicate power, names or battlefield badges")
		check(map.order_tops.has(1) and map.rules.state.board.stacks[1].size() == 2, "stacked orders remain available")
		map._show_order_targets("Shop")
		map.pointer = map.field_cards[0].rect.get_center()
		map._update_order_hover()
		check(map.hovered_destination == 0, "highlight uses the legal battlefield drop geometry")
		map.pointer = map.field_cards[2].rect.get_center()
		map._update_order_hover()
		check(map.hovered_destination == -1, "invalid field cannot accept a Shop order")
		map._end_drag(false)
		var player: Dictionary = map.rules.state.players[0]
		player.support = ["Smithy", "Wind Farm", "Drifter Camp", "Training Yard", "Pack Beasts"]
		map._holdings(0)
		var controls_in_fan: Array = map.modal.find_children("*", "Button", true, false)
		var reorder: Array = controls_in_fan.filter(func(item): return item.text == "Reorder")
		check(reorder.size() == 1, "Holdings offers support ordering")
		if not reorder.is_empty():
			reorder[0].pressed.emit()
			await process_frame
			await process_frame
			var row = map.modal.find_children("*", "HBoxContainer", true, false)[0]
			check(row.get_child_count() == 5 and row.get_global_rect().end.x <= extent.x, "All five supports fit")
			row.get_child(0).pressed.emit()
			row = map.modal.find_children("*", "HBoxContainer", true, false)[0]
			row.get_child(2).pressed.emit()
			check(player.support.slice(0, 3) == ["Wind Farm", "Drifter Camp", "Smithy"], "Tap a card then its destination")
			map.render()
			await process_frame
	Motion.preview.clear()
	# Submit through the same hit test and drop handler used by a drag.
	var payload := {"kind": "order", "action": "Mobilize"}
	map._show_order_targets("Mobilize")
	map.pointer = map.field_cards[0].rect.get_center()
	check(map._can_drop(0, payload), "Pipe Spigot accepts the highlighted order")
	map._drop(0, payload)
	check(map.placing_order, "The animation is in progress")
	check(map.rules.state.active == 1, "The turn changes before the animation ends")
	check(map.rules.state.board.stacks[0].size() == 1, "The drop commits immediately")
	map._place("Mobilize", 0)
	for frame in 180:
		if not map.placing_order and not map.resolving_motion: break
		await process_frame
	check(not map.placing_order and not map.resolving_motion, "Order playback finishes")
	check(map.rules.state.board.stacks[0].size() == 1, "Playback cannot duplicate an order")
	app.queue_free()
	await process_frame
	if failures == 0: print("MAP desktop and phone HUD and hand layout passed")
	quit(failures)
