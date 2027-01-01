extends SceneTree

const Lab = preload("res://map_lab/map_lab.tscn")
const Motion = preload("res://game_motion.gd")
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, message: String) -> void:
	if ok: return
	failures += 1
	printerr("FAIL: ", message)

func _run() -> void:
	root.size = Vector2i(1600,900)
	root.content_scale_size = root.size
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	var screen = app.map_screen
	screen.pending_ai = true
	Motion.preview["animations"] = true
	var state = screen.rules.state
	for stack in state.board.stacks: stack.clear()
	state.phase = "resolve"
	state.active = 0
	var pile: Array = state.board.stacks[0]
	pile.append({"action":"Produce","at":0,"seat":1})
	pile.append({"action":"Mobilize","at":0,"seat":0})
	state.board.stacks[1].append({"action":"Shop","at":1,"seat":0})
	screen.render()
	var start: Transform3D = screen.order_tops[0].mesh.global_transform
	screen._reveal_order(0)
	var card: MeshInstance3D = screen.active_order.card
	screen._reveal_order(0)
	await create_timer(0.22).timeout
	check(screen.resolving_motion and pile.size() == 2, "Double click cannot pop an order while flipping")
	check(card.global_position.y > start.origin.y and absf(card.global_basis.y.y) < 0.6, "Top order lifts and turns")
	check(is_equal_approx(card.global_position.x,start.origin.x) and is_equal_approx(card.global_position.z,start.origin.z), "No travel toward screen center")
	await create_timer(0.32).timeout
	check(state.phase == "move" and pile.size() == 1, "Revealed one order")
	var glow := card.get_node("SelectionFX")
	screen.render()
	check(card.global_transform.is_equal_approx(start), "Print returns to its own slanted slot")
	check(card == screen.active_order.card and glow == card.get_node("SelectionFX") and glow.visible, "Same print and glow through redraw")
	var hit = screen._front_card(screen.table.cam.unproject_position(card.global_position))
	check(hit != null and hit.card == card and not hit.has_meta("mirage") and not screen.order_tops.has(0), "Covered order stays concealed")
	if "--capture" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.playtest/order-active.png"))
	screen.rules.finish_order()
	screen.render()
	check(screen.active_order.site == -1 and screen.order_tops.has(0), "Only action completion uncovers the next order")
	var wind = screen.hover_preview.view.wind
	check(screen.order_tops[0].mesh.visible and not screen.resolving_motion,"Dissolving print does not block the next action")
	check(card.material_override != null and card.global_transform.is_equal_approx(start),"Spent order erodes in place")
	await create_timer(0.24).timeout
	check(is_instance_valid(card) and card.material_override.get_shader_parameter("order_loss") > 0.1,"Erosion advances")
	check(is_equal_approx(card.get_node("ContactShadow").get_instance_shader_parameter("order_loss"),card.material_override.get_shader_parameter("order_loss")),"Order and contact erode together")
	if "--capture" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.playtest/order-eroding.png"))
	var before_water: int = state.players[1].water
	var water = screen.tabletop.bowls[1].pile
	screen._reveal_order(0)
	check(not card.visible,"Same-pile reveal releases remaining print before lifting the next card")
	await create_timer(0.54).timeout
	check(not is_instance_valid(card) and not wind.gusts.is_empty(),"Grains linger through the next reveal after the card is gone")
	check(screen.active_order.site == 0 and screen.resolving_motion and pile.is_empty(), "Rival Produce stays through payment")
	check(water.target == state.players[1].water and water.target > before_water,"Produce starts drops for the authoritative amount")
	check(not water.resting,"Rival water wakes during Produce")
	await create_timer(1.5).timeout
	check(screen.tabletop.bowls[1].pile == water and water.coins.size() == state.players[1].water,"Produce preserves the pile through the redraw")
	check(screen.active_order.site == -1 and pile.is_empty(), "Rival Produce clears after payment")
	Motion.preview["animations"] = false
	for unit in screen.rules.at(0,1): unit.at = 3
	await screen._reveal_order(1)
	screen.render()
	check(state.phase == "shop" and state.order.at == 3 and screen.active_order.site == 1, "Lost forward Shop still marks the original site")
	if not failures: print("PASS: in-place order flip, occlusion, continuous glow, rival Produce and Shop")
	quit(1 if failures else 0)
