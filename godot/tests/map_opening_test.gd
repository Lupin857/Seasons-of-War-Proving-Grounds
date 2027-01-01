extends "res://tests/map_formation_battle_test.gd"

var wide := "--wide" in OS.get_cmdline_user_args()
const OpeningLayout = preload("res://map_lab/layout.gd")

# A screenshot can miss a one-frame intersection. Test the full rectangular
# stock (including the rounded corners' bounding boxes) on separating axes.
func _separate(a: Transform3D,b: Transform3D,depth: float) -> bool:
	var half := Vector3(OpeningLayout.Stock.FACE_SIZE.x,depth,OpeningLayout.Stock.FACE_SIZE.y)*0.5
	var mid := Vector3.UP*(OpeningLayout.TileStock.FACE_Y-depth*0.5)
	var delta := a*mid-b*mid
	var axes := [a.basis.x,a.basis.y,a.basis.z,b.basis.x,b.basis.y,b.basis.z]
	for i in 3:
		for j in range(3,6): axes.append(axes[i].cross(axes[j]))
	for axis: Vector3 in axes:
		if axis.length_squared() < 0.000001: continue
		var n := axis.normalized()
		var reach := half.dot((a.basis.transposed()*n).abs()+(b.basis.transposed()*n).abs())
		if absf(delta.dot(n)) >= reach-0.0001: return true
	return false

func _check_deal(intro,stage: int,meshes: Array,depth: float) -> void:
	var span: Vector2 = intro.spans[stage]
	for frame in 121:
		intro.seek(screen,span.x+span.y*frame/120.0)
		for i in meshes.size():
			for j in i:
				if not _separate(meshes[i].global_transform,meshes[j].global_transform,depth):
					check(false,"Stage %d intersects at sample %d/120, cards %d and %d" % [stage,frame,i,j])
					return

