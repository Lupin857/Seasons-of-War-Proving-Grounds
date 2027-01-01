extends SceneTree

# Exercise the real Map path, including the input and the return to recovery.
const Lab = preload("res://map_lab/map_lab.tscn")
const Motion = preload("res://game_motion.gd")
const Backs = preload("res://map/card_backs.gd")
const Rules = preload("res://map_rules.gd")
var screen
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> bool:
	if not ok:
		printerr("FAIL: ", message)
		failures += 1
	return ok

func mouse(at: Vector2, down: bool, button := false) -> void:
	var event: InputEventMouse
	if button:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = down
		event = click
	else:
		event = InputEventMouseMotion.new()
	event.position = at
	event.global_position = at
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	root.push_input(event, true)

func ring() -> void:
	var bell = screen.table_bell.button
	var point: Vector2 = bell.position + bell.ground * bell.center
	mouse(point, false)
	mouse(point, true, true)
	mouse(point, false, true)

func fight_from_bell() -> bool:
	if not check(screen.confirmation.label(screen) == "Fight" and screen.confirmation.available(screen, "Fight"), "Fight ready before click"):
		return false
	var state = screen.rules.state
	ring()
	# Hard spreads formation search across frames even with animations off.
	# Stop when playback is created so the entrance remains testable.
	var deadline := Time.get_ticks_msec() + 30000
	await process_frame
	if not check(state.phase == "battle" or (state.phase == "formation" and screen.resolving_motion),
			"Fight click accepted by the bell"):
		return false
	while state.phase == "formation" and screen.resolving_motion:
		if Time.get_ticks_msec() >= deadline:
			return check(false,"Timed out waiting for formation search")
		await process_frame
	var playback = screen.confirmation.playback
	return check(state.phase == "battle" and is_instance_valid(playback) and playback.has_method("exit_sources"),
		"Fight enters Map battle")

func stage(size: Vector2i) -> void:
	root.size = size
	root.content_scale_size = size
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	screen.pending_ai = true
	var state = screen.rules.state
	state.phase = "resolve"
	state.active = 0
	# Move both rival outposts into the center for three regular units per side.
	for unit in screen.rules.at(1, 2): unit.at = 1
	for stack in state.board.stacks: stack.clear()
	state.board.stacks[0].append({"seat":1, "action":"Produce", "at":0})
	state.board.stacks[1].append({"seat":0, "action":"Mobilize", "at":1})
	screen.render()
	await screen._reveal_order(1)
	var ids: Array = screen.rules.at(0, 0).map(func(u): return u.id)
	await screen._stage_move(ids)
	await process_frame
	await process_frame

func reorder(view) -> int:
	var row: Array = view.model.deck
	var first: int = row.front().map_id
	var last: int = row.back().map_id
	var slots: Dictionary = view.gather_sources()
	var start: Vector2 = screen.table.cam.unproject_position(slots[last].origin)
	var end: Vector2 = screen.table.cam.unproject_position(slots[first].origin)
	check(start.x < end.x, "First unit starts at right")
	mouse(start, false)
	mouse(start, true, true)
	for i in range(1, 13):
		mouse(start.lerp(end, i / 12.0), true)
		await process_frame
	check(not screen.confirmation.available(screen, "Fight"), "Cannot commit mid-drag")
	mouse(end, false, true)
	await process_frame
	check(view.model.deck.front().map_id == last, "Dragging leftmost to rightmost changes the vanguard")
	return last

func check_defeated_height(mesh: MeshInstance3D) -> void:
	var bounds: AABB = mesh.global_transform * mesh.get_aabb()
	var paper: float = preload("res://map_lab/layout.gd").PAPER_Y
	check(bounds.position.y >= paper - .0001, "Defeated stock above paper (bottom %.5f, paper %.5f)" % [bounds.position.y, paper])

