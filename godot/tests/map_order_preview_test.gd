extends "res://tests/map_mirage_test.gd"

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
	var state = screen.rules.state
	for stack in state.board.stacks: stack.clear()
	state.phase = "resolve"
	state.active = 0
	var pile: Array = state.board.stacks[1]
	pile.append({"action":"Produce","at":1,"seat":1})
	pile.append({"action":"Mobilize","at":1,"seat":0})
	screen.render()
	await create_timer(0.5).timeout
	var preview = screen.hover_preview
	var view = preview.view
	var pos := visible_point(screen.order_tops[1].mesh)
	mouse(pos,false,true)
	await create_timer(0.65).timeout
	check(view.visible and view._amount == 1.0,"Local order preview settled")
	var face = view._stage.stock.get_active_material(0)
	var origin = view.position
	mouse(pos,true)
	mouse(pos,false)
	for i in 8:
		await create_timer(0.07).timeout
		check(view.visible and not view._leaving and view._amount == 1.0,"No blink or restart during reveal and redraw")
		check(view.position == origin and view._stage.stock.get_active_material(0) == face,"Only the same local print persists")
	check(state.phase == "move" and pile.size() == 1,"Click reveals Mobilize")
	if "--capture" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.playtest/og-hover-kept.png"))
	mouse(Vector2(20,200),false,true)
	await create_timer(0.9).timeout
	check(not view.visible,"Leaving the order dismisses the preview")
	screen.rules.finish_order()
	screen.render()
	mouse(visible_point(screen.order_tops[1].mesh),false,true)
	await create_timer(0.65).timeout
	check(not view.visible,"Rival order remains private")
	if failures == 0: print("PASS: persistent order hover, exit and rival privacy")
	quit(failures)
