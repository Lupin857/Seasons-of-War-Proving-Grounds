extends "res://tests/map_support_motion_test.gd"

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
	var rules = screen.rules
	var player: Dictionary = rules.state.players[0]
	var market = rules.state.market
	var support: String = player.support[0]
	player.support.assign([support,market.HARVESTER])
	check(not rules.sell_support(0,support),"No support sale during planning")
	screen.shop_lab.start(screen,0)
	rules = screen.rules
	player = rules.state.players[0]
	market = rules.state.market
	player.support.assign([support,market.HARVESTER])
	screen.render()
	await create_timer(1.2).timeout
	var stock: Array = market.stock.duplicate()
	var water: int = player.water
	check(not rules.sell_support(0,market.HARVESTER),"Reject stale support identity")
	for i in 2:
		var tray = screen.merchant
		var target: Vector2 = tray.center
		var deck: int = tray.SHARED_STOCK if i == 0 else tray.HARVESTER_SUPPLY
		var receiving: MeshInstance3D = tray.deck_sheets[deck][0]
		var public_print: MeshInstance3D = screen.shop_sources[0].mesh
		var public_pose := public_print.global_transform
		var sold: MeshInstance3D = screen.tabletop.support_rows[0][0].mesh
		check(screen.tabletop.support_rows[0][0].mesh.has_node("SelectionFX"), "Sellable support shows an action glow")
		await grab(sold,target)
		check(screen.drag_guides.has(screen.DropReceiver.SALE),"Tray is a valid destination")
		var guide = screen.drag_guides[screen.DropReceiver.SALE]
		check(guide.polygon == tray._sale_quad(screen,tray.group.position),"Glow retains the entire sale target")
		var rim: Vector2 = guide._ink.get_shader_parameter("half_size")
		var radius: float = guide._ink.get_shader_parameter("corner")
		var brass = tray.Tray
		var crest: float = brass.PROFILE[10].x
		var width: float = tray.tray_corners[0].distance_to(tray.tray_corners[1])
		var depth: float = tray.tray_corners[0].distance_to(tray.tray_corners[3])
		var unit: float = brass.unit_scale(width,depth)
		check(is_equal_approx(radius / rim.x,(brass.RADIUS-crest) / (0.5*width/unit - crest)),"Rounded sale guide follows the brass crest")
		if i == 0 and "--capture" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
			await create_timer(0.36).timeout
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.playtest/selector-tray.png"))
		check(screen.drag_guides.has(3) == (i == 0),"Only show the rug when reorder is possible")
		mouse(target,false)
		await create_timer(tray.timing.deck_return * 0.00071).timeout
		check(sold.global_basis.y.y < -0.98 if i == 0 else sold.global_basis.y.y > 0.98, "Only shared stock returns face down")
		check(sold.global_position.y < receiving.global_position.y and absf(sold.global_position.x - receiving.global_position.x) < 0.001,"Insert under the receiving supply")
		check(public_print.global_transform.is_equal_approx(public_pose),"Public offer stays still during a sale")
		await create_timer(0.85).timeout
		check(player.support.size() == 1-i and player.water == water+i+1,"One Water per sale")
		check(market.stock == stock+[support],"Only finite stock is bottomed")
		check(market.unit_buys == 2 and market.market_buys == 1,"Sales preserve purchase limits")
	if failures == 0: print("PASS: support and Harvester tray sales")
	quit(failures)