func check_grave_contacts(view, snap: Array) -> void:
	if DisplayServer.get_name() == "headless": return
	# Toggle the entire stack. Even the second and third contact planes
	# used to project through the uppermost inverted card.
	var shadows: Array[MeshInstance3D] = []
	var centers: Array[Vector2i] = []
	for side in snap:
		if side.grave.is_empty(): continue
		for unit in side.grave:
			shadows.append(view.meshes[unit.uid].get_node("ContactShadow"))
		var top: MeshInstance3D = view.meshes[side.grave.back().uid]
		centers.append(Vector2i(screen.table.cam.unproject_position(top.global_position)))
	paused = true
	for frame in 4: await RenderingServer.frame_post_draw
	var shaded := root.get_texture().get_image()
	for shadow in shadows: shadow.hide()
	for frame in 4: await RenderingServer.frame_post_draw
	var plain := root.get_texture().get_image()
	for shadow in shadows: shadow.show()
	paused = false
	for center in centers:
		var patch := Rect2i(center - Vector2i(12,12), Vector2i(24,24))
		if not check(Rect2i(Vector2i.ZERO, plain.get_size()).encloses(patch), "Defeated pile on screen"): continue
		var stained := 0
		for y in range(patch.position.y, patch.end.y):
			for x in range(patch.position.x, patch.end.x):
				if plain.get_pixel(x,y).get_luminance() - shaded.get_pixel(x,y).get_luminance() > .02:
					stained += 1
		check(stained < 12, "Defeated pile contact darkened %d of 576 top pixels at %s" % [stained,center])

func inspect_frame(view, snap: Array) -> void:
	var slots: Dictionary = view.exit_sources()
	for seat in 2:
		var side: Dictionary = snap[seat]
		var direction := 1 if seat == 0 else -1
		for unit in side.deck:
			check(view.meshes[unit.uid].basis.y.y > 0, "All revealed cards face up")
		for unit in side.grave:
			check(view.meshes[unit.uid].basis.y.y < 0, "Defeated cards face down")
			check_defeated_height(view.meshes[unit.uid])
		if not side.grave.is_empty():
			var button = view.slot_faces[seat][2]
			var point: Vector2 = slots[side.grave.back().map_id].get_center()
			check(button._has_point(point-button.global_position),"Defeated pile remains pickable")
		if side.charge:
			check(view.meshes[side.charge.uid].basis.y.y > 0, "Charging card stays face up")
			var id: int = side.charge.map_id
			if not check(slots.has(id), "Charging unit has a projected slot"): continue
			var center: Vector2 = slots[id].get_center()
			check((center.y - screen.tabletop.field_y) * direction > 0, "Charging on own side")
			if not side.deck.is_empty():
				var deck: Rect2 = slots[side.deck.front().map_id]
				check((center.x - deck.get_center().x) * direction >= deck.size.x, "Revealed outside charge")
			if not side.grave.is_empty():
				var pile: Rect2 = slots[side.grave.back().map_id]
				check((pile.get_center().x - center.x) * direction >= pile.size.x, "Defeated opposite revealed")

func find_double_ko(view) -> int:
	for i in range(1, view.frames.size() - 1):
		var fight: Dictionary = view.frames[i]
		var after: Dictionary = view.frames[i+1]
		if fight.kind != "Fight" or after.kind != "Casualties": continue
		if after.snap[0].grave.size() > fight.snap[0].grave.size() and after.snap[1].grave.size() > fight.snap[1].grave.size():
			return i
	return -1

func wait_for_motion(view) -> void:
	for i in 240:
		if not view._motion_running(): return
		await process_frame
	check(false, "Damage motion resolves without blocking playback")

