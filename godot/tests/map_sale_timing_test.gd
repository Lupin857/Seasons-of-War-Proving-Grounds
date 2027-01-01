extends "res://tests/map_sale_test.gd"

func _lift(id: int, target: Vector2) -> void:
	var start: Vector2 = screen.unit_visuals[id].rect.get_center()
	mouse(start,false,true)
	mouse(start,true)
	mouse(start+Vector2.UP*20,true,true)
	await process_frame
	mouse(target,true,true)
	check(root.gui_is_dragging(), "Sale starts on the base card")

func _run() -> void:
	root.size = Vector2i(1600,900)
	root.content_scale_size = root.size
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	screen.pending_ai = true
	await create_timer(0.65).timeout
	var sliders: Dictionary = screen.hover_preview.tuning._sliders
	sliders.tray_drag_ms.value = 800
	sliders.deck_return.value = 850
	sliders.tray_return_ms.value = 1100
	screen.shop_lab.start(screen,2)
	await create_timer(1.2).timeout
	var tray = screen.merchant
	var id: int = screen.rules.state.players[0].units.back().id
	var cost: int = screen.rules.sale_cost(id)
	var miss := Vector2(100,100)
	await _lift(id,miss)
	await create_timer(0.40).timeout
	check(tray.tray_offset > 0 and tray.tray_offset < tray.FOLD_DISTANCE, "Tray opens at F6 pickup speed")
	mouse(miss,false)
	await create_timer(0.55).timeout
	check(tray.tray_offset > 0, "Cancel respects F6 return speed")
	await create_timer(0.75).timeout
	check(is_zero_approx(tray.tray_offset) and screen.rules.sale_cost(id) == cost, "Cancelled sale settles without spending")
	var deck: Vector2 = tray._deck_rect(cost).get_center()
	await _lift(id,deck)
	await create_timer(0.95).timeout
	var card: MeshInstance3D = screen.drag_mesh
	var bottom: MeshInstance3D = tray.deck_sheets[cost][0]
	check(screen.table.map_drag_clearance > tray.deck_heights[cost], "Held unit clears the deck")
	mouse(deck,false)
	await create_timer(0.39).timeout
	var width: float = bottom.global_basis.x.length() * tray.Layout.Stock.FACE_SIZE.x
	check(absf(card.global_position.x - bottom.global_position.x) > width, "Card clears stack before descending")
	if "--capture" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.playtest/sale-tuck.png"))
	check(screen.resolving_motion and is_equal_approx(tray.tray_offset,tray.FOLD_DISTANCE), "Tray waits for deck insertion")
	await create_timer(1.01).timeout
	check(card.global_position.y < bottom.global_position.y and card.global_position.distance_to(bottom.global_position) < tray.SHEET_STEP + 0.001, "Card settles under stack and follows tray")
	check(screen.resolving_motion and tray.tray_offset > 0 and tray.tray_offset < tray.FOLD_DISTANCE, "Sale retracts at F6 return speed")
	await create_timer(0.90).timeout
	check(is_zero_approx(tray.tray_offset) and screen.rules.sale_cost(id) == 0, "Sale settles with sold unit gone")
	if failures == 0: print("PASS: sale pickup, cancellation, bottoming and tray return follow F6")
	quit(failures)
