extends SceneTree
const Table = preload("res://table.tscn")
const Rules = preload("res://shop_rules.gd")
var failures := 0
var inspections := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, note: String) -> void:
	print("PASS " if ok else "FAIL ",note)
	if not ok: failures += 1

func move(table, point: Vector2, missing_release: bool = false) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	if is_instance_valid(table.held) and not missing_release:
		event.button_mask = MOUSE_BUTTON_MASK_LEFT
	table._input(event)

func lowest_corner_during(card: MeshInstance3D, seconds: float) -> float:
	var timer := create_timer(seconds)
	var bounds := card.get_aabb()
	var minimum := INF
	while timer.time_left>0.0:
		await process_frame
		for corner in 8:
			minimum = minf(minimum,card.to_global(bounds.get_endpoint(corner)).y)
	return minimum

func run() -> void:
	var table = Table.instantiate()
	root.add_child(table)
	var rules := Rules.new()
	rules.setup(false,false,73)
	var state := rules.snapshot()
	var id: String = state.offers[0].id
	table.show_state(state)
	table.inspect_offer.connect(func(_id): inspections += 1)
	var card: Node3D = table.faces[id]
	var home: Transform3D = card.global_transform
	var center: Vector2 = table.cam.unproject_position(home.origin)
	Input.warp_mouse(center)
	move(table,center)
	await create_timer(.34).timeout
	check(card.global_position.y > home.origin.y+.08,"hover lifts the printed card")
	check(card.global_basis.y.dot(table.cam.global_basis.z)>.998,"hover turns the print toward the camera")
	var centered_hover := card.global_transform
	check(Vector2(centered_hover.origin.x,centered_hover.origin.z).is_equal_approx(Vector2(home.origin.x,home.origin.z)),"hover lifts about the card's own center above its slot")
	move(table,Vector2(1,1))
	await create_timer(.28).timeout
	check(card.global_transform.is_equal_approx(home),"moving off settles exactly into the slot")
	var bottom: Vector2 = table.cam.unproject_position(home * Vector3(0,table.CARD_THICKNESS*.5,table.FACE_SIZE.y*.5-.035))
	move(table,bottom)
	await create_timer(.40).timeout
	check(table.hovered_card==card and card.global_transform.is_equal_approx(centered_hover),"entering at the lower edge produces the same steady pose as entering at the center")
	move(table,bottom+Vector2(0,32))
	await create_timer(.35).timeout
	check(card.global_transform.is_equal_approx(home),"leaving the lower edge returns the whole card to its slot")
	for side in [-1,1]:
		var edge: Vector2 = table.cam.unproject_position(home * Vector3(side*(table.FACE_SIZE.x*.5-.035),table.CARD_THICKNESS*.5,0))
		move(table,edge)
		await create_timer(.34).timeout
		check(table.hovered_card==card and card.global_transform.is_equal_approx(centered_hover),"hover pose stays centered at side edge %d" % side)
		move(table,Vector2(1,1))
		await create_timer(.28).timeout
	table._start_hold(card,center,id)
	check(card.global_basis.is_equal_approx(home.basis),"press does not snap to a fixed tilt")
	table._release(center)
	check(inspections==1,"click inspects")
	await create_timer(.42).timeout
	table._start_hold(card,center,id)
	move(table,center+Vector2(44,0))
	table._process(.016)
	check(card.global_basis!=home.basis,"motion creates a legible tilt")
	var anchor_screen: Vector2 = table.cam.unproject_position(card.to_global(table.anchor))
	check(anchor_screen.distance_to(center+Vector2(44,0))<.15,"tilt keeps the grabbed point pinned")
	var right_lean: float = table.lean.x
	for step in 24: table._process(.016)
	for step in 20:
		move(table,table.mouse+Vector2(3,0))
		table._process(.016)
	check(card.global_basis.z.dot(table.cam.global_basis.x)<-.015,"right drag visibly tips the top right")
	right_lean = table.lean.x
	move(table,center-Vector2(44,0))
	for step in 5: table._process(.016)
	check(right_lean > 0.0 and table.lean.x < 0.0,"an abrupt reversal changes lean direction")
	for step in 20:
		move(table,table.mouse-Vector2(3,0))
		table._process(.016)
	check(card.global_basis.z.dot(table.cam.global_basis.x)>.015,"left drag visibly tips the top left")
	for step in 26: table._process(.016)
	check(card.global_basis.y.dot(table.cam.global_basis.z)>.998,"stationary held card damps toward the camera")
	move(table,center)
	table._release(center)
	check(inspections==1,"a drag back to the origin still does not inspect")
	await create_timer(1.0).timeout
	check(table.hovered_card==card and card.global_basis.y.dot(table.cam.global_basis.z)>.998,"release over the slot hovers again under a stationary pointer")
	move(table,Vector2(1,1))
	await create_timer(.28).timeout
	check(card.global_transform.is_equal_approx(home),"release has an exact terminal pose")
	# Sample a real return tween before it has a chance to advance on its own.
	table._start_hold(card,center,id)
	var drop: Vector2 = table.cam.unproject_position(Vector3(0,table.REST,-4))
	move(table,drop)
	for step in 36: table._process(.016)
	table._release(drop)
	var lifted_position := card.global_position
	var return_motion: Tween = card.get_meta("table_motion")
	return_motion.pause()
	return_motion.custom_step(.15)
	check(card.global_position.distance_to(lifted_position)>.05,"release begins a visible glide toward the slot")
	check(card.global_position.y>lifted_position.y-.09,"card initially glides without dropping sharply")
	return_motion.custom_step(.84)
	check(card.global_transform.is_equal_approx(home),"floating return finishes at the exact position and angle")
	for offer_id in [id,"drifter","harvester"]:
		var offer_card: Node3D = table.faces[offer_id]
		var offer_home: Transform3D = offer_card.global_transform
		var point: Vector2 = table.cam.unproject_position(offer_home.origin)
		table._start_hold(offer_card,point,offer_id)
		move(table,point+Vector2(64,28))
		table._process(.08)
		move(table,point+Vector2(72,31),true)
		check(table.held==null,"missing mouse-up cancels "+offer_id)
		await create_timer(.70).timeout
		check(offer_card.global_transform.is_equal_approx(offer_home),"cancelled "+offer_id+" returns to its slot")
	# Follow a hovered supply card through release, checking its underside on every frame.
	var stacked: MeshInstance3D = table.faces["drifter"]
	var slot := stacked.global_transform
	var rest_bottom: float = slot.origin.y-table.CARD_THICKNESS*.5
	var slot_point: Vector2 = table.cam.unproject_position(slot.origin)
	table.tuning.hover = 0.0
	move(table,slot_point)
	await create_timer(.32).timeout
	check(table.hovered_card==stacked and table._press(slot_point),"press picks up the hovered supply card")
	move(table,slot_point+Vector2(0,12))
	table._process(.06)
	table._release(slot_point+Vector2(0,12))
	var minimum := await lowest_corner_during(stacked,1.10)
	check(minimum>=rest_bottom-.0001,"tilted supply card keeps its underside above its slot throughout return")
	move(table,slot_point)
	await create_timer(.32).timeout
	move(table,Vector2(1,1))
	minimum = await lowest_corner_during(stacked,.35)
	check(minimum>=rest_bottom-.0001,"lower edge clears the stack while hover rotates back to flat")
	check(stacked.global_transform.is_equal_approx(slot),"leaving the returned supply card puts it flat on the stack")
	state.players[0].caravan = {"Smithy":1}
	table.show_state(state)
	var support: Node3D
	for pick in table.picks:
		if pick.get("name","")=="Smithy": support = pick.node
	var support_home := support.global_transform
	var support_point: Vector2 = table.cam.unproject_position(support_home.origin)
	move(table,support_point)
	await create_timer(.34).timeout
	check(support.global_position.y>support_home.origin.y+.1,"Caravan card lifts on hover")
	var held_point: Vector2 = table.cam.unproject_position(support.global_position)
	check(table._press(held_point) and table.held == support,"lifted Caravan face is the click target")
	check(Vector3(support.get_meta("home")).is_equal_approx(support_home.origin),"grabbing a tilted Caravan card preserves its slot")
	table._cancel()
	move(table,Vector2(1,1))
	await create_timer(.42).timeout
	check(support.global_transform.is_equal_approx(support_home),"Caravan card settles at its original height and angle")
	move(table,support_point)
	await create_timer(.34).timeout
	check(support.global_position.y>support_home.origin.y+.1,"support re-arms after the pointer leaves and re-enters")
	table.set_modal_blocked(true)
	move(table,support_point)
	await create_timer(.34).timeout
	check(support.global_transform.is_equal_approx(support_home),"a modal lowers the card and blocks hover underneath")
	table.set_modal_blocked(false)
	await create_timer(.28).timeout
	check(table.hovered_card==support and support.global_position.y>support_home.origin.y+.1,"closing the modal restores hover under a stationary mouse")
	move(table,support_point)
	await create_timer(.35).timeout
	var lift_point: Vector2 = table.cam.unproject_position(support.global_position)
	check(table._press(lift_point),"can grab Caravan card a second time")
	move(table,lift_point+Vector2(78,-80))
	table._process(.10)
	root.mouse_exited.emit()
	await create_timer(.72).timeout
	check(table.held==null and support.global_transform.is_equal_approx(support_home),"leaving the window while dragging returns a Caravan card")
	state.turn = 0
	table.show_state(state)
	for pick in table.picks:
		if pick.get("name","")=="Smithy": support = pick.node
	support_home = support.global_transform
	support_point = table.cam.unproject_position(support_home.origin)
	check(table._press(support_point),"can pick up a support for a discard drop")
	var discard_point: Vector2 = table.cam.unproject_position(table._discard_pos())
	move(table,discard_point)
	table._process(.16)
	table._release(discard_point)
	await create_timer(.85).timeout
	check(support.global_transform.is_equal_approx(support_home),"a declined discard drop still returns the card")
	var next := state.duplicate(true)
	next.round = 2
	for offer in next.offers:
		if offer.source=="display": offer.side = true
	await table.play_action(state,next,{"ok":true,"kind":"pass"})
	card = table.faces[id]
	home = card.global_transform
	check(home.basis.x.is_equal_approx(Vector3.FORWARD),"round-two last-chance offer rests sideways")
	# Match the visible failure: an upright, camera-facing card at slot height.
	card.global_basis = Basis(table._camera_face())
	var clipped := card.to_global(Vector3(0,table.CARD_THICKNESS*.5,table.FACE_SIZE.y*.5))
	check(clipped.y<table.TABLE_TOP,"camera-facing card at slot height intersects the rug")
	await create_timer(.05).timeout
	check(card.global_transform.is_equal_approx(home),"idle shop restores the entire clipped pose")
	center = table.cam.unproject_position(home.origin)
	check(table._press(center),"sideways market card can be grabbed after the round changes")
	move(table,drop)
	table._process(.10)
	table._release(drop)
	await create_timer(.78).timeout
	check(card.global_transform.is_equal_approx(home),"sideways market card returns flat after leaving the rug")
	table.queue_free()
	await process_frame
	quit(failures)
