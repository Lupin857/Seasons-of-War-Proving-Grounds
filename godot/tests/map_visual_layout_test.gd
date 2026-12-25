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

func stock_bounds(card: MeshInstance3D) -> AABB:
	var bounds := AABB()
	for point in card.mesh.get_faces(): bounds = bounds.expand(point)
	return bounds

func projected_size(card: MeshInstance3D) -> Vector2:
	# Measure before intentional order/formation rotation.
	var pose := Transform3D(Basis.from_scale(card.scale), card.global_position)
	var q: PackedVector2Array = map.table._face_quad(pose)
	return Vector2((q[1].x-q[0].x + q[2].x-q[3].x)*0.5, q[3].y-q[0].y)

func check_formation_clearance() -> void:
	var layout = preload("res://map_lab/layout.gd")
	var field: MeshInstance3D = map.field_cards[1].mesh
	var tile: PackedVector2Array = map.table._face_quad(field.global_transform)
	var tile_base: PackedVector2Array = map.table._face_quad(field.global_transform.translated(Vector3.DOWN * layout.TileStock.FIELD_THICKNESS))
	var gap := INF
	for seat in 2:
		var cloth: Rect2 = map.location_rects[seat+3]
		for count in range(1,6):
			var slots: Array = map.tabletop.slots(1, seat, count, count)
			for i in count:
				# Mirror the actual height and yaw of each sheet. Moving the near
				# mesh to the far side without rescaling it conceals collisions.
				var pose: Dictionary = map.board._card_pose(slots[i], layout.layer(i))
				var scale: Vector2 = pose.span / layout.Stock.FACE_SIZE
				var yaw := deg_to_rad((i - (count-1)*0.5) * -4.0)
				var basis := Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(scale.x,1,scale.y))
				# Include the side walls, not just the artwork at the top.
				for depth in [0.0, layout.TileStock.CARD_THICKNESS]:
					for corner in map.table._face_quad(Transform3D(basis,pose.origin + Vector3.DOWN * depth)):
						gap = minf(gap, corner.y - tile_base[2].y if seat == 0 else tile[0].y - corner.y)
						gap = minf(gap, cloth.position.y - corner.y if seat == 0 else corner.y - cloth.end.y)
	check(gap > 2.0, "Clears both battlefield and rug at %s with %s by %.2fpx" % [map.rendered_size,map.hover_preview.tuning.camera,gap])

