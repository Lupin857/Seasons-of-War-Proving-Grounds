extends "res://tests/map_sale_test.gd"

func right(at: Vector2) -> void:
	for down in [true,false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_RIGHT
		event.position = at
		event.global_position = at
		event.pressed = down
		root.push_input(event,true)

func click(at: Vector2) -> void:
	mouse(at,true)
	mouse(at,false)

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
	await create_timer(0.85).timeout
	var access = screen.board_access
	var clear := Vector2(35,450)
	var edge := Vector2(800,889)
	var brass := Vector2(800,8)
	var hand = screen.hand_meshes[0]
	var mesh: MeshInstance3D = hand[0].mesh
	var home := mesh.global_position
	right(clear)
	await create_timer(0.6).timeout
	check(access.hand_hidden() and screen.table.cam.unproject_position(mesh.global_position).y > 900,"Planning hand clears the mat")
	mouse(edge,false,true)
	await create_timer(0.06).timeout
	check(access.peek == 0,"Crossing the strip does not pop the hand")
	await create_timer(0.6).timeout
	check(access.peek == access.HAND and mesh.global_position.distance_to(home)<0.01,"Hover restores the hand temporarily")
	mouse(clear,false,true)
	await create_timer(0.55).timeout
	check(access.hand_hidden(),"Hand retracts on departure")
	click(edge)
	await create_timer(0.6).timeout
	check(access.hidden == 0 and screen.choice.is_empty(),"Pin without planning an order")
	var from: Vector2 = hand[0].rect.get_center()
	mouse(from,false,true)
	mouse(from,true)
	mouse(from + Vector2.UP*30,true,true)
	await process_frame
	check(root.gui_is_dragging(),"Real planning drag")
	right(from)
	mouse(from,false)
	await create_timer(0.7).timeout
	check(not root.gui_is_dragging() and access.hidden == 0,"Right click cancels instead of toggling")
	screen.shop_lab.start(screen,2)
	await create_timer(1.35).timeout
	var slide_time: float = screen.hover_preview.tuning.shop.tray_drag_ms * 0.001 + 0.15
	right(clear)
	await create_timer(slide_time).timeout
	var tray = screen.merchant
	check(access.hand_hidden() and tray.tray_offset < -100,"Shop clears both")
	var lip: Vector2 = tray._sale_quad(screen,tray.group.position)[2]
	check(absf(lip.y - access.STRIP) < 1,"Only the brass strip remains")
	if "--capture" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.playtest/clear-table.png"))
	mouse(brass,false,true)
	await create_timer(0.75).timeout
	check(access.hand_hidden() and is_zero_approx(tray.tray_offset),"Brass reveals only tray")
	click(brass)
	mouse(clear,false,true)
	await create_timer(0.65).timeout
	check(is_zero_approx(tray.tray_offset) and access.hand_hidden(),"Pin only tray")
	right(clear)
	await create_timer(0.6).timeout
	check(access.hidden == 0,"Restore all")
	var rug: Rect2 = screen.location_rects[3]
	var bare := Vector2(rug.get_center().x+screen.card_height*1.7,rug.get_center().y)
	click(bare)
	await create_timer(0.55).timeout
	check(access.hand_hidden(),"Bare rug click clears hand")
	var id: int = screen.rules.state.players[0].units.back().id
	var pile: Vector2 = screen.unit_visuals[id].rect.get_center()
	mouse(pile,false,true)
	click(pile)
	await create_timer(0.85).timeout
	var fan = screen.board_fan
	check(is_instance_valid(fan),"Rug shortcut does not steal pile clicks")
	if is_instance_valid(fan):
		right(clear)
		await create_timer(slide_time).timeout
		check(fan.retracted and tray.tray_offset < -100,"Inspector and shop retract together")
		var title := Vector2(fan.poses[0].center.x,888)
		mouse(title,false,true)
		await create_timer(0.75).timeout
		check(not fan.retracted and tray.tray_offset < -100,"Peek inspector alone")
		click(title)
		mouse(clear,false,true)
		await create_timer(0.65).timeout
		check(not fan.retracted and screen.board_fan == fan,"Pin inspector without closing it")
		right(clear)
		await create_timer(0.65).timeout
		check(is_zero_approx(tray.tray_offset),"Restore shop")
		screen._close_map_pile()
		await create_timer(0.75).timeout
		check(access.hand_hidden(),"Inspector respects previous hand state")
	right(clear)
	await create_timer(0.65).timeout
	right(clear)
	await create_timer(slide_time).timeout
	var player: Dictionary = screen.rules.state.players[0]
	var count: int = player.support.size()
	var water: int = player.water
	var support: Vector2 = screen.tabletop.support_rows[0][0].rect.get_center()
	mouse(support,false,true)
	mouse(support,true)
	mouse(support + Vector2.UP * 24,true,true)
	await process_frame
	var drop: Vector2 = tray.center
	mouse(drop,true,true)
	await create_timer(slide_time).timeout
	check(root.gui_is_dragging() and is_equal_approx(tray.tray_offset,tray.FOLD_DISTANCE),"Support pickup reopens the hidden tray")
	mouse(drop,false)
	await create_timer(1.5).timeout
	check(player.support.size() == count-1 and player.water == water+1,"Sell a support from a cleared board")
	if failures == 0: print("PASS: planning, drag cancel, rug, tray, independent hover and pin")
	quit(failures)
