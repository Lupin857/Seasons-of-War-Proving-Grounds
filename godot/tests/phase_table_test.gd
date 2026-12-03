extends SceneTree

const ShopRules = preload("res://shop_rules.gd")
const Shell = preload("res://phase_table.gd")
const Metrics = preload("res://table_card_metrics.gd")
var failures := 0

func _initialize():
	run.call_deferred()

func check(value: bool, description: String):
	print("PASS " if value else "FAIL ",description)
	if not value: failures+=1

func run():
	root.content_scale_mode=Window.CONTENT_SCALE_MODE_DISABLED
	root.size=Vector2i(360,640)
	var table=preload("res://table.tscn").instantiate()
	root.add_child(table)
	var rules=ShopRules.new()
	rules.setup(true,false,73)
	for player in rules.g.players:
		player.caravan={"Training Yard":1,"Smithy":1}
		player.owned={"Training Yard":1,"Smithy":1,"Veteran Soldier":1}
		player.roster.Offense={"Veteran Soldier":1}
	var state=rules.snapshot()
	state.merge({"phase":"mobilize","done":true,"view_seat":0,"active_attacker":0},true)
	table.show_state(state)
	var shell=Shell.new()
	root.add_child(shell)
	shell.setup(table,state,["You","Rival"],0,"Mobilize",[0,0])
	await process_frame
	var near: Control
	var far: Control
	for c in shell.compact_cards:
		if c.get_meta("seat")==0: near=c
		else: far=c
	var near_rest:=near.get_rect()
	var far_rest:=far.get_rect()
	check(is_equal_approx(near.get_node("Art").size.x,Metrics.width(root.size)),"compact Caravan keeps the shared print width")
	for t in [.25,.5,.75,1.0]:
		shell.set_caravan_fold(t)
		check(is_equal_approx(near.get_rect().end.y,near_rest.end.y) and near.position.y>near_rest.position.y,"near Caravan follows the lower edge at %.2f"%t)
		check(is_equal_approx(far.position.y,far_rest.position.y) and far.size.y<far_rest.size.y,"far Caravan stays at the upper edge at %.2f"%t)
		for seat in table.phase_seats:
			if seat.near:
				var expected: float=seat.home.z+(table.FACE_SIZE.y-table.FACE_SIZE.x*Metrics.CROP_RATIO)*t
				check(is_equal_approx(seat.node.position.z,expected),"native near mask follows fixed lower print edge")
			else: check(is_equal_approx(seat.node.position.z,seat.home.z),"native far mask crops upwards in place")
	shell.set_caravan_fold(0)
	check(near.get_rect().is_equal_approx(near_rest) and far.get_rect().is_equal_approx(far_rest),"returning to the Shop restores both complete footprints")
	check(shell.caravan_center(0,"Smithy")!=Vector2.INF,"battle notes can point to a specific printed Caravan support")
	var markets := ShopRules.new()
	markets.setup(false,false,80)
	var shop_state := markets.snapshot()
	table.show_state(shop_state)
	markets.act("pass")
	markets.act("pass")
	var packed := markets.snapshot()
	check(packed.done,"fixture closes after both players pass")
	var kept: Dictionary = packed.offers.filter(func(offer):return offer.source!="supply")[0]
	var returned: Node3D = table.faces[kept.id]
	table.busy = true
	await table._pack_market(shop_state,packed)
	check(table.cam.unproject_position(returned.global_position).x<0,"a retained offer leaves with its deck")
	var furthest := -INF
	for corner in 8:
		var projected: Vector2 = table.cam.unproject_position(table.rug.to_global(table.rug.mesh.get_aabb().get_endpoint(corner)))
		furthest = maxf(furthest,projected.x)
	check(furthest<0,"the rolled carpet clears the actual left edge of the viewport")
	table.show_state(shop_state)
	check(table.rug.visible and is_equal_approx(table.rug.position.x,-2.82),"a new Shop restores the rug to its normal anchor")
	shop_state.phase="battle"
	table.show_state(shop_state)
	check(not table.market.visible and not table.rug.visible,"Battle never re-mounts the market or carpet even with a stale Shop flag")
	shell.queue_free()
	table.queue_free()
	await process_frame
	quit(failures)