func _run() -> void:
	var app = Shop.instantiate()
	root.add_child(app)
	await process_frame
	root.content_scale_size = Vector2i(1280, 720)
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	app._start_map(10)
	for pick in 4: app.map_screen.rules.pick_draft(pick % 2, 0)
	map = app.map_screen
	map.pending_ai = true
	Motion.preview["animations"] = false
	map.rules.state.board.stacks[1] = [{"seat": 1, "action": "Mobilize", "at": 1}, {"seat": 0, "action": "Shop", "at": 1}]
	for copy in 5: map.rules.add_unit(0, "Slinger", 1)
	map.rules.state.players[0].support = ["Smithy", "Wind Farm", "Drifter Camp", "Training Yard", "Pack Beasts"]
	var recovering: Dictionary = map.rules.add_unit(0, "Field Medic", 0)
	map.rules.state.board.remove_unit(0, recovering, preload("res://map/board_state.gd").Removal.BATTLE)
	for extent in [Vector2i(1280, 720), Vector2i(1920, 1000), Vector2i(3440,1377), Vector2i(1024, 768), Vector2i(390, 760)]:
		# Resize the window too so Shop's deferred scale refresh uses the same dimensions.
		root.size = extent
		await process_frame
		await process_frame
		root.content_scale_size = extent
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		if extent.x >= 900:
			var tuning = map.hover_preview.tuning
			for angle in [0.0, 35.0]:
				for height in [0.7, 1.6]:
					tuning.camera = {"angle":angle,"height":height}
					map.render()
					check_formation_clearance()
			tuning.camera = tuning.CAMERA.duplicate()
		map.render()
		check(map.rendered_size.is_equal_approx(Vector2(extent)), "Testing the requested viewport %s at %s" % [extent, map.rendered_size])
		var your: Array = map.hand_meshes[0]
		var rival: Array = map.hand_meshes[1]
		check(your.size() == 6 and rival.size() == 6, "full hands remain modeled")
		for hit in map.card_hits:
			var shadow = hit.card.get_node_or_null("ContactShadow")
			check(is_instance_valid(shadow) == map.on_map, "Only tabletop cards receive contact shadows")
			if is_instance_valid(shadow):
				check(shadow.mesh == map.board.shadow_plane, "All card sizes share the same shadow mesh")
				check(shadow.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "Contact cannot cast a second shadow")
		var supports := []
		if extent.x >= 900:
			var size: Vector2 = map.tabletop.card_size
			var stock = preload("res://card_stock.gd")
			check(is_equal_approx(size.aspect(), 5.0/7.0), "Stock uses the printed 5:7 aspect")
			for hit in map.card_hits:
				var mesh: MeshInstance3D = hit.card
				if map.field_cards.values().any(func(field): return field.mesh == mesh): continue
				if your.any(func(order): return order.mesh == mesh): continue
				if hit.accessibility_name in map.rules.state.players[0].support:
					var layout = preload("res://map_lab/layout.gd")
					check(is_equal_approx(mesh.position.y, layout.CONTACT_Y + layout.MAT_THICKNESS), "Support rests on cloth")
					supports.append(map.table._face_quad(mesh.global_transform))
				check(projected_size(mesh).distance_to(size) < 1.5, "Projected size for %s at %s was %s instead of %s" % [hit.accessibility_name,extent,projected_size(mesh),size])
			check(supports.size() == 5, "All five supports are present")
			for i in range(1, supports.size()):
				for edge in [0, 3]:
					var previous: Vector2 = supports[i-1][1 if edge == 0 else 2]
					check(supports[i][edge].x > previous.x + 3, "Cloth shows between supports")
			for seat in 2:
				var mat: Rect2 = map.location_rects[seat+3]
				check(not mat.intersects(map.base_badges[seat].get_global_rect()), "Water is off the rug")
				var bowl: Rect2 = map.tabletop.bowl_areas[seat]
				var other: Rect2 = map.tabletop.bowl_areas[1 - seat]
				check(bowl.position.x > mat.end.x and bowl.end.x < extent.x, "Bowl stays on the right of the rug")
				check(is_equal_approx(bowl.get_center().x, other.get_center().x) and is_equal_approx(bowl.get_center().y + other.get_center().y, extent.y), "Bowls mirror vertically")
				check(map.tabletop.bowls[seat].get_child_count() == 1 + mini(28, map.rules.state.players[seat].water), "Bowl contains the correct Water")
				var margin: float = extent.y - mat.end.y if seat == 0 else mat.position.y
				check(margin > 0 and margin < extent.y * 0.09, "Rugs leave space for the hands")
				if seat == 0 and supports.size() == 5:
					var middle := Rect2(supports[2][0], Vector2.ZERO)
					for corner in supports[2]: middle = middle.expand(corner)
					check(middle.get_center().distance_to(mat.get_center()) < 2.0, "Support row is centered on the cloth")
					check(mat.encloses(middle), "Rug hems clear both ends of the card")
			check_formation_clearance()
			check(projected_size(map.field_cards[1].mesh).distance_to(size * Vector2(2,1)) < 1.5, "A battlefield fits two cards")
			for site in map.order_tops:
				var entry: Dictionary = map.order_tops[site]
				var depth: int = map.rules.state.board.stacks[site].size()
				var tile = preload("res://map/tile_stock.gd")
				var expected: float = map.tabletop.origin.y + tile.FIELD_THICKNESS + 0.001 + depth * (tile.CARD_THICKNESS + 0.001) - tile.FACE_Y
				check(is_equal_approx(entry.mesh.position.y, expected), "Orders rest on the tile")
				var field_mesh: MeshInstance3D = map.field_cards[site].mesh
				# Godot pads flat surface bounds. Measure the print planes directly.
				var box := stock_bounds(field_mesh)
				check(is_equal_approx(box.size.y, 0.052), "Battlefield has thin board stock")
				var linen: Texture2D = field_mesh.get_surface_override_material(0).get_shader_parameter("linen")
				check(linen != null and linen == field_mesh.get_surface_override_material(1).get_shader_parameter("linen"), "Both sides use shared linen")
				check(is_equal_approx(field_mesh.position.y + box.position.y, map.tabletop.origin.y + 0.001), "Tile sits on paper")
				var top := field_mesh.position.y + box.end.y
				for piece in map.order_meshes[site]:
					var body := stock_bounds(piece)
					check(is_equal_approx(piece.position.y + body.position.y, top + 0.001), "Stack layers meet without clipping")
					top = piece.position.y + body.end.y
			for item in map.content.find_children("*", "Button", true, false):
				check(not item.text.begins_with("Rival ·") and not item.text.begins_with("You ·"), "Order cards have no label plates")
			check(map.on_map and map.tabletop.point(Vector2(800, 24)).y < 1 and map.tabletop.point(Vector2(800, 876)).y > extent.y - 1, "Parchment reaches the top and bottom")
			for entry in your:
				check(entry.rect.size.y > size.y and projected_size(entry.mesh).x > size.x, "Planning hand is larger than stock")
			for entry in map.unit_visuals.values():
				check(entry.rect.size.is_equal_approx(size), "Deck and battlefield units share a size")
			for location in 5:
				check(map._order_slot(location, 3).size.is_equal_approx(size), "Placed orders settle to board size")
			for entry in map._unit_slots(map._field_unit_area(0), 5):
				check(entry.size.is_equal_approx(size), "Staged units keep their size")
		if map.on_map:
			var middle: float = (your.front().rect.get_center().x + your.back().rect.get_center().x) * 0.5
			check(absf(middle - extent.x * 0.5) < 2.0, "Planning hand is centered on the player")
			for entry in your:
				var corners: PackedVector2Array = map.table._face_quad(entry.mesh.global_transform)
				check(maxf(corners[0].y, corners[1].y) < extent.y - entry.rect.size.y * 0.10, "Each title is exposed")
				check(maxf(corners[2].y, corners[3].y) <= extent.y, "Entire planning hand fits on screen")
		else:
			for entry in your:
				check(entry.rect.end.y < map.rendered_size.y, "Compact hand fits above the bottom edge")
		for entry in rival:
			check(entry.rect.position.y < 0 and entry.rect.end.y > 0 and entry.rect.end.y < entry.rect.size.y * 0.52, "rival cards are cropped behind the top edge")
		var controls := []
		for item in map.content.find_children("*", "Label", true, false): controls.append(item.text)
		check(not controls.has("Slinger") and not controls.any(func(line): return "VP ·" in line or line == "1"), "no duplicate power, names or battlefield badges")
		check(map.order_tops.has(1) and map.rules.state.board.stacks[1].size() == 2, "stacked orders remain available")
		map._show_order_targets("Shop")
		map.pointer = map.field_cards[0].rect.get_center()
		map.drop_surface.aim()
		check(map.hovered_destination == 0, "highlight uses the legal battlefield drop geometry")
		map.pointer = map.field_cards[2].rect.get_center()
		map.drop_surface.aim()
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
