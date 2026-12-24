extends SceneTree

const Shop = preload("res://shop.gd")
const Metrics = preload("res://table_card_metrics.gd")
var failures := 0

class TestShop extends Shop:
	func _restore() -> bool:
		versus_ai=false
		rules.setup(false,false,73)
		return true
	func _store() -> void:
		pass

func check(ok: bool,note: String) -> void:
	if not ok:
		failures+=1
		push_error(note)

func _initialize():
	run.call_deferred()

func touch(point: Vector2, down: bool):
	var event := InputEventScreenTouch.new()
	event.index=0
	event.position=point
	event.pressed=down
	root.push_input(event,true)

func drag(point: Vector2):
	var event := InputEventScreenDrag.new()
	event.index=0
	event.position=point
	root.push_input(event,true)

func run():
	root.size=Vector2i(360,640)
	var shop=TestShop.new()
	var board=preload("res://table.tscn").instantiate()
	board.name="Table"
	shop.add_child(board)
	root.add_child(shop)
	shop._leave_mode_picker()
	shop._open_saved_phase()
	await create_timer(2.8).timeout
	var market=shop.phone_shop
	check(is_instance_valid(market) and market.visible,"360×640 window displays compact Shop")
	if not is_instance_valid(market): quit(1); return
	check(market.offer_controls.size()==12,"All twelve cards remain on screen")
	for id in market.offer_controls:
		var card: Control=market.offer_controls[id]
		var rect=card.get_global_rect()
		check(rect.position.y>=market.seat_rects[1-market.viewer].end.y-1,"Card is below rival's bar")
		check(rect.end.y<=market.seat_rects[market.viewer].position.y,"Card is above home bar")
		check(is_equal_approx(card.get_node("Art").size.x,Metrics.width(market.size)),"Printed market width is shared")
		check(card.get_child_count()==1 and "Water" in card.accessibility_name,"Artwork has no added price badge and its accessible price remains")
	var drifter: Control=market.offer_controls.drifter
	var point=drifter.get_global_rect().get_center()
	touch(point,true)
	touch(point,false)
	await process_frame
	check(is_instance_valid(shop.inspector),"Touching an offer opens its inspector")
	shop._close_inspector()
	var before=shop.rules.g.turn
	touch(point,true)
	var end=market.seat_rects[market.viewer].get_center()
	drag(end)
	check(is_instance_valid(market.lifted),"Touch drag lifts full printed card")
	touch(end,false)
	await create_timer(1.6).timeout
	check(shop.rules.g.players[before].owned.get("Drifter",0)==1,"Drop on your row purchases the real offer")
	root.size=Vector2i(1100,720)
	await create_timer(.3).timeout
	check(not market.visible and shop.pass_button.visible and shop.table.stock.visible,"Widening restores the desktop table")
	root.size=Vector2i(360,640)
	await create_timer(.3).timeout
	check(market.visible and not shop.pass_button.visible,"Returning to phone size restores compact controls")
	if DisplayServer.get_name()!="headless" and not OS.get_cmdline_user_args().is_empty():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0])
	await shop._play("pass")
	await shop._play("pass")
	if shop.rules.g.get("phase","")!="mobilize": shop._begin_mobilize()
	check(not market.visible and shop.phase_shell.visible,"Mobilize takes over the same phone table")
	await shop._lock_deck()
	await shop._lock_deck()
	check(shop.rules.g.phase=="battle","Both submitted armies enter the phone battle")
	await shop._after_battle()
	check(market.visible and shop.rules.g.round==2 and not market.blocked,"The next Shop reopens for touch")
	point=market.offer_controls.drifter.get_global_rect().get_center()
	touch(point,true)
	drag(market.seat_rects[market.viewer].get_center())
	check(is_instance_valid(market.lifted),"The next Shop accepts another touch drag")
	touch(point,false)
	shop.queue_free()
	await process_frame
	print("Phone Shop checks: ",failures," failure(s)")
	quit(failures)