func capture_erosion(wounds) -> void:
	# Freeze the battle, sampling the same solid volume before and during loss.
	# The game clock resumes where we left it, before the defeated card turns.
	paused = true
	var cube: Dictionary = wounds.cubes.front()
	var center := Vector2i(screen.table.cam.unproject_position(cube.mesh.global_position))
	var sheet := Image.create(720, 360, false, Image.FORMAT_RGB8)
	var stages := [0.0, 0.35, 0.60, 0.85]
	for column in stages.size():
		var progress: float = stages[column]
		wounds.draw_at(cube.delay + cube.time * progress)
		check(is_equal_approx(wounds.erosion.effect.get_shader_parameter("progress"),progress),"Sampled cube erosion clock")
		for block in wounds.cubes:
			var contact: ShaderMaterial = block.shadow.material_override
			check(is_equal_approx(contact.get_shader_parameter("progress"),progress),"Contact follows the solid")
			if progress > 0.0:
				check(is_equal_approx(contact.get_shader_parameter("shed_phase"),block.mesh.get_instance_shader_parameter("shed_phase")),"Shared erosion phase")
				check(contact.get_shader_parameter("shed_axis").is_equal_approx(block.mesh.get_instance_shader_parameter("shed_axis")),"Shared erosion axis")
		check(cube.mesh.visible and cube.shadow.visible,"Visible eroding cube and contact")
		# Isolate the footprint from moving GPU grains. Top row reconstructs
		# the old uniform fade. Bottom row keeps the actual shader response.
		for cloud in wounds.erosion.clouds: cloud.hide()
		for row in 2:
			if row == 0:
				for block in wounds.cubes:
					var shadow: ShaderMaterial = block.shadow.material_override
					shadow.set_shader_parameter("progress",0.)
					shadow.set_shader_parameter("fade",1.-smoothstep(.20,.90,progress))
			else:
				wounds.draw_at(cube.delay + cube.time * progress)
			for frame in 2: await RenderingServer.frame_post_draw
			var sample := root.get_texture().get_image()
			sample.convert(Image.FORMAT_RGB8)
			sheet.blit_rect(sample,Rect2i(center-Vector2i(90,90),Vector2i(180,180)),Vector2i(column*180,row*180))
	check(sheet.save_png(ProjectSettings.globalize_path("res://../.playtest/wound-pair.png")) == OK,"Matched wound erosion capture")
	for cloud in wounds.erosion.clouds: cloud.show()
	wounds.draw_at(wounds.clock)
	paused = false

func damage_sequence(view) -> void:
	var i := find_double_ko(view)
	if not check(i > 0, "Fixture has a double defeat"): return
	Motion.preview["animations"] = true
	Motion.preview["battle_sounds"] = false
	view._seek(i-1, false)
	view._seek(i)
	check(view.next_button.disabled, "Cannot advance during the hit")
	var snap: Array = view.frames[i].snap
	for seat in 2:
		var wounds = view.slot_faces[seat][1].get_node_or_null("Wounds")
		if not check(is_instance_valid(wounds) and wounds.animated, "Charging damage drops on both sides"): continue
		var old: int = view.frames[i-1].snap[seat].charge.dmg
		check(wounds.count == snap[seat].charge.dmg, "One cube per point of damage")
		var card: MeshInstance3D = view.meshes[snap[seat].charge.uid]
		check(wounds.surface == null and card.is_ancestor_of(wounds.cubes.front().mesh), "Damage uses the fighter's physical mesh and table camera")
		for j in wounds.cubes.size():
			check(wounds.cubes[j].mesh.visible == (j < old), "Old damage stays visible, new cubes wait for impact")
	view.auto_play = true
	view._schedule_next()
	check(view.waiting_for_motion and view.timer.is_stopped(), "Read pause waits for damage")
	await wait_for_motion(view)
	view._pause_playback()
	check(view.step == i, "No early advance during impact")
	for seat in 2:
		var wounds = view.slot_faces[seat][1].get_node_or_null("Wounds")
		if is_instance_valid(wounds):
			for cube in wounds.cubes:
				check(cube.mesh.visible, "Dropped damage settles before defeat")
				var dimensions: Vector3 = cube.mesh.global_basis.get_scale()
				check(dimensions.is_equal_approx(Vector3.ONE * dimensions.x), "Card perspective preserves square cube proportions")
	view._seek(i+1)
	await process_frame
	var removing := {}
	var sample_layer = null
	for anchor in view.ghosts.get_children():
		var wounds = anchor.get_node_or_null("Wounds")
		if wounds and wounds.animated and wounds.count == 0:
			check(is_instance_valid(wounds.erosion), "Map wounds dissolve into sand")
			removing[wounds.unit_id] = wounds.cubes.size()
			sample_layer = wounds
	check(view.next_button.disabled, "Cannot advance while wounds dissolve")
	for side in snap:
		check(removing.get(side.charge.uid, 0) == side.charge.dmg, "Clear damage on its original face")
		check(view.meshes[side.charge.uid].basis.y.y > 0.99, "Dissolving wounds precede the flip")
	if sample_layer and DisplayServer.get_name() != "headless" and "--capture" in OS.get_cmdline_user_args():
		await capture_erosion(sample_layer)
	await wait_for_motion(view)
	for side in snap:
		check(view.meshes[side.charge.uid].basis.y.y < -0.99, "Defeated card finishes face down")
		check_defeated_height(view.meshes[side.charge.uid])
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var path := ProjectSettings.globalize_path("res://../.playtest/grave-frame.png")
		check(root.get_texture().get_image().save_png(path) == OK, "Capture the settled defeat piles")
	Motion.preview["animations"] = false

