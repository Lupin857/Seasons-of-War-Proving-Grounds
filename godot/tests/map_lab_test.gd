extends SceneTree

const Lab = preload("res://map_lab/map_lab.tscn")
const Motion = preload("res://game_motion.gd")
const Inspector = preload("res://card_inspector.gd")
var failures := 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: ", message)

func _initialize():
	call_deferred("_run")

func _run():
	Motion.preview["animations"] = false
	root.size = Vector2i(1440, 810)
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	root.content_scale_size = Vector2i(1440, 810)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	await process_frame
	var screen = app.map_screen
	screen.render()
	screen.pending_ai = true
	check(screen.get_script() == preload("res://map_screen.gd"), "Lab runs the actual Map screen")
	check(screen.on_map and screen.fixture, "Desktop fixture uses the tabletop at %s (preset %s)" % [screen.rendered_size, screen.fixture])
	var art = screen.tabletop.materials
	check(art.paper.resource_path.ends_with("/parchment.png") and art.wood.resource_path.ends_with("/walnut.png"), "Map loads its bundled tabletop")
	check(art.cloth.resource_path.ends_with("/blue-mat.png") and art.rival_cloth.resource_path.ends_with("/red-mat.png"), "Each seat uses its own mat")
	var game = screen.rules
	check(game.state.phase == "planning" and game.state.round_number == 2, "The lab starts in planning")
	check(screen.hand_meshes[0].size() == 4 and game.at(0, 0).size() == 3, "Seeded orders and units use real rosters")
	screen._inspect_battlefield(1)
	check(screen.inspect is Inspector, "Battlefields use the shared inspector")
	check(game.state.board.fields[1].art.contains("dec22") and "at most 2 units" in game.state.board.fields[1].effect, "The Ribs uses the December print and rule")
	screen._close_inspector()
	screen._unit_click(game.at(1, 1)[0], 1)
	check(not is_instance_valid(screen.board_fan), "The opposing army stays hidden")
	screen._unit_click(game.at(0, 0)[0], 0)
	check(is_instance_valid(screen.board_fan) and screen.board_fan.cards.size() == 3, "The player's stack uses the game pile fan")
	screen.render()
	var order = screen.hand_meshes[0][0]
	screen._inspect_order(order.action, order.mesh, 0)
	check(screen.inspect is Inspector, "Orders use the same inspector")
	screen._close_inspector()
	screen._drop(3, {"kind":"order", "action":"Produce"})
	for i in 60:
		if not screen.placing_order: break
		await process_frame
	check(game.state.active == 1 and game.state.board.stacks[3].size() == 1, "A drop spends an order and passes priority")
	check(game.place_order(1, "Produce", 4) and game.place_order(0, "Shop", 3) and game.place_order(1, "Produce", 4), "Complete planning")
	screen.render()
	check(game.state.phase == "resolve" and game.reveal(3), "Planning continues to resolution")
	screen.render()
	check(game.state.phase == "shop" and game.draw_units(0, 1) and game.draw_units(0, 1), "The same match continues to a playable shop")
	screen._reset_fixture(true)
	check(screen.rules != game and screen.rules.at(0, 0).size() == 5, "Restart creates a separate crowded match")
	if failures == 0: print("PASS: Map Lab runs the live Map screen, inspector, orders and market")
	quit(1 if failures else 0)
