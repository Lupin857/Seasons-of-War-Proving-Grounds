extends "res://tests/map_sale_test.gd"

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
	screen.shop_lab.start(screen,0)
	var tray = screen.merchant
	var market = screen.rules.state.market
	var stock: Array = market.stock.duplicate()
	var row: Array = market.row.duplicate()
	var deck: MeshInstance3D = tray.deck_tops[tray.SHARED_STOCK]
	var last := deck.position.y
	for i in row.size():
		var card: MeshInstance3D = screen.shop_sources[i].mesh
		check(card.position.y > last and is_equal_approx(card.position.x,deck.position.x) and card.basis.y.y < 0,"Start on distinct face-down layers")
		last = card.position.y
	var harvester: MeshInstance3D = screen.shop_sources[row.size()].mesh
	var home := harvester.position
	var duration: float = maxf(tray.timing.tray_enter,tray.timing.deal+(row.size()-1)*tray.timing.deal_stagger)*0.001
	await create_timer(duration*0.6).timeout
	check(harvester.position == home and screen.shop_sources[3].mesh.position.x > screen.shop_sources[0].mesh.position.x,"Harvester stays fixed as offers separate")
	await capture("shared-dealing")
	await create_timer(duration*0.4 + 0.25).timeout
	for i in row.size():
		var card: MeshInstance3D = screen.shop_sources[i].mesh
		check(card.transform.is_equal_approx(card.get_meta("tray_slot")),"Public offer lands in its physical slot")
	check(market.row == row and market.stock == stock,"Presentation preserves public market order")
	await capture("shared-dealt")
	screen.render()
	check(screen.shop_sources[0].mesh.basis.y.y > 0,"No repeat deal on redraw")
	if not failures: print("PASS: public shop deal, fixed Harvester, stock, redraw")
	quit(failures)

func capture(label: String) -> void:
	if "--capture" not in OS.get_cmdline_user_args(): return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.playtest/"+label+".png"))