func capture_formation(view, label: String) -> void:
	if DisplayServer.get_name() == "headless" or "--formation-layout" not in OS.get_cmdline_user_args(): return
	for f in 3: await RenderingServer.frame_post_draw
	for group in [view.units.values().map(func(r): return r.card),view.extras.map(func(r): return r.card),view.rival.values()]:
		if group.is_empty(): continue
		var area: Rect2 = screen.hover_preview._footprint(group[0])
		for card in group: area = area.merge(screen.hover_preview._footprint(card))
		print("Formation ",label," ",area)
	var path := ProjectSettings.globalize_path("res://../.playtest/formation-"+label+".png")
	check(root.get_texture().get_image().save_png(path)==OK,"Capture "+label)

func set_formation_offsets(fighters: float, bench: float, rival: float) -> void:
	var tuning = screen.hover_preview.tuning
	tuning._sliders.hand_formation.value = fighters
	tuning._sliders.hand_bench.value = bench
	tuning._sliders.hand_lineup_rival.value = rival
	tuning._apply_camera()
	await process_frame

func run() -> void:
	Motion.preview["animations"] = false
	await stage(Vector2i(1600, 900))
	ring()
	await process_frame
	await process_frame
	var formation = screen.confirmation.formation
	if not check(is_instance_valid(formation) and formation.has_method("gather_sources"), "Map formation opens"):
		quit(1)
		return
	var state = screen.rules.state
	var armies: Array = state.battle.armies.duplicate(true)
	await set_formation_offsets(0,0,0)
	var original: Dictionary = formation.gather_sources()
	var fighter: int = formation.model.deck.front().map_id
	var before: Vector2 = formation.slots.front().get_center()
	var bench_before: Vector2 = formation.extras.front().hit.get_global_rect().get_center()
	var label_before: Vector2 = formation.labels.front().position
	await capture_formation(formation,"original")
	await set_formation_offsets(15,10,20)
	await capture_formation(formation,"adjusted")
	var delta: Vector2 = formation.slots.front().get_center() - before
	check(absf(delta.y + .15 * formation.height) < .1, "F6 moves projected lineup slots")
	check(absf(formation.labels.front().position.y-label_before.y-delta.y) < 3., "First label follows the print")
	check(formation._slot(before+delta)==0, "Moved vanguard accepts a drop")
	var fighter_mesh: MeshInstance3D = formation.units[fighter].card
	check(screen.table.cam.unproject_position(fighter_mesh.global_position).distance_to(before+delta) < .1, "Projected fighter matches its slot")
	var bench_after: Vector2 = formation.extras.front().hit.get_global_rect().get_center()
	check(absf(bench_after.y-bench_before.y+.10*formation.height) < 3.,"F6 moves the bench pick target")
	for enemy in armies[1]:
		var mesh: MeshInstance3D = formation.rival[enemy.id]
		var from: Vector2 = screen.table.cam.unproject_position(original[enemy.id].origin)
		check(screen.table.cam.unproject_position(mesh.global_position).y > from.y + 25.,"F6 lowers rival backs")
		var ink: ShaderMaterial = mesh.get_active_material(0)
		check(ink.get_shader_parameter("print_art") == load(Backs.UNIT), "Opponent remains hidden")
	var bench = formation.extras.front()
	var token: Vector2 = bench.hit.get_global_rect().get_center()
	var target: Vector2 = formation.slots.back().get_center()
	mouse(token, false)
	mouse(token, true, true)
	mouse(target, true)
	mouse(target, false, true)
	await process_frame
	check(formation.model.deck.back().arm == 1, "Smithy Might attaches from the lower row")
	await set_formation_offsets(0,0,0)
	var restored: Dictionary = formation.gather_sources()
	for id in original:
		check(restored[id].is_equal_approx(original[id]), "F6 zero restores each formation pose")
	var vanguard := await reorder(formation)
	check(formation.model.deck.front().arm == 1, "Might follows its unit through the reorder")
	check(state.battle.armies == armies, "Reordering leaves the map roster unchanged")
	check(screen.match_wear.profile(vanguard).is_empty(),"Reorder adds no wear")
	var field_id: int = -100-state.battle.at
	screen.hover_preview.tuning.lighting.wear_field_min = 100.
	screen.hover_preview.tuning.lighting.wear_field_max = 100.
	await process_frame
	if not await fight_from_bell():
		quit(1)
		return
	var playback = screen.confirmation.playback
	check(playback.frames.front().snap[0].deck.front().map_id == vanguard, "Rightmost unit actually leads")
	var marks: Dictionary = screen.match_wear.profile(vanguard).duplicate(true)
	check(marks.get("battles",0)==1,"Committed clash wears vanguard once")
	check(screen.match_wear.profile(vanguard,0).is_empty(),"Playback starts before first clash wear")
	var clashes: int = playback.frames.filter(func(frame): return frame.kind=="Fight").size()
	check(screen.match_wear.profile(field_id).get("scratches",[]).size()==clashes,"One guaranteed battlefield scratch per clash")
	await damage_sequence(playback)
	var charged := false
	for i in playback.frames.size():
		playback._seek(i, false)
		var snap: Array = playback.frames[i].snap
		if snap[0].charge and snap[1].charge: charged = true
		inspect_frame(playback, snap)
	check(charged, "Both charges exercised")
	var lab = screen.attack_lab
	lab.replay(screen)
	lab.pause()
	check(lab._view == playback and not playback.can_return_to_map(),"Preview cannot resolve a live battle")
	lab.seek(0.08)
	lab.restore(screen)
	check(playback.step == playback.frames.size()-1,"Closing preview restores replay position")
	await process_frame
	await process_frame
	check(screen.confirmation.available(screen, "Return"), "Final frame enables Return")
	var final: Array = playback.frames.back().snap
	await check_grave_contacts(playback, final)
	ring()
	await process_frame
	await process_frame
	check(state.phase == "resolve", "Battle returns to the pending order")
	check(screen.match_wear.profile(vanguard)==marks,"Scrub, replay and finish preserve wear")
	check(not lab._last.is_empty(), "Returned battle is available for replay")
	for seat in 2:
		check(not final[seat].grave.is_empty(), "Fixture defeats units on both sides")
		var recovered: Array = state.players[seat].recover.map(func(u): return u.id)
		for unit in final[seat].grave:
			check(unit.map_id in recovered, "Defeated unit returns to its owner")
			var entry: Dictionary = screen.unit_visuals[unit.map_id]
			check(not entry.mesh.has_meta("worn_face"),"Recovered card back does not display unique marks")
			check(entry.mesh.has_meta("wear_owner_profile")== (seat==0),"Only owner can preview combat wear")
			check(entry.at == Rules.BASES[seat] and not entry.ready and entry.mesh.visible, "Visible in defeated mat slot")
	Motion.preview.clear()
	if failures == 0: print("PASS: Map formation drag, rival privacy, mirrored battle, damage timing and recovery")
	quit(failures)
