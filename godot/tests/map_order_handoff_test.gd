extends "res://tests/map_mirage_test.gd"

const Prints = preload("res://map/order_prints.gd")
const Motion = preload("res://game_motion.gd")

func _run() -> void:
	Motion.preview.animations = true
	Motion.preview.battle_sounds = false
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	for dims in [Vector2i(1600,900),Vector2i(3440,1377)]:
		await _exercise(dims)
	Motion.preview.clear()
	if not failures: print("PASS: rapid order handoff, duplicate clicks and rival privacy at both desktop sizes")
	quit(failures)

func _exercise(dims: Vector2i) -> void:
	root.size = dims
	root.content_scale_size = dims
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
	await create_timer(0.50).timeout
	var preview = screen.hover_preview
	var view = preview.view
	var tuning = preview.tuning
	# A long preview crosses the entire order flip on one layout. On the
	# other it finishes while the card is still being turned over.
	tuning._sliders.reveal.value = 500
	tuning._sliders.order_reveal_ms.value = 60 if dims.x == 1600 else 780
	var pos := visible_point(screen.order_tops[1].mesh)
	mouse(pos,false,true)
	for i in 120:
		await process_frame
		if view.visible and view._amount > 0.15: break
	check(view.visible and view._amount > 0.0 and view._amount < 1.0,"Click during local reveal")
	var local_art = load(Prints.face(0,"Mobilize"))
	var prev: float = view._amount
	for i in 90:
		if i in [0,1,2]:
			mouse(pos,true)
			mouse(pos,false)
		await process_frame
		check(view.visible and not view._leaving and view._amount >= prev,"Local reveal remains continuous")
		check(view._stage.stock.get_active_material(0).get_shader_parameter("print_art") == local_art,"Only approved local art through redraw")
		prev = view._amount
		if i > 3 and not screen.resolving_motion and view._amount >= 1.0: break
	check(state.phase == "move" and pile.size() == 1 and pile.front().seat == 1,"Exactly one legal order resolved")
	# Keep the pointer stationary across the change of ownership.
	screen.rules.finish_order()
	screen.render()
	await process_frame
	var rival = screen.order_tops[1].mesh
	var rival_at := visible_point(rival)
	for side in 2:
		check(rival.get_active_material(side).get_shader_parameter("print_art") == load(Prints.back(1)),"Rival print hidden on both sides")
	mouse(rival_at,false,true)
	for i in 60:
		if i < 2:
			mouse(rival_at,true)
			mouse(rival_at,false)
		await process_frame
		check(not view.visible,"No rival preview on hover, click or handoff")
	check(pile.size() == 1 and state.active == 1,"Clicking the rival order does not spend it")
	tuning._sliders.order_reveal_ms.value = tuning.Feel.MOTION.order_reveal_ms
	app.queue_free()
	await process_frame
	await process_frame
