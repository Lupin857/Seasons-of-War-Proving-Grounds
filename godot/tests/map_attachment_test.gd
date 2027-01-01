extends "res://tests/map_formation_battle_test.gd"

const Stack = preload("res://map/attachment_stack.gd")

func check_stagger(owner: MeshInstance3D, sheet: MeshInstance3D, depth: int, left: float, up: float) -> void:
	var offset := owner.to_local(sheet.global_position)
	var step := Vector3(-left * Stack.Layout.Stock.FACE_SIZE.x,-Stack.PITCH,-up * Stack.Layout.Stock.FACE_SIZE.y)
	check(sheet.global_basis.is_equal_approx(owner.global_basis),"Parallel sheets follow the owner")
	check(offset.distance_to(step*depth)<0.0001,"Each attachment steps evenly up and left")

# Step only tweens created by this release. This checks duration without
# depending on the renderer's frame rate or changing the game's clock.
func check_return_timing(view, item: Dictionary, bench: bool) -> void:
	var tuning = screen.hover_preview.tuning
	var key := "attachment_bench_ms" if bench else "attachment_cancel_ms"
	var slider: HSlider = tuning._sliders[key]
	var saved := slider.value
	slider.value = 1200.
	check(tuning.battle[key]==1200. and not slider.tooltip_text.is_empty(),"Live control "+key)
	for i in 4: await process_frame
	var point: Vector2 = screen.table.cam.unproject_position(item.card.global_transform * Vector3(0,0,-Stack.Layout.Stock.FACE_SIZE.y*0.45))
	mouse(point,false)
	mouse(point,true,true)
	if not check(view.inserting,"Lift attached card for "+key): return
	for i in 180:
		if not view.inserting: break
		await process_frame
	var before := get_processed_tweens()
	var destination: Vector2 = view._row_anchor(true) if bench else Vector2(5,5)
	mouse(destination,true)
	mouse(destination,false,true)
	var created := get_processed_tweens().filter(func(t): return t not in before)
	for t in created:
		if t.is_valid(): t.custom_step(.95)
	if bench:
		check(item.source == -1 and item.card.has_meta("returning_to_slot"),"Bench return uses its own duration")
	else:
		check(item.source == 0 and view.inserting and not view.can_lock_formation(),"Canceled removal keeps the unit and finishes retucking")
	for t in created:
		if t.is_valid(): t.custom_step(.26)
	check(not view.inserting and not item.card.has_meta("returning_to_slot"),"Return ends at selected time")
	check(item.card.global_transform.is_equal_approx(item.card.get_meta("slot_pose")),"Return ends at destination")
	slider.value = saved
	for i in 3: await process_frame

