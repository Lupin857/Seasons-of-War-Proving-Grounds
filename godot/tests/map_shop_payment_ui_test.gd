extends "res://tests/map_hand_test.gd"

const Motion = preload("res://game_motion.gd")
const Positions = preload("res://map_lab/positions.gd")

func _run() -> void:
	for size in [Vector2i(1600,900),Vector2i(3440,1377)]:
		await _purchase(size)
	Motion.preview.clear()
	if not failures: print("PASS: three coins, exact UI payment and one Ration Line refund at both sizes")
	quit(failures)

func _bowl(expected: int) -> void:
	var bowl: MeshInstance3D = screen.tabletop.bowls[0]
	var count := 0
	for token in bowl.get_children():
		if token.name.begins_with("Water") and token.is_visible_in_tree(): count += 1
	check(count == expected,"Bowl shows %d Water, got %d" % [expected,count])
	check(bowl.material_override.get_shader_parameter("occupied") == expected,"Bowl shading matches tokens")

func _chips(words: String) -> int:
	var count := 0
	for child in screen.content.get_children():
		if child is Label and child.text == words and child.is_visible_in_tree(): count += 1
	return count

func _capture(tag: String) -> void:
	if not "--capture" in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	var path := "res://../.playtest/payment-%d-%s.png" % [root.size.x,tag]
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(path))

func _purchase(size: Vector2i) -> void:
	Motion.preview.animations = false
	root.size = size
	root.content_scale_size = size
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	screen.pending_ai = true
	screen.rules = Positions.create(false)
	var game = screen.rules
	var state = game.state
	var player: Dictionary = state.players[0]
	player.water = 2
	state.active = 0
	state.phase = "resolve"
	state.board.stacks[3].append({"action":"Shop","seat":0,"at":3})
	check(game.reveal(3),"Open ordinary Shop")
	screen.render()
	await process_frame
	await process_frame
	var inlays := 0
	for socket in screen.merchant.group.get_children():
		if socket.name.begins_with("Inlay3_") and socket.is_visible_in_tree():
			var coin: MeshInstance3D = socket.get_child(-1)
			var finish := coin.get_active_material(0) as ShaderMaterial
			if coin.visible and finish and finish.shader == preload("res://map/water_coin.gdshader"):
				inlays += 1
	check(inlays == 3,"Three visible water coins on premium deck")
	await _capture("deck")
	screen._draw_units(3)
	screen._draw_units(3)
	await process_frame
	await process_frame
	var title: String = game.shop_offers()[0]
	check(game.shop_price(title) == 3,"Displayed offer costs three Water")
	var offered: MeshInstance3D = screen.shop_sources[0].mesh
	check(offered.get_active_material(0).get_shader_parameter("print_art") == load(state.cards[title].art),"Fan shows the charged card")
	var stock_material := offered.get_active_material(0) as ShaderMaterial
	check(stock_material.get_shader_parameter("has_water_price") == true and stock_material.get_shader_parameter("water_stamp") == preload("res://art/map/table/water-waves.png"),"Price enamel uses the same three waves")
	var purchase := {"kind":"purchase","index":0}
	var before: int = player.units.size()
	screen._drop(3,purchase)
	check(player.water == 2 and player.units.size() == before and not screen.resolving_motion,"No borrowing the refund at two Water")
	_bowl(2)
	player.water = 3
	screen.render()
	await process_frame
	await process_frame
	_bowl(3)
	Motion.preview.animations = true
	screen.pointer = screen.location_rects[3].get_center()
	screen.merchant.start_purchase(screen,screen.shop_sources[0].mesh,0)
	var receiver = screen.drop_surface
	receiver._drop_data(Vector2.ZERO,purchase)
	check(screen.resolving_motion and player.units.size() == before+1,"Valid drop starts one purchase")
	check(player.water == 1,"Rules settle exact payment and reward once")
	_bowl(0)
	check(_chips("-3") == 1 and _chips("+1  Ration Line") == 0,"Only the debit is visible during flight")
	await _capture("paid")
	for i in 180:
		if not screen.resolving_motion: break
		await process_frame
	check(not screen.resolving_motion,"Purchase landed")
	_bowl(1)
	check(_chips("+1  Ration Line") == 1,"One named refund after landing")
	check(player.water == 1 and player.units.size() == before+1,"Feedback never repeats payment")
	await _capture("reward")
	# Let the feedback label and any token tweens finish before freeing their hosts.
	await create_timer(1.5).timeout
	screen = null
	app.queue_free()
	for i in 6: await process_frame
