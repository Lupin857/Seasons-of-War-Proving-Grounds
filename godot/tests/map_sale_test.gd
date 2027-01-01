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

func drag(id: int, end: Vector2, capture := false) -> void:
	var start: Vector2 = screen.unit_visuals[id].rect.get_center()
	mouse(start,false,true)
	await create_timer(0.18).timeout
	mouse(start,true)
	mouse(start+Vector2.UP*20,true,true)
	await process_frame
	mouse(end,true,true)
	await create_timer(screen.hover_preview.tuning.shop.tray_drag_ms * 0.001 + 0.10).timeout
	check(root.gui_is_dragging() and root.gui_get_drag_data().get("id")==id,"Pick up correct base or recovery unit")
	if capture and "--capture" in OS.get_cmdline_user_args() and DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.playtest/Oasis-sale.png"))
	mouse(end,false)
	var timing: Dictionary = screen.hover_preview.tuning.shop
	await create_timer((timing.tray_drag_ms + timing.deck_return + timing.tray_return_ms) * 0.001 + 0.25).timeout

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
	var r = screen.rules
	var st = r.state
	var market = st.market
	st.active = 0
	var player: Dictionary = st.players[0]
	var fresh = r.add_unit(0,market.unit_decks[0].pop_front(),3)
	var wounded = r.add_unit(0,market.unit_decks[1].pop_front(),3)
	st.board.remove_unit(0,wounded,st.board.Removal.BATTLE)
	var budget: int = player.water
	var initial = market.unit_decks.duplicate(true)
	check(not r.sell(fresh.id,1) and market.unit_decks==initial and player.water==budget and fresh in player.units,"No sale during planning")
	st.phase="resolve"
	for stack in st.board.stacks: stack.clear()
	st.board.stacks[3].append({"action":"Shop","seat":0,"at":3})
	st.board.stacks[4].append({"action":"Shop","seat":1,"at":4})
	check(r.reveal(3),"Open base Shop")
	screen.render()
	var timing: Dictionary = screen.hover_preview.tuning.shop
	await create_timer(timing.tray_enter * 0.001 + 0.10).timeout
	check(not r.sell(fresh.id,3),"Reject wrong deck in rules")
	check(not r.sell(player.units[0].id,1),"Drifters have no matching deck")
	await drag(fresh.id,Vector2(100,100))
	check(market.unit_decks==initial and player.water==budget and fresh in player.units,"Off-tray release returns unchanged")
	# The sale drag reopens the tray. Aim just inside the expanded deck's lower edge.
	var top: MeshInstance3D = screen.merchant.deck_tops[1]
	var corners: PackedVector2Array = screen.table._face_quad(top.global_transform)
	var near_edge := corners[2].lerp(corners[3],0.5) + Vector2.UP * 3
	screen._draw_units(2)
	await create_timer((timing.deal + timing.deal_stagger) * 0.001 + 0.10).timeout
	screen._draw_units(3)
	await create_timer((timing.deal + timing.retract) * 0.001 + 0.10).timeout
	await drag(fresh.id,near_edge,true)
	check(fresh not in player.units and player.water==budget+1 and market.unit_decks[0]==initial[0]+[fresh.name],"Fresh unit bottomed exactly once")
	check(not r.sell(fresh.id,1) and player.discard.is_empty(),"Cannot double sell and does not discard")
	check(screen.merchant.controls.position.is_zero_approx(),"Tray retracted to market row")
	await drag(wounded.id,screen.merchant._deck_rect(3).get_center())
	check(wounded not in player.recover and player.water==budget+2 and market.unit_decks[1].back()==wounded.name,"Sale over another deck still routes recovering unit to correct deck")
	check(market.unit_buys==2 and market.market_buys==1,"Selling does not spend purchase allowances")
	if failures==0: print("PASS: Shop-only sales, invalid deck return, fresh and recovery drags")
	quit(failures)
