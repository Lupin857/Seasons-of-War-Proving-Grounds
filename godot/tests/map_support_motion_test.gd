extends SceneTree
const Lab = preload("res://map_lab/map_lab.tscn")
var screen
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		printerr("FAIL: ",message)

func mouse(at: Vector2, pressed: bool, moving := false) -> void:
	var event: InputEventMouse
	if moving:
		event = InputEventMouseMotion.new()
		event.relative = at - screen.pointer
	else:
		event = InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
	event.position = at
	event.global_position = at
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	root.push_input(event, true)

func grab(card: MeshInstance3D, target: Vector2) -> void:
	var start: Vector2 = screen.table.cam.unproject_position(card.global_position)

	mouse(start,false,true)
	await create_timer(0.15).timeout
	mouse(start,true)
	mouse(start+Vector2.DOWN*22,true,true)
	await process_frame
	mouse(target,true,true)
	await create_timer(0.15).timeout
	check(root.gui_is_dragging() and screen.drag_mesh == card, "Grab correct physical card")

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
	await create_timer(0.55).timeout
	screen.rules.state.phase = "resolve"
	screen.rules.state.board.stacks[0].append({"action":"Produce","seat":0,"at":0})
	screen.render()
	await create_timer(1.2).timeout
	var row: Array = screen.tabletop.support_rows[0]
	check(screen.order_tops[0].mesh.has_node("SelectionFX"), "Exposed local order still glows")
	for supports in screen.tabletop.support_rows:
		for entry in supports:
			check(not entry.mesh.has_node("SelectionFX"), "Support rearrangement is not a phase action")
	if "--capture" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.playtest/support-idle.png"))
	var player = screen.rules.state.players[0]
	var original: Array = player.support.duplicate()
	var water: int = player.water

	var right: Vector2 = row[1].rect.get_center()
	var neighbor: MeshInstance3D = row[1].mesh
	var origin := neighbor.global_position
	await grab(row[0].mesh,right)
	check(player.support == original and neighbor.global_position.x < origin.x,"Slide into gap without committing")
	mouse(Vector2(100,100),true,true)
	mouse(Vector2(100,100),false)
	await create_timer(0.85).timeout
	check(player.support == original and neighbor.global_position.distance_to(origin)<0.01,"Invalid drop restores row")
	# The enlarged card passes under a stationary pointer on its way back.
	var release: Vector2 = right + Vector2.RIGHT * row[1].rect.size.x * 0.8
	await grab(row[0].mesh,release)
	mouse(release,false)
	await process_frame
	# Refresh Godot's hovered control at the same pixel while still enlarged.
	mouse(release,false,true)
	await create_timer(0.25).timeout
	check(not screen.hover_preview.view.visible, "No preview during support return")
	await create_timer(0.85).timeout
	check(player.support == [original[1],original[0]] and player.water == water,"Reorder on rug without spending")
	check(screen._front_card(release) == null and not screen.hover_preview.view.visible, "No preview on empty rug after release")
	mouse(right,false,true)
	await create_timer(0.35).timeout
	check(screen.hover_preview.current == screen._front_card(right) and screen.hover_preview.view.visible, "Fresh hover previews the landed support")
	screen.shop_lab.start(screen,2)
	await create_timer(1.2).timeout
	player = screen.rules.state.players[0]
	original = player.support.duplicate()
	var offer_index: int = screen.rules.shop_offers().size()-1
	var offer: String = screen.rules.shop_offers()[offer_index]
	var slot: Vector2 = screen.support_motion._area(screen,0,3).get_center()
	screen.hover_preview.tuning._sliders.tray_pickup_ms.value = 800
	await grab(screen.shop_sources[offer_index].mesh,slot)
	check(screen.table.pickup_blend > 0.5,"Tray lift follows F6")
	check(screen.support_motion.preview_slot == 0, "Preview first gap")
	if "--capture" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.playtest/support-gap.png"))
	mouse(slot,false)
	await create_timer(1.9).timeout
	check(player.support == [offer,original[0],original[1]], "Bought support lands in chosen gap")
	if failures == 0: print("PASS: support preview, cancel, reorder, pickup timing and insertion")
	quit(failures)