func _drag_motion(point: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.relative = point - screen.pointer
	event.position = point
	event.global_position = point
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(event,true)

func _capture(tag: String) -> void:
	if DisplayServer.get_name() == "headless" or "--capture" not in OS.get_cmdline_user_args(): return
	await process_frame
	await RenderingServer.frame_post_draw
	var name := "opening-" + tag + ("-wide" if wide else "") + ".png"
	var path := ProjectSettings.globalize_path("res://../.playtest/" + name)
	check(root.get_texture().get_image().save_png(path) == OK,"Saved " + name)

func _opening() -> void:
	var intro = screen.opening
	screen._new_map()
	if not check(intro.running and screen.resolving_motion,"New match locks input for its opening"): return
	intro.playing = false
	var game = screen.rules
	var state = game.state
	var original: Array = state.draft.duplicate()
	var dealt_fields: Array = state.board.fields.duplicate(true)
	var deck: Array = state.market.unit_decks[0].duplicate()
	check(original.size() == 4,"Four offers before playback")
	check(intro.roll.planes.size() == 6,"Three animated planes with corresponding shadows")
	var planes: Array = intro.roll.planes.duplicate()
	var settings = screen.hover_preview.tuning
	var sun: DirectionalLight3D = screen.table.sun
	var sunlight := sun.rotation_degrees
	var energy := sun.light_energy
	var opacity := sun.shadow_opacity
	var print_marks: Array = screen.tabletop.print_areas
	check(print_marks.size() == 5 and print_marks[3].size.x > print_marks[1].size.x * 3.5,"Printed bases span entire rugs")
	var saved_strength: float = settings.finishes.paper_relief
	settings._sliders.paper_relief.value = 0.5 if saved_strength < .25 else 0.0
	var surface: ShaderMaterial = screen.tabletop.layers[screen.tabletop.sheet.get_texture()]
	check(is_equal_approx(surface.get_shader_parameter("relief_strength"),settings.finishes.paper_relief),"F6 live paper relief")
	settings._sliders.paper_relief.value = saved_strength
	for key in settings.opening:
		check(settings._sliders.has(key),"Opening control exposed for " + key)
	check(is_equal_approx(intro.spans[2].x-intro.spans[1].x,settings.opening.deck_delay_ms*.001),"Deck enters alongside rugs at configured offset")
	intro.seek(screen,(settings.opening.paper_drop_ms + 90)*.001)
	check(sun.rotation_degrees.is_equal_approx(sunlight) and is_equal_approx(sun.light_energy,energy) and is_equal_approx(sun.shadow_opacity,opacity),"Opening follows shared daylight")
	check(intro.roll.puffs.size() == 3 and intro.roll.puffs[0].visible == (settings.opening.dust > 0 and settings.opening.dust_ms > 90),"Parchment contact puff")
	await _capture("impact")
	intro.seek(screen,(settings.opening.paper_drop_ms+settings.opening.paper_hold_ms+settings.opening.paper_ms*.89+25)*.001)
	check(intro.roll.flicks[0].visible == (settings.opening.dust > 0),"Paper flicks dust as its free edges land")
	await _capture("paper-flick")
	intro.seek(screen,intro.spans[1].x + settings.opening.rugs_drop_ms*.00025)
	for entry in planes:
		if not entry.paper:
			check((entry.node.position.z-entry.home.z)*entry.side > 0,"Each rug arrives from its own seat")
	await _capture("rug-entry")
	var rug_hit: float = intro.spans[1].x + settings.opening.rugs_drop_ms*.001
	intro.seek(screen,rug_hit+.085)
	var rug_clouds: Array = intro.roll.puffs.filter(func(puff): return puff.material_override.get_shader_parameter("side") != 0.0)
	for cloud in rug_clouds:
		check(cloud.visible == (settings.opening.rugs_dust > 0 and settings.opening.rug_puff_ms > 85),"Both rug impacts share the contact clock")
	await _capture("rug-impact")
	intro.seek(screen,rug_hit+settings.opening.rug_puff_ms*.001+.01)
	for cloud in rug_clouds: check(not cloud.visible, "Rug dust clears on its own timer")
	intro.seek(screen,rug_hit+(settings.opening.rugs_hold_ms+settings.opening.rugs_ms*.89+25)*.001)
	for cloud in intro.roll.flicks:
		if cloud.material_override.get_shader_parameter("side") != 0.0:
			check(cloud.visible == (settings.opening.rugs_dust > 0),"Flick from each rug's free edge")
	await _capture("rug-flick")
	_check_deal(intro,2,intro.deal.cards+intro.deal.props,OpeningLayout.TileStock.FIELD_THICKNESS)
	_check_deal(intro,7,screen.merchant._opening.choices.map(func(choice): return choice.mesh),OpeningLayout.TileStock.CARD_THICKNESS)
	intro.seek(screen,intro.spans[3].x)
	for card in intro.deal.cards:
		check(card.transform.basis.y.y < 0,"All fields rest facedown before reveal")
	await _capture("facedown")
	if "--capture" in OS.get_cmdline_user_args():
		intro.seek(screen,intro.spans[0].y)
		await _capture("parchment")
		intro.seek(screen,intro.water_start+0.02)
		await _capture("cloth")
		intro.seek(screen,intro.water_start+settings.opening.bowl_land_ms*.001+.37)
		await _capture("water")
	var tags := ["roll","rugs","deal","flip","bell","market","supports","draw"]
	var times := [0.42,0.52,0.56,0.50,0.8,0.7,0.7,0.58]
	for i in tags.size():
		var span: Vector2 = intro.spans[i]
		intro.seek(screen,span.x+times[i]*span.y)
		if i < 2:
			for entry in planes:
				if entry.paper == (i == 0):
					if entry.paper and entry.mat.shader == intro.roll.Shade:
						check(not entry.node.visible,"No duplicate paper projection")
						continue
					if entry.mat.shader == intro.roll.Roll:
						check(entry.node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED,"Physical roll casts both sides")
					check(entry.node.visible and entry.node.material_override == entry.mat,"Surface is rolling")
		if i in [2,3]:
			for sheet in intro.deal.cards + intro.deal.props:
				check(sheet.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED,"Deal and flip keep native casting")
		await _capture(tags[i])
		if i >= 5: check(screen.table_bell.button.visible and screen.table_bell.button.modulate.a == 1.0,"Bell stays visible during the market and draft deal")
	screen._draft_pick(0)
	check(state.draft == original and state.active == 0,"Can't commit a draft pick during the deal")
	intro.seek(screen,0.0)
	for entry in planes: check(not entry.node.visible,"Rewind removes paper and rugs")
	intro.seek(screen,intro.spans[0].y*0.42)
	var skip := InputEventKey.new()
	skip.keycode = KEY_SPACE
	skip.pressed = true
	root.push_input(skip,true)
	skip.pressed = false
	root.push_input(skip,true)
	if not check(not intro.running and not screen.resolving_motion and screen.content.visible,"Space skips to interactive draft"): return
	for entry in planes:
		check(entry.node.cast_shadow == entry.cast,"Shadow mode restored")
		check(entry.node.visible and entry.node.mesh == entry.flat and entry.node.material_override == entry.original,"Original surface restored")
	check(sun.rotation_degrees.is_equal_approx(sunlight) and is_equal_approx(sun.light_energy,energy) and is_equal_approx(sun.shadow_opacity,opacity),"Skip preserves shared daylight")
	check(screen.table.cam.position.is_equal_approx(intro.camera_home),"Camera returned home")
	check(state.draft == original and state.market.unit_decks[0] == deck,"Skip does not redeal or consume a pick")
	check(state.board.fields == dealt_fields, "Scrubbing and skipping preserve the battlefield deal")
	await _capture("ready")
	check(screen.table_bell.button.visible,"Bell remains after skipping")
	var merchant = screen.merchant
	var lip: Vector3 = (merchant.tray_corners[2]+merchant.tray_corners[3])*0.5
	var edge: float = screen.table.cam.unproject_position(lip+merchant.group.position).y
	check(edge > 0 and edge < screen.location_rects[Rules.BASES[1]].get_center().y,"Only the top strip remains visible, clear of the rival Base")
	check(screen.hand_meshes[0].size() == 4 and screen.hand_meshes[1].is_empty(),"One public Shop hand contains all four choices")
	screen._menu()
	var level_picker := screen.modal.find_child("MapDifficulty",true,false) as OptionButton
	if not check(level_picker != null and level_picker.item_count == 3,"Three Map difficulty settings"): return
	level_picker.select(1)
	level_picker.item_selected.emit(1)
	screen._return_to_map()
	check(screen.ai.difficulty == "normal" and state.draft == original,"Difficulty change preserves the deal")
	screen.pending_ai = true
	if "--effects" in OS.get_cmdline_user_args():
		# Keep the same card inventory while forcing all four purchase effects.
		state.market.unit_decks[0].append_array(state.draft)
		state.draft = ["Recruiter", "Scrap Dealer", "Pipewalker", "Dew Collector"]
		for title in state.draft: state.market.unit_decks[0].erase(title)
		screen.render()
		await process_frame
	var picks := [[],[]]
	for i in 4:
		if not check(state.draft.size() == 4-i and state.active == i%2,"One pick per alternating seat"): return
		if i == 1:
			check(screen.hand_meshes[0].size() == 3 and screen.hand_meshes[1].is_empty(),"Shared cards remain in the local fan on the rival turn")
			var rival_pick = screen.merchant.controls.find_child("Draft0", true, false)
			check(is_instance_valid(rival_pick) and rival_pick.disabled,"Rival turn locks the shared fan")
			await _capture("rival-draft")
		picks[i%2].append(state.draft.front())
		if i == 0:
			await process_frame
			var source: Vector2 = screen.shop_sources[0].rect.get_center()
			var target: Vector2 = screen.location_rects[Rules.BASES[0]].get_center()
			for point in [Vector2(15,root.size.y*0.5),target]:
				mouse(source,false)
				mouse(source,true,true)
				_drag_motion(source+Vector2(0,28))
				await process_frame
				_drag_motion(point)
				await process_frame
				if point == target: await _capture("drag")
				check(is_instance_valid(screen.drop_surface) and screen.drag_guides.keys() == [Rules.BASES[0]],"Draft drag highlights only own Base")
				mouse(point,false,true)
				if point != target:
					check(state.draft.size() == 4 and state.active == 0,"Cancel outside Base does not claim a card")
					for frame in 60: await process_frame
			if not check(state.draft.size() == 3,"Dragging to Base claims one free pick"): return
		else:
			screen._draft_pick(0)
		check(screen.resolving_motion,"Draft uses the purchase flight")
		for frame in 240:
			if not screen.resolving_motion: break
			await process_frame
		if not check(not screen.resolving_motion,"Draft pick finishes flying home"): return
		if not state.deployment.is_empty():
			if state.active == 0: await _capture("deployment")
			screen._deploy_pipewalker(-1)
		elif not state.market.fence_offers.is_empty():
			if state.active == 0:
				for frame in 240:
					if not screen.merchant.slide or not screen.merchant.slide.is_valid() or not screen.merchant.slide.is_running(): break
					await process_frame
				await _capture("offer")
			screen._skip_fence()
		for frame in 240:
			if not screen.resolving_motion: break
			await process_frame
	screen.pending_ai = false
	check(state.phase == "planning" and state.round_number == 1,"Four picks advance to planning")
	await _capture("planning")
	for seat in 2:
		var roster: Array = game.at(seat,Rules.BASES[seat]).map(func(unit): return unit.name)
		check(roster == picks[seat] and state.players[seat].water == 2 + picks[seat].count("Dew Collector"),"Correct free units at Base plus any Dew Collector income")
	var players: Array = state.players.duplicate(true)
	# Declining a Recruiter offer puts the offered cards on the bottom.
	deck = state.market.unit_decks[0].duplicate()
	var tuning = screen.hover_preview.tuning
	tuning._panel.show()
	for i in tuning.pages.get_tab_count():
		if tuning.pages.get_tab_title(i) == "Opening": tuning.pages.current_tab = i
	check(tuning.pages.get_current_tab_control().name == &"Opening","F6 Opening tab available")
	await _capture("controls")
	intro.preview(screen)
	if not check(intro.active() and intro.running and screen.rules != game,"Preview uses an isolated draft"): return
	intro.playing = false
	intro.seek(screen,intro.end)
	await _capture("preview")
	intro.finish(screen)
	check(not intro.active() and not intro.running and screen.rules == game,"Preview restores original rules")
	check(state.players == players and state.market.unit_decks[0] == deck and state.phase == "planning","No preview changes to the real match")
	check(state.board.fields == dealt_fields, "F6 preview restores the live battlefield order")

	screen._new_map()
	var original_draft: Array = screen.rules.state.draft.duplicate()
	intro.tick(screen,intro.end+1.0)
	check(not intro.running and screen.content.visible and screen.rules.state.draft == original_draft,"Natural completion leaves draft intact")
	screen._new_map()
	tuning._panel.hide()
	var click := InputEventMouseButton.new()
	click.position = screen.shop_sources[0].rect.get_center()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	root.push_input(click,true)
	click.pressed = false
	root.push_input(click,true)
	check(not intro.running,"Click skips")
	check(screen.rules.state.draft.size()==4,"Click to skip cannot also choose a card")

func run() -> void:
	root.size = Vector2i(3440,1440) if wide else Vector2i(1600,900)
	root.content_scale_size = root.size
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	Motion.preview.animations = true
	await _opening()
	if screen.opening.running: screen.opening.finish(screen)
	app.queue_free()
	for i in 6: await process_frame
	if not failures: print("PASS: opening scrub, skip, free draft, Base placement and isolated F6 preview")
	quit(failures)