func run() -> void:
	Motion.preview["animations"] = false
	await stage(Vector2i(1600,900))
	screen.rules.state.players[0].gear.append("Battle Axe")
	screen.rules.state.players[0].gear.append("Heirloom Blade")
	screen.rules.state.players[0].sh = 2
	ring()
	await process_frame
	await process_frame
	var formation = screen.confirmation.formation
	var unit: MeshInstance3D = formation.units[formation.model.deck.front().map_id].card
	var scale := unit.global_basis.get_scale()
	var stock: Vector3 = screen.board.stock_scale()
	check(scale.is_equal_approx(stock) and unit.global_position.y > 1.,"Formation brings physical stock toward the lens")
	for back in formation.rival.values():
		check(back.global_basis.get_scale().is_equal_approx(stock),"Rival deck uses standard physical dimensions")
	for extra in formation.extras:
		check(not extra.hit.has_meta("mirage"),"Loose sheets skip Mirage")
		check(extra.card.global_basis.get_scale().is_equal_approx(scale),"Loose attachments use formation size")
	check(not formation.units[formation.model.deck.front().map_id].hit.has_meta("mirage"),"Fully visible fighters skip Mirage")
	check(formation.extras.filter(func(r): return r.title == "sh").size() == 2,"Duplicate tokens have separate prints")
	var tuning = screen.hover_preview.tuning
	for facing in [0,100,65]:
		tuning.camera.hand_face = facing
		tuning.hand_changed.emit()
		var incline := Vector3.UP.angle_to(unit.global_basis.y)
		check(is_equal_approx(incline,Vector3.UP.angle_to(screen.table.cam.global_basis.z)*facing*0.01),"Formation follows camera facing")
		for record in formation.units.values()+formation.extras:
			var card: MeshInstance3D = record.card
			check(card.global_position.y-screen.table._low_edge_depth(card.global_basis)>Stack.Layout.CONTACT_Y,"Inclined print clears the table")
			check(screen._front_card(screen.table.cam.unproject_position(card.global_position)) == record.hit,"Fanned print remains pickable")
	for title in ["arm","Battle Axe","sh","sh"]:
		Motion.preview["animations"] = false
		tuning.camera.hand_face = 0 if title == "arm" else 100 if title == "Battle Axe" else 65
		tuning.hand_changed.emit()
		await process_frame
		Motion.preview["animations"] = true
		var loose = formation.extras.filter(func(r): return r.source == -1 and r.title == title).front()
		var from: Vector2 = loose.hit.get_global_rect().get_center()
		var to: Vector2 = formation.slots.front().get_center()
		mouse(from,false)
		mouse(from,true,true)
		if title == "sh" and formation.model.available(title) == 2:
			var others: Array = formation.extras.filter(func(r): return r.title == "sh" and r.card != loose.card)
			check(others.size() == 1 and others.front().card.is_visible_in_tree(),"Second shield stays in hand during pickup")
		mouse(to,true)
		await process_frame
		await process_frame
		mouse(to,false,true)
		check(formation.inserting and not formation.can_lock_formation(),"Bell cannot interrupt insertion")
		var crossed_edge := false
		var entered := false
		var width := Stack.Layout.Stock.FACE_SIZE.x
		var base: Transform3D = formation.poses[0]
		for frame in 240:
			if not formation.inserting: break
			await process_frame
			var relative := unit.to_local(loose.card.global_position)
			check(_separated(unit.global_transform,loose.card.global_transform),"Inserting attachment clears the unit")
			for other in formation.extras:
				if other.source == 0 and other.card != loose.card:
					check(_separated(other.card.global_transform,loose.card.global_transform),"Sliding sheet clears "+other.title+" at "+str(frame))
			if absf(relative.x) >= width*0.98:
				crossed_edge = true
				check(absf(relative.z) < Stack.Layout.Stock.FACE_SIZE.y,"No full length dip")
			if relative.y < 0.0 and absf(relative.x) < width*0.85:
				check(crossed_edge,"Card changes sides beyond the side edge")
				entered = true
		check(unit.global_transform.is_equal_approx(base),"Owner settles after insertion")
		check(crossed_edge and entered and not formation.inserting,"Attachment continuously slides beneath its owner")
		check(loose.card.global_transform.is_equal_approx(loose.card.get_meta("slot_pose")), "Attachment settles completely")
		await process_frame
	# Flick the second shield away and back faster than the pickup. The
	# command should be applied once, after clearing the previous stack.
	for destination in [1,0]:
		var selected: Dictionary = formation.extras.filter(func(r): return r.title == "sh" and r.source != destination).back()
		var source: MeshInstance3D = formation.units[selected.owner_id].card
		var start: Vector2 = screen.table.cam.unproject_position(selected.card.global_transform * Vector3(0,0,-Stack.Layout.Stock.FACE_SIZE.y*0.45))
		var end: Vector2 = formation.slots[destination].get_center()
		mouse(start,false)
		mouse(start,true,true)
		mouse(end,true)
		mouse(end,false,true)
		var pulled_clear := false
		for frame in 200:
			if not formation.inserting: break
			await process_frame
			if absf(source.to_local(selected.card.global_position).x) >= Stack.Layout.Stock.FACE_SIZE.x*0.98: pulled_clear = true
		check(pulled_clear and selected.source == destination,"Fast transfer clears the old unit and places one copy")
	var shield: Dictionary = formation.extras.filter(func(r): return r.title == "sh" and r.source == 0).back()
	await check_return_timing(formation,shield,false)
	await check_return_timing(formation,shield,true)
	Motion.preview["animations"] = false
	var bench_point: Vector2 = screen.table.cam.unproject_position(shield.card.global_position)
	mouse(bench_point,false)
	mouse(bench_point,true,true)
	mouse(formation.slots.front().get_center(),true)
	mouse(formation.slots.front().get_center(),false,true)
	await process_frame
	check(shield.source == 0 and not formation.inserting,"Reduced motion reattaches instantly")
	var tucked: Array = formation.extras.filter(func(r): return r.source == 0)
	check(tucked.size() == 4,"Four individual attachments belong to the vanguard")
	for item in tucked:
		var print_mesh: MeshInstance3D = item.card
		check(print_mesh.global_basis.get_scale().is_equal_approx(unit.global_basis.get_scale()),"Tucked sheets retain the unit's dimensions")
		check(-unit.to_local(print_mesh.global_position).y >= Stack.Layout.TileStock.CARD_THICKNESS,"No stock intersection")
		check(item.hit.has_meta("mirage"),"Tucked sheet has a Mirage preview")
		check(not screen.hover_preview._may_tilt(print_mesh),"Hover cannot tilt a tucked print through its owner")
		var exposed: Vector2 = screen.table.cam.unproject_position(print_mesh.global_transform * Vector3(0,0,-Stack.Layout.Stock.FACE_SIZE.y*0.45))
		check(screen._front_card(exposed) == item.hit,"Printed title is independently targetable")
	# Opening a hand must not push its other row sideways. Crossing onto
	# an attached title should preview it without retracting its owner.
	var middle: MeshInstance3D = formation.units[formation.model.deck[1].map_id].card
	var middle_at := middle.global_position
	var spare: Dictionary = formation.extras.filter(func(r): return r.source < 0).front()
	var loose_at: Vector3 = spare.card.global_position
	mouse(formation.slots.front().get_center()+Vector2.RIGHT*3,false)
	await process_frame
	await process_frame
	check(screen.hover_preview.candidate == null and screen.hover_preview.current == null,"No Mirage on a full unit face")
	check(middle.global_position.x < middle_at.x,"Unit hover spreads the upper row")
	check(spare.card.global_position.is_equal_approx(loose_at),"Lower row stays still on unit hover")
	var lifted := unit.global_position
	var attached: Dictionary = tucked.back()
	var title_at: Vector2 = screen.table.cam.unproject_position(attached.card.global_transform * Vector3(0,0,-Stack.Layout.Stock.FACE_SIZE.y*0.45))
	mouse(title_at,false)
	await process_frame
	await process_frame
	check(screen.hover_preview.candidate == attached.hit,"Exposed title starts Mirage")
	check(unit.global_position.is_equal_approx(lifted),"Owner stays still when crossing into a tucked title")
	mouse(Vector2(5,5),false)
	await process_frame
	await process_frame
	tuning.battle.attachment_left = 8.0
	tuning.battle.attachment_up = 17.0
	tuning.battle_changed.emit()
	for item in tucked: check_stagger(unit,item.card,item.depth,0.08,0.17)
	ring()
	await process_frame
	await process_frame
	var battle = screen.confirmation.playback
	for i in battle.frames.size():
		battle._seek(i,false)
		var side: Dictionary = battle.frames[i].snap[0]
		var fighter = side.charge if side.charge else side.deck.front()
		var owner: MeshInstance3D = battle.meshes[fighter.uid]
		for title in ["Battle Axe","arm","sh","sh/1"]:
			var key := "%s/%s" % [fighter.uid,title]
			if check(battle.attached.has(key),"Replay carries the attachment"):
				var card: MeshInstance3D = battle.attached[key]
				check(card.get_parent() == owner and card.visible,"Print rides on its fighter")
				check_stagger(owner,card,card.get_meta("depth"),0.08,0.17)
		if side.charge: break
	Motion.preview.clear()
	if failures == 0: print("PASS: formation stock, upper-left stagger, hover, title hits, replay")
	quit(failures)

func _separated(a: Transform3D,b: Transform3D) -> bool:
	var size := preload("res://card_stock.gd").FACE_SIZE
	var half := Vector3(size.x,preload("res://map/tile_stock.gd").CARD_THICKNESS,size.y) * 0.5
	var axes := [a.basis.x,a.basis.y,a.basis.z,b.basis.x,b.basis.y,b.basis.z]
	for i in 3:
		for j in 3: axes.append(a.basis[i].cross(b.basis[j]))
	for axis: Vector3 in axes:
		if axis.length_squared() < 0.000001: continue
		var n := axis.normalized()
		var radii := (a.basis.transposed()*n).abs() + (b.basis.transposed()*n).abs()
		if absf((a.origin-b.origin).dot(n)) >= radii.dot(half) - 0.0001: return true
	return false
