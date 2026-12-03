extends SceneTree

var failures := 0
var inspected: String
var sold: String
var transfer: String

func _initialize() -> void:
	run.call_deferred()

func check(value: bool, message: String) -> void:
	if value: print("PASS ",message)
	else:
		printerr("FAIL ",message)
		failures += 1

func run() -> void:
	var table = preload("res://table.tscn").instantiate()
	root.add_child(table)
	var rules = preload("res://shop_rules.gd").new()
	rules.setup(false,false,42)
	var state = rules.snapshot()
	state.turn=0
	state.view_seat=0
	state.players[0].deck=["Slinger","Fencer","Slinger"]
	state.discard=["Drifter","Drifter","Slinger"]
	table.show_state(state)
	table.inspect_owned.connect(func(n): inspected=n)
	table.sell_card.connect(func(n): sold=n)
	table.transfer_card.connect(func(n,d): transfer=n+"/"+d)
	table._fan_open(0,"deck")
	var f=table.fan
	check(f.cards.size()==3,"duplicate cards occupy independent positions")
	check(not f.source_sheets.back().visible,"source sheets leave the pile during spread")
	var origin: Dictionary=table.contacts.entries.filter(func(entry): return entry.caster==table.stock_nodes["0deck"])[0]
	check(not origin.shadow.visible,"the vacated pile does not leave a table contact shadow")
	check(f.cards.all(func(card): return card.node.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_OFF),
		"the lifted fan does not cast long table shadows")

	check(f.cards[2].node.global_position.is_equal_approx(f.homes[2].origin),"top sheet starts at exact physical layer")
	var top: MeshInstance3D = f.cards[2].node
	var print: ShaderMaterial = top.get_surface_override_material(0)
	check(print.shader.code.contains("render_mode unshaded"),"the flying face is independent of tabletop light")
	check(print.render_priority>f.shade.render_priority,"the flying print is drawn over the pile backdrop")
	check(print.get_shader_parameter("print_art")==preload("res://card_stock.gd").source_art("Slinger"),
		"the flying face samples the original full-size print")
	check(not f.source_sheets.back().get_surface_override_material(0).shader.code.contains("render_mode unshaded"),
		"the resting pile still uses the tabletop print")

	f.active_motion.pause()
	f.active_motion.custom_step(.030)
	check(f.cards[2].node.global_position.y>f.homes[2].origin.y+.025,"the true top card lifts first")
	check(f.cards[1].node.global_transform.is_equal_approx(f.homes[1]) and f.cards[0].node.global_transform.is_equal_approx(f.homes[0]),"the layers below stay parked through the top card's first lift")
	f.active_motion.play()
	await create_timer(.62).timeout
	check(f.ready_for_input and f.shade.albedo_color.a>.66,"playtest backdrop settles")
	var overlap_shade: Variant = f.cards[0].node.get_instance_shader_parameter("fan_shadow_strength")
	var top_shade: Variant = f.cards[2].node.get_instance_shader_parameter("fan_shadow_strength")
	check(overlap_shade is Vector3 and overlap_shade.x>0,"the lower face receives a local overlap shadow")
	check(top_shade is Vector3 and top_shade==Vector3.ZERO,"the top face has no overlap shadow")

	var center: Vector2=f.poses[1].center
	var viewport_center=root.get_visible_rect().get_center()
	check(absf(center.x-viewport_center.x)<1 and absf(center.y-viewport_center.y)<80,"fan is centered in viewport")
	check(absf(rad_to_deg(f.poses[0].angle)+6)<.01 and absf(rad_to_deg(f.poses[2].angle)-6)<.01,"six-degree splay")
	var overlap: Vector2=(f.poses[1].center+f.poses[2].center)*.5
	var wanted: Node3D=f.cards[2].node
	table._press(overlap)
	check(table.held==wanted,"top card wins overlapping hit")
	table._release(overlap)
	check(inspected=="Slinger" and table.inspection_source("",inspected).node==wanted,"inspector retains the exact tapped copy")
	table.inspector_open=true
	var esc := InputEventKey.new()
	esc.keycode=KEY_ESCAPE
	esc.pressed=true
	table._input(esc)
	check(is_instance_valid(table.fan),"nested inspector owns Escape")
	table.inspector_open=false
	await create_timer(.3).timeout
	var old_nodes=f.cards.map(func(e): return e.node)
	table._press(f.poses[0].center)
	table.mouse=f.poses[2].center
	table._process(.016)
	table._cancel()
	check(f.cards.map(func(e): return e.node)==old_nodes,"cancel restores exact duplicate order")
	await create_timer(.3).timeout
	table._press(f.poses[1].center)
	table.mouse=f.poses[0].center
	table._process(.016)
	table._release(table.mouse)
	check(table.fan_orders.get("0/deck",[]).front()=="Fencer","drop commits the fan order")
	await create_timer(.3).timeout
	var src: Node3D=f.source_sheets.back()
	table._close_fan(true)
	check(not src.visible,"pile stays hidden during retraction")
	await create_timer(.66).timeout
	check(src.visible,"source layers restored at landing")
	check(origin.shadow.visible,"the returned pile restores its table contact shadow")
	table.fan_orders["0/deck"]=["Fencer","Slinger","Slinger"]
	table._fan_open(0,"deck")
	f=table.fan
	check(f.cards[0].name=="Fencer" and f.cards[0].node.global_transform.is_equal_approx(f.source_sheets[1].global_transform),
		"a saved fan order still starts each card at its own physical pile layer")
	table._close_fan()
	table._fan_open(-1,"discard")
	check(table.fan_cards.size()==3,"discard retains duplicate copies")
	table._close_fan()
	table._fan_open(0,"bought")
	check(table.fan.empty.text!="","empty pile keeps its caption and empty state")
	table._close_fan()
	rules.setup(true,false,42)
	state=rules.snapshot()
	state.turn=0
	state.view_seat=0
	state.players[0].roster.Offense={"Fencer":2}
	table.show_state(state)
	table._fan_open(0,"attack")
	check(table.fan_cards.size()==1,"Raid fan groups levels by unit")
	await create_timer(.6).timeout
	table._press(table.fan.poses[0].center)
	var target: Vector3=table._owner_pos(0,"defense")
	table._release(table.cam.unproject_position(target))
	check(transfer=="Fencer/Defense","drag to the other Raid stock requests a transfer")
	table._close_fan()
	table.queue_free()
	await process_frame
	quit(1 if failures else 0)
