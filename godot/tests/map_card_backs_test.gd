extends SceneTree

const Lab = preload("res://map_lab/map_lab.tscn")
const Backs = preload("res://map/card_backs.gd")
const Stock = preload("res://card_stock.gd")
const Motion = preload("res://game_motion.gd")
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func check_print(mesh: MeshInstance3D, surface: int, path: String, detail: String) -> void:
	var ink: ShaderMaterial = mesh.get_surface_override_material(surface)
	if not ResourceLoader.exists(path) or ink.get_shader_parameter("print_art") != load(path):
		failures += 1
		printerr("FAIL: ", detail)

func _run() -> void:
	Motion.preview["animations"] = false
	root.size = Vector2i(1600,900)
	root.content_scale_size = root.size
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	var screen = app.map_screen
	screen.pending_ai = true
	var state = screen.rules.state
	var categories := {"unit":Backs.UNIT,"gear":Backs.EQUIPMENT,"support":Backs.SUPPORT,"token":Backs.TOKEN}
	for card in state.cards.values():
		var expected: String = Backs.DRIFTER if card.name == "Drifter" else categories[card.kind]
		for pile in [false,true]:
			var mesh := Stock.make(card.art,pile)
			check_print(mesh,1,expected,"Reverse of " + card.name)
			mesh.free()
	for seat in 2:
		var drifter = screen.rules.add_unit(seat,"Drifter",3+seat)
		state.players[seat].gear.append(state.market.gear_names[0])
		screen.render()
		for side in 2:
			check_print(screen.unit_visuals[drifter.id].mesh,side,Backs.DRIFTER,"Public Drifter")
			check_print(screen.tabletop.latest_gear[seat].mesh,side,Backs.EQUIPMENT,"Face-down gear")
			check_print(screen.unit_visuals[screen.rules.at(seat,seat)[0].id].mesh,side,Backs.UNIT,"Hidden unit")
	screen.shop_lab.start(screen,2)
	var tray = screen.merchant
	var market = screen.rules.state.market
	for title in [market.gear_names[0],market.HARVESTER]:
		market.stock[0] = title
		screen.render()
		var sheets: Array = tray.deck_sheets[tray.SHARED_STOCK]
		for side in 2:
			check_print(sheets.back(),side,Backs.SUPPORT if title == market.HARVESTER else Backs.EQUIPMENT,"Visible top category")
			check_print(sheets.front(),side,Backs.SUPPORT,"Buried sheet independent of deck order")
			check_print(tray.deck_tops[1],side,Backs.UNIT,"Unit deck")
	screen.rules.state.active = 1
	screen.render()
	for entry in screen.hand_meshes[1]:
		for side in 2: check_print(entry.mesh,side,Backs.UNIT,"Rival hand")
	Motion.preview.clear()
	if failures == 0: print("PASS: Map card backs, inspector, private units and public stock category")
	quit(failures)
